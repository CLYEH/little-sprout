#!/bin/bash
# LS-385：CI `ci-ui` job 的 UITests 分片——把 LittleSproutUITests 的測試類別分到 n 片、各片在獨立 runner 上並行跑
# （09-24 單一 `ci` job 串跑單元測試＋整包 UITests 43–51 分、三次撞 timeout-minutes 被 cancelled；UITests 本身
# 約 36–37 分；UITests 變多後總量到約 106 分，LS-691 由三片改四片）。呼叫端：scripts/gates/tap-target-check.sh --shard <i>/<n>。
#
# 輸出的是「略過清單」而非「執行清單」——這是本腳本的安全方向：掃描漏掉的類別（宣告跨行、繼承自共用基底類別而非
# 直接繼承 XCTestCase、寫法跳脫下列規則）不會出現在任何一片的略過清單裡，於是**每一片都會跑它**（重複跑、多花時間、
# 分片耗時失衡會被 CI「印各 test bundle 耗時」步驟與 patrol「ci job 耗時 ≥40 分」看見），不會變成「哪一片都沒跑」
# 的靜默漏測。
#
# 掃描規則（純文字、逐行、不理解語意）：
#   類別：`class <Name>: XCTestCase`（前面可有 `final`／`@MainActor` 等修飾；`//` 開頭的註解行不算）。
#   支數：該類別宣告之後、同檔下一個 XCTestCase 類別宣告之前的 `func test…(` 數（`class func setUp()`、巢狀
#         helper class 等其他 class 行不切換歸屬）；0 支也記 1，保證每個類別都被分配。
#   權重（LS-685）：估計的 CI 秒數——查下面的 `default_table`；表裡沒有的類別（新加的）＝支數×20。支數本身不是
#         好代理值：同一次 CI 實測 8 支的對比類別 283 秒、6 支的截圖類別 0.7 秒，片 3 因此超過 50 分鐘被取消。
#         表可以舊：只影響分得勻不勻，不會漏跑。表是空的（`LS_UI_SHARD_WEIGHTS=`，自測夾具用）＝權重就是支數。
# 分配：權重大到小（同權重依類別名）逐一放進目前總權重最小的分片（同為最小取編號小者）——LPT 貪婪，決定性，
#       同一份原始碼在每個 runner 上算出同一張表（各片獨立計算，不需要彼此溝通）。
#
# 用法：ui-test-shards.sh --shard <i>/<n> [<UI 測試目錄>]   印第 i 片要略過的類別（＝其他片的類別），每行一個
#                                                          `<target>/<Class>`（`<target>`＝目錄 basename），已排序
#       ui-test-shards.sh --plan <n> [<UI 測試目錄>]        印分配表：每片一行「<i>/<n>  權重 <w>  <Class>、<Class>…」
#   目錄預設 LittleSproutUITests（相對 cwd）。
# exit：0＝成功；1＝目錄裡找不到任何 XCTestCase 類別（fail loud：清單空＝每片都跑全部，分片形同虛設）；2＝參數／目錄錯。
# 環境變數 LS_UI_SHARD_WEIGHTS：覆寫權重表（每行 `<Class> <秒>`，`#` 開頭略過）——只給自測用。
# 自測：scripts/gates/ui-test-shards.test.sh（CI rules job）。規約見 docs/COLLABORATION.md §7。
set -uo pipefail

# 權重表：`<Class> <估計 CI 秒數>`＝LS-685 的類別秒數 × 1.074 ＋ 實際執行的支數（不含 skip）× 2.5，合計校正到 CI run
# 51927189697 三片實測總和 6361 秒（LS-691）。
#   類別秒數（LS-685）：本機整包 UITests 各類別耗時 × 1.40，部分類別改用 CI 片 3 的 xcresult 實測值。
#   每支 2.5 秒：測試與測試之間的時間不算在任何類別的秒數裡。CI run 51884835129 片 3 的類別合計 2171 秒、整片 2439 秒，
#   差 267 秒／106 支。沒加這項時，支數多的片 1（145 支）被低估最多：實測／權重 1.32，另兩片 1.17、1.19。
# 各片 log 只印整片合計，沒有逐類別秒數。要重量：失敗 run 上傳的 xcresult 或本機整包，用 `xcresulttool get test-results tests` 取。
# 整類都 skip 的（*IPadTests、截圖）與 CI 不跑的 QASmokeTests 記 1。
default_table='
TapTargetGateTests 778
FoodBookEntryUITests 457
UploadQueueSheetRemovalUITests 396
EntryFlowUITests 382
FoodRecordDetailUITests 335
UploadQueueEntryUITests 273
FoodRecordSheetUITests 266
EntryFlowInteractionUITests 372
ContentActionsUITests 248
FoodBookUITests 221
FoodFirstCardUITests 212
DiaryCardBabyCaptionUITests 177
EntryFlowTruncationUITests 135
JoinCodeKeyboardVisibilityUITests 370
FoodRecordDetailFlowUITests 166
PhotoCardBabyCaptionUITests 142
InteractionRowUITests 133
ThumbnailCountLabelUITests 132
SettingsViewTests 127
ImportFlowTopBarSafeAreaUITests 125
SettingsViewIPadTests 125
AlbumCardImprintCaptionUITests 108
CommentsSheetUITests 90
DiaryCardPaperScreenshotUITests 87
TimelineHeaderNarrowWidthUITests 87
UploadQueueSheetUITests 87
AlbumDetailViewTests 82
SectionTabBarTests 81
PendingJoinRequestUITests 60
DiaryDetailVideoUITests 72
AlbumsViewTests 62
DeleteConfirmationAX3UITests 61
DeleteAccountFlowUITests 60
ContentActionsAX3UITests 58
SectionTabBarPushRegressionTests 58
LegalDocumentSheetUITests 56
SettingsPushRowUITests 52
DeleteAccountFlowAX3UITests 49
DeleteConfirmationUITests 45
EULAConsentUITests 42
DiaryCardVideoBadgeGeometryTests 38
DiaryDetailCommentsUITests 38
PushPrepromptUITests 31
SignInMethodsUITests 75
TapTargetGateSelfTests 27
ForkViewSignOutUITests 26
FamilyMembersLeaveFlowUITests 125
TimelineImportEntryUITests 22
CreateChildAvatarFieldUITests 15
PasswordSignInUITests 15
AlbumDetailAX3UITests 14
TimelineHeaderAX3UITests 13
AlbumDetailCountTextUITests 10
AlbumsViewIPadTests 1
ChildrenManagementViewIPadTests 1
FoodBookEntryIPadTests 1
FoodBookIPadTests 1
FoodRecordDetailIPadTests 1
FoodRecordSheetScreenshotTests 1
LaunchFailureClassifierTests 1
QASmokeTests 1
TimelineViewIPadTests 1
UploadQueueEntryIPadTests 1
'
per_test_seconds=20   # 6361 秒／314 支

usage() {
  echo "用法：ui-test-shards.sh --shard <i>/<n> [<UI 測試目錄>] | --plan <n> [<UI 測試目錄>]" >&2
  exit 2
}

mode=; spec=
case "${1:-}" in
  --shard|--plan) mode=${1#--}; spec=${2:-}; [ -n "$spec" ] || usage; shift 2 ;;
  *) usage ;;
esac
[ $# -le 1 ] || { echo "✗ ui-test-shards：只接受一個目錄參數（多給了 $2）" >&2; exit 2; }
dir=${1:-LittleSproutUITests}
[ -d "$dir" ] || { echo "✗ ui-test-shards：找不到目錄「${dir}」" >&2; exit 2; }

case "$mode" in
  shard)
    i=${spec%%/*}; n=${spec#*/}
    [ "$i/$n" = "$spec" ] || usage ;;
  plan)
    i=0; n=$spec ;;
esac
case "$i" in ''|*[!0-9]*) usage ;; esac
case "$n" in ''|*[!0-9]*) usage ;; esac
if [ "$n" -lt 1 ] || { [ "$mode" = shard ] && { [ "$i" -lt 1 ] || [ "$i" -gt "$n" ]; }; }; then
  echo "✗ ui-test-shards：分片編號須 1 ≤ i ≤ n（得到「${spec}」）" >&2
  exit 2
fi
target=$(basename "$dir")

files=$(find "$dir" -name '*.swift' | sort)
weights=$(
  [ -n "$files" ] && printf '%s\n' "$files" | while IFS= read -r f; do cat "$f"; printf '\n// __LS385_EOF__\n'; done | awk '
    /^\/\/ __LS385_EOF__$/ { cls = ""; next }
    /^[[:space:]]*\/\// { next }
    /(^|[[:space:]])class[[:space:]]+[A-Za-z0-9_]+[[:space:]]*:[[:space:]]*XCTestCase([^A-Za-z0-9_]|$)/ {
      c = $0
      sub(/.*class[[:space:]]+/, "", c)
      sub(/[^A-Za-z0-9_].*/, "", c)
      cls = c
      if (!(cls in w)) w[cls] = 0
      next
    }
    cls != "" && /func[[:space:]]+test[A-Za-z0-9_]*\(/ { w[cls]++ }
    END { for (k in w) printf "%d\t%s\n", (w[k] > 0 ? w[k] : 1), k }
  '
)
if [ -z "$weights" ]; then
  echo "✗ ui-test-shards：掃過「${dir}」沒找到任何 XCTestCase 類別——分片清單為空，fail loud（不得讓分片形同虛設）" >&2
  exit 1
fi

# 支數 → 權重（估計秒數）。表是空的就維持支數。
table=${LS_UI_SHARD_WEIGHTS-$default_table}
if [ -n "$(printf '%s' "$table" | tr -d '[:space:]')" ]; then
  weights=$(printf '%s\n' "$weights" | LS_TABLE="$table" awk -F '\t' -v per="$per_test_seconds" '
    BEGIN {
      n = split(ENVIRON["LS_TABLE"], lines, "\n")
      for (i = 1; i <= n; i++) {
        k = split(lines[i], f, " ")
        if (k == 0 || f[1] ~ /^#/) continue
        if (k != 2 || f[2] !~ /^[1-9][0-9]*$/) { bad = lines[i]; exit }
        sec[f[1]] = f[2]
      }
    }
    { printf "%d\t%s\n", (($2 in sec) ? sec[$2] : $1 * per), $2 }
    END { if (bad != "") { print "✗ ui-test-shards：權重表這行不是「<Class> <正整數秒>」：" bad > "/dev/stderr"; exit 2 } }
  ') || exit 2
fi

# LPT：權重大到小、同權重依類別名；每個類別放進目前總權重最小的分片（同為最小取編號小者）。輸出「分片\t權重\t類別」
plan=$(printf '%s\n' "$weights" | sort -t "$(printf '\t')" -k1,1nr -k2,2 | awk -F '\t' -v n="$n" '
  BEGIN { for (s = 1; s <= n; s++) load[s] = 0 }
  {
    best = 1
    for (s = 2; s <= n; s++) if (load[s] < load[best]) best = s
    load[best] += $1
    printf "%d\t%d\t%s\n", best, $1, $2
  }
')

if [ "$mode" = plan ]; then
  for s in $(seq 1 "$n"); do
    printf '%s\n' "$plan" | awk -F '\t' -v s="$s" -v n="$n" '
      $1 == s { w += $2; names[++k] = $3 }
      END {
        line = ""
        for (j = 1; j <= k; j++) line = line (j > 1 ? "、" : "") names[j]
        printf "%d/%d  權重 %d  %s\n", s, n, w, (k ? line : "（無）")
      }
    '
  done
  exit 0
fi

printf '%s\n' "$plan" | awk -F '\t' -v s="$i" -v t="$target" '$1 != s { print t "/" $3 }' | sort
exit 0
