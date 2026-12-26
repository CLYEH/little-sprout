#!/bin/bash
# 擋人的 PreToolUse hook「逾時仍要擋」自測（LS-687）。CI rules job 每個 PR 都跑。
# 釘住的意圖：Claude Code 對逾時的 hook 預設放行（官方 hooks 文件），所以 fail-closed 的 hook 要有兩層——引擎在接線逾時之前
# 自己 deny、接線設 onFailure: block（CLI ≥2.1.295，管 bash 殼或 python 起不來就卡住的情況）。少任何一層，構造過的長命令就能讓
# 守門消失。fail-open 的 hook（fork-guard、emu-all-guard）相反：不得設，否則 hook 一壞整條產線停擺。
# gh-marker-guard 自己的逾時樣本在 gh-marker-guard.test.sh ⑥，這裡只驗它的接線。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../gates/lib/selftest-helpers.sh
source "${root}/scripts/gates/lib/selftest-helpers.sh"
command -v python3 >/dev/null 2>&1 || { echo "✗ hook-timeout.test.sh：需要 python3" >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# run <hook 路徑> <命令> → rc／out／el（秒）；9 秒沒結束就砍掉，rc=hang（等同 Claude Code 逾時放棄它）
run() {
  local r
  r=$(python3 - "$1" "$2" "$root" <<'PY'
import json, os, signal, subprocess, sys, time
hook, cmd, root = sys.argv[1:]
if cmd.startswith("@"):   # 長命令用算式，不經 argv
    cmd = eval(cmd[1:])
t = time.time()
p = subprocess.Popen(["bash", hook], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                     start_new_session=True, env=dict(os.environ, CLAUDE_PROJECT_DIR=root))
try:
    out = p.communicate(json.dumps({"tool_name": "Bash", "cwd": root, "tool_input": {"command": cmd}}).encode(), 9)[0].decode()
    rc = p.returncode
    if out:
        d = json.loads(out)["hookSpecificOutput"]   # 逾時路徑印的也必須是合法 JSON
        out = d["permissionDecision"] + " " + d["permissionDecisionReason"]
except subprocess.TimeoutExpired:
    os.killpg(p.pid, signal.SIGKILL)
    rc, out = "hang", ""
print(rc, int(time.time() - t), out.replace("\n", " "))
PY
)
  read -r rc el out <<<"$r"
}

# 複製一份 hook，對指定檔做字面替換（old=>new，必須剛好命中一次）
mutant() {   # mutant <檔名> <替換…>
  rm -rf "$work/m"; mkdir -p "$work/m"
  cp "${root}"/scripts/hooks/*.sh "${root}"/scripts/hooks/*.py "${root}/scripts/gates/prod-push-guard.sh" "$work/m/"
  python3 - "$work/m/$1" "${@:2}" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
for e in sys.argv[2:]:
    a, b = e.split("=>")
    if s.count(a) != 1:
        sys.exit("anchor 命中 %d 次：%s" % (s.count(a), a))
    s = s.replace(a, b)
open(sys.argv[1], "w", encoding="utf-8").write(s)
PY
}

# ---- ① 四支引擎卡住 → 到時自己 deny；拿掉時限（mutation）→ 一直卡著，等於放行 ----
nl=$'\n'
# 卡住的寫法刻意包一層 except：時限若改成拋例外，會被判定途中的 except 吞掉
stall="    while True:${nl}        try:${nl}            while True: pass${nl}        except Exception: pass${nl}"
check() {   # check <hook.sh> <引擎檔> <卡住的位置> <啟動時限那行> <無害命令>
  local limit_file=pretool_engine.py limit='TIME_LIMIT = 5'
  [ "$1" != prod-push-guard.sh ] || limit_file=prod-push-guard.sh
  mutant "$2" "$3=>$3${nl}${stall}" || { fail "① $1 卡住版沒建成"; return; }
  python3 - "$work/m/$limit_file" "$limit" <<'PY' || { fail "① $1 時限沒改成"; return; }
import sys
s = open(sys.argv[1], encoding="utf-8").read()
assert s.count(sys.argv[2]) == 1
open(sys.argv[1], "w", encoding="utf-8").write(s.replace(sys.argv[2], "TIME_LIMIT = 1"))
PY
  run "$work/m/$1" "$5"
  if [ "$rc" = 2 ] && has "$out" 'deny' && has "$out" '判定超過' && has "$out" '機器忙碌時可原樣重試'; then ok "① $1 引擎卡住 → 時限到即 deny（${el} 秒）"; else fail "① $1 引擎卡住應 deny（rc=${rc}，${out}）"; fi
  mutant "$2" "$3=>$3${nl}${stall}" "$4=>" || { fail "① $1 mutation 沒建成"; return; }
  run "$work/m/$1" "$5"
  if [ "$rc" = hang ]; then ok "① mutation：$1 拿掉時限 → 卡到被放棄"; else fail "① mutation：$1 拿掉時限後仍有結論（rc=${rc}）"; fi
}
check pretool.sh pretool_engine.py 'def evaluate(cmd, depth, wrapper_haystack, cwd=None):' '    deny_on_timeout(lambda why: write_fd(1, "H0：" + why))' 'ls'
check main-checkout-guard.sh main_checkout_guard.py 'def heredoc_bodies(raw):' '    E.deny_on_timeout(write_timeout_deny)' 'ls'
check large-file-read-guard.sh large_file_read_guard.py 'def _bash_denies_tasks_output(command):' '    E.deny_on_timeout(lambda why: E.write_fd(1, "H-LF0：" + why))' 'ls'
check prod-push-guard.sh prod-push-guard.sh 'def scan(command, depth=0):' 'signal.setitimer(signal.ITIMER_REAL, TIME_LIMIT)' 'ls'

# ---- ② 真的會拖垮引擎的輸入（LS-687 量到：原本超過 30 秒），用未改動的 hook 跑 ----
run "${root}/scripts/gates/prod-push-guard.sh" "@'<<A ' * 15000 + '\nsupabase db push --linked'"
if [ "$rc" = 2 ] && [ "$el" -le 8 ]; then ok "② prod-push-guard 遇到拖垮引擎的長命令 ${el} 秒內 deny"; else fail "② prod-push-guard 長命令應 deny（rc=${rc}，${el} 秒）"; fi

# ---- ③ 正常與偏長的命令不碰時限 ----
for h in hooks/pretool.sh hooks/main-checkout-guard.sh hooks/large-file-read-guard.sh gates/prod-push-guard.sh; do
  for c in 'ls -la' "@'cat > /tmp/ls687-none.md <<\"E\"\n' + 'some text line\n' * 4000 + 'E'"; do
    run "${root}/scripts/$h" "$c"
    if [ "$rc" = 0 ] && [ "$el" -le 3 ]; then ok "③ ${h##*/} 放行正常命令（${el} 秒）"; else fail "③ ${h##*/} 應放行（rc=${rc}，${el} 秒，${out}）"; fi
  done
done

# ---- ④ 接線：接 || exit 2 的一律要設 onFailure: block；fail-open 的兩支都不得有；引擎時限不超過接線逾時的一半 ----
wiring() {   # wiring <settings.json>：印出問題，沒問題則無輸出
  python3 - "$1" "$root" <<'PY'
import json, re, sys
hooks = [h for e in json.load(open(sys.argv[1], encoding="utf-8"))["hooks"]["PreToolUse"] for h in e["hooks"]]
closed = {"pretool.sh", "main-checkout-guard.sh", "prod-push-guard.sh", "large-file-read-guard.sh", "gh-marker-guard.sh"}
opened = {"fork-guard.sh", "emu-all-guard.sh"}
seen = set()
for h in hooks:
    name = re.search(r"([\w-]+\.sh)", h["command"]).group(1)
    seen.add(name)
    block = h.get("onFailure") == "block"
    if ("|| exit 2" in h["command"]) != block:
        print(f"{name}：|| exit 2 與 onFailure: block 必須同時有或同時沒有")
    if name in closed and not block:
        print(f"{name}：fail-closed 卻沒設 onFailure: block")
    if name in opened and ("onFailure" in h or "|| exit 2" in h["command"]):
        print(f"{name}：fail-open 的 hook 不得設")
    if name in closed:
        src = {"gh-marker-guard.sh": "hooks/gh_marker_guard.py", "prod-push-guard.sh": "gates/prod-push-guard.sh"}.get(name, "hooks/pretool_engine.py")
        limit = int(re.search(r"^TIME_LIMIT = (\d+)", open(f"{sys.argv[2]}/scripts/{src}", encoding="utf-8").read(), re.M).group(1))
        if limit * 2 > h["timeout"]:
            print(f"{name}：引擎時限 {limit} 秒太接近接線逾時 {h['timeout']} 秒")
for n in sorted((closed | opened) - seen):
    print(f"{n}：沒有接線")
PY
}
settings="${root}/.claude/settings.json"
bad=$(wiring "$settings"); st=$?
if [ "$st" -eq 0 ] && [ -z "$bad" ]; then ok '④ 接線極性正確'; else fail "④ 接線不符：${bad}（exit ${st}）"; fi
wm() {   # wm <名稱> <python：hs＝{腳本名: hook}>
  python3 - "$settings" "$work/s.json" "$2" <<'PY'
import json, re, sys
d = json.load(open(sys.argv[1], encoding="utf-8"))
hs = {re.search(r"([\w-]+\.sh)", h["command"]).group(1): h for e in d["hooks"]["PreToolUse"] for h in e["hooks"]}
exec(sys.argv[3])
json.dump(d, open(sys.argv[2], "w", encoding="utf-8"))
PY
  if [ -n "$(wiring "$work/s.json")" ]; then ok "④ mutation：$1 → 紅"; else fail "④ mutation：$1 應紅"; fi
}
for h in pretool.sh main-checkout-guard.sh prod-push-guard.sh large-file-read-guard.sh gh-marker-guard.sh; do
  wm "$h 拿掉 onFailure" "del hs['$h']['onFailure']"
done
wm 'onFailure 改成 continue' "hs['pretool.sh']['onFailure'] = 'continue'"
wm 'fork-guard 設 onFailure: block' "hs['fork-guard.sh']['onFailure'] = 'block'"
wm 'emu-all-guard 設 onFailure: block' "hs['emu-all-guard.sh']['onFailure'] = 'block'"
wm '接線逾時縮到 6 秒' "hs['prod-push-guard.sh']['timeout'] = 6"

if [ "${selftest_helpers_fail}" -ne 0 ]; then echo "✗ hook-timeout.test.sh：有失敗" >&2; exit 1; fi
echo "✓ hook-timeout.test.sh 通過（${selftest_helpers_n} 組）"
