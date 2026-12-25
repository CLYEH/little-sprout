#!/bin/bash
# gh-marker-guard.sh／gh_marker_guard.py 自測（LS-682）。CI rules job 每個 PR 都跑。
# 釘住的意圖：agent 與使用者共用 repo owner 帳號，agent 寫出去的核可標記會被核可 gate 當成使用者本人核可——所以不論字樣從哪裡
# 帶進 gh（命令字面、內文檔、heredoc、管線、命令替換），都要在執行前擋下；看不到內文時也擋；平常的留言與唯讀查詢不受影響。
# 字樣一律從既有 gate 腳本讀出來、放在變數裡：gate 改名而這裡沒跟上就會紅。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
guard="${root}/scripts/hooks/gh-marker-guard.sh"
# shellcheck source=../gates/lib/selftest-helpers.sh
source "${root}/scripts/gates/lib/selftest-helpers.sh"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
command -v python3 >/dev/null 2>&1 || { echo "✗ gh-marker-guard.test.sh：需要 python3" >&2; exit 1; }

# ---- 字樣：從 gate 腳本的判定式取 ----
A=$(sed -n 's/^grep -qE .*\*\([A-Z-]*\)\[\[:space:\]\].*/\1/p' "${root}/scripts/gates/destructive-approval-check.sh")
B=$(sed -n "s/^marker_re='.*\*\([A-Z-]*\):.*/\1/p" "${root}/scripts/gates/migration-immutable-check.sh")
P=$(sed -n 's/^tok = re.compile(r"(?<!\[^)]*)\([A-Z-]*\)=".*/\1/p' "${root}/scripts/gates/prod-push-guard.sh")
[ -n "$P" ] || P=$(sed -n 's/^tok = re\.compile.*)\([A-Z][A-Z-]*\)=" .*/\1/p' "${root}/scripts/gates/prod-push-guard.sh")
for v in "$A" "$B" "$P"; do
  if [ "${#v}" -gt 10 ]; then ok "⓪ 從 gate 腳本讀到字樣（${#v} 字元）"; else fail "⓪ 讀不到 gate 腳本的字樣（得「${v}」）——gate 改寫法時同步這裡"; fi
done
if printf '%s\n' "$A" | bash "${root}/scripts/gates/destructive-approval-check.sh"; then ok "⓪ 讀到的標記確實會被核可 gate 認可"; else fail "⓪ 讀到的標記核可 gate 不認"; fi

# ---- 執行一次 hook ----
hook() {   # hook <命令> [guard 路徑] → 設 rc／out
  out=$(python3 -c 'import json,sys; print(json.dumps({"tool_name":"Bash","cwd":sys.argv[2],"tool_input":{"command":sys.argv[1]}}))' "$1" "$work" \
        | bash "${2:-$guard}" 2>/dev/null); rc=$?
}
deny() {   # deny <名稱> <命令>
  hook "$2"
  if [ "$rc" -eq 2 ] && has "$out" '"permissionDecision":"deny"'; then ok "擋：$1"; else fail "應擋：${1}（exit ${rc}，stdout：${out}）"; fi
}
allow() {
  hook "$2"
  if [ "$rc" -eq 0 ] && [ -z "$out" ]; then ok "放行：$1"; else fail "應放行：${1}（exit ${rc}，stdout：${out}）"; fi
}

printf '說明\n\n%s\n' "$A" > "$work/bad.md"
printf '說明：%s=2026-01-01\n' "$P" > "$work/token.md"
printf '這則留言只提到核可標記四個字。\n' > "$work/good.md"
mkdir -p "$work/sub"; cp "$work/bad.md" "$work/sub/rel.md"; printf 'x\n' > "$work/sub/ok.md"
nl=$'\n'

# ---- ① 命令字面 ----
deny '① pr comment --body 帶標記' "gh pr comment 5 --body '$A'"
deny '① issue comment -b 散文提及也擋' "gh issue comment 5 -b '等待 $A 中'"
deny '① pr review' "gh pr review 5 --approve --body \"$A\""
deny '① pr create' "gh pr create --title x --body '$A'"
deny '① pr edit（旗標在前）' "gh pr -R o/r edit 5 --body '$A'"
deny '① issue create 標題' "gh issue create --title '$A' --body x"
deny '① pr close --comment' "gh pr close 5 --comment '$A'"
deny '① migration 改寫標記' "gh pr comment 5 --body '$B: LS-1'"
deny '① 正式站部署 token' "gh issue comment 5 --body '$P=2026-01-01'"
deny '① gh api 寫留言' "gh api repos/o/r/issues/5/comments -f body='$A'"
deny '① gh api -X PATCH' "gh api -X PATCH repos/o/r/issues/comments/9 -f body='$A'"
deny '① 引號拆開' "gh pr comment 5 --body ${A%APPROVED}\"\"APPROVED"
deny '① 變數拼起來' "x=${A%-APPROVED}${nl}gh pr comment 5 --body \"\$x-APPROVED\""
deny '① 行尾續行' "gh pr comment 5 \\${nl}  --body '$A'"
deny '① 前面有 cd／env／timeout' "cd /tmp && env X=1 timeout 5 gh pr comment 5 --body '$A'"
deny '① bash -c 包起來' "bash -c \"gh pr comment 5 --body '$A'\""
deny '① xargs' "echo 5 | xargs -I{} gh pr comment {} --body '$A'"
deny '① 迴圈' "for i in 1 2; do gh pr comment \$i --body '$A'; done"
deny '① 命令替換裡的 gh' "u=\$(gh pr comment 5 --body '$A')"
deny '① 引號不平衡 → 字面比對' "gh pr comment 5 --body \"it's $A"

# ---- ② 內文檔 ----
deny '② --body-file' "gh pr comment 5 --body-file $work/bad.md"
deny '② --body-file=' "gh pr comment 5 --body-file=$work/bad.md"
deny '② -F（issue comment）' "gh issue comment 5 -F $work/bad.md"
deny '② 檔案含部署 token' "gh issue comment 5 --body-file $work/token.md"
deny '② 相對路徑以 cwd 解析' "gh pr edit 5 --body-file bad.md"
deny '② 相對路徑跟著 cd' "cd sub && gh pr edit 5 --body-file rel.md"
deny '② 路徑放在變數' "f=$work/bad.md; gh pr comment 5 --body-file \"\$f\""
deny '② cat 檔接 stdin' "cat $work/bad.md | gh pr comment 5 --body-file -"
deny '② cat 檔經 sed 接 stdin' "cat $work/bad.md 2>&1 | sed 's/a/b/' | gh pr comment 5 -F -"
deny '② < 重導' "gh pr comment 5 --body-file - < $work/bad.md"
deny '② $(cat 檔)' "gh pr comment 5 --body \"\$(cat $work/bad.md)\""
deny '② $(< 檔)' "gh pr comment 5 --body \"\$(< $work/bad.md)\""
deny '② 先讀進變數' "b=\$(head -50 $work/bad.md); gh pr comment 5 --body \"\$b\""
deny '② gh api -F body=@檔' "gh api repos/o/r/issues/5/comments -F body=@$work/bad.md"
deny '② gh api --input 檔' "gh api repos/o/r/issues/5/comments --input $work/bad.md"
deny '② 同一條命令先由帶標記的檔產生內文檔' "sed 's/x/y/' $work/bad.md > $work/new.md && gh pr comment 5 --body-file $work/new.md"
deny '② 同一條命令 cp 帶標記的檔蓋掉乾淨的內文檔' "cp $work/bad.md $work/sub/ok.md && gh pr comment 5 --body-file $work/sub/ok.md"
deny '② 迴圈裡 cat 檔接 stdin' "for i in 1; do cat $work/bad.md | gh pr comment \$i --body-file -; done"
deny '② 乾淨內容附加到帶標記的檔' "echo hi >> $work/bad.md; gh pr comment 5 --body-file $work/bad.md"

# ---- ③ heredoc ----
deny '③ stdin heredoc' "gh pr comment 5 --body-file - <<'EOF'${nl}說明${nl}$A${nl}EOF"
deny '③ $(cat <<EOF)' "gh pr comment 5 --body \"\$(cat <<'EOF'${nl}it's${nl}$A${nl}EOF${nl})\""
deny '③ 先 heredoc 寫檔再引用' "cat > $work/h.md <<'EOF'${nl}$A${nl}EOF${nl}gh pr comment 5 --body-file $work/h.md"
deny '③ bash heredoc 裡的 gh' "bash <<'EOF'${nl}gh pr comment 5 --body '$A'${nl}EOF"
deny '③ here-string' "gh pr comment 5 --body-file - <<< '$A'"

# ---- ④ 看不到內文 → fail-closed ----
deny '④ 內文檔不存在' "gh pr comment 5 --body-file $work/none.md"
deny '④ 路徑變數展不開' "gh pr comment 5 --body-file \"\$LS682_UNSET_VAR\""
deny '④ 路徑是目錄' "gh pr comment 5 --body-file $work"
deny '④ 內文由程式接進 stdin' "python3 gen.py | gh pr comment 5 --body-file -"
deny '④ 內文檔由程式在同一條命令產生' "python3 gen.py > $work/good.md && gh pr comment 5 --body-file $work/good.md"
deny '④ process substitution' "gh pr comment 5 --body-file <(python3 gen.py)"
hook "gh pr comment 5 --body-file $work/none.md"; expect_has "$out" '再用另一條命令' '④ 訊息寫明怎麼做'
hook "gh pr comment 5 --body '$A'"; expect_not_has "$out" "$A" '④ deny 訊息不回顯字樣'

# ---- ⑤ 合法用法不受影響 ----
allow '⑤ 一般留言' "gh pr comment 5 --body '已修，見 commit abc'"
allow '⑤ 乾淨內文檔' "gh issue comment 5 --body-file $work/good.md"
allow '⑤ 先驗 body 再開 PR' "bash scripts/gates/pr-body-check.sh $work/good.md --branch b --verify && gh pr create --base development --title t --body-file $work/good.md"
allow '⑤ heredoc 寫檔後引用（檔案尚不存在）' "cat > $work/n1.md <<'EOF'${nl}it's fine${nl}EOF${nl}gh pr comment 5 --body-file $work/n1.md"
allow '⑤ mktemp 路徑＋heredoc（\$f 與 \${f} 混用）' "f=\$(mktemp)${nl}cat > \"\$f\" <<'EOF'${nl}內文${nl}EOF${nl}gh pr comment 5 --body-file \"\${f}\""
allow '⑤ --body "$(cat <<EOF)" 內文含單引號' "gh pr create --title t --body \"\$(cat <<'EOF'${nl}it's fine${nl}EOF${nl})\""
allow '⑤ heredoc 接 stdin' "gh pr comment 5 --body-file - <<'EOF'${nl}內文${nl}EOF"
allow '⑤ 留言後接管線取網址' "gh issue comment 5 --body-file $work/good.md 2>&1 | tail -1"
allow '⑤ PR 編號由命令替換取得' "gh pr comment \$(gh pr view --json number -q .number) --body ok"
allow '⑤ 唯讀：在留言裡找標記' "gh pr view 5 --comments | grep -n '$A'"
allow '⑤ 唯讀：gh api GET' "gh api repos/o/r/issues/5/comments --jq '.[].body' | grep '$A'"
allow '⑤ 唯讀：gh api 明寫 GET 帶欄位' "gh api -X GET search/issues -f q='$A'"
allow '⑤ gh api 寫入但不含字樣' "gh api repos/o/r/statuses/abc -f state=success -f context=x"
allow '⑤ 迴圈裡 jq 接 gh api --input -' "for b in a b; do jq -n '{x:1}' | gh api -X PUT repos/o/r/x/\$b --input -; done"
allow '⑤ gh pr merge／run rerun' "gh pr merge 5 --merge && gh run rerun 9 --failed"
allow '⑤ 不是 gh 的命令不管（寫文件、跑 gate）' "printf '%s' '$A' | bash scripts/gates/destructive-approval-check.sh"
allow '⑤ heredoc 寫的文件提到 gh 與字樣，但沒有執行 gh' "cat > $work/doc.md <<'EOF'${nl}gh pr comment 5 --body '$A'${nl}EOF"
allow '⑤ 查 gate 腳本後另外留言（該檔不是內文來源）' "grep -c x ${root}/scripts/gates/destructive-approval-check.sh; gh pr comment 5 --body ok"

# ---- ⑥ 主 session 與 subagent 都擋；輸入異常 fail-closed ----
for who in '' '"agent_id":"a1","agent_type":"ios-dev",'; do
  out=$(printf '{"tool_name":"Bash",%s"tool_input":{"command":"gh pr comment 5 --body %s"}}' "$who" "$A" | bash "$guard" 2>/dev/null); rc=$?
  expect_exit 2 "$rc" "⑥ ${who:+subagent}${who:-主 session} 一樣擋"
done
printf '' | bash "$guard" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ stdin 空 → deny'
printf '{bad' | bash "$guard" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ JSON 壞 → deny'
printf '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | bash "$guard" >/dev/null 2>&1; expect_exit 0 "$?" '⑥ 對照：一般命令放行'
mkdir -p "$work/nopy"; bash_bin=$(type -P bash)
printf '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | PATH="$work/nopy" "$bash_bin" "$guard" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ python3 缺席 → deny'
cp "$guard" "$work/nopy/"; printf '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | bash "$work/nopy/gh-marker-guard.sh" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ 引擎檔缺席 → deny'

# ---- ⑦ settings.json 接線：極性 fail-closed，既有條目仍在 ----
wiring=$(python3 - "${root}/.claude/settings.json" <<'PY'
import json, sys
for e in json.load(open(sys.argv[1], encoding="utf-8"))["hooks"]["PreToolUse"]:
    for h in e["hooks"]:
        print(e["matcher"], h["command"], sep="\t")
PY
)
line=$(grep -F 'scripts/hooks/gh-marker-guard.sh' <<<"$wiring")
if [ "${line%%$'\t'*}" = Bash ] && has "$line" '|| exit 2'; then ok '⑦ matcher Bash、command 接 || exit 2'; else fail "⑦ 接線不符（${line:-沒有這條}）"; fi
for s in pretool.sh main-checkout-guard.sh prod-push-guard.sh emu-all-guard.sh large-file-read-guard.sh fork-guard.sh; do
  expect_has "$wiring" "/$s" "⑦ 既有條目 ${s} 仍在"
done

# ---- ⑧ mutation：拿掉一條規則，對應負樣本必翻成放行 ----
mut() {   # mut <名稱> <python：s→s> <命令>
  local d="$work/mut"; rm -rf "$d"; mkdir -p "$d"
  cp "${root}"/scripts/hooks/{gh-marker-guard.sh,pretool_engine.py,main_checkout_guard.py} "$d/"
  if ! python3 - "${root}/scripts/hooks/gh_marker_guard.py" "$d/gh_marker_guard.py" "$2" <<'PY'
import sys
s = open(sys.argv[1], encoding="utf-8").read()
old, new = sys.argv[3].split("=>")
if s.count(old) != 1:
    sys.exit("anchor 命中 %d 次" % s.count(old))
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(old, new))
PY
  then fail "⑧ $1 mutant 沒建成"; return; fi
  hook "$3"; local base=$rc
  hook "$3" "$d/gh-marker-guard.sh"
  if [ "$base" -eq 2 ] && [ "$rc" -eq 0 ]; then ok "⑧ $1"; else fail "⑧ ${1}（原版 exit ${base}、mutant exit ${rc}，期望 2→0）"; fi
}
mut 'M1 字樣比對失效 → 命令字面放行' 'return any(m in text for m in MARKERS)=>return False' "gh pr comment 5 --body '$A'"
mut 'M2 字樣清單漏部署 token → 放行' ', "PROD-PUSH-APPROVED-BY-USER")=>)' "gh pr comment 5 --body '$P=2026-01-01'"
mut 'M3 不讀內文檔 → 放行' '        if has_marker(data.decode("utf-8", "replace")):=>        if False:' "gh pr comment 5 --body-file $work/bad.md"
mut 'M4 不掃整條命令文字 → stdin heredoc 放行' '    def check_gh(self, kind, args, upstream, cur, env, writers):
        if has_marker(self.raw):=>    def check_gh(self, kind, args, upstream, cur, env, writers):
        if False:' "gh pr comment 5 --body-file - <<'EOF'${nl}$A${nl}EOF"
mut 'M5 看不到內文時放行 → 程式產生的內文放行' '    raise Deny(f"看不到要送出的內文=>    return
    raise Deny(f"看不到要送出的內文' "python3 gen.py | gh pr comment 5 --body-file -"
mut 'M6 不管 gh api → 放行' '("pr", "issue", "api")=>("pr", "issue")' "gh api repos/o/r/issues/5/comments -f body='$A'"

if [ "${selftest_helpers_fail}" -ne 0 ]; then echo "✗ gh-marker-guard.test.sh：有失敗" >&2; exit 1; fi
echo "✓ gh-marker-guard.test.sh 通過（${selftest_helpers_n} 組）"
