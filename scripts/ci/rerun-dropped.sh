#!/bin/bash
# 補跑被 GitHub 丟棄的 job（LS-683）。呼叫端：.github/workflows/ci-rerun-dropped.yml（CI run 結束後）。
#
# macOS runner 缺貨時，排隊約 15 分以上的 job 會被 GitHub 直接取消，annotation 為「The job was not acquired by Runner of type
# hosted even after multiple attempts」——沒有執行任何 step，與程式無關，此前要人工 `gh run rerun --failed`。
# 只在「沒有任何 job 真的失敗」且「至少一個 job 帶這條 annotation」時補跑，最多到第 MAX_ATTEMPT 輪。真失敗（failure／timed_out）
# 混在裡面時不補跑：反正要修，別再佔 runner。PR 關閉或新 commit 造成的取消沒有這條 annotation，不會被誤補。
#
# 用法：rerun-dropped.sh <run id>（需 GH_TOKEN、GITHUB_REPOSITORY）
# exit：0＝已補跑或判定不需補跑（印原因）；1＝gh 查詢或 rerun 失敗；2＝參數錯。自測：rerun-dropped.test.sh
set -uo pipefail

run=${1:-}; repo=${GITHUB_REPOSITORY:-}
case "$run" in ''|*[!0-9]*) echo "✗ rerun-dropped：run id 須為整數（得到「${run}」）" >&2; exit 2 ;; esac
[ -n "$repo" ] || { echo "✗ rerun-dropped：缺 GITHUB_REPOSITORY" >&2; exit 2; }
MAX_ATTEMPT=4

attempt=$(gh api "repos/${repo}/actions/runs/${run}" --jq .run_attempt) || { echo "✗ rerun-dropped：查 run ${run} 失敗" >&2; exit 1; }
if [ "$attempt" -ge "$MAX_ATTEMPT" ]; then
  echo "::warning::rerun-dropped：run ${run} 已到第 ${attempt} 輪，不再自動補跑（runner 持續缺貨，需人工決定）"; exit 0
fi
jobs=$(gh api --paginate "repos/${repo}/actions/runs/${run}/jobs?per_page=100" --jq '.jobs[] | [.id, .conclusion, .name] | @tsv') \
  || { echo "✗ rerun-dropped：查 run ${run} 的 job 失敗" >&2; exit 1; }
real=$(awk -F'\t' '$2=="failure"||$2=="timed_out"{print $3}' <<<"$jobs" | paste -sd' ' -)
if [ -n "$real" ]; then echo "→ rerun-dropped：有真的失敗（${real}），不補跑"; exit 0; fi   # RERUN-REAL-FAILURE
dropped=
while IFS=$'\t' read -r id _ name; do
  [ -n "$id" ] || continue
  notes=$(gh api "repos/${repo}/check-runs/${id}/annotations" --jq '.[].message') || { echo "✗ rerun-dropped：查 ${name} 的 annotation 失敗" >&2; exit 1; }
  if grep -qF 'not acquired by Runner' <<<"$notes"; then dropped="${dropped}${dropped:+ }${name}"; fi   # RERUN-ANNOTATION
done <<<"$(awk -F'\t' '$2=="cancelled"' <<<"$jobs")"
if [ -z "$dropped" ]; then echo "→ rerun-dropped：沒有被丟棄的 job，不補跑"; exit 0; fi
gh run rerun "$run" --repo "$repo" --failed || { echo "✗ rerun-dropped：rerun ${run} 失敗" >&2; exit 1; }
echo "→ rerun-dropped：第 ${attempt} 輪有 job 沒拿到 runner（${dropped}），已補跑"
