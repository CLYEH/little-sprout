#!/bin/bash
# ci-path-scope.sh 的自測（LS-683）。CI rules job 每個 PR／push 都跑。
#
# 三段：① 票文情境（純 iOS／純 Android／純設計稿／純 harness／混合／空 diff／拿不到 diff／未知路徑）；
# ② 反查：從真的 ci.yml 各平台 job 的 step 撈出執行到的 scripts/**（含再往下一層呼叫）、從 project.yml 撈出 `path:`，
#   每一個都必須判成「要跑」——日後 job 多呼叫一支腳本、app 多打包一個目錄而忘了更新清單，這裡就紅；
# ③ mutation：拿掉各規則，對應樣本必翻轉。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=lib/selftest-helpers.sh
source "${root}/scripts/gates/lib/selftest-helpers.sh"
checker="${root}/scripts/gates/ci-path-scope.sh"
ci="${root}/.github/workflows/ci.yml"
fail=0
ok() { echo "✓ $1"; }
fail() { echo "✗ $1" >&2; fail=1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

scope() {   # scope <checker> <platform> <檔…> → $rc、$out
  local c=$1 p=$2; shift 2
  rc=0; out=$(printf '%s\n' "$@" | bash "$c" --platform "$p" --files - 2>&1) || rc=$?
}
both() {   # both <名稱> <ios 期望 exit> <android 期望 exit> <檔…>
  local name=$1 i=$2 a=$3; shift 3
  scope "$checker" ios "$@"; expect_exit "$i" "$rc" "${name}：ios exit ${i}" || fail=1
  scope "$checker" android "$@"; expect_exit "$a" "$rc" "${name}：android exit ${a}" || fail=1
}

# ---- ① 情境（0＝要跑、3＝略過）----
both "純 iOS" 0 3 LittleSprout/Features/A.swift LittleSproutTests/T.swift project.yml
both "純 Android" 3 0 android/app/src/main/kotlin/A.kt .android-api
both "純設計稿（#677 形狀）" 3 3 design/evidence/LS-1-r1-overflow.json docs/design-proposals/x/a.pen docs/design-proposals/x/b@2x.png
both "純 harness（.claude／.codex／docs／scripts／根目錄 md）" 3 3 .claude/agents/qa.md .codex/config.toml docs/COLLABORATION.md scripts/ops/patrol.sh CLAUDE.md AGENTS.md
both "混合 iOS＋Android" 0 0 android/app/A.kt LittleSprout/A.swift
both "混合 設計稿＋iOS 釘住檔" 0 3 design/evidence/a.json .xcodegen-version
both "supabase 兩邊都跑" 0 0 docs/a.md supabase/migrations/1.sql
both "workflow 兩邊都跑" 0 0 .github/workflows/release-build-dispatch.yml
both "貼紙進 app bundle" 0 3 design/food-stickers/stickers/rice.png
both "docs/legal 進 app bundle" 0 3 docs/legal/terms-of-service.md
both "scripts/ 下的 .swift（swiftlint 範圍）" 0 3 scripts/ops/x.swift
# 清單逐項：每一類相關路徑各一個單檔樣本——這些檔都在已知清單裡，從相關清單漏掉就會變成略過（merge-review R1 m1）
for f in LittleSprout/a.json LittleSproutTests/a.json LittleSproutUITests/a.json LittleSprout.xcodeproj/project.pbxproj project.yml \
         Config/Base.xcconfig .xcode-version .ios-runtime .xcodegen-version .swiftlint.yml docs/legal/privacy-policy.md design/food-stickers/a.png \
         scripts/gates/ci-cache-check.sh scripts/gates/ci-path-scope.sh scripts/gates/tap-target-exemptions.txt; do
  scope "$checker" ios "$f"; expect_exit 0 "$rc" "ios 清單逐項：${f}" || fail=1
done
for f in android/a.txt .jdk-version .android-api .gradle-version scripts/gates/ci-path-scope.sh; do
  scope "$checker" android "$f"; expect_exit 0 "$rc" "android 清單逐項：${f}" || fail=1
done
for f in supabase/a.sql .github/workflows/a.yml; do both "兩平台清單逐項：${f}" 0 0 "$f"; done
both "未知頂層目錄保守照跑" 0 0 docs/a.md newdir/a.txt
both "前綴相近不算已知（androidx/）" 0 0 androidx/a.txt
both "空清單照跑" 0 0 ""
scope "$checker" ios docs/a.md newdir/a.txt
expect_has "$out" "未知路徑 newdir/a.txt" "未知路徑：點名" || fail=1

# --base：真的 git diff；搬出 app target 的檔（舊路徑）也算；拿不到 diff → exit 2
repo="${work}/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@t; git -C "$repo" config user.name t
mkdir -p "$repo/LittleSprout" "$repo/docs"; seq 1 50 > "$repo/LittleSprout/a.json"; echo d > "$repo/docs/d.md"
git -C "$repo" add -A; git -C "$repo" commit -qm base
base() { rc=0; out=$(cd "$repo" && bash "$checker" --platform ios --base "$1" 2>&1) || rc=$?; }
git -C "$repo" checkout -qb doc; echo e > "$repo/docs/設計.md"; git -C "$repo" add -A; git -C "$repo" commit -qm doc
base main; expect_exit 3 "$rc" "--base：docs-only（含非 ASCII 檔名）略過" || fail=1
git -C "$repo" checkout -q -b mv main; git -C "$repo" mv LittleSprout/a.json docs/a.json; git -C "$repo" commit -qm mv
base main; expect_exit 0 "$rc" "--base：從 LittleSprout/ 搬出也要跑" || fail=1
git -C "$repo" checkout -q main; base main; expect_exit 0 "$rc" "--base：空 diff 要跑" || fail=1
base no-such-ref; expect_exit 2 "$rc" "--base：拿不到 diff exit 2（呼叫端照跑）" || fail=1
rc=0; bash "$checker" --platform web --files /dev/null >/dev/null 2>&1 || rc=$?
expect_exit 2 "$rc" "未知平台 exit 2" || fail=1
rc=0; bash "$checker" --platform ios >/dev/null 2>&1 || rc=$?
expect_exit 2 "$rc" "缺 --base／--files exit 2" || fail=1

# ---- ② 反查 ----
job_scripts() {   # job_scripts <起始 job> <結束 job（不含）> → 該區段非註解行提到的 scripts/**，加上那些腳本再呼叫的同目錄 .sh
  local direct s
  direct=$(awk -v a="  $1:" -v b="  $2:" '$0==a{p=1} $0==b{p=0} p' "$ci" | grep -vE '^[[:space:]]*#' \
    | grep -oE 'scripts/[A-Za-z0-9_./-]+\.(sh|py|js)' | sort -u)
  printf '%s\n' "$direct"
  for s in $direct; do
    [ -f "${root}/${s}" ] || continue
    grep -vE '^[[:space:]]*#' "${root}/${s}" | grep -E '(bash|source|python3|node) ' | grep -oE '/[A-Za-z0-9_-]+\.(sh|py|js)"' | tr -d '/"' \
      | while IFS= read -r t; do [ -f "${root}/$(dirname "$s")/${t}" ] && echo "$(dirname "$s")/${t}"; done
  done
}
reverse() {   # reverse <平台> <起> <迄> <至少要撈到的腳本…>
  local p=$1 list s; list=$(job_scripts "$2" "$3" | sort -u); shift 3
  for s in "$@"; do expect_has "$list" "$s" "反查（${p}）：撈得到 ${s}（反查本身沒失效）" || fail=1; done
  for s in $list; do
    scope "$checker" "$p" "$s"; expect_exit 0 "$rc" "反查（${p}）：job 用到的 ${s} 判成要跑" || fail=1
  done
}
reverse ios lint android-lint scripts/ops/release-version.sh scripts/gates/stale-xcodebuild-check.sh
reverse android android-lint ci-tree-record scripts/gates/ci-path-scope.sh
paths=$(sed -nE 's/^[[:space:]]*- path: ([^[:space:]]+).*/\1/p' "${root}/project.yml" | sort -u)
expect_has "$paths" "design/food-stickers/stickers" "反查 project.yml：撈得到貼紙目錄" || fail=1
for p in $paths; do
  [ -d "${root}/${p}" ] && p="${p}/x"
  scope "$checker" ios "$p"; expect_exit 0 "$rc" "反查 project.yml：${p} 判成要跑" || fail=1
done

# ---- ③ mutation ----
mut="${work}/mut.sh"
mutant() {   # mutant <名稱> <sed 運算式>：建 mutant，沒改到即紅
  sed "$2" "$checker" > "$mut"
  if cmp -s "$checker" "$mut"; then fail "$1 mutant 沒建成（規則行形狀變了）"; fi
}
mutant M1 '/# CI-PATH-IOS$/s/|docs\/legal\///'
scope "$mut" ios docs/legal/terms-of-service.md; expect_exit 3 "$rc" "M1 拿掉 docs/legal：翻成略過" || fail=1
mutant M2 '/# CI-PATH-IOS$/s/|stale-xcodebuild-check//'
scope "$mut" ios scripts/gates/stale-xcodebuild-check.sh; expect_exit 3 "$rc" "M2 拿掉機制腳本：翻成略過" || fail=1
mutant M3 '/^unknown=/s/=.*/=/'
scope "$mut" ios newdir/a.txt; expect_exit 3 "$rc" "M3 拿掉未知路徑保守規則：翻成略過" || fail=1
mutant M4 '/# CI-PATH-EMPTY$/d'
scope "$mut" ios ""; expect_exit 3 "$rc" "M4 拿掉空清單規則：翻成略過" || fail=1
# M7：相關清單的每一個選項逐一拿掉，至少一個上面的樣本必須翻成略過——新增清單項而沒補樣本也會在這裡紅
alts() { python3 - "$checker" "$1" "$2" <<'PY'
import re, sys
src, tag, idx = open(sys.argv[1], encoding="utf-8").read(), sys.argv[2], sys.argv[3]
line = next(l for l in src.splitlines() if l.endswith("# " + tag))
body = re.search(r"='\^\((.*)\)'", line).group(1)
out, depth, cur = [], 0, ""           # 只在最外層的 | 切；內層 (a|b) 群組再各拆成單項
for ch in body:
    depth += (ch == "(") - (ch == ")")
    if ch == "|" and depth == 0: out.append(cur); cur = ""
    else: cur += ch
out.append(cur)
flat = []
for o in out:
    m = re.fullmatch(r"([^(]*)\(([^()]*)\)([^(?]*)", o)
    flat += [m[1] + x + m[3] for x in m[2].split("|")] if m else [o]
if idx == "count": print(len(flat)); sys.exit()
i = int(idx); print(src.replace(line, line.replace(body, "|".join(flat[:i] + flat[i+1:]))), end=""); print(flat[i], file=sys.stderr)
PY
}
sample_flips() {   # sample_flips <平台> <樣本…>：任一樣本在 $mut 下不再是「要跑」→ 0
  local p=$1 f; shift
  for f in "$@"; do scope "$mut" "$p" "$f"; [ "$rc" -eq 0 ] || return 0; done
  return 1
}
ios_samples=(LittleSprout/a.json LittleSproutTests/a.json LittleSproutUITests/a.json LittleSprout.xcodeproj/project.pbxproj project.yml Config/Base.xcconfig
  .xcode-version .ios-runtime .xcodegen-version .swiftlint.yml supabase/a.sql .github/workflows/a.yml docs/legal/privacy-policy.md design/food-stickers/a.png
  scripts/ops/x.swift scripts/gates/{ci-cache-check,ci-path-scope,detect-simulator,stale-xcodebuild-check,ui-test-trigger,ui-test-shards,tap-target-check,list-ipad-tests,pick-ipad-runtime}.sh
  scripts/gates/tap-target-exemptions.txt scripts/ops/release-version.sh)
android_samples=(android/a.txt .jdk-version .android-api .gradle-version supabase/a.sql .github/workflows/a.yml scripts/gates/ci-path-scope.sh)
for pair in "ios CI-PATH-IOS 20" "android CI-PATH-ANDROID 7"; do
  read -r p tag min <<<"$pair"; n=$(alts "$tag" count)
  [ "$n" -ge "$min" ] || fail "M7 ${p}：只拆出 ${n} 項（規則行形狀變了）"
  for ((k = 0; k < n; k++)); do
    item=$(alts "$tag" "$k" 2>&1 >"$mut")
    if [ "$p" = ios ]; then sample_flips ios "${ios_samples[@]}"; else sample_flips android "${android_samples[@]}"; fi \
      && ok "M7 ${p} 拿掉 ${item}：有樣本翻成略過" || fail "M7 ${p} 拿掉 ${item}：沒有樣本咬住"
  done
done
mutant M5 '/# CI-PATH-ANDROID$/s/|supabase\///'
scope "$mut" android supabase/a.sql; expect_exit 3 "$rc" "M5 android 拿掉 supabase/：翻成略過" || fail=1
mutant M6 's/ --no-renames//'
git -C "$repo" checkout -q mv
rc=0; (cd "$repo" && bash "$mut" --platform ios --base main >/dev/null 2>&1) || rc=$?
expect_exit 3 "$rc" "M6 拿掉 --no-renames：搬出 app target 翻成略過" || fail=1

# ---- PR 關閉取消：兩個 workflow 的 concurrency group 必須對得上，且不得用 github.ref ----
# 併入後 closed 事件的 github.ref 是 base 分支，用它當 group 會取消 development 自己的 push run。
cancel="${root}/.github/workflows/ci-cancel-closed-pr.yml"
cg=$(grep -E '^  group:' "$cancel")
expect_has "$cg" 'ci-pr-${{ github.event.pull_request.number }}' "closed workflow：group＝ci-pr-<編號>" || fail=1
expect_not_has "$cg" 'github.ref' "closed workflow：group 不含 github.ref" || fail=1
expect_has "$(grep -E '^  group:' "$ci")" "github.event_name == 'pull_request' && format('ci-pr-{0}', github.event.pull_request.number)" "ci.yml：PR 用同一個 group" || fail=1
expect_has "$(cat "$cancel")" "cancel-in-progress: true" "closed workflow：cancel-in-progress" || fail=1

# ---- macOS 名額（LS-683）：每個用 macos-26 的 job 都要有 macos-slot 併發組＋queue: max ----
# 漏掛一個，它就會跟其他 job 搶台數；少了 queue: max，GitHub 預設只留一個 pending、會取消別的 run 的 job。
slots() {   # slots <ci.yml>：印「<job> ok｜bad」每個 macos-26 job 一行
  awk '/^  [a-z][a-z-]*:$/ { flush(); job=$1; mac=slot=q=0 } /^    runs-on:.*macos-26/ {mac=1} /^      group:.*macos-slot-/ {slot=1} /^      queue: max$/ {q=1}
       function flush() { if (job != "" && mac) print job, (slot && q ? "ok" : "bad") } END { flush() }' "$1"
}
got=$(slots "$ci" | tr '\n' ' ')
if [ "$got" = "ci: ok ci-ui: ok ci-ipad: ok archive: ok " ]; then ok "macOS 名額：四個 macos-26 job 全在名額內"; else fail "macOS 名額對帳不符：${got}"; fi
python3 -c "import sys;s=open(sys.argv[1]).read();open(sys.argv[2],'w').write(s.replace('      queue: max\n','',1))" "$ci" "${work}/noq.yml"
expect_has "$(slots "${work}/noq.yml")" "ci: bad" "macOS 名額 mutant：拿掉 queue: max 會被抓到" || fail=1

if [ "$fail" -ne 0 ]; then
  echo "✗ ci-path-scope.test.sh：有失敗" >&2
  exit 1
fi
echo "✓ ci-path-scope.test.sh 全數通過"
