#!/bin/bash
# morning-report-facts.sh 自測（LS-513）。CI rules job 每個 PR 都跑。PATH 前置假 gh（不打真 API）＋合成 repo。
# 釘住的意圖：晨報的事實列現在由這支腳本產出、不再經模型——它答錯就是晨報寫錯，而且沒有人會再讀一次原始資料。
# 所以要釘：(1) 視窗外的舊事件不得混進「近期」；(2)【待裁】區塊逐字、不被截掉開頭；(3) 有一個 check 紅就不能報綠；
# (4) 票的階段由 PR／worktree 推導；(5) gh 壞掉時 git 那一半照出、缺的段落寫進 notes 而不是整支失敗。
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
[{"number":901,"title":"feat: LS-703 審查中的票","headRefName":"feature/LS-703-x","baseRefName":"development","headRefOid":"aaaaaaaabbbbbbbb","url":"https://github.com/o/r/pull/901","isDraft":false,
  "statusCheckRollup":[{"name":"rules","conclusion":"SUCCESS"},{"name":"ci","conclusion":"FAILURE"},{"name":"lint","status":"IN_PROGRESS"}]},
 {"number":902,"title":"chore: LS-704 全綠","headRefName":"feature/LS-704-y","baseRefName":"development","headRefOid":"ccccccccdddddddd","url":"https://github.com/o/r/pull/902","isDraft":false,
  "statusCheckRollup":[{"name":"rules","conclusion":"SUCCESS"}]}]
J
    ;;
  "pr list"*"--state merged"*)
    printf '[{"number":890,"title":"近期併入","baseRefName":"development","mergedAt":"%s","mergeCommit":{"oid":"1111111122222222"}},{"number":800,"title":"三天前併入","baseRefName":"development","mergedAt":"%s","mergeCommit":{"oid":"3333333344444444"}}]\n' "$RECENT" "$OLD"
    ;;
  "api repos"*"aaaaaaaabbbbbbbb/status"*) echo '{"statuses":[{"context":"merge-review","state":"success"}]}' ;;
  "api repos"*) echo '{"statuses":[]}' ;;
  "issue list"*"--state open"*)
    printf '[{"number":701,"title":"設計票","labels":[{"name":"lane:design"}],"url":"https://github.com/o/r/issues/701","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[{"url":"https://github.com/o/r/issues/701#issuecomment-5001","author":{"login":"a"},"createdAt":"%s","body":"舊留言"},{"url":"https://github.com/o/r/issues/701#issuecomment-5002","author":{"login":"b"},"createdAt":"%s","body":"前言不該被帶進去\\\\n【待裁】柔粉方向要不要採\\\\n選項：a 採／b 不採\\\\n建議：a\\\\n不裁的後果：設計票停住"}]},{"number":703,"title":"審查中的票","labels":[{"name":"lane:ui"},{"name":"hold:user"}],"url":"https://github.com/o/r/issues/703","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[]},{"number":705,"title":"還沒開工","labels":[],"url":"https://github.com/o/r/issues/705","updatedAt":"%s","closedAt":null,"stateReason":null,"comments":[{"url":"https://github.com/o/r/issues/705#issuecomment-5003","author":{"login":"a"},"createdAt":"%s","body":"三天前的留言"}]}]\n' "$RECENT" "$OLD" "$RECENT" "$RECENT" "$OLD" "$OLD"
    ;;
  "issue list"*"--state closed"*)
    printf '[{"number":702,"title":"近期完成","labels":[{"name":"lane:backend"}],"url":"u","updatedAt":"%s","closedAt":"%s","stateReason":"COMPLETED","comments":[]},{"number":706,"title":"近期取消","labels":[],"url":"u","updatedAt":"%s","closedAt":"%s","stateReason":"NOT_PLANNED","comments":[]},{"number":650,"title":"三天前完成","labels":[],"url":"u","updatedAt":"%s","closedAt":"%s","stateReason":"COMPLETED","comments":[]}]\n' "$RECENT" "$RECENT" "$RECENT" "$RECENT" "$OLD" "$OLD"
    ;;
  *) echo "stub gh：沒有這個分支：\$*" >&2; exit 1 ;;
esac
STUB
chmod +x "$work/bin/gh"

run() { PATH="$work/bin:$PATH" MORNING_FACTS_NOW=$NOW bash "$facts" --repo "$work/repo" "$@"; }
q() { python3 -c 'import json,sys; d=json.load(open(sys.argv[1])); print(eval(sys.argv[2]))' "$work/out.json" "$1"; }
is() { # is <名稱> <python 表達式> <期望值>
  local got; got=$(q "$2" 2>&1)
  if [ "$got" = "$3" ]; then ok "$1"; else fail "${1}（期望「${3}」，實得「${got}」）"; fi
}

out=$(run --out "$work/out.json" 2>&1); rc=$?
expect_exit 0 "$rc" '① 正常跑 → exit 0'
expect_has "$out" '已寫' '① --out 寫檔並回報'
is '① 輸出是合法 JSON 且無 notes' 'd["notes"]' '[]'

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
mut 's/        return "failure"/        return "success"/' 'M3 有紅仍報綠 → ③ 的 failure 消失' '[p["ci"] for p in d["open_prs"] if p["number"]==901][0]' 'failure'

if [ "${selftest_helpers_fail}" -ne 0 ]; then
  echo "✗ morning-report-facts 自測失敗" >&2
  exit 1
fi
echo "✓ morning-report-facts 自測通過（${selftest_helpers_n} 組）"
