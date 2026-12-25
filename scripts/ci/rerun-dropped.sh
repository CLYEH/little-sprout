#!/bin/bash
# 補跑被 GitHub 丟棄的 job（LS-683）。呼叫端：.github/workflows/ci-rerun-dropped.yml（CI run 結束後）；也可本機手動執行。
#
# macOS runner 缺貨時，排隊約 15 分以上的 job 會被 GitHub 直接取消，annotation 為「The job was not acquired by Runner of type
# hosted even after multiple attempts」——沒有執行任何 step，與程式無關，此前要人工 `gh run rerun --failed`。
#
# 以下全部成立才補跑：
#   1. run 已結束，且輪數未到 MAX_ATTEMPT——或已到，但距上次補跑（本輪開始時間 run_started_at）至少 RETRY_GAP_MIN 分鐘（LS-682：
#      缺貨可持續數小時，4 輪不夠。被丟棄的 job 都先排隊約 15 分以上，所以缺貨時會一直補；短時間內連續失敗的才停下等人）。
#      另有總時限：從 run 首次建立（created_at，補跑不會改變）起滿 MAX_TOTAL_HOURS 小時就不再補，等人決定；
#   2. 沒有任何 job 是 failure／timed_out；
#   3. 至少一個 job 被取消，且**每一個**被取消的 job 都帶上面那條 annotation。混有其他取消就不補：新 commit／PR 關閉／人工取消
#      不該復活；job 撞 timeout-minutes 時 GitHub 也記成 cancelled（不是 timed_out），同樣在這裡擋下；
#   4. run 仍是最新：pull_request 要有開著的 PR 且 head SHA 相同；push／workflow_dispatch 要分支 tip 相同。舊 run 補跑後會與新 run
#      同一個 concurrency group 而取消新 run；已關閉的 PR 補跑後也不會再有 closed 事件來取消它。
#
# 用法：rerun-dropped.sh <run id>（需 gh 登入／GH_TOKEN、GITHUB_REPOSITORY）
# exit：0＝已補跑或判定不需補跑（印原因）；1＝gh 查詢或 rerun 失敗（不補跑）；2＝參數錯。自測：rerun-dropped.test.sh
set -uo pipefail

run=${1:-}; repo=${GITHUB_REPOSITORY:-}
case "$run" in ''|*[!0-9]*) echo "✗ rerun-dropped：run id 須為整數（得到「${run}」）" >&2; exit 2 ;; esac
[ -n "$repo" ] || { echo "✗ rerun-dropped：缺 GITHUB_REPOSITORY" >&2; exit 2; }
MAX_ATTEMPT=4      # 前幾輪不看間隔
RETRY_GAP_MIN=10   # 到 MAX_ATTEMPT 之後，距上次補跑至少這麼多分鐘才再補
MAX_TOTAL_HOURS=12 # run 首次建立後滿這麼多小時就不再補（不論輪數）
die() { echo "✗ rerun-dropped：$*" >&2; exit 1; }
skip() { echo "→ rerun-dropped：$*，不補跑"; exit 0; }

info=$(gh api "repos/${repo}/actions/runs/${run}" \
  --jq '[.run_attempt, .status, .event, .head_sha, .head_branch, (.head_repository.owner.login // "-"), ((now - (.run_started_at | fromdateiso8601)) / 60 | floor), ((now - (.created_at | fromdateiso8601)) / 60 | floor)] | @tsv') || die "查 run ${run} 失敗"
IFS=$'\t' read -r attempt status event sha branch owner age total <<<"$info"
[ "$status" = completed ] || skip "run ${run} 還在跑（${status}，可能已有人補跑）"
case "$age" in ''|*[!0-9]*) die "run ${run} 的本輪開始時間讀不到（${age}）" ;; esac
case "$total" in ''|*[!0-9]*) die "run ${run} 的建立時間讀不到（${total}）" ;; esac
if [ "$total" -ge $((MAX_TOTAL_HOURS * 60)) ]; then   # RERUN-TOTAL
  echo "::warning::rerun-dropped：run ${run} 首次建立至今已 $((total / 60)) 小時（上限 ${MAX_TOTAL_HOURS} 小時）、第 ${attempt} 輪仍有 job 拿不到 runner，不再自動補跑，需人工決定：之後手動 gh run rerun ${run} --failed，或先停下"; exit 0
fi
if [ "$attempt" -ge "$MAX_ATTEMPT" ] && [ "$age" -lt "$RETRY_GAP_MIN" ]; then   # RERUN-GAP
  echo "::warning::rerun-dropped：run ${run} 已到第 ${attempt} 輪、距上次補跑才 ${age} 分（不到 ${RETRY_GAP_MIN} 分），不再自動補跑，需人工決定"; exit 0
fi

jobs=$(gh api --paginate "repos/${repo}/actions/runs/${run}/jobs?per_page=100" --jq '.jobs[] | [.id, .conclusion, .name] | @tsv') \
  || die "查 run ${run} 的 job 失敗"
real=$(awk -F'\t' '$2=="failure"||$2=="timed_out"{print $3}' <<<"$jobs" | paste -sd' ' -)
if [ -n "$real" ]; then skip "有真的失敗（${real}）"; fi   # RERUN-REAL-FAILURE
dropped=; other=
while IFS=$'\t' read -r id _ name; do
  [ -n "$id" ] || continue
  notes=$(gh api "repos/${repo}/check-runs/${id}/annotations" --jq '.[].message') || die "查 ${name} 的 annotation 失敗"
  if grep -qF 'not acquired by Runner' <<<"$notes"; then dropped="${dropped}${dropped:+ }${name}"; else other="${other}${other:+ }${name}"; fi
done <<<"$(awk -F'\t' '$2=="cancelled"' <<<"$jobs")"
if [ -n "$other" ]; then skip "有不是被丟棄的取消（${other}：新 commit／PR 關閉／人工取消／逾時）"; fi   # RERUN-OTHER-CANCEL
[ -n "$dropped" ] || skip "沒有被丟棄的 job"

case "$event" in
  pull_request)
    heads=$(gh api --method GET "repos/${repo}/pulls" -f state=open -f head="${owner}:${branch}" --jq '.[].head.sha') || die "查 ${branch} 的 PR 失敗"
    [ -n "$heads" ] || skip "PR 已關閉（${branch}）"   # RERUN-PR-CLOSED
    ;;
  push|workflow_dispatch)
    heads=$(gh api "repos/${repo}/branches/${branch}" --jq .commit.sha) || die "查 ${branch} 的 tip 失敗" ;;
  *) skip "不處理 ${event} 事件的 run" ;;
esac
if ! grep -qxF "$sha" <<<"$heads"; then skip "${branch} 已前進，這個 run 是舊的（${sha:0:8}）"; fi   # RERUN-STALE-HEAD

gh run rerun "$run" --repo "$repo" --failed || die "rerun ${run} 失敗"
echo "→ rerun-dropped：第 ${attempt} 輪有 job 沒拿到 runner（${dropped}），已補跑"
