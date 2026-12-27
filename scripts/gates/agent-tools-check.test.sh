#!/bin/bash
# agent-tools-check.sh 的自測：從真的定義複製一份，逐項改壞，確認每種違規都會紅。CI rules job 跑。
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
check="${root}/scripts/gates/agent-tools-check.sh"
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
fail=0; n=0

# t <期望 exit> <名稱> <輸出必含> <agent> <sed 程式>：在乾淨複本上對該檔套 sed 再檢查
t() {
  local want=$1 name=$2 must=$3 agent=$4 prog=$5 out rc
  rm -rf "$work/a"; cp -R "${root}/.claude/agents" "$work/a"
  if [ -n "$prog" ]; then
    sed -E "$prog" "$work/a/${agent}.md" > "$work/x"
    if cmp -s "$work/x" "$work/a/${agent}.md"; then echo "✗ ${name}：夾具沒有改到檔案" >&2; fail=1; return; fi
    cp "$work/x" "$work/a/${agent}.md"
  fi
  out=$(bash "$check" "$work/a" 2>&1); rc=$?; n=$((n + 1))
  if [ "$rc" -eq "$want" ] && [[ "$out" == *"$must"* ]]; then echo "✓ ${name}"; else
    echo "✗ ${name}（期望 exit ${want}、含「${must}」；實得 ${rc}）" >&2; printf '%s\n' "$out" >&2; fail=1; fi
}

t 0 '現行定義' '✓' qa ''
t 0 '改寫正文不受檢' '✓' qa 's/^目標是.*$/改寫過的一句/'
t 1 '缺必要工具' 'merge-reviewer.md：tools: 缺 Bash' merge-reviewer 's/^tools: Bash, /tools: BashOutput, /'
t 1 '實作 agent 不得有 Pencil' 'ios-dev.md：tools: 含禁止的 mcp__pencil__' ios-dev 's/^(tools: .*)$/\1, mcp__pencil__get_app_state/'
t 1 'qa 不得有會切檔的 Pencil 工具' 'qa.md：tools: 含禁止的 mcp__pencil__execute' qa 's/^(tools: .*)$/\1, mcp__pencil__execute/'
t 1 'Explore 不得寫檔' 'Explore.md：tools: 含禁止的 Edit' Explore 's/^(tools: .*)$/\1, Edit/'
t 1 '受限 agent 拿掉 tools: 行' '繼承全部工具' android-dev '/^tools:/d'
t 1 'model 不對' 'ui-designer.md：model 是「haiku」' ui-designer 's/^model: .*/model: haiku/'
t 1 'frontmatter 沒閉合' 'frontmatter' qa '2,$s/^---$//'
rm -rf "$work/a"; cp -R "${root}/.claude/agents" "$work/a"; rm "$work/a/qa.md"; n=$((n + 1))
if out=$(bash "$check" "$work/a" 2>&1) || [[ "$out" != *'qa.md：檔案不存在'* ]]; then echo "✗ 缺檔應紅" >&2; fail=1; else echo "✓ 缺檔"; fi
bash "$check" "$work/none" >/dev/null 2>&1; [ $? -eq 2 ] && echo "✓ 目錄不存在 → exit 2" || { echo "✗ 目錄不存在應 exit 2" >&2; fail=1; }

[ "$fail" -eq 0 ] && echo "✓ agent-tools-check 自測通過（$((n + 1)) 組）"
exit "$fail"
