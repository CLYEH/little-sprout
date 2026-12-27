#!/bin/bash
# Agent 定義的工具與 model 檢查（LS-87；LS-700 精簡：不再釘正文字樣——措辭由寫定義的人判斷）。
# `tools:` 是窮舉白名單：漏列必要工具，該 agent 的工作會靜默做不到；列了不該有的工具，實作或唯讀 agent 會動到共用設計檔。
#   REQUIRED   必要工具（整字）。沒有 tools: 行＝繼承全部，算有。
#   FORBIDDEN  禁止工具（字首）。沒有 tools: 行＝繼承全部，算違規。實作 agent 不碰 Pencil（LS-188／LS-192 越權改檔）；
#              qa／審查／巡檢不持有會切換 Pen 開啟檔的工具（LS-208／LS-349）；Explore 唯讀。
#   MODEL      期望的 model 別名（docs/COLLABORATION.md §1）；別名打錯會靜默退回預設模型。
# 用法：agent-tools-check.sh [<agents 目錄>]。exit 0／1 違規（列出全部）／2 參數或路徑錯誤。CI rules job；自測同名 .test.sh。
set -uo pipefail

[ $# -le 1 ] || { echo "✗ agent-tools-check：只接受一個 agents 目錄參數" >&2; exit 2; }
if [ $# -eq 1 ]; then dir=$1; else
  dir="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)/.claude/agents"
fi
[ -d "$dir" ] || { echo "✗ agent-tools-check：找不到目錄 ${dir}" >&2; exit 2; }

PEN_WRITE="mcp__pencil__execute mcp__pencil__read_skill mcp__pencil__browser"
# <agent>|<model>|<必要工具>|<禁止字首>
RULES="ios-dev|sonnet|Bash Read Edit Write Grep Glob Agent|mcp__pencil__
android-dev|sonnet|Bash Read Edit Write Grep Glob Agent|mcp__pencil__
qa|sonnet|Bash Read mcp__pencil__get_app_state|Edit Write NotebookEdit ${PEN_WRITE}
merge-reviewer|opus|Bash Read|Edit Write NotebookEdit ${PEN_WRITE}
dead-code-sweeper|sonnet|Bash Read|Edit Write NotebookEdit ${PEN_WRITE}
Explore|sonnet|Bash Read Grep Glob|Edit Write NotebookEdit Agent mcp__pencil__ mcp__linear__
ui-designer|opus|Bash mcp__pencil__execute|
visual-reviewer|opus|Bash mcp__pencil__execute|"

hits=
while IFS='|' read -r agent model required forbidden; do
  f="${dir}/${agent}.md"
  if [ ! -r "$f" ]; then hits+="    ${agent}.md：檔案不存在"$'\n'; continue; fi
  if ! fm=$(awk 'NR==1 { if ($0 !~ /^---[ \t\r]*$/) exit 1; next } /^---[ \t\r]*$/ { ok=1; exit } { print } END { exit ok ? 0 : 1 }' "$f"); then
    hits+="    ${agent}.md：frontmatter 沒有以 --- 開頭並閉合"$'\n'; continue
  fi
  got_model=$(sed -nE 's/^model:[[:space:]]*([^[:space:]]*).*$/\1/p' <<<"$fm")
  [ "$got_model" = "$model" ] || hits+="    ${agent}.md：model 是「${got_model:-（沒有）}」，應為 ${model}"$'\n'
  if ! grep -q '^tools:' <<<"$fm"; then
    [ -z "$forbidden" ] || hits+="    ${agent}.md：沒有 tools: 行＝繼承全部工具，包含禁止的 ${forbidden}"$'\n'
    continue
  fi
  tools=" $(sed -n 's/^tools://p' <<<"$fm" | tr ',\r\t' '   ' | tr -s ' ') "
  for t in $required; do
    case "$tools" in *" $t "*) ;; *) hits+="    ${agent}.md：tools: 缺 ${t}"$'\n' ;; esac
  done
  for t in $forbidden; do
    case "$tools" in *" $t"*) hits+="    ${agent}.md：tools: 含禁止的 ${t}"$'\n' ;; esac
  done
done <<<"$RULES"

if [ -n "$hits" ]; then
  echo "✗ agent-tools-check：" >&2; printf '%s' "$hits" >&2; exit 1
fi
echo "✓ agent-tools-check：$(grep -c . <<<"$RULES") 份 agent 定義的工具與 model 正確"
