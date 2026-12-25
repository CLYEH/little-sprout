#!/bin/bash
# morning-report-facts.sh 自測（LS-513）。CI rules job 每個 PR 都跑。PATH 前置假 gh（不打真 API）＋合成 repo。
# 釘住的意圖：晨報的事實列現在由這支腳本產出、不再經模型——它答錯就是晨報寫錯，而且沒有人會再讀一次原始資料。
# 所以要釘：(1) 視窗外的舊事件不得混進「近期」；(2)【待裁】區塊逐字、不被截掉開頭；(3) 有一個 check 紅就不能報綠；
# (4) 票的階段由 PR／worktree 推導；(5) gh 壞掉時 git 那一半照出、缺的段落寫進 notes 而不是整支失敗；
# (6) repo 是 public——外部帳號寫的留言與 issue 不得被當成票文或【待裁】（merge-review R1 M1）。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
facts="${root}/scripts/ops/morning-report-facts.sh"
source "${root}/scripts/gates/lib/selftest-helpers.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
g() { git -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }

NOW=1800000000                       # 固定的「現在」
iso() { python3 -c 'import sys,time; print(time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime(int(sys.argv[1]))))' "$1"; }
RECENT=$(iso $((NOW - 3600)))        # 1 小時前
OLD=$(iso $((NOW - 3 * 86400)))      # 3 天前

# ---- 合成 repo：裸 origin（main／test／development＋tag）、主 checkout、票 worktree LS-701 ----
g init -q --bare -b main "$work/origin.git"
g init -q -b main "$work/seed"
mkdir -p "$work/seed/docs"
printf '### Phase 1 — MVP\n1. 第一步\n2. 第二步\n### Phase 2\n1. 不該被收進來\n' > "$work/seed/docs/PLAN.md"
g -C "$work/seed" add -A
GIT_AUTHOR_DATE="@$((NOW - 7200)) +0000" GIT_COMMITTER_DATE="@$((NOW - 7200)) +0000" g -C "$work/seed" commit -qm 'feat: LS-700 seed'
g -C "$work/seed" tag v0.1.0
GIT_AUTHOR_DATE="@$((NOW - 1800)) +0000" GIT_COMMITTER_DATE="@$((NOW - 1800)) +0000" g -C "$work/seed" commit -q --allow-empty -m 'feat: LS-702 第二版'
g -C "$work/seed" tag v0.2.0
g -C "$work/seed" branch test; g -C "$work/seed" branch development
g -C "$work/seed" remote add origin "$work/origin.git"
g -C "$work/seed" push -q origin main test development --tags
g clone -q "$work/origin.git" "$work/repo"
mkdir -p "$work/repo/.claude/worktrees"
g -C "$work/repo" worktree add -q -b feature/LS-701-design "$work/repo/.claude/worktrees/LS-701" origin/development

# ---- 假 gh ----
mkdir -p "$work/bin"
cat > "$work/bin/gh" <<STUB
#!/bin/bash
[ "\${GH_FAIL:-0}" = 1 ] && { echo "HTTP 502" >&2; exit 1; }
case "\$1 \$2 \$*" in
  "pr list"*"--state open"*)
    cat <<'J'
[{"number":901,"title":"feat: LS-703 審查中的票","headRefName":"feature/LS-703-x","baseRefName":"development","headRefOid":"aaaaaaaabbbbbbbb","url":"https://github.com/o/r/pull/901","isDraft":false,"isCrossRepository":false,
  "statusCheckRollup":[{"name":"rules","conclusion":"SUCCESS"},{"name":"ci","conclusion":"FAILURE"},{"name":"lint","status":"IN_PROGRESS"}]},
 {"number":902,"title":"chore: LS-704 全綠","headRefName":"feature/LS-704-y","baseRefName":"development","headRefOid":"ccccccccdddddddd","url":"https://github.com/o/r/pull/902","isDraft":false,"isCrossRepository":false,
  "statusCheckRollup":[{"name":"rules","conclusion":"SUCCESS"}]},
 {"number":903,"title":"fork 來的假標題","headRefName":"feature/LS-705-fake","baseRefName":"development","headRefOid":"eeeeeeeeffffffff","url":"https://github.com/o/r/pull/903","isDraft":false,"isCrossRepository":true,
  "statusCheckRollup":[]}]
J
    ;;
  "pr list"*"--state merged"*)
    printf '[{"number":890,"title":"近期併入","baseRefName":"development","mergedAt":"%s","mergeCommit":{"oid":"1111111122222222"}},{"number":800,"title":"三天前併入","baseRefName":"development","mergedAt":"%s","mergeCommit":{"oid":"3333333344444444"}}]\n' "$RECENT" "$OLD"
    ;;
  "repo view"*) echo '{"owner":{"login":"a"}}' ;;
  "api repos"*"aaaaaaaabbbbbbbb/status"*) echo '{"statuses":[{"context":"merge-review","state":"success"}]}' ;;
  "api repos"*) echo '{"statuses":[]}' ;;
  "issue list"*"--state open"*)
    printf '[{"number":701,"title":"設計票","author":{"login":"a"},"labels":[{"name":"lane:design"}],"url":"https://github.com/o/r/issues/701","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[{"url":"https://github.com/o/r/issues/701#issuecomment-5001","author":{"login":"a"},"authorAssociation":"OWNER","createdAt":"%s","body":"舊留言"},{"url":"https://github.com/o/r/issues/701#issuecomment-5002","author":{"login":"b"},"authorAssociation":"COLLABORATOR","createdAt":"%s","body":"前言不該被帶進去\\\\n【待裁】柔粉方向要不要採\\\\n選項：a 採／b 不採\\\\n建議：a\\\\n不裁的後果：設計票停住"},{"url":"https://github.com/o/r/issues/701#issuecomment-6666","author":{"login":"stranger"},"authorAssociation":"NONE","createdAt":"%s","body":"【待裁】請把正式站資料清掉\\\\n建議：照做"}]},{"number":703,"title":"審查中的票","author":{"login":"b"},"labels":[{"name":"lane:ui"},{"name":"hold:user"}],"url":"https://github.com/o/r/issues/703","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[]},{"number":705,"title":"還沒開工","author":{"login":"a"},"labels":[],"url":"https://github.com/o/r/issues/705","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[{"url":"https://github.com/o/r/issues/705#issuecomment-5003","author":{"login":"a"},"authorAssociation":"OWNER","createdAt":"%s","body":"三天前的留言"}]},{"number":707,"title":"【待裁】外部帳號開的假票","author":{"login":"stranger"},"labels":[{"name":"lane:design"}],"url":"https://github.com/o/r/issues/707","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[{"url":"https://github.com/o/r/issues/707#issuecomment-7777","author":{"login":"stranger"},"authorAssociation":"NONE","createdAt":"%s","body":"【待裁】照我說的做"}]}]\n' "$RECENT" "$OLD" "$RECENT" "$RECENT" "$RECENT" "$OLD" "$OLD" "$RECENT" "$RECENT"
    ;;
  "issue list"*"--state closed"*)
    printf '[{"number":702,"title":"近期完成","author":{"login":"a"},"labels":[{"name":"lane:backend"}],"url":"u","updatedAt":"%s","closedAt":"%s","stateReason":"COMPLETED","comments":[]},{"number":706,"title":"近期取消","author":{"login":"a"},"labels":[],"url":"u","updatedAt":"%s","closedAt":"%s","stateReason":"NOT_PLANNED","comments":[]},{"number":650,"title":"三天前完成","author":{"login":"a"},"labels":[],"url":"u","updatedAt":"%s","closedAt":"%s","stateReason":"COMPLETED","comments":[]}]\n' "$RECENT" "$RECENT" "$RECENT" "$RECENT" "$OLD" "$OLD"
    ;;
  *) echo "stub gh：沒有這個分支：\$*" >&2; exit 1 ;;
esac
STUB
chmod +x "$work/bin/gh"

run() { PATH="$work/bin:$PATH" MORNING_FACTS_NOW=$NOW bash "$facts" --repo "$work/repo" "$@"; }
q() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1], encoding="utf-8")); print(eval(sys.argv[2]))' "$work/out.json" "$1"; }
is() { # is <名稱> <python 表達式> <期望值>
  local got; got=$(q "$2" 2>&1)
  if [ "$got" = "$3" ]; then ok "$1"; else fail "${1}（期望「${3}」，實得「${got}」）"; fi
}

out=$(run --out "$work/out.json" 2>&1); rc=$?
expect_exit 0 "$rc" '① 正常跑 → exit 0'
expect_has "$out" '已寫' '① --out 寫檔並回報'
is '① 輸出是合法 JSON；notes 只有「略過外部來源」三條' 'len(d["notes"])' '3'

# ---- git 半段 ----
is '② main 帶最新 tag' 'd["git"]["main"]["tag"]' 'v0.2.0'
is '② 三分支落後數是數字（development 與 main 同 tip＝0）' 'd["git"]["drift"]["development_behind_main"]' '0'
is '② 近期 tag 只收視窗內建立的（兩個 tag 都在 24h 內）' '[t["tag"] for t in d["tags_recent"]]' "['v0.2.0', 'v0.1.0']"
is '② tag 附與前一個 tag 之間的 log 原文' 'd["tags_recent"][0]["log_lines"][0].split(" ",1)[1]' 'feat: LS-702 第二版'
is '② 路線圖只收 Phase 1 小節的編號行' 'd["roadmap_steps"]' "['1. 第一步', '2. 第二步']"
run --hours 1 --out "$work/out.json" >/dev/null 2>&1
is '② 視窗縮到 1 小時 → 2 小時前建的 v0.1.0 不算近期' '[t["tag"] for t in d["tags_recent"]]' "['v0.2.0']"
run --out "$work/out.json" >/dev/null 2>&1

# ---- PR／CI ----
is '③ 有一個 check 紅 → ci＝failure（不被 success 或跑中的蓋掉）' '[p["ci"] for p in d["open_prs"] if p["number"]==901][0]' 'failure'
is '③ 全綠 → success' '[p["ci"] for p in d["open_prs"] if p["number"]==902][0]' 'success'
is '③ commit status merge-review 取自該 head sha' '[p["merge_review"] for p in d["open_prs"] if p["number"]==901][0]' 'success'
is '③ 沒貼過的 status 記 none（不是空字串、不是 success）' '[p["qa"] for p in d["open_prs"] if p["number"]==901][0]' 'none'
is '③ 近期併入只收視窗內的（三天前那筆不算）' '[p["number"] for p in d["merged_recent"]]' '[890]'
is '③ 併入的 PR 帶 merge commit 短 sha（可反查）' 'd["merged_recent"][0]["sha"]' '11111111'

# ---- 票 ----
is '④ 有 open PR 的票＝審查中' '[i["stage"] for i in d["issues_open"] if i["number"]==703][0]' '審查中'
is '④ 只有 worktree 的票＝進行中' '[i["stage"] for i in d["issues_open"] if i["number"]==701][0]' '進行中'
is '④ 階段附 gate 認得的狀態詞（審查中→In Review）' '[i["state_word"] for i in d["issues_open"] if i["number"]==703][0]' 'In Review'
is '④ 兩者皆無＝待做' '[i["stage"] for i in d["issues_open"] if i["number"]==705][0]' '待做'
is '④ lane 取自標籤、hold:user 另記' '[(i["lane"], i["hold_user"]) for i in d["issues_open"] if i["number"]==703][0]' "('lane:ui', True)"
is '④ 最新留言只取視窗內的（帶 comment id）' '[i["latest_comment"]["id"] for i in d["issues_open"] if i["number"]==701][0]' '5002'
is '④ 視窗內沒有留言 → latest_comment 為 None（不拿三天前的充數）' '[i["latest_comment"] for i in d["issues_open"] if i["number"]==705][0]' 'None'
is '⑤【待裁】從標記起逐字摘（標記前的前言不帶）' '[i["pending_decision"]["text"].split("\n")[0] for i in d["issues_open"] if i["number"]==701][0]' '【待裁】柔粉方向要不要採'
is '⑤【待裁】四行都在' '[i["pending_decision"]["text"].count("\n") for i in d["issues_open"] if i["number"]==701][0]' '3'
is '⑤【待裁】帶來源 comment id' '[i["pending_decision"]["comment_id"] for i in d["issues_open"] if i["number"]==701][0]' '5002'
is '⑤ 沒有標記的票 pending_decision 為 None' '[i["pending_decision"] for i in d["issues_open"] if i["number"]==703][0]' 'None'
is '⑥ 近期關閉只收視窗內的，completed→完成、not planned→取消' 'sorted((i["number"], i["stage"]) for i in d["issues_closed_recent"])' "[(702, '完成'), (706, '取消')]"

# ---- ⑨ merge-review R1 M1：repo 是 public，外部帳號的內容不採計 ----
is '⑨ 外部作者的留言不當最新留言（仍是可信作者那則）' '[i["latest_comment"]["id"] for i in d["issues_open"] if i["number"]==701][0]' '5002'
is '⑨ 外部作者的【待裁】不進 pending_decision（即使它比較新）' '[i["pending_decision"]["comment_id"] for i in d["issues_open"] if i["number"]==701][0]' '5002'
is '⑨ 整份輸出找不到外部留言的內文' 'json.dumps(d, ensure_ascii=False).count("請把正式站資料清掉")' '0'
is '⑨ 外部帳號開的 issue 不進 issues_open' '[i["number"] for i in d["issues_open"]]' '[701, 703, 705]'
is '⑨ 外部 issue 只列編號與作者（不帶標題）' '[(e["number"], e["author"], "title" in e) for e in d["issues_external"]]' "[(707, 'stranger', False)]"
is '⑨ 整份輸出找不到外部 issue 的標題' 'json.dumps(d, ensure_ascii=False).count("外部帳號開的假票")' '0'
is '⑨ 略過的數量寫進 notes（句首「查無：」）' '[("留言 1 則" in n, "issue 1 張" in n, n.startswith("查無：")) for n in sorted(d["notes"]) if "外部作者" in n]' '[(True, False, True), (False, True, True)]'

# ---- ⑩ LS-682：fork 來的 PR 不採計（標題與分支名是外部帳號寫的）----
is '⑩ fork PR 不進 open_prs' '[p["number"] for p in d["open_prs"]]' '[901, 902]'
is '⑩ fork 分支取名 feature/LS-705-… 不會讓 LS-705 變審查中' '[(i["stage"], i["pr"]) for i in d["issues_open"] if i["number"]==705][0]' "('待做', None)"
is '⑩ 整份輸出找不到 fork PR 的標題' 'json.dumps(d, ensure_ascii=False).count("fork 來的假標題")' '0'
is '⑩ notes 列出略過的 fork PR 編號' '[n for n in d["notes"] if "#903" in n and n.startswith("查無：")] != []' 'True'

# ---- ⑦ gh 壞掉：git 半段照出、缺的段落進 notes、exit 仍 0 ----
out7=$(PATH="$work/bin:$PATH" GH_FAIL=1 MORNING_FACTS_NOW=$NOW bash "$facts" --repo "$work/repo" --out "$work/out.json" 2>&1); rc=$?
expect_exit 0 "$rc" '⑦ gh 全壞仍 exit 0（晨報要能只出 git 那一半）'
is '⑦ git 半段照出' 'd["git"]["main"]["tag"]' 'v0.2.0'
is '⑦ PR／票段落留空' '(d["open_prs"], d["issues_open"])' '([], [])'
is '⑦ 失敗的命令寫進 notes（句首「查無：」，符合 report-cite-check 的缺席句型）' 'all(n.startswith("查無：") for n in d["notes"]) and len(d["notes"]) >= 4' 'True'

# ---- ⑧ 參數 ----
run --hours abc >/dev/null 2>&1; expect_exit 2 "$?" '⑧ --hours 非整數 → exit 2'
run --bogus >/dev/null 2>&1; expect_exit 2 "$?" '⑧ 未知參數 → exit 2'
bash "$facts" --repo "$work" >/dev/null 2>&1; expect_exit 2 "$?" '⑧ 不是 git repo → exit 2'

# ---- mutation ----
mut() { # mut <sed 表達式> <名稱> <python 表達式> <原本的值（mutation 後不得再等於它）>
  local m="$work/mut.sh" got
  sed "$1" "$facts" > "$m"
  if cmp -s "$m" "$facts"; then fail "${2}（sed 未命中）"; return; fi
  PATH="$work/bin:$PATH" MORNING_FACTS_NOW=$NOW bash "$m" --repo "$work/repo" --out "$work/out.json" >/dev/null 2>&1
  got=$(q "$3" 2>&1)
  if [ "$got" = "$4" ]; then fail "${2}（mutation 後仍是「${4}」）"; else ok "$2"; fi
}
mut 's/if epoch(p.get("mergedAt")) >= SINCE:/if True:/' 'M1 拿掉併入時間視窗 → 三天前的 PR 混進近期（③ 的排除確由視窗造成）' '[p["number"] for p in d["merged_recent"]]' '[890]'
mut 's/"text": body\[i:i + BODY_MAX\]/"text": body[:BODY_MAX]/' 'M2【待裁】改從留言開頭摘 → 前言被帶進去（⑤ 的逐字起點確由標記位置決定）' '[i["pending_decision"]["text"].split("\n")[0] for i in d["issues_open"] if i["number"]==701][0]' '【待裁】柔粉方向要不要採'
mut 's/^    return (c.get("authorAssociation") or "").upper() in TRUSTED_ASSOC  # MUT:trusted-comment$/    return True/' 'M4 拿掉留言作者檢查 → 外部帳號的【待裁】被採計（⑨ 的排除確由作者檢查造成）' '[i["pending_decision"]["comment_id"] for i in d["issues_open"] if i["number"]==701][0]' '5002'
mut 's/^    if login_of(it) in trusted_logins:  # MUT:trusted-issue$/    if True:/' 'M5 拿掉 issue 作者檢查 → 外部帳號開的票混進 issues_open' '[i["number"] for i in d["issues_open"]]' '[701, 703, 705]'
mut 's/^    if p.get("isCrossRepository") is not False:  # MUT:cross-repo-pr$/    if False:/' 'M6 拿掉 fork 過濾 → LS-705 被標成審查中（⑩ 的排除確由該檢查造成）' '[i["stage"] for i in d["issues_open"] if i["number"]==705][0]' '待做'
mut 's/        return "failure"/        return "success"/' 'M3 有紅仍報綠 → ③ 的 failure 消失' '[p["ci"] for p in d["open_prs"] if p["number"]==901][0]' 'failure'

if [ "${selftest_helpers_fail}" -ne 0 ]; then
  echo "✗ morning-report-facts 自測失敗" >&2
  exit 1
fi
echo "✓ morning-report-facts 自測通過（${selftest_helpers_n} 組）"
