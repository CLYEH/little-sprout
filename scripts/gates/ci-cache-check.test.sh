#!/bin/bash
# ci-cache-check.sh 的自測（LS-350）。CI rules job 每個 PR／push 都跑。
#
# 票文三例：① tree 相同→命中（空 commit／FF 同 SHA，印「沿用 run <id>（tree <sha>）」）；② tree 不同→未命中；
# ③ harness＋Swift 混改→不略過。另補：harness-only→略過、harness-only 但動到 ci.yml→不略過、dispatch 在保護分支
# →強制全跑（即使快取有）、dispatch 在工作分支→blocked、gh 失敗→照跑、過期 artifact 不算、PR 且 UI 觸發判定略過
# →record=false、參數錯 exit 2。
# mutation：key 改成 commit sha（HEAD）→ ① 必翻成未命中。路徑規則自己的 mutation 在 ci-path-scope.test.sh（LS-683）。
set -uo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=lib/selftest-helpers.sh
source "${root}/scripts/gates/lib/selftest-helpers.sh"
checker="${root}/scripts/gates/ci-cache-check.sh"
fail=0
ok() { echo "✓ $1"; }
fail() { echo "✗ $1" >&2; fail=1; }

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1

# 假 gh：`gh api repos/x/y/actions/artifacts?name=<n>&...` → 印 $CI_CACHE_FAKE_STORE/<n>.json（沒有就空列表）；
# CI_CACHE_FAKE_FAIL=1 → exit 1。其餘引數一律 exit 1（呼叫形狀變了要讓測試紅）。
mkdir -p "${work}/bin" "${work}/store"
cat > "${work}/bin/gh" <<'EOF'
#!/bin/bash
[ "${CI_CACHE_FAKE_FAIL:-0}" = 1 ] && exit 1
[ "$1" = api ] || exit 1
case "$2" in
  repos/x/y/actions/artifacts\?name=*) ;;
  *) exit 1 ;;
esac
name=${2#*name=}; name=${name%%&*}
if [ -f "${CI_CACHE_FAKE_STORE}/${name}.json" ]; then cat "${CI_CACHE_FAKE_STORE}/${name}.json"
else echo '{"total_count":0,"artifacts":[]}'; fi
EOF
chmod +x "${work}/bin/gh"
export PATH="${work}/bin:$PATH" CI_CACHE_FAKE_STORE="${work}/store"

record() {   # record <tree> <run id> [expired]
  printf '{"total_count":1,"artifacts":[{"id":9,"name":"ci-tree-%s","expired":%s,"created_at":"2026-09-23T00:00:00Z","workflow_run":{"id":%s}}]}\n' \
    "$1" "${3:-false}" "$2" > "${CI_CACHE_FAKE_STORE}/ci-tree-$1.json"
}

repo="${work}/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@t; git -C "$repo" config user.name t
mkdir -p "$repo/LittleSprout" "$repo/scripts/ops" "$repo/docs" "$repo/.github/workflows"
echo a > "$repo/LittleSprout/A.swift"; echo s > "$repo/scripts/ops/x.sh"; echo d > "$repo/docs/d.md"
echo w > "$repo/.github/workflows/ci.yml"
git -C "$repo" add -A; git -C "$repo" commit -qm base
base_sha=$(git -C "$repo" rev-parse HEAD)

run() {   # run <checker> <args…>：在 $repo 內跑，輸出 stdout＋output 檔內容，rc 放 $rc
  local c=$1; shift
  : > "${work}/out"
  out=$(cd "$repo" && bash "$c" --repo x/y --output "${work}/out" "$@" 2>&1); rc=$?
  outs=$(cat "${work}/out")
}

# ① tree 相同 → 命中（空 commit：新 SHA、同 tree——FF 晉升／空 merge commit 的形狀）
tree0=$(git -C "$repo" rev-parse 'HEAD^{tree}')
record "$tree0" 111
git -C "$repo" commit -q --allow-empty -m empty
run "$checker" --event push --ref refs/heads/test
expect_exit 0 "$rc" "① tree 相同：exit 0" || fail=1
expect_has "$out" "沿用 run 111（tree ${tree0}）" "① tree 相同：印沿用來源 run 與 tree" || fail=1
expect_has "$outs" "mode=hit" "① tree 相同：mode=hit" || fail=1
expect_has "$outs" "skip_macos=true" "① tree 相同：skip_macos=true" || fail=1
expect_has "$outs" "skip_db=true" "① tree 相同：skip_db=true" || fail=1
expect_has "$outs" "record=false" "① tree 相同：命中不重複登記" || fail=1

# 過期 artifact 不算
record "$tree0" 111 true
run "$checker" --event push --ref refs/heads/test
expect_has "$outs" "mode=full" "①b 過期 artifact 不算命中" || fail=1
record "$tree0" 111

# ② tree 不同 → 未命中、record=true（push）
echo b > "$repo/LittleSprout/A.swift"; git -C "$repo" commit -qam change
run "$checker" --event push --ref refs/heads/development
expect_has "$outs" "mode=full" "② tree 不同：mode=full" || fail=1
expect_has "$outs" "skip_macos=false" "② tree 不同：skip_macos=false" || fail=1
expect_has "$outs" "record=true" "② tree 不同：push 全跑可登記" || fail=1
expect_not_has "$out" "沿用 run" "② tree 不同：不印沿用" || fail=1
git -C "$repo" reset -q --hard "$base_sha"

# gh 失敗 → 照跑（fail-safe）
CI_CACHE_FAKE_FAIL=1 run "$checker" --event push --ref refs/heads/test
expect_has "$outs" "mode=full" "gh 失敗：當未命中照跑" || fail=1
expect_has "$out" "查 ci-tree-" "gh 失敗：印 warning" || fail=1

# workflow_dispatch：保護分支強制全跑（快取存在也不查）；工作分支 blocked
run "$checker" --event workflow_dispatch --ref refs/heads/main
expect_has "$outs" "mode=full" "dispatch main：強制全跑（不吃快取）" || fail=1
expect_has "$outs" "record=true" "dispatch main：可登記" || fail=1
run "$checker" --event workflow_dispatch --ref refs/heads/feature/LS-1-x
expect_has "$outs" "mode=blocked" "dispatch 工作分支：blocked" || fail=1
expect_has "$outs" "skip_macos=true" "dispatch 工作分支：不上 macOS" || fail=1

# PR 情境：在 feature 分支上改檔，base＝main
pr_case() {   # pr_case <名稱> <檔…>：從 base 切分支、改列出的檔、commit
  git -C "$repo" checkout -q -B "pr-$1" "$base_sha"
  local f; shift
  for f in "$@"; do mkdir -p "$repo/$(dirname "$f")"; echo "$RANDOM$f" >> "$repo/$f"; done
  git -C "$repo" add -A; git -C "$repo" commit -qm "$1"
}

# ③ 混改 → 不略過
pr_case mixed scripts/ops/x.sh LittleSprout/A.swift
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "③ 混改：mode=full（不略過）" || fail=1
expect_has "$outs" "skip_macos=false" "③ 混改：skip_macos=false" || fail=1
expect_has "$out" "相關路徑 LittleSprout/A.swift" "③ 混改：點名相關檔" || fail=1
expect_has "$outs" "record=true" "③ 混改含 Swift：UI 觸發判定要跑→完整集合可登記" || fail=1
expect_has "$outs" "skip_ui=false" "③ 混改含 Swift：ci-ui／ci-ipad 要跑" || fail=1

# ③b 混改（非 Swift 的 iOS 檔：project.yml）→ 不略過
pr_case mixed2 scripts/ops/x.sh project.yml
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "③b 混改（project.yml）：mode=full（不略過）" || fail=1
expect_has "$out" "相關路徑 project.yml" "③b 混改：點名相關檔" || fail=1

# harness-only → 略過 macOS，db 照跑
pr_case harness scripts/ops/x.sh docs/d.md CLAUDE.md .claude/agents/a.md
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=path-skip" "harness-only：mode=path-skip" || fail=1
expect_has "$outs" "skip_macos=true" "harness-only：skip_macos=true" || fail=1
expect_has "$outs" "skip_ui=true" "harness-only：skip_ui 跟著 true" || fail=1
expect_has "$outs" "skip_db=false" "harness-only：db 照跑" || fail=1
expect_has "$outs" "record=false" "harness-only：不登記" || fail=1

# harness-only 但動到 ci.yml（macOS job 機制檔）→ 不略過；UI 判定略過→record=false
pr_case mech scripts/ops/x.sh .github/workflows/ci.yml
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "機制檔：不略過" || fail=1
expect_has "$out" "相關路徑 .github/workflows/ci.yml" "機制檔：點名" || fail=1
expect_has "$outs" "record=false" "機制檔：PR 無 UI 變更→非完整集合不登記" || fail=1

# LS-385：只動分片腳本（ci-ui job 在 macOS 上執行它）→ 不略過，否則分片機制改壞的 PR 走 harness-skip、ci-ui 不跑就綠
pr_case shards scripts/gates/ui-test-shards.sh
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "機制檔（ui-test-shards.sh）：不略過" || fail=1
expect_has "$out" "相關路徑 scripts/gates/ui-test-shards.sh" "機制檔（ui-test-shards.sh）：點名" || fail=1

# R1 M1：harness 目錄下但 macOS job 會讀到的檔 → 不略過
pr_case legal docs/legal/terms-of-service.md
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "不可略過：docs/legal/ 改動不略過（app bundle＋LegalMarkdownDocumentTests）" || fail=1
expect_has "$out" "相關路徑 docs/legal/terms-of-service.md" "不可略過：點名 docs/legal 檔" || fail=1
pr_case swift scripts/ops/review-demo-genvideo.swift docs/d.md
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "不可略過：scripts/ 下的 .swift 不略過（swiftlint --strict 範圍）" || fail=1
expect_has "$out" "相關路徑 scripts/ops/review-demo-genvideo.swift" "不可略過：點名 .swift 檔" || fail=1

# LS-477：android/** 與三個釘住檔視同 harness（macOS job 不讀）→ Android-only PR 略過 macOS；混 iOS 路徑則不略過
pr_case android android/app/src/main/kotlin/A.kt android/gradle/libs.versions.toml .android-api .jdk-version .gradle-version
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=path-skip" "Android-only（android/** ＋三個釘住檔）：mode=path-skip" || fail=1
expect_has "$outs" "skip_macos=true" "Android-only：skip_macos=true" || fail=1
expect_has "$outs" "skip_db=false" "Android-only：db 照跑" || fail=1
pr_case android-mixed android/app/src/main/kotlin/A.kt LittleSprout/Views/B.swift
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "Android＋iOS 混改：不略過" || fail=1
pr_case android-mixed2 android/app/src/main/kotlin/A.kt project.yml
run "$checker" --event pull_request --base main
expect_has "$out" "相關路徑 project.yml" "Android＋project.yml 混改：點名相關檔" || fail=1
pr_case android-lookalike androidx/foo.txt
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "鄰近路徑 androidx/ 不算 android/（前綴比對含斜線）" || fail=1

# LS-683：設計稿-only（#677 的形狀）→ 略過；路徑判定腳本壞掉／拿不到 diff → 照全跑
pr_case design design/evidence/LS-1-r1-overflow.json docs/design-proposals/x.pen
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=path-skip" "設計稿-only：mode=path-skip" || fail=1
run "$checker" --event pull_request --base no-such-ref
expect_exit 0 "$rc" "拿不到 diff：exit 0" || fail=1
expect_has "$outs" "skip_macos=false" "拿不到 diff：照全跑" || fail=1
expect_has "$outs" "record=false" "拿不到 diff：不登記" || fail=1
# push 不套路徑過濾：同一個設計稿-only tree 以 push 事件判定仍全跑
run "$checker" --event push --ref refs/heads/development
expect_has "$outs" "skip_macos=false" "push：設計稿-only 也全跑" || fail=1

# 非 harness、非 UI（supabase/）→ 全跑但不登記
pr_case db supabase/migrations/1.sql
run "$checker" --event pull_request --base main
expect_has "$outs" "mode=full" "supabase-only：全跑" || fail=1
expect_has "$outs" "record=false" "supabase-only：UI 判定略過→不登記" || fail=1
expect_has "$outs" "skip_macos=false" "supabase-only：ci／archive 仍在 macOS 跑" || fail=1
expect_has "$outs" "skip_ui=true" "supabase-only：ci-ui／ci-ipad 不借 macOS（LS-683）" || fail=1
# skip_ui 不得比 ci.yml 內 ci-ui／ci-ipad 自己的判定更寬：那兩條 regex 認得的每一個檔，這裡都必須 skip_ui=false
hits=$(grep -oE "_job_diff\" \| grep -E -m1 '[^']+'" "${root}/.github/workflows/ci.yml" | sed "s/.*-m1 '//; s/'$//")
[ "$(grep -c . <<<"$hits")" -eq 2 ] || fail "ci.yml 內 ci-ui／ci-ipad 的機制檔判定應有 2 條（形狀變了，對帳失效）"
mechs=$(cd "$root" && git ls-files | grep -E "$(paste -sd'|' - <<<"$hits")")
[ "$(grep -c . <<<"$mechs")" -ge 7 ] || fail "機制檔對帳只撈到：${mechs}"
i=0
while IFS= read -r f; do
  i=$((i + 1)); pr_case "uimech$i" "$f"
  run "$checker" --event pull_request --base main
  expect_has "$outs" "skip_ui=false" "ci-ui／ci-ipad 機制檔 ${f}：skip_ui=false" || fail=1
done <<<"$mechs"
run "$checker" --event push --ref refs/heads/development
expect_has "$outs" "skip_ui=false" "push：ci-ui／ci-ipad 照跑" || fail=1

# LS-683 R1 m2：hit 會略過 archive，所以登記快取必須以 archive 成功為條件（needs 與 if 都要有）
rec=$(awk '/^  ci-tree-record:/{p=1} p' "${root}/.github/workflows/ci.yml")
for j in db lint ci ci-ui ci-ipad archive; do
  expect_has "$rec" "needs.${j}.result == 'success'" "ci-tree-record 條件含 ${j}" || fail=1
  if grep -E '^    needs:' <<<"$rec" | tr -d '[],' | tr ' ' '\n' | grep -xF "$j" >/dev/null; then ok "ci-tree-record needs 含 ${j}"; else fail "ci-tree-record needs 缺 ${j}"; fi
done

# 參數錯
run "$checker" --event bogus
expect_exit 2 "$rc" "參數錯：--event 非法 exit 2" || fail=1
run "$checker" --event pull_request
expect_exit 2 "$rc" "參數錯：PR 缺 --base exit 2" || fail=1

# ---- mutation ----
# mutant 放 $work/gates/，旁邊擺一份 ui-test-trigger.sh 與 ci-path-scope.sh（checker 以自身目錄找它們），不在 repo 內留檔
mkdir -p "${work}/gates"; cp "${root}/scripts/gates/ui-test-trigger.sh" "${root}/scripts/gates/ci-path-scope.sh" "${work}/gates/"
mut="${work}/gates/ci-cache-check.sh"
# M1：key 改成 commit sha → ① 空 commit 必翻成未命中
sed '/# CI-CACHE-KEY$/s/HEAD\^{tree}/HEAD/' "$checker" > "$mut"
if ! grep -q "rev-parse 'HEAD' " "$mut"; then fail "M1 mutant 沒建成（CI-CACHE-KEY 行形狀變了）"; fi
git -C "$repo" checkout -q main; git -C "$repo" reset -q --hard "$base_sha"
git -C "$repo" commit -q --allow-empty -m empty2
run "$mut" --event push --ref refs/heads/test
expect_not_has "$outs" "mode=hit" "M1 key 改 commit sha：① 翻成未命中（證明 ① 釘住 tree key）" || fail=1
if [ "$fail" -ne 0 ]; then
  echo "✗ ci-cache-check.test.sh：有失敗" >&2
  exit 1
fi
echo "✓ ci-cache-check.test.sh 全數通過"
