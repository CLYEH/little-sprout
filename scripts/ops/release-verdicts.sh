#!/bin/bash
# 核對一個 SHA 能不能晉升：審查結論，加 --qa 時另看 QA 結論（LS-705，自 promote.sh 抽出）。
# 呼叫端：promote.sh（晉升前）、.github/workflows/release-gate.yml（GitHub 端擋 main，同一套判定）。
#
# 用法：release-verdicts.sh [--range <base>] [--qa] <40 位 SHA>
#       release-verdicts.sh --main <40 位 SHA>
#   --main          能不能進 main：一定要 qa；SHA 已在 origin/test 或 origin/development 上就是晉升，等同 --range origin/main，
#                   否則是 hotfix／revert PR，只看 head。看 commit 不看分支名：把 test tip 取名 hotfix/* 也要逐一核對。
#   --range <base>  核對 <base>..<sha> 第一親鏈上的每個 commit（tip 過了不代表其他的過了）。
#                   內容與重算結果相同的 PR merge 看 PR head；夾帶內容的 merge 和不是 merge 的 commit 看它自己；
#                   merge commit 自己若有非 success 的結論一律擋。不給＝只看 <sha> 自己（hotfix PR 的 head）。
#   --qa            另外要 <sha> 自己的 qa success。
# 結論的來源與格式見 verdict-read.sh。全部列完才回傳，不逐項停。
# exit 0＝都過；1＝有缺或非 success；2＝參數錯、shallow clone 或讀不到（不猜）。自測：promote.test.sh ⑮ 起。
set -uo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

usage() { echo "用法：release-verdicts.sh [--range <base>] [--qa] <40 位 SHA>，或 --main <40 位 SHA>" >&2; exit 2; }
base=; qa=0; sha=; main=0
while [ $# -gt 0 ]; do
  case "$1" in
    --range) [ -n "${2:-}" ] || usage; base=$2; shift 2 ;;
    --qa) qa=1; shift ;;
    --main) main=1; qa=1; shift ;;
    -*) usage ;;
    *) [ -z "$sha" ] || usage; sha=$1; shift ;;
  esac
done
[ -n "$sha" ] || usage
# shallow 邊界的 commit 看不到 parent，會漏掉更早的 PR
[ "$(git rev-parse --is-shallow-repository)" = false ] || { echo "✗ release-verdicts：shallow clone，無法核對完整範圍。" >&2; exit 2; }

if [ "$main" -eq 1 ]; then
  for b in origin/test origin/development; do
    git merge-base --is-ancestor "$sha" "$b"; rc=$?
    case "$rc" in 0) base=origin/main ;; 1) ;; *) echo "✗ release-verdicts：無法判斷 ${sha} 是否在 ${b} 上。" >&2; exit 2 ;; esac
  done
fi

# verdict <context> <sha> → 設 v_rc／v_state／v_desc／v_url；gh 失敗直接結束，不猜
verdict() {
  local line
  line=$(bash "${here}/verdict-read.sh" "$1" "$2"); v_rc=$?
  [ "$v_rc" -ne 2 ] || { echo "✗ release-verdicts：讀不到 ${2} 的 ${1} 結論——不猜，拒絕晉升。" >&2; exit 2; }
  IFS=$'\t' read -r v_state v_desc v_url <<< "$line"
}

if [ -n "$base" ]; then
  commits=$(git rev-list --first-parent "${base}..${sha}") || { echo "✗ release-verdicts：列不出 ${base}..${sha}。" >&2; exit 2; }
else
  commits=$sha
fi
bad=0
for m in $commits; do
  subj=$(git log -1 --format='%h %s' "$m")
  target=$m; note=
  if [ -n "$base" ]; then
    read -r p1 p2 rest <<< "$(git log -1 --format=%P "$m")"
    if [ -n "$rest" ]; then
      note='；多親 merge，要審這個 commit 本身'
    elif [ -n "$p2" ]; then
      merged=$(git merge-tree --write-tree "$p1" "$p2" 2>/dev/null); mt=$?
      if [ "$mt" -gt 1 ]; then
        echo "✗ release-verdicts：無法重算 merge ${subj}（git merge-tree exit ${mt}）。git 要 2.38 以上。" >&2
        exit 2
      fi
      if [ "$mt" -eq 0 ] && [ "$merged" = "$(git rev-parse "${m}^{tree}")" ]; then target=$p2
      else note='；merge 內容和重算結果不同（手解衝突或夾帶），要審這個 commit 本身'; fi
    fi
  fi
  verdict merge-review "$m"
  # merge commit 自己被退就擋；其餘（含它自己 success）都還要看 PR head
  if [ "$v_rc" -ne 1 ] && [ "$target" != "$m" ]; then verdict merge-review "$target"; fi
  case "$v_rc" in
    0) echo "  merge-review: ✓ ${subj}（審的是 ${target:0:7}，${v_desc}）" ;;
    1) echo "  merge-review: ✗ ${subj}——${v_state}（${v_desc}）  ${v_url}"; bad=1 ;;
    *) echo "  merge-review: 缺 ${subj}${note}（merge-reviewer 審過後，在票上留言寫一行：Verdict: merge-review <success|failure> ${target}）"; bad=1 ;;
  esac
done
if [ "$qa" -eq 1 ]; then
  verdict qa "$sha"
  case "$v_rc" in
    0) echo "  qa: ✓ success（${v_desc}）" ;;
    1) echo "  qa: ✗ ${v_state}（${v_desc}）  ${v_url}"; bad=1 ;;
    *) echo "  qa: 缺（qa agent 驗收後，在票上留言寫一行：Verdict: qa <success|failure> ${sha}；SHA 前進就要重驗，orchestrator 不得代寫）"; bad=1 ;;
  esac
fi
exit "$bad"
