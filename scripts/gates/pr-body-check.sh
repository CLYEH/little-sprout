#!/bin/bash
# PR body 檢查（LS-63；LS-700 精簡）：
#   (a) 檔頭段必須含本票票號 LS-<n>——防平行 agent 覆寫暫存檔、把別票的 body 貼上來（LS-53／LS-56，PR #78）。
#   (b) hotfix/* 分支（-backmerge-* 豁免）要有非空 `Hotfix-reason:` 行（LS-351）。
#   (c) --verify：diff 動到 .pen 或新增 SwiftUI View 時，`Design:` 行的板名／id 要對得上設計檔（design-ref-check.sh，LS-316）。
# CI rules job 每個 PR 跑；gh pr create/edit 前可先在本機跑同一支。自測 pr-body-check.test.sh。
#
# 用法：pr-body-check.sh [--branch <name>] [--verify] [--head-sha <sha>] [--base <ref>] <body-file>
#   --branch    預設當前分支；CI 是 detached merge ref，必須傳。票號來源見 lib/branch-ticket.sh。
#   --head-sha  (c) 與 claude/* 票號用的 PR head，預設 HEAD。--base 預設 hotfix/*→origin/main、其餘→origin/development。
#   (c) 的 base 解析不到時略過：CI 的 Design gate step 會再驗一次。
#
# 檔頭段：開頭到第一個內容段落結束。空白行、`#` 標題行、單行 HTML 註解與 `_Requested by …_` 署名行不算內容（一併納入）。
# 票號整字比對、大小寫敏感。exit 0＝過；1＝違規（stdout 最後一行必為 ✗，接了 | tail 也看得到，LS-186）；2＝參數／分支錯誤。
# 改 PR body 不會讓 CI 重跑，rerun 也只重放舊 body：要再 push 或 close/reopen（LS-37）。
set -uo pipefail

self_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

branch=; file=; verify=0; head_sha=; design_ref_base_override=
while [ $# -gt 0 ]; do
  case "$1" in
    --branch)
      if [ -z "${2:-}" ]; then echo "✗ pr-body-check：--branch 缺值" >&2; exit 2; fi
      branch=$2; shift 2 ;;
    --verify) verify=1; shift ;;
    --head-sha)
      # LS-316：design-ref-check 分支反查段用的 PR head（見下）；預設 HEAD（本機當前 checkout）。CI 傳
      # PR head sha 避開 LS-127 merge-ref 誤讀（同 design-notes-check.sh 慣例）。
      if [ -z "${2:-}" ]; then echo "✗ pr-body-check：--head-sha 缺值" >&2; exit 2; fi
      head_sha=$2; shift 2 ;;
    --base)
      # LS-316：design-ref 分支反查段的 base 覆寫（同 design-notes-check.sh 既有的 --base 慣例）；不給時
      # 依 branch 前綴推（hotfix/* → origin/main、其餘 → origin/development，見下）。
      if [ -z "${2:-}" ]; then echo "✗ pr-body-check：--base 缺值" >&2; exit 2; fi
      design_ref_base_override=$2; shift 2 ;;
    -*) echo "✗ pr-body-check：未知參數 $1" >&2; exit 2 ;;
    *)
      if [ -n "$file" ]; then echo "✗ pr-body-check：只接受一個 body 檔（多給了 $1）" >&2; exit 2; fi
      file=$1; shift ;;
  esac
done
[ -n "$file" ] || { echo "✗ pr-body-check：缺 PR body 檔（gh pr create/edit 用的 --body-file）" >&2; exit 2; }
[ -r "$file" ] || { echo "✗ pr-body-check：讀不到 ${file}。" >&2; exit 2; }
[ -n "$branch" ] || branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo DETACHED)

if [ -n "$design_ref_base_override" ]; then
  design_ref_base=$design_ref_base_override
else
  case "$branch" in
    hotfix/*) design_ref_base=origin/main ;;
    *) design_ref_base=origin/development ;;
  esac
fi
# shellcheck source=scripts/gates/lib/branch-ticket.sh
source "${self_dir}/lib/branch-ticket.sh"
ticket=$(branch_ticket "$branch" "$design_ref_base" "${head_sha:-HEAD}" || true)
if [ -z "$ticket" ]; then
  echo "✗ pr-body-check：「${branch}」不是 (feature|fix|hotfix)/LS-<n>-<slug> 工作分支，沒有本票票號可比（CI 請傳 --branch \$HEAD；claude/* 分支要至少有一筆帶 LS-<n> 的 commit）。" >&2
  exit 2
fi

# 抽檔頭段（純 bash 3.2：不依賴 awk 方言）。`|| [ -n "$line" ]` 讓最後一行沒有結尾換行時也讀得到。
head_text=; content=0
while IFS= read -r line || [ -n "$line" ]; do
  case "$line" in
    *[![:space:]]*) ;;
    *) if [ "$content" -eq 1 ]; then break; fi; continue ;;
  esac
  head_text="${head_text}${line}"$'\n'
  stripped="${line#"${line%%[![:space:]]*}"}"
  case "$stripped" in
    '#'*|'<!--'*'-->'*|'_Requested by '*) ;;
    *) content=1 ;;
  esac
done < "$file"

rerun_hint="  修好 body 後 CI 不會自動重跑（pull_request 觸發不含 edited；gh run rerun 也只重放舊 body）——請 close/reopen PR 或再 push 一個 commit（LS-37 實測，COLLABORATION §6）。"
# 所有違規出口共用（LS-186）：止血指示到 stderr 之後，最後一行到 stdout 印 ✗——`| tail -1` 只看得到 stdout，上面的 ✗ 全在 stderr，
# LS-185 就是這樣把紅 body 當綠推上 PR 的。exit code 仍是唯一正式判據。
red_exit() {
  echo "$rerun_hint" >&2
  echo "✗ pr-body-check：未通過（exit 1）——原因見上方 ✗ 各行；請以 exit code 分支，勿接 | tail"
  exit 1
}

if [ -z "$head_text" ]; then
  echo "✗ pr-body-check：PR body 是空的（或只有空白）——檔頭段必須含本票票號 ${ticket}。" >&2
  red_exit
fi

if ! printf '%s' "$head_text" | grep -qE "(^|[^A-Za-z0-9])${ticket}([^0-9]|$)"; then
  others=$(printf '%s' "$head_text" | grep -oE 'LS-[1-9][0-9]*' | sort -u | paste -s -d, - | sed 's/,/, /g')
  echo "✗ pr-body-check：PR body 檔頭段沒有本票票號 ${ticket}（分支 ${branch}）：" >&2
  printf '%s' "$head_text" | sed 's/^/    | /' >&2
  if [ -n "$others" ]; then
    echo "  檔頭段含其他票號（${others}）：若為刻意引用可忽略此句、只需補上 ${ticket}；若非，請確認 body 檔是否被平行 agent 覆寫（LS-53／LS-56 事故；COLLABORATION §3：暫存檔一律 LS-<n>-<用途>.<ext>）。" >&2
  else
    echo "  檔頭段沒有任何 LS-<n>：PR 模板的「LS-」還沒填，或票號寫在更下面——請在檔頭段（Ticket 行）寫 ${ticket}。" >&2
  fi
  red_exit
fi
echo "✓ PR body 檔頭段含本票票號 ${ticket}"

# ---- LS-351 R2（orchestrator 裁定，LS-354 池項 42904905）：hotfix/* 只限巡檢判定「擋住在飛工作」的 harness fix
# （§2）——body 必有非空的 `Hotfix-reason:` 行（容 `- `／`**Hotfix-reason:**`／全形冒號），一句寫明擋住哪張在飛票／PR。
# 本地合併版 back-merge 分支 `hotfix/LS-<n>-backmerge-*`（§2 規定的命名）不是 fix，豁免。
case "$branch" in
  hotfix/LS-*-backmerge-*) ;;
  hotfix/*)
    hr_line=$(grep -m1 -E '^[[:space:]]*([-*][[:space:]]+)?(\*\*)?Hotfix-reason[[:space:]]*(:|：)' "$file" || true)
    hr_text=$(printf '%s' "$hr_line" | sed -E 's/^[[:space:]]*([-*][[:space:]]+)?(\*\*)?Hotfix-reason[[:space:]]*(:|：)(\*\*)?//; s/[[:space:]]+$//; s/^[[:space:]]+//')
    if [ -z "$hr_text" ]; then
      echo "✗ pr-body-check：hotfix 分支（${branch}）的 PR body 需有非空的 \`Hotfix-reason:\` 行，一句寫明擋住哪張在飛票／PR——harness 預設走 feature|fix/* → development，只有巡檢判定擋住在飛工作的 fix 才走 hotfix（COLLABORATION §2，LS-351）。" >&2
      [ -n "$hr_line" ] && echo "    | ${hr_line}" >&2
      red_exit
    fi
    echo "✓ hotfix 分支附 Hotfix-reason" ;;
esac

[ "$verify" -eq 1 ] || exit 0

# ---- (c) design-ref ----
fail=0
design_ref_head=${head_sha:-HEAD}
if design_ref_base_sha=$(git merge-base "$design_ref_base" "$design_ref_head" 2>/dev/null); then
  design_ref_new_views=$(git diff "$design_ref_base_sha"..."$design_ref_head" -- '*.swift' 2>/dev/null | grep '^+' \
    | grep -cE 'struct +[A-Za-z0-9_]+(<[^>]*>)? *: *([A-Za-z0-9_]+ *, *)*(some +)?View\b' || true)
  # LS-489：提案稿（docs/design-proposals/**/*.pen）同觸發，與 ci.yml Design gate 的 pens_touched 一致。
  design_ref_pen_touched=$(git diff --name-only "$design_ref_base_sha"..."$design_ref_head" -- 'design/*.pen' 'docs/design-proposals/*.pen' 2>/dev/null || true)
  if [ "${design_ref_new_views:-0}" -gt 0 ] || [ -n "$design_ref_pen_touched" ]; then
    design_ref_args=("$file" design/littlesprout.pen)
    [ -n "$head_sha" ] && design_ref_args+=(--head-sha "$head_sha")
    if ! bash "${self_dir}/design-ref-check.sh" "${design_ref_args[@]}"; then
      echo "  design-ref-check 未通過（見上方 ✗ 各行）——body 的 Design: 行板名／id 須與 design/littlesprout.pen 頂層節點一致（LS-316）。" >&2
      fail=1
    fi
  fi
fi

if [ "$fail" -eq 1 ]; then
  red_exit
fi
exit 0
