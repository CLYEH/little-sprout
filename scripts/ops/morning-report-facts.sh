#!/bin/bash
# 晨報事實收集（LS-513；取代 morning-report workflow 原本的 7 支模型收集員）：把「輸入完全決定輸出」的
# 收集一次做完，印成單一 JSON——git 三分支與 tag、open PR 與 CI／commit status、近 24h 併入的 PR 與 release tag、
# GitHub issue（票）依 lane 的現況與最新留言、近 24h 關閉的票、【待裁】區塊逐字摘、docs/PLAN.md 路線圖步驟。
# 彙整（把素材寫成使用者看得懂的句子）才交給模型（.claude/workflows/morning-report.js 的彙整員）。
#
# 用法：morning-report-facts.sh [--out <file>] [--hours <N>] [--repo <path>]
#   --out    寫到檔案（預設印 stdout）
#   --hours  「近期」視窗小時數（預設 24）
#   --repo   指定 repo（任一 worktree 路徑皆可；預設取腳本所在 repo，解到主 checkout）
# 環境：MORNING_FACTS_NOW=<epoch> 覆寫「現在」（自測用）。
#
# **只採計可信作者的內容**（merge-review R1 M1）：repo 是 public、任何 GitHub 帳號都能開 issue 與留言，所以
# 留言只收 authorAssociation 為 OWNER／MEMBER／COLLABORATOR 的；issue 只收作者是 repo owner 或曾以上述身分
# 留言的帳號開的。其他作者的留言不進 latest_comment／pending_decision，其他作者開的 issue 只列編號與作者
# （issues_external，不帶標題與內文），並各記一條 notes；open PR 只收本 repo 分支開的，fork 來的只在 notes 列編號——外部帳號寫的【待裁】不會出現在晨報裡。
# repo owner 查不到時一律當不可信（fail-closed：寧可晨報少一段，也不把來路不明的內容當票文）。
#
# 每一筆都帶可反查的 id（issue comment id、PR #號、commit sha、tag），供 report-cite-check gate 與
# orchestrator 的抽樣反查。任何一條 git／gh 命令失敗都不中止：該段留空並把失敗的命令寫進 notes
# （晨報要能在 gh 壞掉時照樣出 git 那一半）。只讀不寫（唯一副作用是 git fetch）。
#
# exit：0＝已輸出 JSON（即使部分段落查無）；2＝參數／環境錯誤（不是 git repo、缺 python3）。
# 自測：scripts/ops/morning-report-facts.test.sh（PATH 前置假 gh＋合成 repo，掛 CI rules job）。
set -uo pipefail

OUT=; HOURS=24; REPO=
while [ $# -gt 0 ]; do
  case "$1" in
    --out) [ -n "${2:-}" ] || { echo "✗ morning-report-facts：--out 缺值" >&2; exit 2; }; OUT=$2; shift ;;
    --hours)
      case "${2:-}" in ''|*[!0-9]*) echo "✗ morning-report-facts：--hours 須為整數" >&2; exit 2 ;; esac
      HOURS=$2; shift ;;
    --repo) [ -n "${2:-}" ] || { echo "✗ morning-report-facts：--repo 缺值" >&2; exit 2; }; REPO=$2; shift ;;
    -h|--help) echo "用法：morning-report-facts.sh [--out <file>] [--hours <N>] [--repo <path>]（說明見檔頭）"; exit 0 ;;
    *) echo "✗ morning-report-facts：未知參數 $1" >&2; exit 2 ;;
  esac
  shift
done

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -n "$REPO" ] || REPO="$(cd "${here}/../.." && pwd)"
common=$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null) || { echo "✗ morning-report-facts：${REPO} 不是 git repo" >&2; exit 2; }
case "$common" in /*) ;; *) common="${REPO}/${common}" ;; esac
ROOT=$(cd "$(dirname "$common")" && pwd)
command -v python3 >/dev/null 2>&1 || { echo "✗ morning-report-facts：需要 python3" >&2; exit 2; }

json=$(ROOT="$ROOT" HOURS="$HOURS" python3 - <<'PY'
import calendar
import json
import os
import re
import subprocess
import time

ROOT = os.environ["ROOT"]
HOURS = int(os.environ["HOURS"])
NOW = int(os.environ.get("MORNING_FACTS_NOW") or time.time())
SINCE = NOW - HOURS * 3600
notes = []
BODY_MAX = 1500  # 每則留言最多帶這麼多字給彙整員


def run(cmd, timeout=60):
    """回 (ok, stdout)。失敗把命令記進 notes，不丟例外。"""
    try:
        r = subprocess.run(cmd, cwd=ROOT, capture_output=True, text=True, timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as e:
        notes.append("查無：%s（%s）" % (" ".join(cmd[:4]), type(e).__name__))
        return False, ""
    if r.returncode != 0:
        notes.append("查無：%s（exit %d）" % (" ".join(cmd[:4]), r.returncode))
        return False, r.stdout
    return True, r.stdout


def gh_json(args):
    ok, out = run(["gh"] + args)
    if not ok:
        return None
    try:
        return json.loads(out)
    except ValueError:
        notes.append("查無：gh %s（輸出不是 JSON）" % " ".join(args[:3]))
        return None


def epoch(iso):
    if not iso:
        return 0
    try:
        return calendar.timegm(time.strptime(iso[:19], "%Y-%m-%dT%H:%M:%S"))  # gh 的時間是 UTC（…Z）
    except ValueError:
        return 0


# ---------------- git ----------------
run(["git", "fetch", "-q", "origin", "--tags"], timeout=30)


def short(ref):
    ok, out = run(["git", "rev-parse", "--short", ref])
    return out.strip() if ok else ""


def count(rng):
    ok, out = run(["git", "rev-list", "--count", rng])
    return int(out.strip()) if ok and out.strip().isdigit() else None


ok, tag_main = run(["git", "describe", "--tags", "--abbrev=0", "origin/main"])
git = {
    "main": {"sha": short("origin/main"), "tag": tag_main.strip() if ok else ""},
    "test": {"sha": short("origin/test")},
    "development": {"sha": short("origin/development")},
    "drift": {
        "development_behind_main": count("origin/development..origin/main"),
        "test_behind_main": count("origin/test..origin/main"),
        "test_behind_development": count("origin/test..origin/development"),
    },
    "worktrees": [],
}
worktree_tickets = set()
ok, out = run(["git", "worktree", "list", "--porcelain"])
if ok:
    path = None
    for ln in out.splitlines():
        if ln.startswith("worktree "):
            path = ln[9:]
        elif ln.startswith("branch ") and path:
            branch = ln[7:].replace("refs/heads/", "")
            git["worktrees"].append({"dir": os.path.basename(path), "branch": branch})
            m = re.search(r"LS-(\d+)", os.path.basename(path) + " " + branch)
            if m:
                worktree_tickets.add(int(m.group(1)))

# release tag：近期建立的 vX.Y.Z，附與前一個 tag 之間的 log
tags_recent = []
ok, out = run(["git", "tag", "--sort=-v:refname", "--list", "v*"])
all_tags = out.split() if ok else []
for i, tag in enumerate(all_tags[:12]):
    ok, ct = run(["git", "log", "-1", "--format=%ct", tag])
    if not (ok and ct.strip().isdigit() and int(ct.strip()) >= SINCE):
        continue
    prev = all_tags[i + 1] if i + 1 < len(all_tags) else ""
    ok, lg = run(["git", "log", "--oneline", "%s..%s" % (prev, tag) if prev else tag, "-8"])
    tags_recent.append({"tag": tag, "prev_tag": prev, "log_lines": lg.splitlines() if ok else []})

# ---------------- PR ----------------


def ci_of(rollup):
    states = []
    for c in rollup or []:
        s = (c.get("conclusion") or c.get("state") or c.get("status") or "").upper()
        states.append(s)
    if not states:
        return "none"
    if any(s in ("FAILURE", "ERROR", "TIMED_OUT", "CANCELLED", "ACTION_REQUIRED") for s in states):
        return "failure"
    if any(s in ("PENDING", "QUEUED", "IN_PROGRESS", "EXPECTED", "") for s in states):
        return "pending"
    return "success"


open_prs = []
pr_tickets = {}
prs = gh_json(["pr", "list", "--state", "open", "--limit", "50", "--json",
               "number,title,headRefName,baseRefName,headRefOid,url,isDraft,isCrossRepository,statusCheckRollup"])
prs_external = []
for p in prs or []:
    # fork 來的 PR：標題與分支名都是外部帳號寫的——不進 open_prs、不標「審查中」。欄位缺席也當外部（fail-closed）
    if p.get("isCrossRepository") is not False:  # MUT:cross-repo-pr
        prs_external.append(p.get("number"))
        continue
    sha = p.get("headRefOid") or ""
    statuses = {}
    if sha:
        st = gh_json(["api", "repos/{owner}/{repo}/commits/%s/status" % sha])
        for s in (st or {}).get("statuses", []):
            statuses.setdefault(s.get("context"), s.get("state"))
    open_prs.append({
        "number": p.get("number"), "title": p.get("title"), "head": p.get("headRefName"), "base": p.get("baseRefName"),
        "head_sha": sha[:8], "draft": bool(p.get("isDraft")), "url": p.get("url"), "ci": ci_of(p.get("statusCheckRollup")),
        "merge_review": statuses.get("merge-review", "none"), "qa": statuses.get("qa", "none"),
    })
    m = re.search(r"LS-(\d+)", p.get("headRefName") or "")
    if m:
        pr_tickets[int(m.group(1))] = p.get("number")

merged_recent = []
merged = gh_json(["pr", "list", "--state", "merged", "--limit", "40", "--json", "number,title,baseRefName,mergedAt,mergeCommit"])
for p in merged or []:
    if epoch(p.get("mergedAt")) >= SINCE:
        merged_recent.append({"number": p.get("number"), "title": p.get("title"), "base": p.get("baseRefName"),
                              "merged_at": p.get("mergedAt"), "sha": ((p.get("mergeCommit") or {}).get("oid") or "")[:8]})

# ---------------- 票（GitHub issue）----------------
PENDING_MARK = "【待裁】"
TRUSTED_ASSOC = ("OWNER", "MEMBER", "COLLABORATOR")


def trusted_comment(c):
    return (c.get("authorAssociation") or "").upper() in TRUSTED_ASSOC  # MUT:trusted-comment


def login_of(x):
    return ((x or {}).get("author") or {}).get("login") or ""


skipped_comments = {}  # 票號 -> 被略過的外部留言數


def comment_of(c):
    url = c.get("url") or ""
    m = re.search(r"issuecomment-(\d+)", url)
    return {"id": m.group(1) if m else "", "url": url, "author": (c.get("author") or {}).get("login", ""),
            "created_at": c.get("createdAt"), "body": (c.get("body") or "")[:BODY_MAX]}


def issue_entry(it):
    labels = [l.get("name") for l in it.get("labels") or []]
    lane = next((l for l in labels if l.startswith("lane:")), "")
    all_comments = it.get("comments") or []
    comments = [c for c in all_comments if trusted_comment(c)]
    if len(comments) != len(all_comments):
        skipped_comments[it.get("number")] = len(all_comments) - len(comments)
    recent = [c for c in comments if epoch(c.get("createdAt")) >= SINCE]
    latest = comment_of(recent[-1]) if recent else None
    pending = None
    for c in reversed(comments):
        body = c.get("body") or ""
        i = body.find(PENDING_MARK)
        if i >= 0:
            pc = comment_of(c)
            pending = {"comment_id": pc["id"], "url": pc["url"], "text": body[i:i + BODY_MAX]}
            break
    n = it.get("number")
    # stage＝COLLABORATION §5 的階段名；state_word＝report-cite-check 認得的整字狀態詞（「LS-<n>＋狀態詞」那種引據用）
    if n in pr_tickets:
        stage, word = "審查中", "In Review"
    elif n in worktree_tickets:
        stage, word = "進行中", "In Progress"
    else:
        stage, word = "待做", "open"
    return {"ticket": "LS-%s" % n, "number": n, "title": it.get("title"), "lane": lane, "hold_user": "hold:user" in labels,
            "stage": stage, "state_word": word, "pr": pr_tickets.get(n), "url": it.get("url"), "updated_at": it.get("updatedAt"),
            "comment_count": len(comments), "latest_comment": latest, "pending_decision": pending}


FIELDS = "number,title,author,labels,url,updatedAt,closedAt,stateReason,comments"
open_raw = gh_json(["issue", "list", "--state", "open", "--limit", "100", "--json", FIELDS]) or []
closed_raw = gh_json(["issue", "list", "--state", "closed", "--limit", "40", "--json", FIELDS]) or []
# 可信帳號＝repo owner＋曾以 OWNER／MEMBER／COLLABORATOR 身分留言的帳號（issue 本身的 JSON 沒有 authorAssociation）
trusted_logins = set()
owner = gh_json(["repo", "view", "--json", "owner"])
owner_login = ((owner or {}).get("owner") or {}).get("login") or ""
if owner_login:
    trusted_logins.add(owner_login)
else:
    notes.append("查無：repo owner（無法判定 issue 作者是否可信，所有 issue 一律不採計）")
for it in open_raw + closed_raw:
    for c in it.get("comments") or []:
        if trusted_comment(c) and login_of(c):
            trusted_logins.add(login_of(c))
issues_external = []


def trusted_issue(it):
    if login_of(it) in trusted_logins:  # MUT:trusted-issue
        return True
    issues_external.append({"number": it.get("number"), "url": it.get("url"), "author": login_of(it)})
    return False


issues_open = []
for it in open_raw:
    if trusted_issue(it):
        issues_open.append(issue_entry(it))
issues_open.sort(key=lambda e: (e["lane"] or "~", e["number"] or 0))

issues_closed = []
for it in closed_raw:
    if epoch(it.get("closedAt")) < SINCE:
        continue
    if not trusted_issue(it):
        continue
    e = issue_entry(it)
    e["stage"] = "取消" if (it.get("stateReason") or "").upper() in ("NOT_PLANNED", "DUPLICATE") else "完成"
    e["state_word"] = "Canceled" if e["stage"] == "取消" else "Done"
    e["closed_at"] = it.get("closedAt")
    issues_closed.append(e)

# ---------------- 路線圖 ----------------
roadmap = []
try:
    grab = False
    for ln in open(os.path.join(ROOT, "docs/PLAN.md"), encoding="utf-8"):
        if ln.startswith("### Phase 1"):
            grab = True
            continue
        if grab and ln.startswith("### "):
            break
        if grab and re.match(r"^[0-9]+\. ", ln):
            roadmap.append(ln.rstrip("\n"))
except OSError:
    notes.append("查無：docs/PLAN.md")

if skipped_comments:
    notes.append("查無：略過外部作者的留言 %d 則、不採計（%s）" % (
        sum(skipped_comments.values()), "、".join("LS-%s" % n for n in sorted(skipped_comments))))
if prs_external:
    notes.append("查無：略過 fork 來的 PR %d 支、不採計（%s）" % (
        len(prs_external), "、".join("#%s" % n for n in prs_external)))
if issues_external:
    notes.append("查無：略過外部作者開的 issue %d 張、不採計（%s）" % (
        len(issues_external), "、".join("#%s" % e["number"] for e in issues_external)))

print(json.dumps({
    "generated_at": NOW, "window_hours": HOURS,
    "git": git, "tags_recent": tags_recent, "open_prs": open_prs, "merged_recent": merged_recent,
    "issues_open": issues_open, "issues_closed_recent": issues_closed, "issues_external": issues_external,
    "roadmap_steps": roadmap, "notes": notes,
}, ensure_ascii=False, indent=1))
PY
) || { echo "✗ morning-report-facts：收集引擎異常中止" >&2; exit 2; }

if [ -n "$OUT" ]; then
  printf '%s\n' "$json" > "$OUT" || { echo "✗ morning-report-facts：寫不進 ${OUT}" >&2; exit 2; }
  echo "✓ morning-report-facts：已寫 ${OUT}"
else
  printf '%s\n' "$json"
fi
