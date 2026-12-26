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
deny '① 別名 pr new' "gh pr new --title x --body '$A'"
deny '① 別名 issue new' "gh issue new --title x --body '$A'"
deny '① pr merge --body' "gh pr merge 5 --squash --body '$A'"
deny '① pr revert --body' "gh pr revert 5 --body '$A'"
deny '① pr reopen --comment' "gh pr reopen 5 --comment '$A'"
deny '① issue reopen -c' "gh issue reopen 5 -c '$A'"
deny '① 字樣在同一條命令的別處也擋' "echo '$A'; gh pr comment 5 --body ok"
deny '① gh 放在變數' "G=gh; \$G pr comment 5 --body '$A'"
deny '① 整串 gh 命令放在變數' "C='gh pr comment 5'; \$C --body '$A'"
deny '① \${GH:-gh}' "\${GH:-gh} pr comment 5 --body '$A'"
deny '① printf 格式字串拼出字樣' "gh pr comment 5 --body \"\$(printf '%s-%s' ${A%-APPROVED} APPROVED)\""
deny '① printf -v' "printf -v b '%s-APPROVED' ${A%-APPROVED}; gh pr comment 5 --body \"\$b\""
deny '① += 拼起來' "b=${A%-APPROVED}; b+=-APPROVED; gh pr comment 5 --body \"\$b\""
deny "① \$'…' 跳脫" "gh pr comment 5 --body \$'\\x44${A#D}'"
deny '① python -c 呼叫 gh' "python3 -c \"import subprocess; subprocess.run(['gh','pr','comment','5','--body','$A'])\""
deny '① python heredoc 呼叫 gh' "python3 - <<'EOF'${nl}import os${nl}os.system(\"gh pr comment 5 --body '$A'\")${nl}EOF"
deny '① node -e 呼叫 gh' "node -e \"require('child_process').execSync('gh issue comment 5 --body $A')\""
deny '① xargs bash -c' "echo 5 | xargs -I{} bash -c \"gh pr comment {} --body '$A'\""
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

deny '② glob 接 stdin' "cat $work/b*.md | gh pr comment 5 -F -"
deny '② glob 先寫成內文檔' "cat $work/b*.md > $work/g.md; gh pr comment 5 -F $work/g.md"
deny '② \$(cat glob)' "gh pr comment 5 --body \"\$(cat $work/b*.md)\""
deny '② xargs 把檔案內容接到 --body' "cat $work/bad.md | xargs -0 gh pr comment 5 --body"
deny '② xargs -I 代入內文' "cat $work/bad.md | xargs -0 -I{} gh pr comment 5 --body {}"
deny '② xargs -a 檔' "xargs -0 -a $work/bad.md gh pr comment 5 --body"
deny '② 群組的前一段帶字樣' "{ cat $work/bad.md; echo x; } | gh pr comment 5 -F -"
deny '② 子殼的前一段帶字樣' "(cat $work/bad.md; echo x) | gh pr comment 5 -F -"
deny '② 子殼寫成內文檔' "(cat $work/bad.md; echo x) > $work/g2.md; gh pr comment 5 -F $work/g2.md"
deny '② pr new -F' "gh pr new -t x -F $work/bad.md"
deny '② 未加引號的 heredoc 內 \$(cat 檔)' "gh pr comment 5 -F - <<EOF${nl}\$(cat $work/bad.md)${nl}EOF"

# LS-687 n2：掃錯檔或漏掃——內文檔原本就在且乾淨，內容在同一條命令裡才換掉。$work/sub/ok.md 乾淨、$work/twin 下同名檔帶字樣
mkdir -p "$work/twin"; cp "$work/bad.md" "$work/twin/good.md"; cp "$work/bad.md" "$work/twin/ok.md"
deny '② 命令替換裡先 cd' "gh pr comment 5 --body \"\$(cd twin && cat good.md)\""
deny '② 子殼裡的 cd 不影響外面' "cd twin; (cd ../sub && ls); gh pr comment 5 -F ok.md"
deny '② 整段在子殼裡的 cd' "cd twin; (cd ../sub); cat ok.md | gh pr comment 5 -F -"
deny '② \$PWD 組成的路徑' "cp bad.md \"\$PWD/good.md\"; gh pr comment 5 -F good.md"
deny '② cp 到目錄（目的地是 .）' "cp twin/good.md . && gh pr comment 5 -F good.md"
deny '② cp 後面接重導' "cp bad.md good.md 2>/dev/null; gh pr comment 5 -F good.md"
deny '② cp -t 目錄' "cp -t . twin/good.md && gh pr comment 5 -F good.md"
deny '② cp 目錄' "cp -R twin/ . && gh pr comment 5 -F good.md"
deny '② cp glob 到目錄' "cp twin/g*.md . && gh pr comment 5 -F good.md"
deny '② cp 目的地展不開、檔名相同' "cp twin/good.md \"\$LS687_UNSET/good.md\"; gh pr comment 5 -F good.md"
deny '② rsync' "rsync twin/good.md good.md; gh pr comment 5 -F good.md"
deny '② install' "install twin/good.md good.md; gh pr comment 5 -F good.md"
deny '② ln -sf' "ln -sf bad.md good.md; gh pr comment 5 -F good.md"
deny '② bash -c 寫檔' "bash -c 'cat bad.md > good.md'; gh pr comment 5 -F good.md"
deny '② eval 寫檔' "eval 'cp bad.md good.md'; gh pr comment 5 -F good.md"
deny '② 命令替換裡寫檔' "x=\$(cat bad.md > good.md); gh pr comment 5 -F good.md"
deny '② 寫檔後在命令替換裡留言' "cat bad.md >> good.md; u=\$(gh pr comment 5 -F good.md)"
deny '② tee 到 process substitution' "cat bad.md | tee >(cat > good.md); gh pr comment 5 -F good.md"
deny '② sed 的程式文字帶入' "sed \"s/a/\$(cat bad.md)/\" good.md | gh pr comment 5 -F -"
deny '② timeout 60 之後的讀檔命令' "timeout 60 cat bad.md | gh pr comment 5 -F -"

# LS-690：install 帶值旗標、目錄旗標的各種寫法；真正的來源檔不能跟著旗標值一起被略過
for f in '-m 644' '-Dm 644' '-m644' '--mode 644' '-m 644 -o me -g staff' '-S' '-D' '-m 644 --'; do
  deny "② install ${f}" "install $f bad.md good.md; gh pr comment 5 -F good.md"
done
for f in '-t .' '-Dt .' '-t.' '-m 644 -t .'; do
  deny "② install ${f}（目錄）" "install $f twin/good.md; gh pr comment 5 -F good.md"
done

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
deny '④ stdin 來源看不到' "gh pr comment 5 --body-file -"
deny '④ 迴圈重導當 stdin' "while true; do gh pr comment 5 --body-file -; done < $work/good.md"
deny '④ glob 沒對到檔' "cat $work/zz*.md | gh pr comment 5 -F -"
deny '④ read 帶入' "read -r x < $work/bad.md; gh pr comment 5 --body \"\$x\""
deny '④ while read 帶入' "while read -r l; do gh pr comment 5 --body \"\$l\"; done < $work/bad.md"
deny '④ --body 由程式產生' "gh pr comment 5 --body \"\$(python3 gen.py)\""
deny '④ 變數由程式產生' "b=\$(python3 gen.py); gh pr comment 5 --body \"\$b\""
deny '④ 沒賦值過的變數' "gh pr comment 5 --body \"\$LS682_UNSET_VAR\""
deny '④ git log 內文' "gh pr comment 5 --body \"\$(git log -1 --format=%B)\""
deny '④ 同一條命令先用程式改內文檔' "python3 fix.py $work/good.md && gh pr edit 5 --body-file $work/good.md"
deny '④ 內嵌程式改內文檔' "python3 -c \"open('$work/good.md','a').write(x)\"; gh pr edit 5 --body-file $work/good.md"
deny '④ 內嵌程式呼叫 gh（字樣看不到）' "python3 -c \"import subprocess; subprocess.run(['gh','pr','comment','5','--body',x])\""
deny '④ 斷詞失敗：引號不平衡且帶內文檔' "gh pr comment 5 --body-file $work/good.md --title \"x"
# LS-687 n1：位置參數、陣列、整段旗標放在變數
deny '④ \$1' "post(){ gh pr comment 5 --body \"\$1\"; }; post \"\$(cat bad.md)\""
deny '④ \${1}' "post(){ gh pr comment 5 --body \"\${1}\"; }; post \"\$(cat bad.md)\""
deny '④ \$@' "post(){ gh pr comment 5 --body \"\$@\"; }; post \"\$(cat bad.md)\""
deny '④ \$*' "post(){ gh pr comment 5 --body \"\$*\"; }; post \"\$(cat bad.md)\""
deny '④ set --' "set -- \"\$(cat bad.md)\"; gh pr comment 5 --body \"\$1\""
deny '④ 位置參數先放進變數' "post(){ local b=\"\$1\"; gh pr comment 5 --body \"\$b\"; }; post \"\$(cat bad.md)\""
deny '④ \${x:-\$1}' "post(){ gh pr comment 5 --body \"\${LS687_X:-\$1}\"; }; post \"\$(cat bad.md)\""
deny '④ bash -c 的位置參數' "bash -c 'gh pr comment 5 --body \"\$1\"' _ \"\$(cat bad.md)\""
deny '④ 未加引號的 heredoc 內 \$1' "gh pr comment 5 -F - <<EOF${nl}\$1${nl}EOF"
deny '④ gh \"\$@\"' "set -- pr comment 5 -F bad.md; gh \"\$@\""
deny '④ gh pr comment \"\$@\"' "post(){ gh pr comment \"\$@\"; }; post 5 -F bad.md"
deny '④ 旗標放在變數' "O='-F bad.md'; gh pr comment 5 \$O"
deny '④ 旗標放在變數、檔名又是變數' "f=bad.md; O=\"-F \$f\"; gh pr comment 5 \$O"
deny '④ 旗標放在加引號的變數' "O=--body-file=bad.md; gh pr comment 5 \"\$O\""
deny '④ 旗標放在陣列' "a=(-F bad.md); gh pr comment 5 \"\${a[@]}\""
deny '④ 內文放在陣列' "a=(x); a+=(y \"\$(cat bad.md)\"); gh pr comment 5 --body \"\${a[*]}\""
deny '④ 間接引用' "y=LS687_X; gh pr comment 5 --body \"\${!y}\""
deny '④ 展不開的變數放在旗標位置' "read -r O < list; gh pr comment 5 \$O"
deny '④ 子命令放在變數' "V=comment; gh pr \$V 5 -F bad.md"
deny '④ gh api 的欄位旗標放在變數' "O='-F body=@bad.md'; gh api repos/o/r/issues/5/comments \$O"
# LS-690：單行函式把全部參數轉給 gh（多行寫法 LS-687 已擋）
for f in 'post(){ gh "$@"; }' 'post() { gh "$@"; }' 'post () { gh "$@"; }' 'function post { gh "$@"; }' 'function post() { gh "$@"; }' 'post()(gh "$@")' \
         'post(){ gh $*; }' 'post(){ gh "${@}"; }' 'post(){ timeout 60 gh "$@"; }' 'if true; then post(){ gh "$@"; }; fi' "post(){${nl}gh \"\$@\"${nl}}"; do
  deny "④ 函式包裝：${f//$nl/⏎}" "$f; post pr comment 5 -F bad.md"
done
deny '④ 函式包裝：gh pr comment "${@}"' 'post(){ gh pr comment "${@}"; }; post 5 -F bad.md'
deny '④ 函式包裝：整條命令在子殼裡' '(post(){ gh "$@"; }; post pr comment 5 -F bad.md)'
deny '④ 子殼函式本體裡的 gh' 'post()(gh pr comment 5 -F bad.md); post'
deny '④ 單行函式裡 cd 之後的內文檔' 'post(){ cd twin; gh pr comment 5 -F good.md; }; post'
deny '④ 函式裡 cd 過，之後的相對路徑不明' 'go(){ cd twin; }; go; gh pr comment 5 -F good.md'
# macOS 的 cp／install 沒有 -t，也不認 --mode 644、-Dm 644：一定失敗、舊內容還在，不能當成已換成乾淨的（dirty/good.md 帶字樣）
mkdir -p "$work/dirty"; cp "$work/bad.md" "$work/dirty/good.md"
for w in 'cp -t dirty good.md' 'install -t dirty good.md' 'install -m 644 -t dirty good.md' 'install -Dt dirty good.md' 'cp --target-directory=dirty good.md' \
         'install --mode 644 good.md dirty/good.md' 'install -Dm 644 good.md dirty/good.md' 'install -m 644 good.md dirty/'; do
  deny "④ 複製失敗、舊內容還在：${w}" "$w; gh pr comment 5 -F dirty/good.md"
done
deny '④ install 的目的地展不開，看不到現有內容' 'install -m 644 good.md "$LS687_UNSET/good.md"; gh pr comment 5 -F "$LS687_UNSET/good.md"'
deny '④ if 裡沒執行到的 install' 'if false; then install -m 644 good.md bad.md; fi; gh pr comment 5 -F bad.md'
# 定義不等於呼叫過：本體裡的寫檔與賦值不能讓帶字樣的檔變成「已換成乾淨的」
for b in 'cp good.md bad.md' 'mv good.md bad.md' 'install -m 644 good.md bad.md' 'echo hi | tee bad.md' "bash -c 'cp good.md bad.md'"; do
  deny "④ 函式本體寫檔不算數：${b}" "p(){ $b; }; gh pr comment 5 -F bad.md"
done
deny '④ 子殼函式本體用 bash -c 寫檔不算數' "p()(bash -c 'cp good.md bad.md'); gh pr comment 5 -F bad.md"
deny '④ 函式本體用 bash -c 弄髒內文檔' "p(){ bash -c 'cp bad.md good.md'; }; p; gh pr comment 5 -F good.md"
deny '④ 函式本體賦值不算數' 'f=bad.md; p(){ f=good.md; }; gh pr comment 5 -F "$f"'
# LS-690：引號裡以 gh 開頭的字面一律當命令看。曾加過「只是說明文字就放行」的豁免，兩版都漏掉下面這些會真的送出的寫法，故整個拿掉；
# 這批樣本留著，誰再加豁免先過這裡
G5='gh pr comment 5 -F bad.md'
for w in "echo '$G5' | bash" "printf '$G5' | sh -s" "echo '$G5' | bash -x" "echo '$G5' | sudo /bin/bash" "{ echo '$G5'; } | bash" "eval \"\$(echo '$G5')\"" \
         "\$(echo '$G5')" "bash <(echo '$G5')" "echo '$G5' > r.sh; bash r.sh" "echo '$G5' | tee r.sh; bash r.sh" "echo '$G5' | xargs -I{} sh -c '{}'" \
         "git rebase --exec '$G5' x" "git submodule foreach '$G5'" "watch '$G5'"; do
  deny "④ 字面會被執行：${w}" "$w"
done
for w in 'bash 2>&1' 'bash 2>&1 | tail -3' 'bash -euo pipefail 2>/dev/null' 'bash /dev/stdin' '$SHELL' 'while read -r l; do bash -c "$l"; done' \
         'timeout 60 bash 2>&1' 'sh 2>&1 || true' '{ bash 2>&1; }' '{ cat; bash; }' '(cat; sh)' "python3 -c 'import os,sys; os.system(sys.stdin.read())'" \
         'at now' 'fish' 'cat | bash 2>&1' './cat' "sed 's/x/y/e'" 'awk "{system(\$0)}"' 'cat > x.sh; bash x.sh' 'tee x.sh | cat; bash x.sh' 'dd of=x.sh; bash x.sh'; do
  deny "④ 印給 ${w}" "echo '$G5' | $w"
done
for w in "echo '$G5' > \"\${F}\"; bash \"\$F\"" "echo '$G5' >| x.sh; bash x.sh" "echo '$G5' > \$F; bash /tmp/x.sh" "echo '$G5' &> x.sh; ./x.sh" \
         "echo '$G5' > >(bash 2>&1)" "f(){ echo '$G5'; }; \$(f)" "f(){ echo '$G5'; }; f | sh 2>&1" "x=\$(echo '$G5'); \$x" "for c in \"\$(echo '$G5')\"; do \$c; done" \
         "(echo '$G5'; echo x) | bash 2>&1" "if true; then echo '$G5'; fi | bash 2>&1" "for i in 1; do echo '$G5'; done > x.sh; bash x.sh" \
         "exec > x.sh; echo '$G5'; bash x.sh" "bash -c \"echo '$G5'\" | bash 2>&1" "echo '$G5' > .git/hooks/pre-commit; git commit -m x" \
         "grep -o '$G5' notes.md | sh" "eval \"\$(grep -o '$G5' f)\"" "bash -c \"\$(grep -o '$G5' f)\"" "rg --pre '$G5' x" "rg -o '$G5' f | sh 2>&1" \
         "x=\$(case a in a) echo '$G5';; esac); \$x" "printf -v x '$G5'; \$x" "echo '$G5'; \$_" "echo '$G5'; bash -c \"\${_}\"" "alias cat=bash; echo '$G5' | cat" "cat(){ bash; }; echo '$G5' | cat" \
         "echo '$G5' | sort -o x.sh; bash x.sh" "echo '$G5' | uniq - x.sh; bash x.sh" "git -c core.pager=sh grep '$G5'" "git grep -h '$G5' | sh" "git grep -h '$G5' > x.sh; bash x.sh"; do
  deny "④ 字面可能被執行：${w}" "$w"
done
for w in "echo '$G5' >\"x.sh\"; bash x.sh" "F=x.sh; echo '$G5' >\"\$F\"; bash \"\$F\"" "echo '$G5' >>\"\$F\"; bash \"\$F\"" "echo '$G5' 1>\"x.sh\"; bash x.sh" \
         "echo '$G5' &>\"x.sh\"; bash x.sh" "{ echo x; echo '$G5'; } >\"\$F\"; bash \"\$F\"" "echo '$G5'>x.sh; bash x.sh" "(echo '$G5')>x.sh; bash x.sh" \
         "if true; then echo '$G5'; fi>x.sh; bash x.sh" "for i in 1; do echo '$G5'; done >\"x.sh\"; bash x.sh" "grep -h '$G5' n >\"x.sh\"; bash x.sh" \
         "echo '$G5' | cat >\"x.sh\"; bash x.sh" "git commit -m '$G5'; git log -1 --format=%B | sh" "git grep -Osh '$G5'"; do
  deny "④ 重導黏著、經 git 再執行：${w}" "$w"
done
deny '④ 印給 bash 2>&1，字樣直接寫在命令裡' "echo 'gh pr comment 5 --body $A' | bash 2>&1"
# LS-687 n2：同一條命令裡由別的程式寫出內文檔
for w in 'curl -so good.md http://x' 'curl -O http://x/good.md' 'wget -O good.md http://x' 'dd if=bad.md of=good.md' 'patch good.md < p' \
         'sort -o good.md bad.md' 'git checkout x -- good.md' 'find . -name bad.md -exec cp {} good.md \;' './gen good.md'; do
  deny "④ 內文檔由 ${w%% *} 產生：${w}" "$w; gh pr comment 5 -F good.md"
done
deny '④ 內嵌程式以相對路徑改內文檔' "python3 -c \"open('good.md','a').write(x)\"; gh pr edit 5 -F good.md"
deny '④ sed 讀的檔名有一部分展不開' "n=\$(ls x); sed p /tmp/\$n.md | gh pr comment 5 -F -"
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
allow '⑤ --body 帶時間與 sha' "gh pr comment 5 --body \"\$(date +%H:%M) 併入 \$(git rev-parse --short HEAD)，見 \$(gh pr view 5 --json url -q .url)\""
allow '⑤ --body 帶命令內賦值的變數' "n=5; s=完成; gh pr comment \$n --body \"第 \$n 支 \$s\""
allow '⑤ 迴圈變數是字面' "for n in 5 6; do gh pr comment \$n --body \"#\$n 完成\"; done"
allow '⑤ 整條命令包在子殼裡' "(cd $work && gh pr comment 5 -F good.md) 2>&1 | tail -1"
allow '⑤ 單引號內的 \$ 是文字' "gh pr comment 5 --body 'cost \$X 與 \$(python3 x.py)'"
allow '⑤ glob 對到乾淨檔' "cat $work/goo*.md | gh pr comment 5 -F -"
allow '⑤ xargs 只帶編號' "gh pr list --json number -q '.[].number' | xargs -I{} gh pr comment {} --body ok"
allow '⑤ < /dev/null' "gh pr edit 5 --body-file $work/good.md < /dev/null"
allow '⑤ python 改文件時提到 gh 命令與字樣（沒有呼叫）' "python3 - <<'EOF'${nl}s = 'gh pr comment 5 寫 $A 會被擋'${nl}open('$work/x.txt','w').write(s)${nl}EOF"
allow '⑤ 唯讀：在留言裡找標記' "gh pr view 5 --comments | grep -n '$A'"
allow '⑤ 唯讀：gh api GET' "gh api repos/o/r/issues/5/comments --jq '.[].body' | grep '$A'"
allow '⑤ 唯讀：gh api 明寫 GET 帶欄位' "gh api -X GET search/issues -f q='$A'"
allow '⑤ gh api 寫入但不含字樣' "gh api repos/o/r/statuses/abc -f state=success -f context=x"
allow '⑤ 迴圈裡 jq 接 gh api --input -' "for b in a b; do jq -n '{x:1}' | gh api -X PUT repos/o/r/x/\$b --input -; done"
allow '⑤ gh pr merge／run rerun' "gh pr merge 5 --merge && gh run rerun 9 --failed"
allow '⑤ 不是 gh 的命令不管（寫文件、跑 gate）' "printf '%s' '$A' | bash scripts/gates/destructive-approval-check.sh"
allow '⑤ heredoc 寫的文件提到 gh 與字樣，但沒有執行 gh' "cat > $work/doc.md <<'EOF'${nl}gh pr comment 5 --body '$A'${nl}EOF"
allow '⑤ 查 gate 腳本後另外留言（該檔不是內文來源）' "grep -c x ${root}/scripts/gates/destructive-approval-check.sh; gh pr comment 5 --body ok"

allow '⑤ 函式參數只當 PR 編號' "post(){ gh pr comment \"\$1\" --body ok; }; post 5"
allow '⑤ 展不開的變數當 PR 編號' "while read -r n; do gh pr comment \$n -F good.md; done < good.md"
allow '⑤ 旗標變數指到乾淨檔' "O='-F good.md'; gh pr comment 5 \$O"
allow '⑤ 展不開的變數當旗標的值' "gh pr create --base development --title \"\$LS687_T\" --body-file good.md"
allow '⑤ gh api 端點放在變數' "gh api \"\$LS687_U\" -f state=success"
allow '⑤ 唯讀子命令的參數' "gh pr list \"\$@\"; gh run view \"\$id\" --log"
allow '⑤ \$? 只是數字' "gh pr comment 5 --body \"rc=\$?\""
allow '⑤ 單引號內的 \$1 是文字' "gh pr comment 5 --body 'pay \$1'"
allow '⑤ 子殼的 cd 之後回到原處' "(cd twin && ls); gh pr comment 5 -F good.md"
allow '⑤ cp 乾淨檔到目錄' "cp good.md sub/ && gh pr comment 5 -F sub/good.md"
allow '⑤ 先用 shell 腳本驗內文' "timeout 60 bash x.sh good.md && gh pr create -t x -F good.md"
allow '⑤ 讀過、比對過內文檔' "wc -l good.md; diff good.md bad.md; gh pr comment 5 -F good.md"
allow '⑤ sed -i 改字' "sed -i '' 's/a/b/' good.md; gh pr comment 5 -F good.md"
allow '⑤ 命令替換取網址後再用' "u=\$(gh pr comment 5 -F good.md) && bash scripts/ops/post-status.sh abc --url \"\$u\" --id \"\${u##*-}\""
allow '⑤ curl 寫別的檔' "curl -so other.json http://x; gh pr comment 5 -F good.md"
# LS-690：已知誤擋——只是搜尋或顯示也擋，但訊息要說怎麼改；照著改就會放行
for w in "grep -c 'gh pr comment 5 -F none.md' good.md" "echo 'gh pr comment 5 -F none.md'" "git commit -m 'gh pr comment -F none.md 改法'"; do
  deny "⑤ 已知誤擋：${w}" "$w"; expect_has "$out" 'grep -f' '⑤ 訊息說出路'
done
hook "gh pr comment 5 -F none.md"; expect_not_has "$out" 'grep -f' '⑤ 真的 gh 命令被擋時不加這句'
hook "gh pr comment 5 -F none.md --title 'gh pr 說明'"; expect_not_has "$out" 'grep -f' '⑤ gh 命令的參數裡提到 gh 也不加'
printf 'gh pr comment 5 -F none.md\n' > "$work/pat.txt"
allow '⑤ 照訊息改：grep -f' 'grep -nf pat.txt good.md'
allow '⑤ 照訊息改：字串不以 gh 開頭' "grep -n '[g]h pr comment 5 -F none.md' good.md; echo '範例：gh pr comment 5 -F none.md'"
for f in '-m 644' '-m644' '--mode=644' '--mode 644' '-Dm 644' '-m 0644 -o me -g staff' ''; do
  allow "⑤ install ${f:-（不帶旗標）} 乾淨檔" "install $f good.md new.md && gh pr comment 5 -F new.md"
done
allow '⑤ install -t 目錄 乾淨檔' "install -m 644 -t sub good.md && gh pr comment 5 -F sub/good.md"
allow '⑤ cp -t 目錄 乾淨檔' "cp -t sub good.md && gh pr comment 5 -F sub/good.md"
allow '⑤ 單行函式裡沒有 cd、只轉傳給別的命令' 'log(){ echo "$@"; }; gh pr comment 5 -F good.md'

allow '⑤ 同一條命令才建的目錄：cp -t' "mkdir -p zz && cp -t zz good.md && gh pr comment 5 -F zz/good.md"
allow '⑤ 同一條命令才建的目錄：install -t' "mkdir -p zz && install -m 644 -t zz good.md && gh pr comment 5 -F zz/good.md"

# ---- ⑥ 主 session 與 subagent 都擋；輸入異常 fail-closed ----
for who in '' '"agent_id":"a1","agent_type":"ios-dev",'; do
  out=$(printf '{"tool_name":"Bash",%s"tool_input":{"command":"gh pr comment 5 --body %s"}}' "$who" "$A" | bash "$guard" 2>/dev/null); rc=$?
  expect_exit 2 "$rc" "⑥ ${who:+subagent}${who:-主 session} 一樣擋"
done
printf '' | bash "$guard" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ stdin 空 → deny'
printf '{bad' | bash "$guard" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ JSON 壞 → deny'
printf '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | bash "$guard" >/dev/null 2>&1; expect_exit 0 "$?" '⑥ 對照：一般命令放行'
# 注入故障：改掉任一條「出事就擋」的路徑，這裡會紅
broken() {   # broken <名稱> <python 引擎改法 old=>new>：對一條無害命令，期望仍擋
  local d="$work/broken"; rm -rf "$d"; mkdir -p "$d"
  cp "$guard" "${root}"/scripts/hooks/{pretool_engine.py,main_checkout_guard.py} "$d/"
  python3 -c '
import sys
s = open(sys.argv[1], encoding="utf-8").read()
for e in sys.argv[3:]:
    a, b = e.split("=>")
    assert s.count(a) == 1, a
    s = s.replace(a, b)
open(sys.argv[2], "w", encoding="utf-8").write(s)' "${root}/scripts/hooks/gh_marker_guard.py" "$d/gh_marker_guard.py" "${@:2}" || { fail "⑥ $1 沒建成"; return; }
  hook "gh pr view 5" "$d/gh-marker-guard.sh"
  expect_exit 2 "$rc" "⑥ $1 → deny"
}
JUDGE='def judge(cmd, cwd):'
broken '引擎拋出未預期例外' "$JUDGE=>$JUDGE${nl}    raise ValueError(1)"; expect_has "$out" 'ValueError' '⑥ 訊息點名例外'
broken '引擎回未知 rc' "$JUDGE=>$JUDGE${nl}    os._exit(7)"; expect_has "$out" 'rc=7' '⑥ 訊息點名 rc'
broken '判定逾時（引擎卡住）' "$JUDGE=>$JUDGE${nl}    while True: pass" 'TIME_LIMIT = 4 =>TIME_LIMIT = 1 '; expect_has "$out" '超過 1 秒' '⑥ 訊息點名逾時'; expect_has "$out" '機器忙碌時可原樣重試' '⑥ 逾時訊息說可以重試'
# 效能：刻意構造的 60 KB 單行（舊正則要 9.8 秒，逼近 hook 逾時）：不靠時限也要很快有結論
for big in "'gh pr x ' * 7500" "'gh pr x ' * 7500 + '\"'" "'\$(' * 20000" "'\$a gh ' * 10000"; do
  s0=$(date +%s)
  python3 -c "import json; print(json.dumps({'tool_name':'Bash','tool_input':{'command':$big}}))" | bash "$guard" >/dev/null 2>&1; rc=$?
  el=$(( $(date +%s) - s0 ))
  if [ "$el" -le 2 ] && { [ "$rc" -eq 0 ] || [ "$rc" -eq 2 ]; }; then ok "⑥ 60 KB 單行 ${el} 秒內有結論（exit ${rc}）"; else fail "⑥ 60 KB 單行花了 ${el} 秒（exit ${rc}）：${big}"; fi
done
mkdir -p "$work/nopy"; bash_bin=$(type -P bash)
printf '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | PATH="$work/nopy" "$bash_bin" "$guard" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ python3 缺席 → deny'
cp "$guard" "$work/nopy/"; printf '{"tool_name":"Bash","tool_input":{"command":"ls"}}' | bash "$work/nopy/gh-marker-guard.sh" >/dev/null 2>&1; expect_exit 2 "$?" '⑥ 引擎檔缺席 → deny'

# ---- ⑦ settings.json 接線：極性 fail-closed，既有條目仍在 ----
wiring=$(python3 - "${root}/.claude/settings.json" <<'PY'
import json, sys
for e in json.load(open(sys.argv[1], encoding="utf-8"))["hooks"]["PreToolUse"]:
    for h in e["hooks"]:
        print(e["matcher"], h["command"], "onFailure=%s" % h.get("onFailure"), "timeout=%s" % h.get("timeout"), sep="\t")
PY
)
line=$(grep -F 'scripts/hooks/gh-marker-guard.sh' <<<"$wiring")
if [ "${line%%$'\t'*}" = Bash ] && has "$line" '|| exit 2'; then ok '⑦ matcher Bash、command 接 || exit 2'; else fail "⑦ 接線不符（${line:-沒有這條}）"; fi
expect_has "$line" 'onFailure=block' '⑦ onFailure: block（hook 逾時預設是放行）'
limit=$(sed -n 's/^TIME_LIMIT = \([0-9]*\).*/\1/p' "${root}/scripts/hooks/gh_marker_guard.py")
if [ "$((limit * 2))" -le "$(sed -n 's/.*timeout=\([0-9]*\).*/\1/p' <<<"$line")" ]; then ok '⑦ 引擎時限小於接線逾時的一半'; else fail "⑦ 引擎時限 ${limit} 秒太接近接線逾時"; fi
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
CG='    def check_gh(self, kind, args, gh_at, pairs, upstream, cur, writers):
'
mut 'M4 不掃整條命令文字 → 字樣在別處時放行' "${CG}        if has_marker(self.raw):=>${CG}        if False:" "echo '$A'; gh pr comment 5 --body ok"
mut 'M5 看不到內文時放行 → 程式產生的內文放行' '    raise Deny(f"看不到要送出的內文=>    return
    raise Deny(f"看不到要送出的內文' "python3 gen.py | gh pr comment 5 --body-file -"
mut 'M7 拿掉別名 new → 放行' '{"new", =>{' "gh pr new -t x -F $work/bad.md"
mut 'M8 拿掉 reopen → 放行' '"close", "reopen", "merge"=>"close", "merge"' "gh pr reopen 5 --comment '$A'"
mut 'M9 stdin 看不到來源時放行' '                deny_unseen("內文來自 stdin，但看不到來源")=>                pass' "gh pr comment 5 --body-file -"
mut 'M10 斷詞失敗時放行' '            deny_unseen("命令無法斷詞，引號或括號不平衡")=>            pass' "gh pr comment 5 --body-file $work/good.md --title \"x"
mut 'M11 變數來源不明時放行' '                deny_unseen(f"變數 {name} 的內容來源不明")=>                pass' "read -r x < $work/bad.md; gh pr comment 5 --body \"\$x\""
mut 'M12 不追 xargs → 放行' '        if "xargs" not in before:=>        if True:' "cat $work/bad.md | xargs -0 gh pr comment 5 --body"
mut 'M13 不看內嵌程式 → 放行' '        elif c in M.INTERPRETERS:=>        elif False:' "python3 -c \"import subprocess; subprocess.run(['gh','pr','comment','5','--body',x])\""
mut 'M14 不展開 glob → 放行' '            for f in found:=>            for f in []:' "cat $work/b*.md | gh pr comment 5 -F -"
mut 'M15 位置參數不算來源不明 → 放行' '            deny_unseen("內文用到位置參數或陣列")=>            pass' "set -- \"\$(cat bad.md)\"; gh pr comment 5 --body \"\$1\""
mut 'M16 不攤開旗標變數 → 放行' '            gh_pairs = self.spread(pairs)=>            gh_pairs = pairs' "O='-F bad.md'; gh pr comment 5 \$O"
mut 'M17 展不開的旗標變數放行' '        if many:
            return True=>        if many:
            return False' "a=(-F bad.md); gh pr comment 5 \"\${a[@]}\""
mut 'M18 命令替換裡不跟 cd → 掃到外面的乾淨檔' 'cur = self.leave(closes, stack, self.chdir(pairs, cur))=>pass' "gh pr comment 5 --body \"\$(cd twin && cat good.md)\""
mut 'M19 離開子殼不還原目錄 → 掃錯檔' '            cur = stack.pop() if stack else cur=>            pass' "cd twin; (cd ../sub && ls); gh pr comment 5 -F ok.md"
mut 'M20 cp 到目錄不換算檔名 → 放行' '                for src in srcs:=>                for src in []:' "cp twin/good.md . && gh pr comment 5 -F good.md"
mut 'M21 bash -c 寫的檔不算 → 放行' 'cur = self.walk(Lexer(self.defs).lex(p)[0], cur, depth + 1, writers)=>cur = self.walk(Lexer(self.defs).lex(p)[0], cur, depth + 1)' "bash -c 'cat bad.md > good.md'; gh pr comment 5 -F good.md"
mut 'M22 不記別的程式碰過的檔 → 放行' '                self.note_touch(bc, bargs)=>                pass' "curl -so good.md http://x; gh pr comment 5 -F good.md"
mut 'M23 路徑只有一部分展不開時略過 → 放行' '                    self.check_source(t, cur, writers)
            script = script and flag=>                    pass
            script = script and flag' "n=\$(ls x); sed p /tmp/\$n.md | gh pr comment 5 -F -"
mut 'M24 不去掉函式頭 → 單行函式放行' 'tokens, func = peel_func(seg["tokens"])=>tokens, func = seg["tokens"], False' 'post(){ gh "$@"; }; post pr comment 5 -F bad.md'
mut 'M25 不認 \${@} → 放行' 'r"\$\{?[@*]|=>r"\$[@*]|' 'post(){ gh pr comment "${@}"; }; post 5 -F bad.md'
mut 'M26 函式裡 cd 過仍沿用原目錄 → 掃錯檔' 'cur = cur if cur == before else None=>cur = before' 'go(){ cd twin; }; go; gh pr comment 5 -F good.md'
mut 'M30 -Dt 目錄 不認 → 放行' '        if m and m.group(1) == "t":=>        if False:' "install -Dt . twin/good.md; gh pr comment 5 -F good.md"
# 反向：拿掉修正，合法用法必翻成擋
mut_allow() {   # mut_allow <名稱> <old=>new> <命令>
  local d="$work/mut"; rm -rf "$d"; mkdir -p "$d"
  cp "${root}"/scripts/hooks/{gh-marker-guard.sh,pretool_engine.py,main_checkout_guard.py} "$d/"
  python3 -c 'import sys
s = open(sys.argv[1], encoding="utf-8").read(); a, b = sys.argv[3].split("=>"); assert s.count(a) == 1, a
open(sys.argv[2], "w", encoding="utf-8").write(s.replace(a, b))' "${root}/scripts/hooks/gh_marker_guard.py" "$d/gh_marker_guard.py" "$2" || { fail "⑧ $1 mutant 沒建成"; return; }
  hook "$3"; local base=$rc
  hook "$3" "$d/gh-marker-guard.sh"
  if [ "$base" -eq 0 ] && [ "$rc" -eq 2 ]; then ok "⑧ $1"; else fail "⑧ ${1}（原版 exit ${base}、mutant exit ${rc}，期望 0→2）"; fi
}
mut_allow 'M33 install 的旗標值當來源檔 → 誤擋' '            args = install_args(args) if c == "install" else args=>            pass' "install -m 644 good.md new.md && gh pr comment 5 -F new.md"
mut_allow 'M41 -t 目錄 當成檔案 → 誤擋' 'to_dir = c != "rsync" and any(=>to_dir = False and any(' "mkdir -p zz && cp -t zz good.md && gh pr comment 5 -F zz/good.md"
mut 'M28 函式本體的寫檔算數 → 放行' '            if func:
                book = =>            if False:
                book = ' 'p(){ cp good.md bad.md; }; gh pr comment 5 -F bad.md'
mut 'M29 -t／install 旗標不查現有內容 → 放行' 'keep = to_dir or may_fail=>keep = False' 'cp -t dirty good.md; gh pr comment 5 -F dirty/good.md'
mut 'M27 引號字面不當命令 → 印給 shell 的放行' 'if words and words[0].rsplit("/", 1)[-1] == "gh":
                at, head=>if len(words) == 1 and words[0].rsplit("/", 1)[-1] == "gh":
                at, head' "echo '$G5' | bash 2>&1"
mut 'M6 不管 gh api → 放行' 'KINDS = ("pr", "issue", "api")=>KINDS = ("pr", "issue")' "gh api repos/o/r/issues/5/comments -f body='$A'"

if [ "${selftest_helpers_fail}" -ne 0 ]; then echo "✗ gh-marker-guard.test.sh：有失敗" >&2; exit 1; fi
echo "✓ gh-marker-guard.test.sh 通過（${selftest_helpers_n} 組）"
