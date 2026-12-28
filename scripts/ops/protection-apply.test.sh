#!/bin/bash
# protection-apply.sh 的自測（LS-478 新增；此前沒有自測）。假 gh（PATH shim）回罐頭 protection JSON，不連 GitHub、不改任何設定
#（①–⑥ 只跑 --dry-run；⑧ 的套用是打到假 gh 的 state 檔）。涵蓋 LS-478 範圍 6 的清單變更與 LS-682 的 bootstrap（⑧）：
#   - test／main 的 request 含 android-lint／android-unit@15368，且「現況已等於目標」判定認得完整十二個 context；
#   - development 的 patch request 把 android-lint／android-unit 加進去（其餘 check 照 before、ci-ui-* 由 DEV_ADD 重建），
#     且重跑冪等（before 已含它們時不重複、不遺失）；
#   - 與 promote.sh REQUIRED_CHECKS 同步（兩處清單的差集為空）——LS-209 merge-review R1 M3 的事故形狀；
#   - ci-ui 分片數（⑨，LS-691）：ci.yml matrix.shard、promote.sh、CHECKS_JSON、DEV_ADD 四處一致，且每片都有名額槽。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
script="${root}/scripts/ops/protection-apply.sh"
fail=0; n=0
ok() { echo "✓ $1"; n=$((n + 1)); }
bad() { echo "✗ $1" >&2; fail=1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
command -v jq >/dev/null 2>&1 || { echo "⊘ protection-apply.test.sh：沒有 jq，SKIP"; exit 0; }

bin="$work/bin"; mkdir -p "$bin"
cat > "$bin/gh" <<'STUB'
#!/bin/bash
# gh api <endpoint> [...]：protection GET 回 $FAKE_PROTECTION；collaborators 回空
case "$*" in
  *collaborators*) exit 0 ;;
  *"-X "*) echo "不該有寫入：$*" >> "$FAKE_WORK/WRITE"; exit 1 ;;
  *) cat "$FAKE_PROTECTION" ;;
esac
STUB
chmod +x "$bin/gh"
export FAKE_WORK="$work"
repo="$work/repo"; mkdir -p "$repo"; git -C "$repo" init -q

mkjson() {   # mkjson <out> <require_pr true|false> <context@app…>  （app: 數字或 any）
  local out=$1 pr=$2; shift 2
  local checks="" c ctx app
  for c in "$@"; do ctx=${c%@*}; app=${c#*@}; [ "$app" = any ] && app=null
    checks="${checks:+${checks},}{\"context\":\"${ctx}\",\"app_id\":${app}}"; done
  local prblock=null; [ "$pr" = true ] && prblock='{"required_approving_review_count":0}'
  cat > "$out" <<JSON
{"required_status_checks":{"strict":false,"checks":[${checks}]},"enforce_admins":{"enabled":true},
 "required_pull_request_reviews":${prblock},"restrictions":null,"required_linear_history":{"enabled":false},
 "allow_force_pushes":{"enabled":false},"allow_deletions":{"enabled":false}}
JSON
}
dry() {   # dry <branch> <protection.json> → 輸出
  ( cd "$repo" && PATH="$bin:$PATH" FAKE_PROTECTION="$2" bash "$script" "$1" --dry-run --out "$work/out-$1" 2>&1 )
}
has() { grep -qF -- "$2" <<<"$1"; }

ALL11=(ci@15368 ci-ipad@15368 ci-ui-1@15368 ci-ui-2@15368 ci-ui-3@15368 ci-ui-4@15368 db@15368 lint@15368 rules@15368 android-lint@15368 android-unit@15368)
OLD8=(ci@15368 ci-ipad@15368 ci-ui-1@15368 ci-ui-2@15368 ci-ui-3@15368 db@15368 lint@15368 rules@15368 merge-review@any)
UI3=(ci@15368 ci-ipad@15368 ci-ui-1@15368 ci-ui-2@15368 ci-ui-3@15368 db@15368 lint@15368 rules@15368 android-lint@15368 android-unit@15368 merge-review@any)   # LS-691 套用前的現況

# ---- test／main（PUT 整份）----
mkjson "$work/tm-old.json" false "${OLD8[@]}"
out=$(dry main "$work/tm-old.json")
if has "$out" '"context": "android-lint"' && has "$out" '"context": "android-unit"'; then ok '① main request 含 android-lint／android-unit'; else bad '① main request 應含 android-lint／android-unit'; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi
if has "$out" '現況已等於目標'; then bad '① 只有舊八個 check 時不該判「現況已等於目標」'; else ok '① 舊八個 check 的現況 → 判定需要套用（verify 認得新清單）'; fi
mkjson "$work/tm-new.json" false "${ALL11[@]}"
out=$(dry test "$work/tm-new.json")
if has "$out" '現況已等於目標'; then ok '② 十一個 check 的現況 → 冪等（已等於目標）'; else bad '② 完整清單應判已等於目標'; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi

mkjson "$work/tm-ui3.json" false "${UI3[@]}"
out=$(dry main "$work/tm-ui3.json")
if ! has "$out" '"context": "merge-review"' && has "$out" '"context": "ci-ui-4"' && ! has "$out" '現況已等於目標'; then ok '② 只有三片的現況 → request 含 ci-ui-4、不含 merge-review、判定需要套用（LS-691）'; else bad '② 三片現況應判需要套用並補 ci-ui-4'; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi

# ---- release-gate 只在 main（LS-705）----
out=$(dry main "$work/tm-new.json")
if has "$out" '"context": "release-gate"' && ! has "$out" '現況已等於目標'; then ok '② main 缺 release-gate → request 補上、判定需要套用'; else bad '② main 應補 release-gate'; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi
mkjson "$work/main-new.json" false "${ALL11[@]}" release-gate@15368
if has "$(dry main "$work/main-new.json")" '現況已等於目標'; then ok '② main 十一個＋release-gate → 已等於目標'; else bad '② main 完整清單應判已等於目標'; fi
mkjson "$work/main-any.json" false "${ALL11[@]}" release-gate@any
if has "$(dry main "$work/main-any.json")" '現況已等於目標'; then bad '② release-gate 沒限 GitHub Actions 不該算數'; else ok '② release-gate 沒限 GitHub Actions → 判定需要套用'; fi
if has "$(dry test "$work/tm-new.json")" 'release-gate'; then bad '② test 不該要求 release-gate'; else ok '② test 不要求 release-gate'; fi

# ---- development（PATCH required_status_checks）----
mkjson "$work/dev-old.json" true ci@15368 lint@any rules@any db@15368 ci-ui-1@15368 ci-ui-2@15368 ci-ui-3@15368 merge-review@any
out=$(dry development "$work/dev-old.json")
req="$work/out-development/protection-development-request.json"
got=$(jq -r '[.checks[].context] | sort | join(",")' "$req" 2>/dev/null)
want="android-lint,android-unit,ci,ci-ui-1,ci-ui-2,ci-ui-3,ci-ui-4,db,lint,rules"
if [ "$got" = "$want" ]; then ok '③ development request：既有 check 保留、三片補成四片＋加 android-lint／android-unit、移除 merge-review（LS-702）'; else bad "③ development request contexts 不符：得「${got}」"; fi
if [ "$(jq -r '.checks[] | select(.context=="lint") | .app_id' "$req")" = "-1" ]; then ok '③ development 其餘 check 的 app_id 照現況（lint 的 null→-1，不順手收緊）'; else bad '③ lint 的 app_id 應維持 any(-1)'; fi
if [ "$(jq -r '.checks[] | select(.context=="android-lint") | .app_id' "$req")" = "15368" ]; then ok '③ android-lint@15368'; else bad '③ android-lint 應為 15368'; fi
mkjson "$work/dev-new.json" true ci@15368 lint@any rules@any db@15368 ci-ui-1@15368 ci-ui-2@15368 ci-ui-3@15368 ci-ui-4@15368 android-lint@15368 android-unit@15368
out=$(dry development "$work/dev-new.json")
req="$work/out-development/protection-development-request.json"
cnt=$(jq -r '[.checks[] | select(.context=="android-lint")] | length' "$req")
if [ "$cnt" = 1 ] && has "$out" '現況已等於目標'; then ok '④ development 已含 android check 時重跑冪等（不重複、判已等於目標）'; else bad "④ 冪等失敗（android-lint 出現 ${cnt} 次）"; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi

# ---- 與 promote.sh 同步 ----
promote_set=$(sed -n 's/^REQUIRED_CHECKS="\(.*\)"/\1/p' "$root/scripts/ops/promote.sh" | tr ' ' '\n' | sort)
apply_set=$(sed -n '/^CHECKS_JSON=/,/^  }'"'"'/p' "$script" | grep -oE '"context": "[^"]+"' | sed 's/.*: "//;s/"//' | sort)
if [ -n "$promote_set" ] && [ "$promote_set" = "$apply_set" ]; then ok '⑤ promote.sh REQUIRED_CHECKS 與 protection-apply.sh CHECKS_JSON 同步'; else bad '⑤ 兩處 required 清單不同步'; diff <(echo "$promote_set") <(echo "$apply_set") >&2; fi
# ---- required 清單 ↔ ci.yml（LS-478 範圍 6）：每個 required check 在 ci.yml 都有對應 job；android-lint／android-unit 沒有 job 層 if ----
ci_yml="$root/.github/workflows/ci.yml"
job_block() { awk -v j="$1" '$0 ~ "^  "j":$" {f=1; next} f && /^  [A-Za-z0-9_-]+:/ {exit} f {print}' "$ci_yml"; }
missing=""
for c in $promote_set; do
  key=$c; case "$c" in ci-ui-[0-9]*) key=ci-ui ;; esac
  grep -qE "^  ${key}:" "$ci_yml" || missing="$missing $c"
done
if [ -z "$missing" ]; then ok '⑦ promote.sh REQUIRED_CHECKS 每一個在 ci.yml 都有對應 job（ci-ui-N 對 ci-ui matrix）'; else bad "⑦ ci.yml 缺 job：${missing}"; fi
for j in android-lint android-unit; do
  blk=$(job_block "$j")
  if [ -z "$blk" ]; then bad "⑦ 找不到 ${j} job 區塊"
  elif grep -qE '^    if:' <<<"$blk"; then bad "⑦ ${j} 不得有 job 層 if（required check 被 skipped 會讓 promote.sh 拒收；早退要放 step 層）"
  else ok "⑦ ${j} 無 job 層 if（永遠建立 check-run）"; fi
done
gate_yml="$root/.github/workflows/release-gate.yml"
if grep -qE '^          bash scripts/ops/release-verdicts\.sh --main "\$SHA" && exit 0$' "$gate_yml"; then ok '⑦ release-gate.yml 用 --main 核對（審查＋QA，範圍由 commit 決定）'; else bad '⑦ release-gate.yml 沒有用 release-verdicts.sh --main 核對'; fi
if grep -qE '^  release-gate:$' "$gate_yml" && ! grep -qE '^    if:' "$gate_yml"; then ok '⑦ release-gate.yml 有同名 job、沒有 job 層 if（跳過會被 GitHub 當成通過）'; else bad '⑦ release-gate.yml 缺 release-gate job，或有 job 層 if'; fi
# ---- ⑨ ci-ui 分片數四處一致（LS-691）----
# 少列一片＝那片紅照樣併入／晉升；多列一片＝等一個不存在的 check，永遠卡住。另驗每片都有名額槽：漏寫 include 的片會落到
# 自己的「macos-slot-」組、不受 3 個名額限制（ci-path-scope.test.sh 只看 job 有沒有掛組，看不到這個）。
shard_names() { tr -s ' ,' '\n' <<<"$1" | grep -E '^[0-9]+$' | sort -n | sed 's/^/ci-ui-/'; }
shard_sync() {   # shard_sync <ci.yml> <promote.sh>：一致回 0，否則印哪裡不同
  local want got
  want=$(shard_names "$(sed -n 's/^        shard: \[\(.*\)\]$/\1/p' "$1")")
  [ -n "$want" ] || { echo "抽不到 matrix.shard"; return 1; }
  got=$(sed -n 's/^REQUIRED_CHECKS="\(.*\)"/\1/p' "$2" | tr ' ' '\n' | grep '^ci-ui-' | sort)
  [ "$got" = "$want" ] || { echo "promote.sh REQUIRED_CHECKS：${got//$'\n'/ }"; return 1; }
  got=$(sed -n "s/^DEV_ADD='\(.*\)'/\1/p" "$script" | jq -r '.[].context' | grep '^ci-ui-' | sort)
  [ "$got" = "$want" ] || { echo "protection-apply.sh DEV_ADD：${got//$'\n'/ }"; return 1; }
  got=$(grep '^ci-ui-' <<<"$apply_set" | sort)
  [ "$got" = "$want" ] || { echo "protection-apply.sh CHECKS_JSON：${got//$'\n'/ }"; return 1; }
  got=$(sed -n 's/^          - {shard: \([0-9]*\), slot: [1-3]}$/ci-ui-\1/p' "$1" | sort)
  [ "$got" = "$want" ] || { echo "ci.yml 名額槽 include：${got//$'\n'/ }"; return 1; }
}
if out=$(shard_sync "$ci_yml" "$root/scripts/ops/promote.sh"); then ok '⑨ ci-ui 分片：matrix.shard＝promote.sh＝CHECKS_JSON＝DEV_ADD，且每片都有名額槽'; else bad "⑨ ci-ui 分片不一致：${out}"; fi
mut_sync() {   # mut_sync <名稱> <期望點名> <ci.yml> <promote.sh>
  local out
  if out=$(shard_sync "$3" "$4"); then bad "⑨ mutant ${1}：應該不一致卻通過"
  elif has "$out" "$2"; then ok "⑨ mutant ${1} → 點名「${2}」"; else bad "⑨ mutant ${1}：點名錯（${out}）"; fi
}
sed 's/^        shard: \[.*\]$/        shard: [1, 2, 3, 4, 5]/' "$ci_yml" > "$work/ci-5.yml"
mut_sync 'ci.yml 加片沒同步' 'promote.sh REQUIRED_CHECKS' "$work/ci-5.yml" "$root/scripts/ops/promote.sh"
sed 's/^\(REQUIRED_CHECKS=".*\) ci-ui-4/\1/' "$root/scripts/ops/promote.sh" > "$work/promote-3.sh"
mut_sync 'promote.sh 少一片' 'promote.sh REQUIRED_CHECKS' "$ci_yml" "$work/promote-3.sh"
grep -v '^          - {shard: 4, slot:' "$ci_yml" > "$work/ci-noslot.yml"
mut_sync '第四片沒有名額槽' '名額槽' "$work/ci-noslot.yml" "$root/scripts/ops/promote.sh"
[ ! -e "$work/WRITE" ] && ok '⑥ 全程 --dry-run：沒有任何寫入呼叫' || bad '⑥ 出現寫入呼叫'


# ---- ⑧ LS-682 bootstrap：GET 404「Branch not protected」→ 整份 PUT＋回讀驗證。假 gh 以 state 檔記住 PUT 的內容 ----
bin2="$work/bin2"; mkdir -p "$bin2"
cat > "$bin2/gh" <<'STUB'
#!/bin/bash
# state 檔不存在＝分支沒有保護；PUT 把 request 轉成 GET 的形狀存起來；DROP_PR=1 模擬 GitHub 沒把 require PR 套上
st="$FAKE_WORK/state.json"
case "$*" in
  *collaborators*) exit 0 ;;
  *"-X PUT"*)
    echo "$*" >> "$FAKE_WORK/PUTS"
    jq '{required_status_checks, restrictions, required_pull_request_reviews: (if env.DROP_PR == "1" then null else .required_pull_request_reviews end)}
        + ({enforce_admins, required_linear_history, allow_force_pushes, allow_deletions} | map_values({enabled: .}))' "${!#}" > "$st" ;;
  *"-X "*) echo "不該有 PUT 以外的寫入：$*" >> "$FAKE_WORK/WRITE2"; exit 1 ;;
  *) if [ -f "$st" ]; then cat "$st"
     else printf '{"message":"%s","status":"%s"}' "${ERR_MSG:-Branch not protected}" "${ERR_STATUS:-404}"; echo "gh: HTTP ${ERR_STATUS:-404}" >&2; exit 1; fi ;;
esac
STUB
chmod +x "$bin2/gh"
boot() {   # boot <腳本> <branch> [--dry-run] → 輸出；清 state
  local s=$1; shift
  rm -f "$work/state.json" "$work/PUTS"
  ( cd "$repo" && PATH="$bin2:$PATH" bash "$s" "$@" --out "$work/boot-$1" 2>&1 )
}
for b in development test main; do
  out=$(boot "$script" "$b"); rc=$?
  if [ "$rc" -eq 0 ] && has "$out" '已套用並回讀一致' && [ "$(wc -l < "$work/PUTS" | tr -d ' ')" = 1 ]; then ok "⑧ ${b} 沒有保護 → PUT 一次、回讀一致、exit 0"
  else bad "⑧ ${b} bootstrap 失敗（exit ${rc}）"; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi
  want_pr=null; [ "$b" = development ] && want_pr=0
  got_pr=$(jq -r '.required_pull_request_reviews.required_approving_review_count' "$work/state.json")
  got_n=$(jq -r '[.required_status_checks.checks[].context] | length' "$work/state.json")
  want_n=11; [ "$b" = main ] && want_n=12
  if [ "$got_pr" = "$want_pr" ] && [ "$got_n" = "$want_n" ]; then ok "⑧ ${b} require PR 核准數＝${want_pr}、${want_n} 個 context"; else bad "⑧ ${b} 內容不符（核准數 ${got_pr}、context ${got_n}）"; fi
done
# bootstrap 之後再跑一次 development：走平常的 PATCH 路徑、判定已等於目標（兩條路徑的目標狀態一致）
boot "$script" development >/dev/null
out=$( cd "$repo" && PATH="$bin2:$PATH" bash "$script" development --dry-run --out "$work/boot-again" 2>&1 )
if has "$out" '現況已等於目標' && has "$out" 'request: PATCH'; then ok '⑧ bootstrap 後重跑 development → 走 PATCH、已等於目標'; else bad '⑧ bootstrap 後重跑應冪等'; printf '%s\n' "$out" | sed 's/^/    /' >&2; fi
out=$(boot "$script" development --dry-run); rc=$?
if [ "$rc" -eq 0 ] && [ ! -e "$work/PUTS" ] && has "$out" 'bootstrap'; then ok '⑧ --dry-run 只印 request、不 PUT'; else bad "⑧ --dry-run 不該寫入（exit ${rc}）"; fi
for e in '404|Branch not found' '404|Not Found' '403|Resource not accessible' '502|Branch not protected'; do
  rc=0; ERR_STATUS=${e%%|*} ERR_MSG=${e#*|} boot "$script" development >/dev/null || rc=$?
  if [ "$rc" -eq 2 ] && [ ! -e "$work/PUTS" ]; then ok "⑧ GET 失敗「${e}」→ exit 2、不 PUT"; else bad "⑧ 「${e}」不該 bootstrap（exit ${rc}）"; fi
done
rc=0; DROP_PR=1 boot "$script" development >/dev/null || rc=$?
if [ "$rc" -eq 1 ]; then ok '⑧ PUT 後 require PR 沒套上 → 回讀驗證 exit 1'; else bad "⑧ 回讀不符應 exit 1（實得 ${rc}）"; fi
# mutation：腳本放在 repo 外也能跑（只靠 cwd 的 repo）
sed 's/ and \.message == "Branch not protected"//' "$script" > "$work/mut1.sh"
rc=0; ERR_MSG='Branch not found' boot "$work/mut1.sh" development >/dev/null || rc=$?
if ! cmp -s "$script" "$work/mut1.sh" && [ -e "$work/PUTS" ]; then ok '⑧ M1 拿掉訊息比對 → 分支不存在也去 PUT（負樣本確由該比對擋下）'; else bad '⑧ M1 mutant 應 PUT'; fi
sed "s/^  if \[ \"\$branch\" = development \]; then pr_ok=.*/  :/" "$script" > "$work/mut2.sh"
rc=0; boot "$work/mut2.sh" development >/dev/null || rc=$?
if ! cmp -s "$script" "$work/mut2.sh" && [ "$rc" -eq 1 ]; then ok '⑧ M2 驗證不分 development → 回讀不符（驗證確實看 require PR）'; else bad "⑧ M2 mutant 應 exit 1（實得 ${rc}）"; fi
[ ! -e "$work/WRITE2" ] && ok '⑧ bootstrap 全程沒有 PUT 以外的寫入' || bad '⑧ 出現 PUT 以外的寫入'

[ "$fail" -eq 0 ] || { echo "✗ protection-apply.test.sh：有失敗" >&2; exit 1; }
echo "✓ protection-apply.test.sh：${n} 項通過"
