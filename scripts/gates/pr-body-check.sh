#!/bin/bash
# PR body 票號檢查（LS-63）：PR body 的「檔頭段」必須含本票票號 `LS-<n>`（票號取自工作分支名）。
# 來源：2026-08-24 LS-53 與 LS-56 兩個 agent 同時用 scratchpad/pr-body.md 暫存 PR body，LS-56 覆寫後
# LS-53 的 `gh pr edit 78` 把 LS-56 的 body 貼上 PR #78——若當時含核可標記或 BREAKING: 段落會誤觸 gate。
# 檔名規約（暫存檔一律 LS-<n>-<用途>.<ext>）在 repo 外、無法機械驗；這裡驗的是它要防的結果：body 貼錯票。
# agent 在 `gh pr create/edit --body-file <f>` 前呼叫；CI rules job 對 github.event.pull_request.body 以 head
# 分支票號再驗（伺服器端兜底）；自測 pr-body-check.test.sh。規約見 docs/COLLABORATION.md §3、§7。
#
# 用法：pr-body-check.sh [--branch <name>] [--verify] [--head-sha <sha>] [--base <ref>] <body-file>
#   --branch  分支名，預設當前分支（CI 的 checkout 是 detached merge ref，必須傳 $HEAD）。不符
#             (feature|fix|hotfix)/LS-<n>-<slug> 即 exit 2——promote／back-merge 的 head 是保護分支，沒有本票可比。
#   --verify  反查申報（LS-140，見下）：CI rules job 帶；本機 `source .env` 後亦可（不帶 key 只驗格式＋git）。
#   --head-sha  LS-316 design-ref 分支反查段（見下）用的 PR head；預設 HEAD（本機當前 checkout）。
#   --base      LS-316 design-ref 分支反查段的 base 覆寫；不給時依 branch 前綴推（見下）。
#   本機驗 body 一律用 CI 的完整形式 `pr-body-check.sh <f> --branch <分支> --verify`，**勿接管線（`| tail -1`），以 exit code
#   分支**——管線會吃掉 exit code、`| tail` 只看 stdout 也看不到 stderr 的 ✗（LS-185 兩次把紅 body 推上 PR：一次 `| tail -1`、
#   一次不帶 `--verify` 只驗了格式）。紅時最後一行一律在 stdout 印 `✗ pr-body-check：未通過…`，接了 `| tail -1` 也看得到（LS-186）。
#
# LS-316 design-ref 分支反查（--verify 才跑）：branch 對 base（hotfix/* 對 origin/main、feature|fix/* 對
# origin/development，同 push-gate.sh 既有的 base 判定慣例）的 diff 若含 `design/*.pen` 或新增 SwiftUI
# View（判定同 ci.yml Design gate 段；LS-489 起 `docs/design-proposals/**/*.pen` 也算），呼叫 design-ref-check.sh 核對 body 的 `Design:` 行板名／id 是否
# 與 head 的 design/littlesprout.pen 頂層節點一致；不觸發時整段略過（多數 PR 不動設計稿）。base 解析不到
# （origin/development／origin/main 本機未 fetch）時這段整個略過、不 fail closed——這裡只是 agent 本機
# `gh pr create` 前的提早攔截，真正把關的是 CI 對同一支 ci.yml「Design gate」step 的獨立呼叫（用
# github.base_ref 算出的 origin/$BASE，fetch-depth: 0 保證存在，且用 PR head sha 避開 LS-127 merge-ref
# 誤讀），兩處各自獨立、都呼叫同一支 gate。
#
# 檔頭段：從檔頭到第一個「內容段落」結束為止——開頭的空白行與 Markdown 標題行（`#` 開頭）不算內容、但一併
#   納入；第一個非空白非標題行起算內容段落，遇下一個空白行結束。這樣 PR 模板的「## Ticket／空行／LS-<n>」
#   與「Ticket: LS-<n> …」（PR #90）、「## Ticket／LS-<n> …」（PR #78）三種實際形狀都是同一段。
#   [[:space:]] 含 CR，web UI 貼上的 CRLF 也認得。
# 票號比對：整字——`LS-63` 不被 `LS-630` 滿足；大小寫敏感（分支 regex 亦然）。檔頭段之後貼錯內容（第二段起
#   是別票的 body）看不出來，靠 merge-reviewer scope 維度。
#
# LS-351 R2 hotfix 理由：hotfix/* 分支（`-backmerge-*` 豁免）body 必有非空 `Hotfix-reason:` 行（格式模式即驗）。
# LS-351 新 gate 門檻（--verify 才跑，見檔尾 (d)）：branch 對 base 的 diff 新增 scripts/gates/<name>.sh（非 *.test.sh）時，
#   body 必有 `Incidents:` 行列 ≥2 個同型事故（LS-<n>／≥8 位 hex id，本票不算）——§7「單次事故不開 gate」。
#
# LS-140 申報可驗證（來源：LS-125 R3 申報「已修」但 commit 裡沒有該變更，靠 merge-reviewer 逐條查實才抓到）。
#   檔頭段之外再對全 body 逐行掃（LS-513：原本另有一條「待辦池申報必附 comment id」，隨 Linear 與待辦池停用移除）：
#   (b) 含「已修」的行必須帶 7–40 位小寫 hex 的 commit SHA，且只認**同一行「已修」之後的第一個 hex token**：「已修 `7c2ff80`」
#       「**已修**（commit `7c2ff80`）」「已修：`7c2ff80`」「已修，改用 X。commit `7c2ff80`。」「| 已修：… | `7c2ff80` |」都算；
#       「…`d87d4334` …皆已修」不算（hex 在「已修」之前）；「已修（comment `d87d4334`，commit `7c2ff80`）」--verify 紅（第一個
#       hex 是 comment id）——「已修」之前的 hex 與第一個之後的 hex 都不是候選（LS-186：LS-185 PR body 標題行的 review comment id
#       被當 SHA 反查、CI 紅兩次；R1 版「緊鄰」會擋掉 repo 歷史 28% 的申報寫法，merge-review R1 minor-1 改採此規則。comment id
#       請寫在 SHA 之後）。
#   刻意全 body 掃、不辨「處置語境」（判語境太脆）：引用而非申報的行（「LS-138 已修」）會誤中，
#   由 agent 改寫措辭避開字樣；「已修」行只看第一個「已修」之後的第一個 hex。
#   --verify 反查：候選 SHA 須
#   `git cat-file -e <sha>^{commit}` 且 `git merge-base --is-ancestor <sha> HEAD`（CI 的 HEAD 是 PR merge ref，PR commits
#   皆為祖先；已在 base 上的 commit 也是祖先——盲區，COLLABORATION §7）；「已修」之後的第一個 hex 不是 commit object（comment id
#   形狀、打錯的 SHA）→ 紅「已修行需附 commit SHA 於『已修』之後」，是 commit 但非祖先 → 紅「不在 PR commits 內」（LS-186）。
#   LS-198（LS-186 R2 info-1／2）：格式模式分不出短 SHA 與純數字 token（CI run id、migration 檔名前綴 20260904212530 都是 7–40 位
#   [0-9a-f]）——不帶 --verify 時對純數字候選印一行 ⚠ 警告、exit 不變（裁判仍是 --verify 的 git cat-file）；--verify 紅「不是本 repo
#   的 commit」時補「檔名／行號裡的數字也算 hex token，把 SHA 放『已修』後第一個」（殘餘誤紅多是 migration 檔名排在 SHA 之前）。
# exit 0＝全過；1＝違規（空 body、模板未填、票號不在檔頭段、檔頭段是他票、「已修」行缺 SHA、
#   --verify 反查不到；最後一行 stdout 必為 `✗ pr-body-check：未通過…`）；2＝參數／分支／環境錯誤（fail closed）。
# 紅了之後：改 PR body 不會讓 CI 自動重跑（on: pull_request 不含 edited；gh run rerun 重放舊 payload），要 close/reopen PR
#   或再 push 一個 commit——失敗輸出會提示（PR #93 review F1；LS-37 在 DESTRUCTIVE-APPROVED 踩過同坑，COLLABORATION §6）。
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

ticket=$(printf '%s' "$branch" | sed -nE 's#^(feature|fix|hotfix)/(LS-[1-9][0-9]*)-[a-z0-9][a-z0-9-]*$#\2#p')
if [ -z "$ticket" ]; then
  echo "✗ pr-body-check：「${branch}」不是 (feature|fix|hotfix)/LS-<n>-<slug> 工作分支，沒有本票票號可比（CI 請傳 --branch \$HEAD）。" >&2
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
    '#'*) ;;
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

# ---- LS-140：申報可驗證——全 body 逐行掃「已修」行要 commit SHA ----
# 一行內的獨立英數 token 中，全為小寫 hex 且長度在 {$2,$3} 者，逗號串（$3 空＝無上限）。LC_ALL=C：CJK 位元組 ≥0x80，
# 永不落在 [0-9A-Za-z]，token 邊界因此穩定；反引號／括號／連字號都是邊界，UUID 首段、`sha` 皆可抽出。
hex_tokens() {
  printf '%s' "$1" | LC_ALL=C grep -oE '[0-9A-Za-z]+' | LC_ALL=C grep -E "^[0-9a-f]{$2,$3}\$" | paste -s -d, -
}
# LS-327：Incidents 行的 hex id 候選（規則 (d) 用）——完整 UUID（[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}）一律
# 以首段為候選——即使首段恰為 8 位純數字（機率≈2.3%）也不套後面 hex_id_candidates 裡的純數字過濾，因為它是
# 合法 UUID 首段、不是裸 run id；其後四段（如 -698d、-49ae、-9a1e、-391cb3fbadf9）不再當獨立候選——單獨看 12
# 位尾段是合法 hex 但非純數字，會漏過純數字過濾變成候選（PR #486 第 72 行 `16074303-698d-49ae-9a1e-391cb3fbadf9`、
# LS-304 R4 皆實測踩到：格式綠、--verify 反查尾段找不到而誤紅）。做法：先抓完整 UUID 首段，再把整段 UUID 從
# 文字中拿掉，剩下文字才走原本逐 token 抽取＋純數字過濾（孤立 run id／行號仍排除，不受影響）。
uuid_regex='[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}'
hex_id_candidates() {
  local line=$1 uuid_ids rest plain_ids
  uuid_ids=$(printf '%s' "$line" | LC_ALL=C grep -oE "$uuid_regex" | LC_ALL=C cut -d- -f1 | paste -s -d, -)
  rest=$(printf '%s' "$line" | LC_ALL=C sed -E "s/${uuid_regex}//g")
  plain_ids=$(hex_tokens "$rest" 8 '' | tr , '\n' | grep -vE '^[0-9]+$' | paste -s -d, -)
  printf '%s\n%s\n' "$uuid_ids" "$plain_ids" | tr ',' '\n' | grep -v '^$' | paste -s -d, -
}
# 「已修」的 SHA 候選（LS-186）：同一行第一個「已修」之後、第一個為 7–40 位小寫 hex 的獨立英數 token（token 規則同 hex_tokens：
# `x9f348e36y` 不算、`commit`／`：`／`，` 這類非 hex token 跳過）；「已修」之前的 hex（LS-185 標題行的 comment id）與之後的
# 第二個起都不算。`${1#*已修}` 是位元組字面比對，C／UTF-8 locale 皆穩。R1 版要求緊鄰（只隔空白／反引號／*／左括號）會擋掉
# repo 歷史 28% 的申報寫法（merge-review R1 minor-1 實測 60 個 PR），R2 改為此規則。
fix_shas() {
  local rest=${1#*已修}
  [ "$rest" != "$1" ] || return 0
  hex_tokens "$rest" 7 40 | cut -d, -f1
}
n=0; bad_b=0; fix_claims=
while IFS= read -r line || [ -n "$line" ]; do
  n=$((n + 1))
  line=${line%$'\r'}
  case "$line" in
    *已修*)
      shas=$(fix_shas "$line")
      if [ -z "$shas" ]; then
        echo "✗ pr-body-check：第 ${n} 行含「已修」，但『已修』之後沒有 commit SHA（7–40 位小寫 hex 的獨立 token；「已修」之前的 hex 不算）：" >&2
        echo "    | ${line}" >&2
        bad_b=1
      else
        fix_claims="${fix_claims}${n} ${shas}"$'\n'
        # LS-198：格式模式對純數字候選只警告不紅——它可能是 CI run id／migration 檔名前綴，--verify 才裁得出來
        if [ "$verify" -eq 0 ]; then
          case "$shas" in
            *[!0-9]*) ;;
            *) echo "⚠ pr-body-check：第 ${n} 行「已修」之後的第一個 hex token ${shas} 是純數字——若它是 CI run id／migration 檔名前綴而不是 commit SHA，--verify 會紅；檔名／行號裡的數字也算 hex token，把 SHA 放『已修』後第一個（LS-198）" ;;
          esac
        fi
      fi ;;
  esac
done < "$file"
if [ "$bad_b" -eq 1 ]; then
  echo "  已修行需附 commit SHA 於『已修』之後：每條「已修」必附 commit SHA（＋檔案:行號）寫在同一行、SHA 是「已修」之後的第一個 hex token，如「已修 \`7c2ff80\` \`Foo.swift:12\`」「**已修**（commit \`7c2ff80\`）」；comment id 寫在 SHA 之後（「已修 \`7c2ff80\`（comment \`d87d4334\`）」）；檔名／行號裡的數字也算 hex token（migration 前綴 \`20260904212530_…\`），把 SHA 放『已修』後第一個、檔名寫在 SHA 之後；沒有 SHA 的「已修」視為未修（LS-140／LS-186／LS-198）。" >&2
fi
if [ "$bad_b" -eq 1 ]; then
  echo "  全 body 逐行掃、不辨語境：此行若只是引用而非本 PR 的申報（如「LS-138 已修」），請改寫措辭避開字樣（LS-140，COLLABORATION §3／§7）。" >&2
  red_exit
fi
n_fix=$(printf '%s' "$fix_claims" | grep -c .)
if [ "$verify" -eq 0 ]; then
  echo "✓ 申報格式：「已修」行 ${n_fix} 條皆帶 SHA（--verify 才反查）"
  exit 0
fi

# ---- --verify (b)：「已修」之後的第一個 hex 候選須是 commit object 且為 HEAD 祖先（需在 repo 內執行）----
# 兩種紅分開講（LS-186）：候選不是 commit object（comment id 形狀、打錯的 SHA）→「需附 commit SHA 於『已修』之後」；
# 是 commit 但不是 HEAD 祖先（他分支、未 push）→「不在 PR commits 內」。LS-185 當時兩者混成一句，實作者照著找不存在的 commit。
fail=0
while read -r ln toks; do
  [ -n "$ln" ] || continue
  ok=; is_commit=
  for t in $(printf '%s' "$toks" | tr , ' '); do
    git cat-file -e "${t}^{commit}" 2>/dev/null || continue
    is_commit=$t
    if git merge-base --is-ancestor "$t" HEAD 2>/dev/null; then ok=$t; break; fi
  done
  if [ -n "$ok" ]; then
    echo "✓ 第 ${ln} 行「已修」SHA ${ok} 在 PR commits 內"
  elif [ -z "$is_commit" ]; then
    echo "✗ pr-body-check：第 ${ln} 行「已修」之後的第一個 hex token 不是本 repo 的 commit（候選：${toks}）——已修行需附 commit SHA 於『已修』之後，且 SHA 要寫在 comment id 之前；comment id／issue uuid 片段、未 push 或他 repo 的 SHA 都不算（LS-186）；檔名／行號裡的數字也算 hex token（migration 前綴 \`20260904212530_…\`、CI run id），把 SHA 放『已修』後第一個、檔名寫在 SHA 之後（LS-198）。" >&2
    fail=1
  else
    echo "✗ pr-body-check：第 ${ln} 行「已修」的 SHA 不在 PR commits 內（候選：${toks}）——須 git cat-file -e <sha> 且 git merge-base --is-ancestor <sha> HEAD 皆成立（需在 repo 內執行）；請確認 SHA 抄自本分支的 commit、且已 push。" >&2
    fail=1
  fi
done <<< "$fix_claims"

# ---- --verify (c)：LS-316 design-ref 分支反查——branch 對 base 的 diff 含 design/*.pen 或新增 SwiftUI
# View 時，body 的 Design: 行板名／id 是否與 head 的 design/littlesprout.pen 頂層節點一致（見檔頭）。
# base 解析不到（origin/development、origin/main 未 fetch——自測的合成 repo 本來就沒有 origin remote）
# 時整段略過、不 fail closed：這裡是 agent 本機 gh pr create 前的提早攔截，真正的把關是 CI 對同一支
# ci.yml「Design gate」step 的獨立呼叫（用 github.base_ref 算出的 origin/$BASE，fetch-depth: 0 保證存在）
# ----
if [ -n "$design_ref_base_override" ]; then
  design_ref_base=$design_ref_base_override
else
  case "$branch" in
    hotfix/*) design_ref_base=origin/main ;;
    *) design_ref_base=origin/development ;;
  esac
fi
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

# ---- --verify (d)：LS-351 新 gate 門檻——branch 對 base 的 diff **新增** `scripts/gates/<name>.sh`（直屬、非 *.test.sh；
# lib/ 助手不算）時，body 必有 `Incidents:` 行（容 `- `／`**Incidents:**`／全形冒號）列 ≥2 個同型事故：`LS-<n>` 票號
# 或 ≥8 位 hex id（comment id／commit SHA；純數字不算）；本票票號與四張舊待辦池票號（LS-494／LS-413／LS-354／LS-96）不算——
# 事故是開 gate 之前發生過的那幾次；池已停用，但 repo 註解仍大量以「LS-96 池項 `<id>`」引出處，那種寫法只算 1 個（id 本身）。
# §7「單次事故不開 gate，同型 ≥2 次才開」的機械面。base 同 (c)（解析不到整段略過，CI 以 origin/$BASE 必解得到）。
if [ -n "${design_ref_base_sha:-}" ]; then
  new_gates=$(git diff --name-only --diff-filter=A "$design_ref_base_sha"..."$design_ref_head" -- scripts/gates 2>/dev/null \
    | grep -E '^scripts/gates/[^/]+\.sh$' | grep -vE '\.test\.sh$' | paste -s -d' ' - || true)
  if [ -n "$new_gates" ]; then
    inc_line=$(grep -m1 -E '^[[:space:]]*([-*][[:space:]]+)?(\*\*)?Incidents[[:space:]]*(:|：)' "$file" || true)
    # R2 m1（LS-513 merge-review R1 m1 還原）：舊池票號是池項 id 的容器、不是事故——「LS-96 池項 `<id>`」只算 1 個
    inc_ls=$(printf '%s' "$inc_line" | grep -oE 'LS-[1-9][0-9]*' | grep -vxF -e "$ticket" -e LS-494 -e LS-413 -e LS-354 -e LS-96 || true)
    inc_hex=$(hex_id_candidates "$(printf '%s' "$inc_line" | LC_ALL=C sed -E 's/LS-[0-9]+//g')" | tr ',' '\n')
    inc_n=$(printf '%s\n%s\n' "$inc_ls" "$inc_hex" | grep -v '^$' | sort -u | grep -c . || true)
    if [ "${inc_n:-0}" -ge 2 ]; then
      echo "✓ 新增 gate（${new_gates}）：Incidents 行列 ${inc_n} 個同型事故"
    else
      echo "✗ pr-body-check：本 PR 新增 gate（${new_gates}），PR body 需有 \`Incidents:\` 行列 ≥2 個同型事故（LS-<n> 票號或 ≥8 位 hex id；本票 ${ticket} 與舊池票號不算），實得 ${inc_n:-0} 個——單次事故不開 gate、同型 ≥2 次才開（COLLABORATION §7，LS-351）。" >&2
      [ -n "$inc_line" ] && echo "    | ${inc_line}" >&2
      fail=1
    fi
  fi
fi

if [ "$fail" -eq 1 ]; then
  red_exit
fi
echo "✓ 申報反查：「已修」行 ${n_fix} 條"
exit 0
