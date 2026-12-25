#!/bin/bash
# pr-body-check.sh 的自測（LS-63；LS-140 加申報可驗證段）。CI rules job 每個 PR 都跑。
# 「前饋必有反饋」對 gate 本身也適用：若檢查退化成全文子字串比對（第二段有票號就放行、LS-630 滿足 LS-63）、
# 模板形狀「## Ticket／空行／LS-<n>」被誤擋、缺檔／非工作分支時靜默放行、或失敗輸出丟掉「CI 不會自動重跑」止血指示，這裡會紅。
# LS-140：「已修」行缺 SHA 若放行（拿掉規則即紅）、--verify 反查退化（SHA 不在 PR 內卻綠）這裡也會紅。
# LS-513：待辦池申報規則與 Linear 反查已移除——⑤c 釘住「池字樣不再觸發任何檢查、--verify 不再有 exit 3」。
# LS-186（⑦）：「已修」SHA 候選只認同一行「已修」之後的第一個 hex——退回「行內任一 hex」時 LS-185 回歸案（標題行 comment id 在「皆已修」
#   之前）會被當成有 SHA 而綠、--verify 又把 comment id 報成「不在 PR commits 內」；改成「之後全部 hex 任一」時「第一個是 comment id、
#   真 SHA 在其後」會綠——這裡都會紅；紅時 stdout 最後一行不是 ✗ 也會紅。R2（merge-review R1 minor-1）自「緊鄰」放寬：冒號／
#   `（commit `sha`）`／逗號句／表格別欄四種 repo 常見形狀為正樣本。
# LS-198（⑧）：格式模式對「已修」後第一個 hex 為純數字（migration 檔名前綴／CI run id）印 ⚠ 警告、exit 仍 0——拿掉警告即紅；非純數字不得印警告；
#   --verify 紅「不是本 repo 的 commit」時 deny 訊息須含「檔名／行號裡的數字也算 hex token」——刪掉那半句即紅。
# LS-351 R2（⑫j、⑫l、⑬）：只修改既有 gate 不觸發（帶 mutation）；hotfix/* 分支 body 必有非空
#   Hotfix-reason 行、-backmerge-* 豁免（mutation：hotfix 判斷失效即綠）。
# LS-351（⑫）：新增 scripts/gates/<name>.sh 的 PR body 須有 `Incidents:` 行列 ≥2 個同型事故（本票不算、純數字不算、只加自測／lib 不觸發）；
#   mutation 拿掉該段即綠。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
check="${root}/scripts/gates/pr-body-check.sh"
fail=0

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

# expect <期望 exit code> <樣本名稱> <輸出必含字串|''> <body 內容> [<checker 參數…>]
# body 內容寫進 $work/body 後，以檔案路徑當最後一個參數傳給 checker。
expect() {
  local want=$1 name=$2 must=$3 body=$4 out got
  shift 4
  printf '%s' "$body" > "$work/body"
  out="$(bash "$check" "$@" "$work/body" 2>&1)"
  got=$?
  if [ "$got" -eq "$want" ] && { [ -z "$must" ] || printf '%s' "$out" | grep -qF -- "$must"; }; then
    echo "✓ ${name}"
  else
    echo "✗ ${name}（期望 exit ${want}${must:+、輸出含「${must}」}，實得 ${got}）" >&2
    printf '%s\n' "$out" | sed 's/^/    /' >&2
    fail=1
  fi
}

# LS-351 R2：預設用 fix/ 分支——hotfix/* 另需 Hotfix-reason 行（⑬ 專測），這裡測的是與分支型別無關的規則
B=fix/LS-63-scratchpad

# ① 應放行：三種實際 PR body 形狀
expect 0 '① Ticket: 行在第一行（PR #90 形狀）' 'LS-63' $'Ticket: LS-63 — Harness：暫存檔名帶票號\n\n## 變更\n- 東西\n' --branch "$B"
expect 0 '① 模板形狀：## Ticket／空行／LS-<n>（標題行不算內容段落）' 'LS-63' $'## Ticket\n\nLS-63\n\n## 變更摘要\n\n說明\n' --branch "$B"
expect 0 '① ## Ticket 下一行接票號（PR #78 形狀）' 'LS-63' $'## Ticket\nLS-63 — 說明。hotfix-from-main。\n\n## 變更\n' --branch "$B"
expect 0 '① 開頭空行＋CRLF（web UI 貼上）' 'LS-63' $'\r\n\r\n  Ticket: LS-63  \r\n\r\n## 變更\r\n' --branch "$B"
expect 0 '① 票號在 URL 內' 'LS-63' $'Ticket: https://example.invalid/x/issue/LS-63/harness-slug\n\n說明\n' --branch "$B"
expect 0 '① 檔頭段同時提到他票（承 LS-50）' 'LS-63' $'Ticket: LS-63（承 LS-50 的 --pr-body，補票號半邊）\n\n說明\n' --branch "$B"
expect 0 '① 末行無結尾換行（printf %s 的實際形狀）' 'LS-63' 'Ticket: LS-63' --branch "$B"

# ② 不得放行：事故原形與退化方向
expect 1 '② 事故原形：檔頭段是他票的 body → 紅並點名 LS-56' 'LS-56' $'## Ticket\nLS-56 — error-codes-check 抽取規則硬化\n\n## 變更\n提到 LS-63 也沒用\n' --branch "$B"
expect 1 '② 票號只在第二個內容段落（全文子字串比對會放行）' '沒有本票票號 LS-63' $'## 變更摘要\n做了很多事\n\nTicket: LS-63\n' --branch "$B"
expect 1 '② 相似票號 LS-630 不算（整字比對）' 'LS-630' $'Ticket: LS-630\n' --branch "$B"
expect 1 '② 小寫 ls-63 不算' '沒有本票票號' $'Ticket: ls-63\n' --branch "$B"
expect 1 '② 模板未填（LS- 沒有數字）' 'LS-」還沒填' $'## Ticket\n\nLS-\n\n## 變更摘要\n' --branch "$B"
expect 1 '② 紅時附止血指示：修 body 後 CI 不會自動重跑（PR #93 review F1）' 'close/reopen' $'Ticket: LS-\n' --branch "$B"
expect 1 '② 空 body' '空的' '' --branch "$B"
expect 1 '② 只有空白與空行' '空的' $'\n  \r\n\n' --branch "$B"

# ③ 參數／分支錯誤：fail closed（exit 2）
expect 2 '③ --branch 是保護分支（promote PR 不該呼叫）' '沒有本票票號可比' $'Ticket: LS-63\n' --branch development
expect 2 '③ 未知參數' '未知參數' $'Ticket: LS-63\n' --branch "$B" --pr-body
if out="$(bash "$check" --branch "$B" 2>&1)"; then
  echo "✗ ③ 缺 body 檔 → 應 exit 2（實得 0）" >&2; fail=1
elif [ $? -eq 2 ] && printf '%s' "$out" | grep -qF '缺 PR body 檔'; then
  echo "✓ ③ 缺 body 檔 → exit 2"
else
  echo "✗ ③ 缺 body 檔（期望 exit 2、輸出含「缺 PR body 檔」）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1
fi
if out="$(bash "$check" --branch "$B" "$work/nope.md" 2>&1)"; then
  echo "✗ ③ 讀不到 body 檔 → 應 exit 2（實得 0）" >&2; fail=1
elif [ $? -eq 2 ] && printf '%s' "$out" | grep -qF '讀不到'; then
  echo "✓ ③ 讀不到 body 檔 → exit 2"
else
  echo "✗ ③ 讀不到 body 檔（期望 exit 2、輸出含「讀不到」）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1
fi

# ④ 未傳 --branch：票號取自當前分支（agent 本機用法）。臨時 repo 與本機 git 設定隔離，結果不因人而異。
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
R="$work/repo"; mkdir -p "$R"
g() { git -C "$R" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
g init -q -b feature/LS-7-inferred
g commit -q --allow-empty -m 'chore: LS-7 init'
printf 'Ticket: LS-7\n' > "$work/body7"
printf 'Ticket: LS-63\n' > "$work/body63"
run_in_repo() { (cd "$R" && bash "$check" "$@" 2>&1); }
out="$(run_in_repo "$work/body7")"; got=$?
if [ "$got" -eq 0 ] && printf '%s' "$out" | grep -qF 'LS-7'; then echo "✓ ④ 未傳 --branch：從當前分支 feature/LS-7 推得票號 → 綠"; else echo "✗ ④ 未傳 --branch 推票號（期望 exit 0，實得 ${got}）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1; fi
out="$(run_in_repo "$work/body63")"; got=$?
if [ "$got" -eq 1 ] && printf '%s' "$out" | grep -qF 'LS-63'; then echo "✓ ④ 未傳 --branch：body 是 LS-63 但分支是 LS-7 → 紅"; else echo "✗ ④ 未傳 --branch 他票 body（期望 exit 1，實得 ${got}）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1; fi
g checkout -q --detach
out="$(run_in_repo "$work/body7")"; got=$?
if [ "$got" -eq 2 ] && printf '%s' "$out" | grep -qF 'DETACHED'; then echo "✓ ④ detached HEAD 且未傳 --branch → exit 2"; else echo "✗ ④ detached HEAD（期望 exit 2，實得 ${got}）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1; fi

# ⑤ LS-140 申報可驗證（格式，全 body 逐行；不帶 --verify）：含「已修」的行要 7–40 位 hex SHA。
#   H 佔 3 行，申報從第 4 行起。
H=$'Ticket: LS-63\n\n## 未完成\n'
sha40="7c2ff80$(printf '%033d' 0 | tr 0 a)"   # 7＋33＝40 位（用產生的、不用手數的字面）
expect 0 '⑤b 已修帶 7 位 SHA → 綠' '皆帶 SHA' "${H}- m1：已修 \`7c2ff80\` \`Foo.swift:12\`"$'\n' --branch "$B"
expect 0 '⑤b 已修帶 40 位 SHA → 綠' '皆帶 SHA' "${H}- m1：已修 ${sha40}"$'\n' --branch "$B"
expect 1 '⑤b 已修缺 SHA → 紅並指示附 SHA' '必附 commit SHA' "${H}- m1：已修——改用 label closure"$'\n' --branch "$B"
expect 1 '⑤b 只有 6 位 hex 不夠' '沒有 commit SHA' "${H}- m1：已修 \`7c2ff8\`"$'\n' --branch "$B"
expect 1 '⑤b 41 位 hex 超過 SHA 長度不算' '沒有 commit SHA' "${H}- m1：已修 ${sha40}a"$'\n' --branch "$B"
expect 1 '⑤b 「已修正」含「已修」子字串也要 SHA' '沒有 commit SHA' "${H}- R2 已修正（M2）"$'\n' --branch "$B"
expect 1 '⑤b 引用他票的「LS-138 已修」也會中（全 body 掃取捨）' '改寫措辭' "${H}不做：Swift 程式碼（LS-138 已修）"$'\n' --branch "$B"
expect 0 '⑤ 同一行同時寫 SHA 與 comment id' '「已修」行 1 條皆帶 SHA' "${H}- m3：已修 \`7c2ff80\`；殘餘見 comment \`c2ee062d\`"$'\n' --branch "$B"
# ⑤c LS-513：待辦池規則已移除——池字樣／舊池票號不再要求 comment id（防規則被悄悄加回來）
expect 0 '⑤c 「記入待辦池」「入池」「LS-96」字樣沒有 id 也綠（規則已移除）' '「已修」行 0 條' "${H}- i1：記入 LS-96 待辦池"$'\n'"- i2：入池"$'\n' --branch "$B"
expect 0 '⑤ 表格列（單行）帶 SHA：SHA 在別欄、仍在「已修」之後（LS-186 R2 恢復為綠）' '皆帶 SHA' "${H}| m1 | minor | **已修**：補一句 | \`5727b65\` |"$'\n' --branch "$B"
expect 0 '⑤ CRLF 行尾不影響 token 抽取' '皆帶 SHA' "${H}- m1：已修 \`7c2ff80\`"$'\r\n' --branch "$B"
expect 1 '⑤ 多處違規一次全點名（不只報第一條）' '第 5 行' "${H}- 已修——沒 SHA"$'\n'"- m2 也已修，同樣沒 SHA"$'\n' --branch "$B"
expect 1 '⑤ 檔頭段紅時仍先報檔頭、不跑申報掃描' '沒有本票票號 LS-63' $'Ticket: LS-56\n\n- 已修——沒 SHA\n' --branch "$B"

# ⑥ --verify 反查：SHA 用臨時 repo 驗 cat-file＋is-ancestor。
V="$work/vrepo"; mkdir -p "$V"
gv() { git -C "$V" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
gv init -q -b "$B"
gv commit -q --allow-empty -m 'chore: LS-63 base'
gv commit -q --allow-empty -m 'fix: LS-63 m1'
sha_in=$(gv rev-parse --short=7 HEAD)
sha_full=$(gv rev-parse HEAD)
gv checkout -q -b other
gv commit -q --allow-empty -m 'chore: LS-63 elsewhere'
sha_out=$(gv rev-parse --short=7 HEAD)
gv checkout -q "$B"
# run_v <保留欄位（未使用）> <checker 參數…>：在臨時 repo 內跑（票號從當前分支推得）。第一個參數是 Linear 反查時代
# 傳 key 的位置，LS-513 起不使用——保留位置只為了不動既有呼叫點。
run_v() { shift; (cd "$V" && bash "$check" "$@" 2>&1); }
# vexpect <期望 exit> <名稱> <輸出必含> <保留欄位> <body>
vexpect() {
  local want=$1 name=$2 must=$3 key=$4 body=$5 out got
  printf '%s' "$body" > "$work/vbody"
  out="$(run_v "$key" --verify "$work/vbody")"; got=$?
  if [ "$got" -eq "$want" ] && { [ -z "$must" ] || printf '%s' "$out" | grep -qF -- "$must"; }; then
    echo "✓ ${name}"
  else
    echo "✗ ${name}（期望 exit ${want}${must:+、輸出含「${must}」}，實得 ${got}）" >&2
    printf '%s\n' "$out" | sed 's/^/    /' >&2
    fail=1
  fi
}
both="${H}- m1：已修 \`${sha_in}\`"$'\n'"- i1：記入 LS-96 \`9f348e36\`"$'\n'
vexpect 0 '⑥a 池字樣行不再反查、也不再有 exit 3（LS-513）；git 半段照跑' "SHA ${sha_in} 在 PR commits 內" '' "$both"
vexpect 1 '⑥a git 半段仍擋（SHA 不存在——LS-186 起與「非祖先」分開講：不是 commit object）' '不是本 repo 的 commit（候選：abcdef1）' '' "${H}- m1：已修 \`abcdef1\`"$'\n'
vexpect 0 '⑥e 完整 40 位 SHA → 綠' '在 PR commits 內' '' "${H}- m1：已修 ${sha_full}"$'\n'
vexpect 1 '⑥e SHA 存在但不是 HEAD 祖先（他分支）→ 紅' "候選：${sha_out}" '' "${H}- m1：已修 \`${sha_out}\`"$'\n'
vexpect 0 '⑥e 同行多 token：SHA 與 comment id 並列，任一可驗即過' '在 PR commits 內' '' "${H}- m1：已修 \`${sha_in}\`（殘餘 \`c2ee062d\`）"$'\n'
vexpect 1 '⑥e 同行多 token 但沒有一個是 PR 內的 commit → 紅' '不在 PR commits 內' '' "${H}- m1：已修 \`${sha_out}\` \`c2ee062d\`"$'\n'

# ⑦ LS-186：「已修」SHA 候選只認同一行「已修」之後的第一個 7–40 hex token（R2；R1 曾要求緊鄰），--verify 另須為 commit object；
#   紅時最後一行在 stdout 印 ✗。來源：LS-185 PR body 標題行「## R2（merge-review R1 `d87d4334` … 皆已修）」的 review comment id
#   被當 SHA 反查、CI 紅兩次；實作者本機 `| tail -1` 吃掉 exit code 沒發現。d87d4334 在臨時 repo $V 內不是任何 object。
# absent <名稱> <輸出不得含> <body> [<checker 參數…>]：只驗輸出不含該字串（exit code 由對應的 expect 驗）。
absent() {
  local name=$1 mustnot=$2 body=$3 out
  shift 3
  printf '%s' "$body" > "$work/body"
  out="$(bash "$check" "$@" "$work/body" 2>&1)"
  if printf '%s' "$out" | grep -qF -- "$mustnot"; then
    echo "✗ ${name}（輸出不得含「${mustnot}」）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1
  else
    echo "✓ ${name}"
  fi
}
LS185_RED='## R2（merge-review R1 `d87d4334` APPROVE 帶 2 minor，皆已修）'
expect 1 '⑦ LS-185 回歸（格式）：標題行含 comment id＋「皆已修」、無緊鄰 SHA → 紅並指示「需附 commit SHA 於『已修』之後」' '已修行需附 commit SHA 於『已修』之後' "${H}${LS185_RED}"$'\n' --branch "$B"
absent '⑦ LS-185 回歸（格式）：行內的 comment id 不被列為 SHA 候選' '候選：d87d4334' "${H}${LS185_RED}"$'\n' --branch "$B"
expect 0 '⑦ 已修 `<sha>`（comment `<id>`）→ 綠（LS-185 修正後的寫法）' '「已修」行 1 條皆帶 SHA' "${H}## R2：merge-review R1 APPROVE 帶 2 minor，已修 \`73fa7e1\`（review comment \`d87d4334\`）"$'\n' --branch "$B"
expect 0 '⑦ 已修（<sha>）：全形左括號可隔' '皆帶 SHA' "${H}- m1：已修（7c2ff80）"$'\n' --branch "$B"
expect 0 '⑦ 已修：`<sha>`（冒號隔開，PR #256 形狀）→ 綠（R2：不再要求緊鄰）' '皆帶 SHA' "${H}- m1：已修：\`7c2ff80\`"$'\n' --branch "$B"
expect 0 '⑦ **已修**（commit `<sha>`）（PR #286 形狀：括號後先寫 commit）→ 綠' '皆帶 SHA' "${H}- m1：**已修**（commit \`7bed50a\`）"$'\n' --branch "$B"
expect 0 '⑦ 已修，…。commit `<sha>`。（PR #270 形狀：句尾才給 SHA）→ 綠' '皆帶 SHA' "${H}- m1：已修，改用 label closure 取代 delegate。commit \`d2df2ef\`。"$'\n' --branch "$B"
expect 0 '⑦ 表格別欄 | 已修：… | `<sha>` |（PR #251／#254 形狀）→ 綠' '皆帶 SHA' "${H}| m2 | minor | 已修：補一句 | \`5727b65\` |"$'\n' --branch "$B"
expect 1 '⑦ `<sha>` 已修：hex 在「已修」之前不算' '沒有 commit SHA' "${H}- m1：\`7c2ff80\` 已修"$'\n' --branch "$B"
expect 1 '⑦ 已修 x<sha>y：截出的 hex 不算獨立 token' '沒有 commit SHA' "${H}- m1：已修 x7c2ff80y"$'\n' --branch "$B"
expect 0 '⑦ 已修（<8 hex>）：格式模式分不出 comment id 與短 SHA → 綠（--verify 才紅，見下）' '皆帶 SHA' "${H}- minor-1 已修（d87d4334）"$'\n' --branch "$B"
expect 0 '⑦ 一行兩個「已修」：只看第一個「已修」之後的第一個 hex' '「已修」行 1 條皆帶 SHA' "${H}- m1 已修 \`7c2ff80\`；m2 已修 \`5727b65\`"$'\n' --branch "$B"
# 紅時最後一行在 stdout（不是 stderr）印 ✗：模擬 LS-185 的 `| tail -1` 用法——只接 stdout 也要看得到 ✗；三條 exit 1 出口都驗
last_stdout() { printf '%s' "$1" > "$work/body"; bash "$check" --branch "$B" "$work/body" 2>/dev/null | tail -n 1; }
last="$(last_stdout "${H}${LS185_RED}"$'\n')"
case "$last" in '✗ pr-body-check：未通過'*) echo '✓ ⑦ 申報紅：stdout 最後一行是「✗ pr-body-check：未通過…」（| tail -1 也看得到）' ;; *) echo "✗ ⑦ 申報紅：stdout 最後一行應為 ✗ pr-body-check：未通過…（實得「${last}」）" >&2; fail=1 ;; esac
last="$(last_stdout $'Ticket: LS-56\n')"
case "$last" in '✗ pr-body-check：未通過'*) echo '✓ ⑦ 檔頭段紅：stdout 最後一行也是 ✗' ;; *) echo "✗ ⑦ 檔頭段紅：stdout 最後一行應為 ✗（實得「${last}」）" >&2; fail=1 ;; esac
last="$(last_stdout '')"
case "$last" in '✗ pr-body-check：未通過'*) echo '✓ ⑦ 空 body 紅：stdout 最後一行也是 ✗' ;; *) echo "✗ ⑦ 空 body 紅：stdout 最後一行應為 ✗（實得「${last}」）" >&2; fail=1 ;; esac
last="$(last_stdout "${H}- m1：已修 \`7c2ff80\`"$'\n')"
case "$last" in '✓ '*) echo '✓ ⑦ 綠時 stdout 最後一行是 ✓（不印「未通過」）' ;; *) echo "✗ ⑦ 綠時 stdout 最後一行應為 ✓（實得「${last}」）" >&2; fail=1 ;; esac
# --verify：緊鄰候選須為 commit object（臨時 repo $V）
vexpect 1 '⑦ --verify LS-185 回歸：「皆已修」無 SHA → 紅、訊息是「需附 commit SHA」' '已修行需附 commit SHA 於『已修』之後' '' "${H}${LS185_RED}"$'\n'
vexpect 0 '⑦ --verify 已修 `<PR 內 sha>`（review comment `d87d4334`）→ 綠' "SHA ${sha_in} 在 PR commits 內" '' "${H}## R2：merge-review R1 APPROVE 帶 2 minor，已修 \`${sha_in}\`（review comment \`d87d4334\`）"$'\n'
vexpect 1 '⑦ --verify 已修（<comment id>）：「已修」後第一個 hex 不是 commit object → 紅「不是本 repo 的 commit」＋「需附 commit SHA」' '不是本 repo 的 commit（候選：d87d4334）' '' "${H}- minor-1 已修（d87d4334）"$'\n'
vexpect 1 '⑦ --verify 「已修」後第一個 hex 是 comment id、真 SHA 在其後 → 仍紅（只看第一個，不是「之後任一 hex 即過」）' '不是本 repo 的 commit（候選：d87d4334）' '' "${H}- 已修（comment \`d87d4334\`，commit \`${sha_in}\`）"$'\n'
printf '%s' "${H}- minor-1 已修（d87d4334）"$'\n' > "$work/vbody"
out="$(run_v '' --verify "$work/vbody")"
if printf '%s' "$out" | grep -qF '不在 PR commits 內'; then
  echo "✗ ⑦ --verify comment id 形狀不得再報成「不在 PR commits 內」（LS-185 的誤導訊息）" >&2; printf '%s\n' "$out" | sed 's/^/    /' >&2; fail=1
else
  echo "✓ ⑦ --verify comment id 形狀不再報成「不在 PR commits 內」（與「非祖先」分開講）"
fi

# ⑧ LS-198（LS-186 R2 info-1／2）：格式模式對純數字候選印警告不紅；deny 訊息補「檔名／行號裡的數字也算 hex token」。
#   20260904212530 是 migration 檔名前綴：14 位 [0-9] 落在 7–40 hex 內，格式模式無法與短 SHA 區分（只有 --verify 的 git cat-file 裁得出來）。
expect 0 '⑧-a 已修 `20260904212530_x.sql` `<sha>`：格式模式仍綠、但對純數字候選印 ⚠ 警告（mutation：拿掉警告即紅）' '是純數字' "${H}- m1：已修 \`20260904212530_suspension.sql\` \`7c2ff80\`"$'\n' --branch "$B"
absent '⑧-a 已修 `<sha>` `20260904212530_x.sql`（SHA 在前）→ 不印純數字警告' '是純數字' "${H}- m1：已修 \`7c2ff80\` \`20260904212530_suspension.sql\`"$'\n' --branch "$B"
vexpect 1 '⑧-b --verify：migration 檔名前綴排在 SHA 之前 → 紅，deny 訊息指出檔名／行號裡的數字也算 hex token、把 SHA 放『已修』後第一個' '檔名／行號裡的數字也算 hex token' '' "${H}- m1：已修 \`20260904212530_suspension.sql\` \`${sha_in}\`"$'\n'

# ⑫ LS-351 新 gate 門檻（--verify (d)）：branch 對 base 的 diff 新增 scripts/gates/<name>.sh（直屬、非 *.test.sh）時，
#   body 必有 `Incidents:` 行列 ≥2 個同型事故（LS-<n>／≥8 位 hex id，本票不算）；只加自測／lib 助手不觸發。
Rg="$work/grepo"; mkdir -p "$Rg"
gg() { git -C "$Rg" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
gg init -q -b base
mkdir -p "$Rg/scripts/gates"
printf '#!/bin/bash\n' > "$Rg/scripts/gates/old-check.sh"
gg add -A; gg commit -q -m 'chore: LS-63 base'
gg checkout -q -b "$B"
mkdir -p "$Rg/scripts/gates/lib"
printf '#!/bin/bash\n' > "$Rg/scripts/gates/new-check.sh"
gg add -A; gg commit -q -m 'feat(gates): LS-63 new-check'
# R2 m2：base 已有 old-check.sh、分支只修改它 → 不是「新增 gate」，不觸發 (d)
gg checkout -q -b fix/LS-63-modonly base
printf '# changed\n' >> "$Rg/scripts/gates/old-check.sh"
gg add -A; gg commit -q -m 'fix(gates): LS-63 modify old-check'
gg checkout -q -b fix/LS-63-onlytests base
printf '#!/bin/bash\n' > "$Rg/scripts/gates/new-check.test.sh"
printf '#!/bin/bash\n' > "$Rg/scripts/gates/lib/helper.sh"
gg add -A; gg commit -q -m 'test(gates): LS-63 only tests'
gg checkout -q "$B"
# gexpect <期望 exit> <名稱> <輸出必含> <body> [<分支>]：在 $Rg 以 --base base --verify 跑
gexpect() {
  local want=$1 name=$2 must=$3 body=$4 br=${5:-$B} out got
  printf '%s' "$body" > "$work/gbody"
  out="$( (cd "$Rg" && git -c advice.detachedHead=false checkout -q "$br" && bash "${GCHECK:-$check}" --branch "$br" --verify --base base "$work/gbody" 2>&1) )"; got=$?
  if [ "$got" -eq "$want" ] && { [ -z "$must" ] || printf '%s' "$out" | grep -qF -- "$must"; }; then
    echo "✓ ${name}"
  else
    echo "✗ ${name}（期望 exit ${want}${must:+、輸出含「${must}」}，實得 ${got}）" >&2
    printf '%s\n' "$out" | sed 's/^/    /' >&2
    fail=1
  fi
}
T=$'Ticket: LS-63\n\n'
gexpect 1 '⑫a 新增 gate、body 無 Incidents 行 → 紅' '需有 `Incidents:` 行列 ≥2 個同型事故' "${T}說明"$'\n'
gexpect 1 '⑫b Incidents 只列 1 個 → 紅、點名實得 1' '實得 1 個' "${T}Incidents: LS-292"$'\n'
gexpect 0 '⑫c Incidents 列 2 個票號 → 綠' 'Incidents 行列 2 個同型事故' "${T}Incidents: LS-292、LS-294"$'\n'
gexpect 1 '⑫d 本票票號不算（LS-63＋LS-292 只算 1 個）' '實得 1 個' "${T}Incidents: LS-63、LS-292"$'\n'
gexpect 0 '⑫e 票號＋8 位 hex id 混列、列點＋粗體＋全形冒號形狀 → 綠' 'Incidents 行列 2 個同型事故' "${T}- **Incidents：** LS-292、comment \`9f348e36\`"$'\n'
gexpect 1 '⑫f 純數字（run id）不算 hex id' '實得 1 個' "${T}Incidents: LS-292（run 17654321987）"$'\n'
gexpect 0 '⑫g 只新增 *.test.sh 與 lib/ 助手 → 不觸發' '' "${T}說明"$'\n' fix/LS-63-onlytests
# R2 m1：舊池票號（LS-96／LS-354／LS-413／LS-494）不算事故——「LS-96 池項 `<id>`」只算 1 個（池停用後門檻不放寬）
gexpect 1 '⑫i 池票號不算事故：Incidents: LS-96 池項 <id> 只算 1 個 → 紅' '實得 1 個' "${T}Incidents: LS-96 池項 \`9f348e36\`"$'\n'
gexpect 1 '⑫i LS-494 同理 → 紅' '實得 1 個' "${T}Incidents: LS-494 池項 \`a3543543\`"$'\n'
gexpect 1 '⑫i LS-413 同理 → 紅' '實得 1 個' "${T}Incidents: LS-413 池項 \`b4134134\`"$'\n'
gexpect 1 '⑫i LS-354 同理 → 紅' '實得 1 個' "${T}Incidents: LS-354 池項 \`c3543543\`"$'\n'
# R2 m2：只修改既有 gate → 不觸發
gexpect 0 '⑫j 只修改既有 gate（base 已有 old-check.sh）→ 不觸發 (d)' '' "${T}說明"$'\n' fix/LS-63-modonly
# ⑫k mutation（m1）：拿掉池票號排除 → ⑫i 變成算 2 個、不再紅
mut12k="$work/pr-body-check.no-pool-exclude.sh"
sed 's/ -e LS-494 -e LS-413 -e LS-354 -e LS-96//' "$check" > "$mut12k"
if cmp -s "$check" "$mut12k"; then
  echo "✗ ⑫k mutant 沒被正確合成" >&2; fail=1
else
  GCHECK="$mut12k" gexpect 0 '⑫k mutant（拿掉池票號排除）：⑫i 同一份 body 不再紅——證明 ⑫i 的紅來自這條排除' '' "${T}Incidents: LS-96 池項 \`9f348e36\`"$'\n'
fi
# ⑫l mutation（m2）：拿掉 --diff-filter=A → 只修改既有 gate 也被當成新增而紅
mut12l="$work/pr-body-check.no-diff-filter.sh"
sed 's/ --diff-filter=A//' "$check" > "$mut12l"
if cmp -s "$check" "$mut12l"; then
  echo "✗ ⑫l mutant 沒被正確合成" >&2; fail=1
else
  GCHECK="$mut12l" gexpect 1 '⑫l mutant（拿掉 --diff-filter=A）：⑫j 誤紅——證明 ⑫j 的綠來自只看新增' '需有 `Incidents:` 行' "${T}說明"$'\n' fix/LS-63-modonly
fi

# ⑬ LS-351 R2：hotfix/* 分支 body 必有非空 Hotfix-reason 行；-backmerge-* 豁免；fix/* 不要求（上面全部樣本即是）
HB=hotfix/LS-63-urgent
expect 1 '⑬a hotfix 分支無 Hotfix-reason → 紅' '需有非空的 `Hotfix-reason:` 行' $'Ticket: LS-63\n\n說明\n' --branch "$HB"
expect 1 '⑬b Hotfix-reason 空值 → 紅' '需有非空的 `Hotfix-reason:` 行' $'Ticket: LS-63\n\nHotfix-reason:   \n' --branch "$HB"
expect 1 '⑬b 粗體包住但無內容 → 紅' '需有非空的 `Hotfix-reason:` 行' $'Ticket: LS-63\n\n**Hotfix-reason:**\n' --branch "$HB"
expect 0 '⑬c 列點＋粗體＋全形冒號＋內容 → 綠' 'hotfix 分支附 Hotfix-reason' $'Ticket: LS-63\n\n- **Hotfix-reason：** 擋住 LS-999 在飛 PR #1 的 CI\n' --branch "$HB"
expect 0 '⑬d 本地合併版 back-merge 分支豁免' '' $'Ticket: LS-63\n\n說明\n' --branch hotfix/LS-63-backmerge-development
# ⑬e mutation：hotfix 分支型別判斷失效（case 永不命中）→ ⑬a 變綠
mut13="$work/pr-body-check.no-hotfix-reason.sh"
sed 's#^  hotfix/\*)$#  hotfix/NEVER-MATCH*)#' "$check" > "$mut13"
if cmp -s "$check" "$mut13"; then
  echo "✗ ⑬e mutant 沒被正確合成" >&2; fail=1
else
  printf '%s' $'Ticket: LS-63\n\n說明\n' > "$work/body13"
  out13="$(bash "$mut13" --branch "$HB" "$work/body13" 2>&1)"; got13=$?
  if [ "$got13" -eq 0 ]; then echo "✓ ⑬e mutant（hotfix 判斷失效）：⑬a 同一份 body 變綠——證明 ⑬a 的紅來自這段"; else echo "✗ ⑬e mutant 應 exit 0（實得 ${got13}）" >&2; printf '%s\n' "$out13" | sed 's/^/    /' >&2; fail=1; fi
fi
# ⑫h mutation：拿掉 (d) 段 → ⑫a 變綠，證明紅來自這段
mut12="$work/pr-body-check.no-incidents.sh"
sed 's/^if \[ -n "\${design_ref_base_sha:-}" \]; then$/if false; then  # LS-351 mutation/' "$check" > "$mut12"
if ! grep -q 'LS-351 mutation' "$mut12"; then
  echo "✗ ⑫h mutant 沒被正確合成" >&2; fail=1
else
  GCHECK="$mut12" gexpect 0 '⑫h mutant（拿掉 Incidents 段）：⑫a 同一份 body 變綠——證明 ⑫a 的紅來自這段' '' "${T}說明"$'\n'
fi

if [ "$fail" -eq 0 ]; then
  echo "✓ pr-body-check 自測通過"
fi
exit "$fail"
