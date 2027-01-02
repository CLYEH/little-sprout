#!/usr/bin/env python3
"""票併入後自動清掉這台機器上的開發殘留（LS-745）。

挑出「已併入、沒人在用」的票，逐張交給 cleanup-merged.sh --apply LS-<n>：worktree、本機分支、專屬模擬器、
Android AVD、DerivedData。能不能刪 worktree 由那支判斷（dirty、未併入、Pen 開著都不刪）；這裡只決定輪到哪些票。

由 .claude/settings.json 的 SessionStart hook 帶 --hook 呼叫。不用 git 的 post-merge：PR 在 GitHub 上併入，這台機器
不會觸發它；而殘留都是這台機器上的 session 產生的，下一個 session 開始時清就夠了。雲端 session 不跑。

用法：cleanup-finished.py [--dry-run|--hook] [--repo <path>]
  （預設）   立刻清，逐張印結果
  --dry-run  只列出會清哪些票、哪些留著與原因
  --hook     印出上次背景清理的結果（SessionStart JSON），再於背景啟動一次；一小時內跑過就不再跑。永遠 exit 0
紀錄：<git common dir>/cleanup-finished.log（上次的完整輸出）與 .json（上次結果）。
自測：scripts/ops/cleanup-finished.test.sh。
"""
import datetime
import fcntl
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
MERGE_AGE = 60 * 60        # 剛併入的票可能還在收尾
BOOT_AGE = 24 * 60 * 60    # 還開著、最近才開機的模擬器可能正在 QA
ACTIVE_AGE = 6 * 60 * 60   # worktree 最近有 commit／切換／pull：可能正要接著做下一輪
INTERVAL = 60 * 60
TICKET = re.compile(r"(?<![A-Za-z0-9])LS-[0-9]+(?![0-9])")
MERGED = re.compile(r"^Merge pull request #\d+ from [^/]+/(?:feature|fix|hotfix)/(LS-[0-9]+)-")
ERRORS = (RuntimeError, OSError, ValueError, KeyError, subprocess.TimeoutExpired)
REMOVED = re.compile(r"^  → (移除|刪除|delete|prune)")


def run(*cmd, cwd=None, timeout=120):
    return subprocess.run(cmd, cwd=cwd, timeout=timeout, text=True, errors="replace",
                          stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def git(root, *args):
    r = run("git", "-C", str(root), *args)
    if r.returncode:
        raise RuntimeError(f"git {args[0]} 失敗：{r.stderr.strip()}")
    return r.stdout


def tickets_in(text):
    return set(TICKET.findall(text))


def worktrees(root):
    """主 checkout 以外、目錄還在的 worktree：(路徑, 分支；detached 為 None, 有沒有 lock)。"""
    found = []
    for block in git(root, "worktree", "list", "--porcelain").split("\n\n"):
        fields = dict(line.partition(" ")[::2] for line in block.splitlines())
        path = fields.get("worktree")
        if path and os.path.isdir(path) and os.path.realpath(path) != str(root):
            found.append((path, fields.get("branch", "").replace("refs/heads/", "") or None, "locked" in fields))
    return found


def simulators():
    if not shutil.which("xcrun"):
        return []
    r = run("xcrun", "simctl", "list", "devices", "-j")
    if r.returncode:
        raise RuntimeError(f"simctl list 失敗：{r.stderr.strip()}")
    return [d for group in json.loads(r.stdout)["devices"].values() for d in group]


def recently_booted(device, now):
    if device.get("state") == "Shutdown":
        return False
    try:
        booted = datetime.datetime.strptime(device["lastBootedAt"], "%Y-%m-%dT%H:%M:%SZ")
    except (KeyError, ValueError):
        return True
    return now - booted.replace(tzinfo=datetime.timezone.utc).timestamp() < BOOT_AGE


def process_dirs():
    r = run("lsof", "-w", "-a", "-d", "cwd", "-Fn")   # 有讀不到的行程時 exit 1，仍有輸出
    dirs = [line[1:] for line in r.stdout.splitlines() if line.startswith("n/")]
    if not dirs:
        raise RuntimeError("lsof 讀不到行程所在目錄，無法確認 worktree 有沒有人在用")
    return dirs


def fetch(root):
    for attempt in range(4):   # session 開始時 patrol.sh 也在 fetch，搶不到 ref lock 會失敗
        try:
            return git(root, "fetch", "-q", "--prune", "origin")
        except RuntimeError:
            if attempt == 3:
                raise
            time.sleep(3)


def worktree_in_use(path, locked, trees, dirs, now):
    real = os.path.realpath(path)
    if locked:
        return f"worktree {path} 被鎖住"
    if any(os.path.realpath(t[0]).startswith(real + "/") for t in trees):
        return f"{path} 裡面還有別的 worktree"
    if any(d == real or d.startswith(real + "/") for d in dirs):
        return f"有程式正在 {path} 裡執行"
    try:
        if git(path, "status", "--porcelain").strip():
            return f"{path} 有未提交的修改"
        head_log = Path(git(path, "rev-parse", "--path-format=absolute", "--git-path", "logs/HEAD").strip())
    except RuntimeError as e:
        return f"讀不到 {path} 的狀態（{e}）"
    if not head_log.exists() or now - head_log.stat().st_mtime < ACTIVE_AGE:
        return f"{path} 6 小時內還有動作"
    return None


def plan(root):
    """回傳 (要清的票, {留著的票: 原因})。還沒併入的票兩邊都不列。"""
    now = time.time()
    bases = ["origin/main", "origin/development"]

    merged_at = {}
    for line in git(root, "log", "--merges", "--format=%ct %s", *bases).splitlines():
        when, _, subject = line.partition(" ")
        m = MERGED.match(subject)
        if m:
            merged_at[m[1]] = max(merged_at.get(m[1], 0), int(when))

    trees = worktrees(root)
    sims = simulators()
    # refname 全名：短名在同名 tag 存在時會變形
    branches = git(root, "for-each-ref", "--format=%(refname)", "refs/heads").split()
    unmerged = git(root, "for-each-ref", "--format=%(refname)", f"--no-merged={bases[0]}",
                   f"--no-merged={bases[1]}", "refs/heads", "refs/remotes/origin").split()

    seen = set()
    for path, branch, locked in trees:
        seen |= tickets_in(f"{branch or ''} {os.path.basename(path)}")
    seen |= {t for b in branches for t in tickets_in(b)}
    seen |= {m[0] for d in sims if (m := re.match(r"LS-[0-9]+(?=-)", d["name"]))}
    avd_home = Path(os.environ.get("ANDROID_AVD_HOME") or Path.home() / ".android/avd")
    seen |= {m[1] for p in avd_home.glob("LS-*.ini") if (m := re.match(r"(LS-[0-9]+)-Pixel8\.ini$", p.name))}
    derived = Path(os.environ.get("LS_DERIVED_DATA_ROOT") or Path.home() / "Library/Developer/Xcode/DerivedData")
    for info in derived.glob("LittleSprout-*/info.plist"):
        m = re.search(r"<key>WorkspacePath</key>\s*<string>(.*?)</string>", info.read_text(errors="replace"))
        seen |= tickets_in(m[1]) if m else set()

    dirs = process_dirs() if trees else []
    commands = run("ps", "-axo", "command").stdout
    head = run("git", "-C", str(root), "symbolic-ref", "-q", "HEAD").stdout

    def reason_to_keep(ticket):
        if now - merged_at[ticket] < MERGE_AGE:
            return "併入不到 60 分鐘"
        if ticket in tickets_in(head):
            return "主 checkout 正在這張票的分支上"
        pending = [b for b in unmerged if ticket in tickets_in(b)]
        if pending:
            return "還有未併入的分支 " + "、".join(re.sub(r"^refs/(heads|remotes)/", "", b) for b in pending)
        for path, branch, locked in trees:
            if ticket not in tickets_in(f"{branch or ''} {os.path.basename(path)}"):
                continue
            if branch is None:
                return f"worktree {path} 不在分支上，無法確認內容已併入"
            busy = worktree_in_use(path, locked, trees, dirs, now)
            if busy:
                return busy
        for d in sims:
            if not d["name"].startswith(ticket + "-"):
                continue
            if recently_booted(d, now):
                return f"模擬器 {d['name']} 開機中，且 24 小時內才開"
            if any("xcodebuild" in c and d["udid"] in c for c in commands.splitlines()):
                return f"模擬器 {d['name']} 正在跑 xcodebuild"
        if re.search(rf"-avd {ticket}-Pixel8(\s|$)", commands, re.M) or f"@{ticket}-Pixel8" in commands:
            return f"Android 模擬器 {ticket}-Pixel8 執行中"
        return None

    ready, kept = [], {}
    for ticket in sorted(seen & merged_at.keys(), key=lambda t: int(t[3:])):
        why = reason_to_keep(ticket)
        if why:
            kept[ticket] = why
        else:
            ready.append(ticket)
    return ready, kept


def clean(root, state, dry_run):
    fetch(root)
    ready, kept = plan(root)
    for ticket, why in kept.items():
        print(f"留著 {ticket}：{why}")
    if dry_run:
        print("會清：" + ("、".join(ready) or "無"))
        return 0
    removed, problems = [], []
    try:
        for ticket in ready:
            # 前面幾張票可能清了好幾分鐘，輪到這張時重看一次有沒有人開始用
            if ticket not in plan(root)[0]:
                print(f"留著 {ticket}：清理途中開始有人用")
                continue
            try:
                r = run("bash", str(HERE / "cleanup-merged.sh"), "--apply", "--local-only", ticket, "--repo", str(root),
                        cwd=root, timeout=900)
                output, result = r.stdout + r.stderr, r.returncode
            except subprocess.TimeoutExpired as e:
                output, result = (e.stdout or b"").decode(errors="replace"), "逾時"
            print(f"==== {ticket}（exit {result}）\n{output}", flush=True)
            removed += [line.strip()[2:] for line in output.splitlines() if REMOVED.match(line)]
            if result:
                problems.append(f"{ticket} 沒清完")
    finally:
        record(state, removed, problems)
    print(f"清掉 {len(removed)} 項" + (f"；{'、'.join(problems)}" if problems else ""))
    return 1 if problems else 0


def record(state, removed, problems):
    last = read_state(state)
    if not last.get("shown", True):   # 還沒有 session 看過上次的結果，累積起來
        removed = last.get("removed", []) + removed
        problems = list(dict.fromkeys(last.get("problems", []) + problems))
    write_state(state, {"removed": removed, "problems": problems, "shown": not (removed or problems)})


def read_state(path):
    try:
        return json.loads(path.read_text())
    except (OSError, ValueError):
        return {}


def write_state(path, data):
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, ensure_ascii=False))
    tmp.replace(path)


def hook(root, log, state):
    last = read_state(state)
    if not last.get("shown", True):
        lines = ["上次自動清理已併入票的開發殘留（scripts/ops/cleanup-finished.py）："]
        lines += [f"- {item}" for item in last.get("removed", [])[:20]]
        if len(last.get("removed", [])) > 20:
            lines.append(f"- …共 {len(last['removed'])} 項")
        if last.get("problems"):
            lines.append(f"⚠ {'、'.join(last['problems'])}；紀錄在 {log}")
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "SessionStart",
                                                 "additionalContext": "\n".join(lines)}}, ensure_ascii=False))
        write_state(state, {**last, "shown": True})
    if log.exists() and time.time() - log.stat().st_mtime < INTERVAL:
        return
    with open(log, "w") as out:
        subprocess.Popen([sys.executable, str(Path(__file__).resolve()), "--repo", str(root)], cwd=root,
                         stdin=subprocess.DEVNULL, stdout=out, stderr=out, start_new_session=True)


def main():
    args = sys.argv[1:]
    repo = os.environ.get("CLAUDE_PROJECT_DIR") or str(HERE)
    if "--repo" in args:
        i = args.index("--repo")
        if i + 1 >= len(args):
            sys.exit("✗ cleanup-finished：--repo 缺值")
        repo = args[i + 1]
        del args[i:i + 2]
    if args not in ([], ["--dry-run"], ["--hook"]):
        print(__doc__, file=sys.stderr)
        return 2
    if os.environ.get("CLAUDE_CODE_REMOTE") == "true":
        if args != ["--hook"]:
            print("雲端 session 沒有要清的東西，略過")
        return 0
    common = Path(git(repo, "rev-parse", "--path-format=absolute", "--git-common-dir").strip()).resolve()
    root, log, state = common.parent, common / "cleanup-finished.log", common / "cleanup-finished.json"
    if args == ["--hook"]:
        hook(root, log, state)
        return 0
    os.chdir(root)
    with open(common / "cleanup-finished.lock", "w") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print("另一個清理正在進行，略過")
            return 0
        try:
            return clean(root, state, args == ["--dry-run"])
        except ERRORS as e:
            if args != ["--dry-run"]:
                record(state, [], [f"清理中斷：{e}"])
            raise


if __name__ == "__main__":
    try:
        sys.exit(main())
    except ERRORS as e:
        print(f"✗ cleanup-finished：{e}；什麼都沒再清", file=sys.stderr)
        sys.exit(0 if "--hook" in sys.argv else 1)
