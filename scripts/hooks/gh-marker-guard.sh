#!/bin/bash
# PreToolUse fail-closed gate（LS-682）：擋 agent 用 `gh` 把核可標記／正式站部署 token 寫進 GitHub 留言、review 或 PR／issue
# 內文——agent 與使用者共用 repo owner 帳號，寫出去就會被核可 gate 當成使用者本人核可。選 fail-closed 的理由：漏擋＝破壞性變更
# 未經使用者核可就能併入，不可逆；擋錯只是多一次「先把內文寫成檔再留言」。
#
# bash 只做「讀 stdin → 呼叫引擎 → 轉譯」；字樣、規則 G0–G3、盲區全部在 scripts/hooks/gh_marker_guard.py 檔頭。
# 註冊：.claude/settings.json PreToolUse matcher `Bash`（獨立一條，接 `|| exit 2`）。
# deny：stdout 印 deny JSON、stderr 同一句、exit 2；允許：exit 0、無輸出。自測 gh-marker-guard.test.sh（CI rules job）。
set -u

RESPONDED=
COLL_REF="docs/COLLABORATION.md §7"

json_deny() {
  printf '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"deny","permissionDecisionReason":"%s"}}' "$1"
}

final_deny() {
  json_deny "$1"
  printf '%s\n' "$1" >&2
  RESPONDED=1
  exit 2
}

final_allow() {
  RESPONDED=1
  exit 0
}

on_exit() {
  if [ -z "$RESPONDED" ]; then
    json_deny "G0：gh-marker-guard.sh 未預期中止（fail-closed，見 ${COLL_REF}）"
    exit 2
  fi
}
trap on_exit EXIT

SCRIPT_DIR="${BASH_SOURCE[0]%/*}"
[ "$SCRIPT_DIR" != "${BASH_SOURCE[0]}" ] || SCRIPT_DIR="."
ENGINE_PY="${SCRIPT_DIR}/gh_marker_guard.py"

# ---- 讀 stdin：用內建 `read -d ''`，不倚賴外部 cat（PATH 淨空時仍要撐到這裡；同其餘 hook）----
input=
IFS= read -r -d '' input || true
[ -n "$input" ] || final_deny "G0：stdin 是空的，無法判斷 tool_input（fail-closed），見 ${COLL_REF}"

command -v python3 >/dev/null 2>&1 || final_deny "G0：python3 不存在，無法執行 LS-682 命令評估引擎（fail-closed），見 ${COLL_REF}"
[ -f "$ENGINE_PY" ] || final_deny "G0：gh_marker_guard.py 不存在（fail-closed），見 ${COLL_REF}"

# run rc：0＝allow；2＝deny（stdout 是理由文字，這裡才包成 JSON）；其他＝執行異常，fail-closed。
out=$(printf '%s' "$input" | python3 "$ENGINE_PY")
rc=$?
case "$rc" in
  0) final_allow ;;
  2)
    [ -n "$out" ] || out="G0：命令評估引擎回傳 deny 但無理由文字（fail-closed），見 ${COLL_REF}"
    final_deny "$out"
    ;;
  *) final_deny "G0：gh_marker_guard.py 執行異常（rc=${rc}），fail-closed，見 ${COLL_REF}" ;;
esac
