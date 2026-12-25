#!/bin/bash
# rerun-dropped.sh 的自測（LS-683）。假 gh 依 $CASE 回 job 清單／annotation，rerun 呼叫記到檔案，不打真 API。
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
# job 清單格式：id<TAB>conclusion<TAB>name；id 以 9 開頭＝帶「not acquired」annotation
if [ "$1 $2" = "run rerun" ]; then echo "$*" >> "$W/rerun.log"; exit "${RERUN_RC:-0}"; fi
[ "${API_FAIL:-0}" = 1 ] && exit 1
case "$*" in
  *annotations*) case "$*" in *check-runs/9*) echo "The job was not acquired by Runner of type hosted even after multiple attempts" ;; *) echo "The operation was canceled." ;; esac ;;
  *jobs*) cat "$W/jobs" ;;
  *run_attempt*) echo "${ATTEMPT:-1}" ;;
  *) exit 1 ;;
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
D='91\tcancelled\tci-ui-3'; S='1\tsuccess\trules'; F='2\tfailure\tci'; C='3\tcancelled\tlint'
t "① 有 job 被丟棄 → 補跑一次" 1 0 "$sut" "$S" "$D"
expect_has "$(cat "$work/rerun.log")" "run rerun 123 --repo x/y --failed" "① 只補跑失敗的 job" || fail=1
expect_has "$out" "ci-ui-3" "① 點名被丟棄的 job" || fail=1
t "② 混有真失敗 → 不補跑" 0 0 "$sut" "$D" "$F"
t "③ 一般取消（PR 關閉／新 commit）→ 不補跑" 0 0 "$sut" "$S" "$C"
t "④ 全綠 → 不補跑" 0 0 "$sut" "$S"
ATTEMPT=4 t "⑤ 到次數上限 → 不補跑" 0 0 "$sut" "$D"
ATTEMPT=3 t "⑤b 上限前一輪仍補跑" 1 0 "$sut" "$D"
API_FAIL=1 t "⑥ 查詢失敗 → exit 1、不補跑" 0 1 "$sut" "$D"
RERUN_RC=1 t "⑦ rerun 失敗 → exit 1" 1 1 "$sut" "$D"
rc=0; bash "$sut" abc >/dev/null 2>&1 || rc=$?; expect_exit 2 "$rc" "⑧ run id 非整數 exit 2" || fail=1
sed '/# RERUN-REAL-FAILURE$/d' "$sut" > "$work/m1.sh"
t "M1 拿掉真失敗判斷：② 翻成補跑" 1 0 "$work/m1.sh" "$D" "$F"
sed '/# RERUN-ANNOTATION$/s/if grep .*; then/if true; then/' "$sut" > "$work/m2.sh"
t "M2 拿掉 annotation 判斷：③ 翻成補跑" 1 0 "$work/m2.sh" "$S" "$C"
if [ "$fail" -ne 0 ]; then echo "✗ rerun-dropped.test.sh：有失敗" >&2; exit 1; fi
echo "✓ rerun-dropped.test.sh 全數通過"
