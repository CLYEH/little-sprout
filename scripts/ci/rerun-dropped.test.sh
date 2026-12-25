#!/bin/bash
# rerun-dropped.sh 的自測（LS-683）。假 gh 依環境變數回 run／job／annotation／PR／分支，rerun 呼叫記到檔案，不打真 API。
set -uo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=../gates/lib/selftest-helpers.sh
source "${root}/scripts/gates/lib/selftest-helpers.sh"
sut="${root}/scripts/ci/rerun-dropped.sh"
fail=0
ok() { echo "✓ $1"; }
fail() { echo "✗ $1" >&2; fail=1; }
work="$(mktemp -d)"; trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'FAKE'
#!/bin/bash
# job 清單格式：id<TAB>conclusion<TAB>name；annotation 依 id 首碼：9＝被丟棄、8＝逾時、7＝被新 commit 取代
if [ "$1 $2" = "run rerun" ]; then echo "$*" >> "$W/rerun.log"; exit "${RERUN_RC:-0}"; fi
case "$*" in *"${API_FAIL:-<無>}"*) exit 1 ;; esac
case "$*" in
  *check-runs/9*/annotations*) echo "The job was not acquired by Runner of type hosted even after multiple attempts" ;;
  *check-runs/8*/annotations*) echo "The job has exceeded the maximum execution time of 50m0s" ;;
  *check-runs/7*/annotations*) echo "Canceling since a higher priority waiting request for ci-pr-684 exists" ;;
  *annotations*) ;;
  *"/jobs?"*) cat "$W/jobs" ;;
  *"/pulls "*"state=open"*"head=me:feature/x"*) printf '%s' "${PR_HEAD-aaa111}" ;;
  *"/branches/feature/x "*) echo "${TIP:-aaa111}" ;;
  *"/actions/runs/123 "*)   # 用真 jq 跑腳本自己的 --jq（含時間差計算）
    jq -nc --argjson a "${ATTEMPT:-1}" --arg s "${STATUS:-completed}" --arg e "${EVENT:-pull_request}" --argjson m "${AGE_MIN:-0}" --argjson t "${TOTAL_MIN:-${AGE_MIN:-0}}" \
      '{run_attempt:$a, status:$s, event:$e, head_sha:"aaa111", head_branch:"feature/x", head_repository:{owner:{login:"me"}}, run_started_at:(now - $m*60 | floor | todateiso8601), created_at:(now - $t*60 | floor | todateiso8601)}' \
      | jq -r "${!#}" ;;
  *) echo "假 gh 不認得：$*" >&2; exit 1 ;;
esac
FAKE
chmod +x "$work/bin/gh"; export W="$work" PATH="$work/bin:$PATH" GITHUB_REPOSITORY=x/y
t() {   # t <名稱> <期望 rerun 次數> <期望 exit> <腳本> <job 列…>
  local name=$1 want=$2 wrc=$3 s=$4 n; shift 4
  printf '%b\n' "$@" > "$work/jobs"; : > "$work/rerun.log"
  rc=0; out=$(bash "$s" 123 2>&1) || rc=$?
  n=$(grep -c . "$work/rerun.log" || true)
  if [ "$n" = "$want" ] && [ "$rc" = "$wrc" ]; then ok "$name"; else fail "${name}（rerun ${n} 次、exit ${rc}）：${out}"; fi
}
D='91\tcancelled\tci-ui-3'; S='1\tsuccess\trules'; F='2\tfailure\tci'; C='71\tcancelled\tlint'; T='81\tcancelled\tci-ui-2'
t "① 只有丟棄、PR 仍是最新 → 補跑一次" 1 0 "$sut" "$S" "$D"
expect_has "$(cat "$work/rerun.log")" "run rerun 123 --repo x/y --failed" "① 只補跑失敗的 job" || fail=1
expect_has "$out" "ci-ui-3" "① 點名被丟棄的 job" || fail=1
EVENT=push t "①b push run、分支 tip 相同 → 補跑" 1 0 "$sut" "$D"
t "② 混有真失敗 → 不補跑" 0 0 "$sut" "$D" "$F"
t "③ 只有一般取消 → 不補跑" 0 0 "$sut" "$S" "$C"
t "③b 丟棄＋被新 commit 取代的取消 → 不補跑（run 51746683943 的形狀）" 0 0 "$sut" "$D" "$C"
t "③c 丟棄＋逾時（GitHub 記成 cancelled）→ 不補跑" 0 0 "$sut" "$D" "$T"
PR_HEAD=bbb222 t "③d PR head 已前進 → 不補跑" 0 0 "$sut" "$D"
EVENT=push TIP=bbb222 t "③e push 分支 tip 已前進 → 不補跑" 0 0 "$sut" "$D"
PR_HEAD='' t "③f PR 已關閉 → 不補跑" 0 0 "$sut" "$D"
expect_has "$out" "PR 已關閉" "③f 印原因" || fail=1
t "④ 全綠 → 不補跑" 0 0 "$sut" "$S"
ATTEMPT=4 AGE_MIN=3 t "⑤ 到次數上限、距上次補跑不到間隔 → 不補跑" 0 0 "$sut" "$D"
ATTEMPT=4 AGE_MIN=16 t "⑤d 到次數上限、距上次補跑夠久 → 繼續補" 1 0 "$sut" "$D"
ATTEMPT=12 AGE_MIN=16 t "⑤e 第 12 輪同樣繼續補（缺貨數小時）" 1 0 "$sut" "$D"
ATTEMPT=30 AGE_MIN=16 TOTAL_MIN=719 t "⑤i 總時限前一分鐘 → 仍補" 1 0 "$sut" "$D"
ATTEMPT=30 AGE_MIN=16 TOTAL_MIN=721 t "⑤j 首次建立滿 12 小時 → 停" 0 0 "$sut" "$D"
expect_has "$out" "需人工決定" "⑤j 印明要人工決定" || fail=1
ATTEMPT=2 AGE_MIN=16 TOTAL_MIN=721 t "⑤k 輪數還少，滿總時限一樣停" 0 0 "$sut" "$D"
ATTEMPT=9 AGE_MIN=60 t "⑤f 超過上限後三個條件照舊：混有真失敗 → 不補跑" 0 0 "$sut" "$D" "$F"
ATTEMPT=9 AGE_MIN=60 t "⑤g 超過上限後三個條件照舊：混有一般取消 → 不補跑" 0 0 "$sut" "$D" "$C"
ATTEMPT=9 AGE_MIN=60 PR_HEAD=bbb222 t "⑤h 超過上限後三個條件照舊：head 已前進 → 不補跑" 0 0 "$sut" "$D"
ATTEMPT=3 t "⑤b 上限前一輪仍補跑" 1 0 "$sut" "$D"
STATUS=in_progress t "⑤c run 已在跑（別人先補了）→ 不重複補跑" 0 0 "$sut" "$D"
for q in actions/runs/123 '/jobs?' annotations /pulls; do API_FAIL="$q" t "⑥ 查 ${q} 失敗 → exit 1、不補跑" 0 1 "$sut" "$D"; done
RERUN_RC=1 t "⑦ rerun 失敗 → exit 1" 1 1 "$sut" "$D"
rc=0; bash "$sut" abc >/dev/null 2>&1 || rc=$?; expect_exit 2 "$rc" "⑧ run id 非整數 exit 2" || fail=1

# ---- mutation：拿掉各條件，對應樣本必翻成補跑 ----
mut="$work/m.sh"
mutant() { sed "/# $1\$/d" "$sut" > "$mut"; if cmp -s "$sut" "$mut"; then fail "mutant $1 沒建成"; fi; }
sed 's/ && \[ "\$age" -lt "\$RETRY_GAP_MIN" \]; then   # RERUN-GAP/; then/' "$sut" > "$mut"
if cmp -s "$sut" "$mut"; then fail "mutant RERUN-GAP 沒建成"; fi
ATTEMPT=4 AGE_MIN=16 t "M0 拿掉間隔條件（回到只看輪數）：⑤d 翻成不補" 0 0 "$mut" "$D"
sed 's/^if .*# RERUN-TOTAL$/if false; then/' "$sut" > "$mut"
if cmp -s "$sut" "$mut"; then fail "mutant RERUN-TOTAL 沒建成"; fi
ATTEMPT=30 AGE_MIN=16 TOTAL_MIN=721 t "M0c 拿掉總時限：⑤j 翻成補跑" 1 0 "$mut" "$D"
sed 's/^if .*# RERUN-GAP$/if false; then/' "$sut" > "$mut"
ATTEMPT=4 AGE_MIN=3 t "M0b 整個上限拿掉：⑤ 翻成補跑" 1 0 "$mut" "$D"
mutant RERUN-REAL-FAILURE; t "M1 拿掉真失敗判斷：② 翻成補跑" 1 0 "$mut" "$D" "$F"
mutant RERUN-OTHER-CANCEL; t "M2 拿掉「其他取消」判斷：③b 翻成補跑" 1 0 "$mut" "$D" "$C"
t "M2 拿掉「其他取消」判斷：③c 翻成補跑" 1 0 "$mut" "$D" "$T"
mutant RERUN-STALE-HEAD; PR_HEAD=bbb222 t "M3 拿掉最新判斷：③d 翻成補跑" 1 0 "$mut" "$D"
EVENT=push TIP=bbb222 t "M3 拿掉最新判斷：③e 翻成補跑" 1 0 "$mut" "$D"
sed '/# RERUN-PR-CLOSED$/d; /# RERUN-STALE-HEAD$/s/skip "/[ -z "$heads" ] || skip "/' "$sut" > "$mut"
PR_HEAD='' t "M4 拿掉 PR 已關閉判斷：③f 翻成補跑" 1 0 "$mut" "$D"
PR_HEAD=bbb222 t "M4 對照：head 已前進仍不補跑" 0 0 "$mut" "$D"
if [ "$fail" -ne 0 ]; then echo "✗ rerun-dropped.test.sh：有失敗" >&2; exit 1; fi
echo "✓ rerun-dropped.test.sh 全數通過"
