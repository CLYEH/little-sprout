#!/bin/bash
# 票狀態查詢（LS-513）：任務狀態來源改為 GitHub Issues＋PR 之後，巡檢與 Pen 守門要問的三件事改由這支
# 以 `gh` 回答。票號沿用 `LS-<n>`，`<n>`＝GitHub issue 編號。
#
# 用法：ticket-query.sh (--closed <n,n,…> | --lane <n> | --inflight <lane 標籤>) [--repo <path>]
#   --closed <n,n,…>   這些票號哪些已關閉：每行「LS-<n>\t<Done|Canceled>」（completed→Done、not planned→Canceled），
#                      仍開著／查無此 issue 的不印。patrol.sh 的專屬模擬器段用。
#   --lane <n>         這張票的 lane 標籤：印一行（`lane:design` 之類；沒掛 lane 標籤印空行）。
#                      patrol.sh 的「Pen 開錯檔（實作票）」偵測用。
#   --inflight <標籤>   這個 lane 在飛的票：開著的 issue 掛該標籤、且主 checkout 下有 `.claude/worktrees/LS-<n>`
#                      （有 worktree＝已開工）者，每行一個 `LS-<n>`（依號碼排序，沒有就不印）。
#                      pen-read.sh 與 patrol.sh 的「設計票在飛」判定用（--inflight lane:design）。
#   --repo <path>      指定 repo（任一 worktree 路徑皆可；預設取腳本所在 repo，ROOT 解到主 checkout）
#
# Exit：0＝查過（含空結果）；3＝查不了（沒有 gh，或票號是舊 Linear 票）；2＝參數錯；1＝gh 查詢失敗。
# 呼叫端對非 0 一律 fail-open（退回只用 worktree 判定／印 ?），所以這支不必替「查不到」猜答案。
#
# 舊票：LS-513（含）以前的票號來自已停用的 Linear，編號與 GitHub 的 issue／PR 編號無關（GitHub 編號
# 在切換時已超過 676，兩者不相撞）——這些號碼不拿去問 GitHub，否則會讀到不相干的舊 PR。歷史內容見
# docs/archive/linear/。`--closed` 遇到舊票號直接略過該號；`--lane` 遇到舊票號 exit 3。
#
# 自測：scripts/ops/ticket-query.test.sh（PATH 前置假 gh，不打真 API）掛 CI rules job。
set -uo pipefail

LEGACY_MAX=513   # ≤ 此號碼＝舊 Linear 票，不查 GitHub

MODE=; REPO=; ARG=
while [ $# -gt 0 ]; do
  case "$1" in
    --closed)
      [ -n "${2:-}" ] || { echo "✗ ticket-query：--closed 缺值" >&2; exit 2; }
      case "$2" in *[!0-9,]*|,*|*,|*,,*|'') echo "✗ ticket-query：--closed 須為逗號分隔的票號數字（得到「$2」）" >&2; exit 2 ;; esac
      MODE=closed; ARG=$2; shift ;;
    --lane)
      [ -n "${2:-}" ] || { echo "✗ ticket-query：--lane 缺值" >&2; exit 2; }
      case "$2" in *[!0-9]*|'') echo "✗ ticket-query：--lane 須為單一票號數字（得到「$2」）" >&2; exit 2 ;; esac
      MODE=lane; ARG=$2; shift ;;
    --inflight)
      [ -n "${2:-}" ] || { echo "✗ ticket-query：--inflight 缺值" >&2; exit 2; }
      case "$2" in lane:[a-z]*) ;; *) echo "✗ ticket-query：--inflight 須為 lane 標籤（lane:<名稱>；得到「$2」）" >&2; exit 2 ;; esac
      MODE=inflight; ARG=$2; shift ;;
    --repo)
      [ -n "${2:-}" ] || { echo "✗ ticket-query：--repo 缺值" >&2; exit 2; }
      REPO=$2; shift ;;
    -h|--help)
      echo "用法：ticket-query.sh (--closed <n,n,…> | --lane <n> | --inflight <lane 標籤>) [--repo <path>]（說明見檔頭）"; exit 0 ;;
    *) echo "✗ ticket-query：未知參數 $1" >&2; exit 2 ;;
  esac
  shift
done
[ -n "$MODE" ] || { echo "✗ ticket-query：須指定 --closed／--lane／--inflight 其一" >&2; exit 2; }

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
[ -n "$REPO" ] || REPO="$(cd "${here}/../.." && pwd)"
[ -d "$REPO" ] || { echo "✗ ticket-query：找不到 repo 目錄 ${REPO}" >&2; exit 2; }
common=$(git -C "$REPO" rev-parse --git-common-dir 2>/dev/null) || { echo "✗ ticket-query：${REPO} 不是 git repo" >&2; exit 2; }
case "$common" in /*) ;; *) common="${REPO}/${common}" ;; esac
ROOT=$(cd "$(dirname "$common")" && pwd)

command -v gh >/dev/null 2>&1 || { echo "⚠ ticket-query：沒有 gh，票狀態未查" >&2; exit 3; }
cd "$ROOT" || exit 2

# 只讀 issue 的狀態與標籤，不讀留言內文（留言誰都能寫，見 morning-report-facts.sh 的作者檢查）。
# 查單一 issue：印「<state>\t<stateReason>\t<lane 標籤或空>」。查無此 issue（或該號碼是 PR）→ return 4；
# 其他 gh 失敗 → return 1。issue 與 PR 共用編號，`gh issue view` 對 PR 號碼也會回資料，所以用 url 分辨。
issue_row() {  # $1＝票號數字
  local out err rc
  err=$(mktemp "${TMPDIR:-/tmp}/ticket-query.XXXXXX") || return 1
  out=$(gh issue view "$1" --json state,stateReason,labels,url \
    --jq '[.url, .state, (.stateReason // ""), ([.labels[].name | select(startswith("lane:"))][0] // "")] | @tsv' 2>"$err")
  rc=$?
  if [ "$rc" -ne 0 ]; then
    # 只有「這個號碼不是 issue／PR」才算查無此票；「Could not resolve to a Repository」（repo 改名、remote 設錯、
    # token 看不到 repo）是查詢失敗，不能當成空結果回 exit 0（merge-review R1 m3）。
    if grep -qiE 'could not resolve to an? (issue|pull)' "$err"; then rm -f "$err"; return 4; fi
    cat "$err" >&2; rm -f "$err"; return 1
  fi
  rm -f "$err"
  case "$out" in
    */issues/*) printf '%s\n' "${out#*$'\t'}" ;;
    *) return 4 ;;   # 這個號碼是 PR，不是票
  esac
}

case "$MODE" in
  closed)
    rc_all=0
    old_ifs=$IFS; IFS=,
    for num in $ARG; do
      IFS=$old_ifs
      [ "$num" -gt "$LEGACY_MAX" ] || continue
      row=$(issue_row "$num"); rc=$?
      case "$rc" in
        0) ;;
        4) continue ;;
        *) rc_all=1; continue ;;
      esac
      state=${row%%$'\t'*}; rest=${row#*$'\t'}; reason=${rest%%$'\t'*}
      [ "$state" = CLOSED ] || continue
      case "$reason" in
        NOT_PLANNED|DUPLICATE) printf 'LS-%s\tCanceled\n' "$num" ;;
        *) printf 'LS-%s\tDone\n' "$num" ;;
      esac
    done
    IFS=$old_ifs
    exit "$rc_all"
    ;;
  lane)
    if [ "$ARG" -le "$LEGACY_MAX" ]; then
      echo "⚠ ticket-query：LS-${ARG} 是舊 Linear 票（≤ LS-${LEGACY_MAX}），不查 GitHub" >&2
      exit 3
    fi
    row=$(issue_row "$ARG"); rc=$?
    case "$rc" in
      0) printf '%s\n' "${row##*$'\t'}" ;;
      4) echo ;;   # 查無此票＝沒有 lane 標籤（呼叫端當「非 lane:design」處理）
      *) exit 1 ;;
    esac
    ;;
  inflight)
    nums=$(gh issue list --state open --label "$ARG" --limit 200 --json number --jq '.[].number') || exit 1
    for num in $(printf '%s\n' "$nums" | sort -n); do
      [ -d "${ROOT}/.claude/worktrees/LS-${num}" ] && printf 'LS-%s\n' "$num"
    done
    exit 0
    ;;
esac
