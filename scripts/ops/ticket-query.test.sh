#!/bin/bash
# ticket-query.sh 自測（LS-513）。CI rules job 每個 PR 都跑。PATH 前置假 gh（不打真 API）＋合成 repo。
# 釘住的意圖：巡檢與 Pen 守門靠這三個查詢決定「能不能清模擬器／Pen 是不是開錯檔／設計票在不在飛」，
# 答錯的方向各有代價——把開著的票說成已關會讓巡檢建議刪別人的模擬器；把舊 Linear 票號拿去問 GitHub 會讀到
# 不相干的舊 PR；把沒開工（無 worktree）的設計票算成在飛會讓 qa 的 pen-read 被無故拒跑。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
tq="${root}/scripts/ops/ticket-query.sh"
n=0
ok() { echo "✓ $1"; n=$((n + 1)); }
fail=0
bad() { echo "✗ $1" >&2; fail=1; }
source "${root}/scripts/gates/lib/selftest-helpers.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# ---- 合成 repo：主 checkout＋兩個票 worktree 目錄（LS-701 有、LS-702 沒有）----
repo="$work/repo"
git init -q "$repo"
git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
mkdir -p "$repo/.claude/worktrees/LS-701" "$repo/.claude/worktrees/LS-705"

# ---- 假 gh：依編號回固定結果；呼叫紀錄寫到 GH_LOG ----
mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "${GH_LOG:-/dev/null}"
if [ "${GH_FAIL:-0}" = 1 ]; then echo "HTTP 502: bad gateway" >&2; exit 1; fi
if [ "${GH_FAIL:-0}" = repo ]; then echo "GraphQL: Could not resolve to a Repository with the name 'o/r'. (repository)" >&2; exit 1; fi
if [ "$1 $2" = "issue view" ]; then
  case "$3" in
    701) printf 'https://github.com/o/r/issues/701\tOPEN\t\tlane:design\n' ;;
    702) printf 'https://github.com/o/r/issues/702\tCLOSED\tCOMPLETED\tlane:ui\n' ;;
    703) printf 'https://github.com/o/r/issues/703\tCLOSED\tNOT_PLANNED\t\n' ;;
    704) printf 'https://github.com/o/r/pull/704\tCLOSED\t\t\n' ;;          # 這個號碼是 PR
    *) echo "GraphQL: Could not resolve to an Issue with the number of $3." >&2; exit 1 ;;
  esac
  exit 0
fi
if [ "$1 $2" = "issue list" ]; then
  printf '705\n702\n701\n'   # 705／701 有 worktree、702 沒有；故意不照順序
  exit 0
fi
exit 1
STUB
chmod +x "$work/bin/gh"
run() { PATH="$work/bin:$PATH" GH_LOG="$work/gh.log" bash "$tq" "$@" --repo "$repo"; }

# ---- ① --closed：只印已關閉者，completed→Done、not planned→Canceled ----
out=$(run --closed 701,702,703 2>&1); rc=$?
expect_exit 0 "$rc" '① --closed exit 0'
[ "$out" = "$(printf 'LS-702\tDone\nLS-703\tCanceled')" ] && ok '① 只印已關閉的兩張（開著的 701 不印），名稱對應 Done／Canceled' || bad "① 輸出不符：${out}"

# ---- ② 舊 Linear 票號（≤513）不問 GitHub；號碼其實是 PR、查無此 issue 都不印 ----
: > "$work/gh.log"
out=$(run --closed 480,513,704,799 2>&1); rc=$?
expect_exit 0 "$rc" '② exit 0'
[ -z "$out" ] && ok '② 舊票號／PR 號碼／查無此 issue 都不印' || bad "② 應無輸出：${out}"
expect_not_has "$(cat "$work/gh.log")" 'issue view 480' '② 舊票號 480 沒有拿去問 gh'
expect_not_has "$(cat "$work/gh.log")" 'issue view 513' '② 邊界 513 沒有拿去問 gh'
expect_has "$(cat "$work/gh.log")" 'issue view 704' '② 514 以上才問 gh（704 有問）'

# ---- ③ --lane：印 lane 標籤；沒掛印空行；舊票 exit 3 ----
out=$(run --lane 701 2>/dev/null); rc=$?
expect_exit 0 "$rc" '③ --lane exit 0'
[ "$out" = "lane:design" ] && ok '③ 印出 lane:design' || bad "③ 應為 lane:design：${out}"
out=$(run --lane 703 2>/dev/null); rc=$?
{ [ "$rc" -eq 0 ] && [ -z "$out" ]; } && ok '③ 沒掛 lane 標籤 → 空行、exit 0' || bad "③ 應為空行 exit 0（rc=${rc}，out=${out}）"
out=$(run --lane 799 2>/dev/null); rc=$?
{ [ "$rc" -eq 0 ] && [ -z "$out" ]; } && ok '③ 查無此票 → 空行、exit 0（呼叫端當非 design）' || bad "③ 查無此票應空行 exit 0（rc=${rc}）"
run --lane 209 >/dev/null 2>&1; expect_exit 3 "$?" '③ 舊 Linear 票號 → exit 3（查不了，呼叫端 fail-open）'

# ---- ④ --inflight：開著且有 worktree 才算在飛，依號碼排序 ----
out=$(run --inflight lane:design 2>/dev/null); rc=$?
expect_exit 0 "$rc" '④ --inflight exit 0'
[ "$out" = "$(printf 'LS-701\nLS-705')" ] && ok '④ 只列有 worktree 的 701／705（702 沒 worktree 不算），已排序' || bad "④ 輸出不符：${out}"
expect_has "$(cat "$work/gh.log")" '--label lane:design' '④ 以標籤過濾交給 gh'

# ---- ⑤ gh 壞掉／沒有 gh／參數錯 ----
PATH="$work/bin:$PATH" GH_FAIL=1 bash "$tq" --closed 701 --repo "$repo" >/dev/null 2>&1; expect_exit 1 "$?" '⑤ gh 查詢失敗（非查無此票）→ exit 1'
PATH="$work/bin:$PATH" GH_FAIL=1 bash "$tq" --inflight lane:design --repo "$repo" >/dev/null 2>&1; expect_exit 1 "$?" '⑤ --inflight gh 失敗 → exit 1'
# merge-review R1 m3：repo 解析不到是查詢失敗，不是「查無此票」——回 0 會讓巡檢印「票狀態已查」、--lane 誤報 Pen 開錯檔
PATH="$work/bin:$PATH" GH_FAIL=repo bash "$tq" --closed 701 --repo "$repo" >/dev/null 2>&1; expect_exit 1 "$?" '⑤ repo 解析不到（Could not resolve to a Repository）→ --closed exit 1'
PATH="$work/bin:$PATH" GH_FAIL=repo bash "$tq" --lane 701 --repo "$repo" >/dev/null 2>&1; expect_exit 1 "$?" '⑤ repo 解析不到 → --lane exit 1（不是空行 exit 0）'
mkdir -p "$work/nogh"
for tool in git dirname mktemp grep cat rm sort; do ln -s "$(command -v "$tool")" "$work/nogh/$tool"; done
PATH="$work/nogh" /bin/bash "$tq" --lane 701 --repo "$repo" >/dev/null 2>&1; expect_exit 3 "$?" '⑤ 沒有 gh → exit 3'
run --closed 7x >/dev/null 2>&1; expect_exit 2 "$?" '⑤ --closed 非數字 → exit 2'
run --inflight design >/dev/null 2>&1; expect_exit 2 "$?" '⑤ --inflight 不是 lane:<名稱> → exit 2'
bash "$tq" --repo "$repo" >/dev/null 2>&1; expect_exit 2 "$?" '⑤ 沒給查詢模式 → exit 2'

# ---- ⑥ mutation：拿掉「有 worktree 才算在飛」→ ④ 會多出 702 ----
mut="$work/mut.sh"
sed 's|\[ -d "${ROOT}/.claude/worktrees/LS-${num}" \] \&\& printf|printf|' "$tq" > "$mut"
if diff -q "$tq" "$mut" >/dev/null; then
  bad '⑥ mutant 與原始檔相同（sed 未命中）'
else
  out=$(PATH="$work/bin:$PATH" bash "$mut" --inflight lane:design --repo "$repo" 2>/dev/null)
  has "$out" 'LS-702' && ok '⑥ mutant：拿掉 worktree 判定後 702 被算成在飛（④ 的排除確由該判定造成）' || bad "⑥ mutant 應多出 LS-702：${out}"
fi
# ---- ⑧ mutation：比對放寬回「could not resolve」→ repo 解析不到被當成查無此票、exit 0 ----
mut3="$work/mut3.sh"
sed "s/could not resolve to an? (issue|pull)/could not resolve/" "$tq" > "$mut3"
if diff -q "$tq" "$mut3" >/dev/null; then
  bad '⑧ mutant 與原始檔相同（sed 未命中）'
else
  PATH="$work/bin:$PATH" GH_FAIL=repo bash "$mut3" --closed 701 --repo "$repo" >/dev/null 2>&1
  [ "$?" -eq 0 ] && ok '⑧ mutant：比對放寬後 repo 解析不到回 exit 0（⑤ 的 exit 1 確由收窄的比對造成）' || bad '⑧ mutant 應回 exit 0'
fi
# ---- ⑦ mutation：舊票門檻改成 0 → ② 的 480 會被拿去問 gh ----
mut2="$work/mut2.sh"
sed 's/^LEGACY_MAX=513 /LEGACY_MAX=0 /' "$tq" > "$mut2"
if diff -q "$tq" "$mut2" >/dev/null; then
  bad '⑦ mutant 與原始檔相同（sed 未命中）'
else
  : > "$work/gh.log"
  PATH="$work/bin:$PATH" GH_LOG="$work/gh.log" bash "$mut2" --closed 480 --repo "$repo" >/dev/null 2>&1
  has "$(cat "$work/gh.log")" 'issue view 480' && ok '⑦ mutant：門檻歸零後舊票號被拿去問 gh（② 的略過確由門檻造成）' || bad '⑦ mutant 應問 gh 480'
fi

if [ "$fail" -eq 0 ] && [ "${selftest_helpers_fail:-0}" -eq 0 ]; then
  echo "✓ ticket-query.sh 自測通過"
  exit 0
fi
exit 1
