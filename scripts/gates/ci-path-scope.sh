#!/bin/bash
# CI 路徑範圍判定（LS-683）：PR 的 diff 需不需要跑某個平台（ios／android）的 CI job。
# 呼叫端：scripts/gates/ci-cache-check.sh（ios → lint／ci／ci-ui／ci-ipad／archive 的 skip_macos）、
#         .github/workflows/ci.yml 的 android-lint／android-unit／android-connected「判定是否需要跑」step（android）。
# push／workflow_dispatch 不呼叫本腳本：保護分支一律跑全套。
#
# 規則：變更清單每一個檔都「認得」且「與該平台無關」才略過；其餘一律跑（寧可多跑）——
#   1. 與平台相關（ios_re／android_re）→ 跑；
#   2. 不在已知路徑清單（known_re）→ 跑。repo 新增頂層目錄或根目錄檔時先落在這裡，確定無關再加進 known_re；
#   3. 清單為空、拿不到 diff、參數錯 → 不略過。
#
# ios_re 的來源（改 ci.yml 的 macOS job 時一起看；自測會從 ci.yml 與 project.yml 反查、漏列即紅）：
#   - 原始碼／專案定義／釘住檔、supabase/（FoodStickerAssetsTests 讀 supabase/seed-data/food_catalog.csv）、.github/workflows/
#   - docs/legal/（進 app bundle，LegalMarkdownDocumentTests 讀）、design/food-stickers/（貼紙進 app bundle）
#   - 任何 *.swift（lint job 的 swiftlint --strict 掃全 repo）
#   - macOS job 直接或間接執行的腳本（stale-xcodebuild-check.sh 由 detect-simulator.sh 呼叫、release-version.sh 由 archive 呼叫）
#
# 用法：ci-path-scope.sh --platform <ios|android> (--base <ref> | --files <file>|-)
#   --base   對 `<ref>...HEAD` 取變更清單（--no-renames：搬移的新舊路徑都算；core.quotePath=false）
#   --files  變更清單一行一路徑（`-` 讀 stdin），供自測與對真實 PR 乾跑：gh pr diff <n> --name-only | … --files -
# exit：0＝要跑（印原因檔）；3＝略過；2＝參數錯或拿不到 diff（呼叫端照跑）。
# 自測：ci-path-scope.test.sh（CI rules job）。規約見 docs/COLLABORATION.md §7。
set -uo pipefail

platform=; mode=; arg=
while [ $# -gt 0 ]; do
  case "$1" in
    --platform|--base|--files)
      [ -n "${2:-}" ] || { echo "✗ ci-path-scope：$1 缺值" >&2; exit 2; }
      if [ "$1" = --platform ]; then platform=$2
      else
        [ -z "$mode" ] || { echo "✗ ci-path-scope：--base 與 --files 只能擇一" >&2; exit 2; }
        mode=${1#--}; arg=$2
      fi
      shift 2 ;;
    *) echo "✗ ci-path-scope：未知參數「$1」" >&2; exit 2 ;;
  esac
done

ios_re='^(LittleSprout(Tests|UITests)?/|LittleSprout\.xcodeproj/|project\.yml$|Config/|\.(xcode-version|ios-runtime|xcodegen-version|swiftlint\.yml)$|supabase/|\.github/workflows/|docs/legal/|design/food-stickers/|.*\.swift$|scripts/gates/(ci-cache-check|ci-path-scope|detect-simulator|stale-xcodebuild-check|ui-test-trigger|ui-test-shards|tap-target-check|list-ipad-tests|pick-ipad-runtime)\.sh$|scripts/gates/tap-target-exemptions\.txt$|scripts/ops/release-version\.sh$)'   # CI-PATH-IOS
android_re='^(android/|\.(jdk-version|android-api|gradle-version)$|supabase/|\.github/workflows/|scripts/gates/ci-path-scope\.sh$)'   # CI-PATH-ANDROID
known_re='^((LittleSprout|LittleSproutTests|LittleSproutUITests|LittleSprout\.xcodeproj|Config|android|supabase|docs|site|design|design-canvas|design-canvas-d|scripts|\.claude|\.codex|\.githooks|\.github)/|(project\.yml|CLAUDE\.md|AGENTS\.md|README\.md|\.mcp\.json|\.xcode-version|\.ios-runtime|\.xcodegen-version|\.swiftlint\.yml|\.jdk-version|\.android-api|\.gradle-version)$)'   # CI-PATH-KNOWN

case "$platform" in
  ios) relevant=$ios_re ;;
  android) relevant=$android_re ;;
  *) echo "✗ ci-path-scope：--platform 須為 ios|android（實得「${platform}」）" >&2; exit 2 ;;
esac
case "$mode" in
  base) changed=$(git -c core.quotePath=false diff --name-only --no-renames "${arg}...HEAD" 2>/dev/null) \
          || { echo "✗ ci-path-scope：git diff ${arg}...HEAD 失敗" >&2; exit 2; } ;;
  files) if [ "$arg" = - ]; then changed=$(cat); else
           changed=$(cat "$arg" 2>/dev/null) || { echo "✗ ci-path-scope：讀不到 ${arg}" >&2; exit 2; }
         fi ;;
  *) echo "✗ ci-path-scope：須給 --base <ref> 或 --files <file>|-" >&2; exit 2 ;;
esac

n=$(grep -c '[^[:space:]]' <<<"$changed" || true)
if [ "$n" -eq 0 ]; then echo "→ ci-path-scope（${platform}）：要跑——變更清單為空，無法證明可略過"; exit 0; fi   # CI-PATH-EMPTY
hit=$(grep -Em1 "$relevant" <<<"$changed" || true)
if [ -n "$hit" ]; then echo "→ ci-path-scope（${platform}）：要跑——變更含相關路徑 ${hit}"; exit 0; fi
unknown=$(grep '[^[:space:]]' <<<"$changed" | grep -Evm1 "$known_re" || true)
if [ -n "$unknown" ]; then echo "→ ci-path-scope（${platform}）：要跑——變更含未知路徑 ${unknown}（不在已知清單，保守照跑）"; exit 0; fi
echo "→ ci-path-scope（${platform}）：略過——${n} 個檔皆與 ${platform} job 無關"
exit 3
