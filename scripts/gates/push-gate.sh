#!/bin/bash
# Push gate（pre-push）：目標 ref 分類（刪除／tag 早退；test／main 只准 promote.sh 的 FF 晉升）+ 全 repo lint +
# API 契約／錯誤碼對帳 + migration 版本號撞號／分級 + unit tests（LS-65：秒級便宜檢查前移到 xcodebuild 之前執行）。
# 規約見 docs/COLLABORATION.md §4。
#
# LS-209（push 韌性）：本 gate（尤其 unit tests 那步）常跑 8–10 分鐘，期間 SSH 連線閒置會被 GitHub 斷線——
# `git push` 中途印兩次 `Connection closed by remote host`（exit 141）才成功（LS-191 R4 實測三次 push）。
# `scripts/ops/session-start.sh` 已在每次 SessionStart 冪等設定 repo 層 `git config core.sshCommand
# "ssh -o ServerAliveInterval=30 -o ServerAliveCountMax=120"`（全 repo 共用單一 config，不需要對每個
# worktree 分別設；不改使用者全域 `~/.gitconfig`）——正常情況下這裡不必再做什麼；忘記跑過 SessionStart
# 的環境（如手動起的 shell）可手動補設同一行，或直接 `GIT_SSH_COMMAND="ssh -o ServerAliveInterval=30
# -o ServerAliveCountMax=120" git push` 單次覆寫。
# **LS-333 R2（merge-review R1 m1／R2 m3 訂正）**：`ServerAliveCountMax` 只在「送出 keepalive 後伺服器沒回應」時才
# 起作用、一收到回覆就歸零——實測時 GitHub 對 keepalive 正常回應（細節見 session-start.sh 同段），LS-313 R2／R3 的斷線是在往返正常的情況下
# 被對端重置，把 CountMax 由 20 拉高到 120 對那次斷線**沒有作用**，純粹是「伺服器真的停止回應」時的第二道防線
# （`ServerAliveInterval=30` 防的是 NAT／中間設備閒置斷線，另一回事）。**真正有效的修法**：`git push` 前一律
# 先用 scripts/ops/push-gate-wait.sh 暖 tree-hash 快取（LS-358；見 ios-dev.md），讓 `git push` 觸發的 pre-push hook 只是重放快取、秒過，
# 把 SSH 連線閒置的時間從 20–40 分鐘收斂到幾秒。
set -euo pipefail

# LS-73：pre-push hook 由 git 啟動時會 export GIT_DIR／GIT_WORK_TREE／GIT_INDEX_FILE（linked worktree 指向
# .git/worktrees/<n>）。xcodebuild 內嵌的 SPM 用 git 操作相依套件 mirror 時會繼承它們，跑去本 repo 找套件的
# tree → 「fatal: unable to read tree <sha>」（LS-46 merge 帶進新相依時 100% 重現；先前被誤判為 SPM 瞬斷）。
# 在任何 git／xcodebuild 呼叫前一律清掉；本腳本自己的 git 指令以 cwd 為準不受影響。
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_PREFIX

cd "$(git rev-parse --show-toplevel)"

# 0) 目標 ref 分類（LS-85 G4／LS-87 G4；scripts/gates/push-ref-check.sh 讀 pre-push 的 stdin）：
#    刪除分支／tag → 沒有要驗的內容，早退（29 條分支刪除與 2 個 tag 各跑了整套 gate）；目標 test／main → 只准
#    scripts/ops/promote.sh（PROMOTE_VIA_SCRIPT=1）且 fast-forward，否則擋；通過也早退——被推的是 origin/<from> 的 SHA，
#    check 由 promote.sh 與 GitHub required checks 驗，本機 lint／tests 跑的是當前 worktree、與它無關。
#    stdin 是 tty（手動執行）或空 → 維持既有：跑完整 gate。
if [ ! -t 0 ]; then
  rc=0; bash "$(git rev-parse --show-toplevel)/scripts/gates/push-ref-check.sh" || rc=$?
  case "$rc" in
    0) ;;
    3) echo "✓ push gate：本次 push 無需完整 gate（刪除／tag／promote.sh 的 FF 晉升）"; exit 0 ;;
    *) exit "$rc" ;;
  esac
fi

# 0b) 純文件變更偵測（LS-76）：純文件／harness 設定的 PR 也會跑到第 1／2 步（SwiftLint／xcodebuild
#     test），沒有 Swift 檔可 lint、也沒有任何行為受影響，卻一樣要吃模擬器 flake（PR #113 R1 push 案例：
#     一行文件變更被模擬器啟動 app 失敗擋下，重推即過）。判定本分支相對 target 的 diff 是否含
#     LittleSprout/、LittleSproutTests/、project.yml、*.xcodeproj、Package.resolved、.swiftlint.yml、
#     *.xcconfig、.xcode-version——皆無才跳過第 1／2 步；CI 的 ci job 不受影響（仍無條件全跑，這裡只省
#     本機時間，不動 CI 那道強制層）。方向矩陣與下面第 5／7 步一致（hotfix/* 對 origin/main，其餘對
#     origin/development）；保護分支（main/test/development）與 detached HEAD 沒有自然的「相對 target」
#     概念，維持原行為（不跳過，兩步照跑）。target ref 不存在（未 fetch）時同樣不跳過——這只是本機最佳化，
#     抓不到就退回原行為，不新增一個「找不到 ref」的失敗模式（與第 5／7 步刻意 fail-closed 不同：那兩步
#     是正確性把關，這裡只是省時間）。
#     R1 F1（major）：allowlist 原漏 `Config/*.xcconfig`——`project.yml` 的 configFiles 對 Debug/Release
#     都指向 `Config/Base.xcconfig`，注入 SUPABASE_URL／ANON_KEY 等 build settings，格式錯會讓 AppConfig
#     的 precondition 在啟動時崩潰（LS-49）；xcconfig 內容不寫進 pbxproj，只改它的 PR 不會命中
#     `.xcodeproj`／`project.yml`，若不單獨列出會被誤判「無變更」而跳過本機 build/test——該跑卻跳，是本
#     機制唯一該避免的 unsafe 方向。R1 F2（minor）：`.xcode-version` 同理補上，避免只改它時連帶跳過 1b
#     工具鏈對齊步。LS-95 merge-review R1 m2：`(^|/)LittleSprout/` 只匹配「LittleSprout/」這個精確路徑
#     片段，不會匹配 `LittleSproutUITests/`（同名前綴、不同資料夾）——只改該目錄下既有 Swift 檔會被誤判
#     「無變更」而跳過本機 SwiftLint／unit tests／tap-target 三步，是同一種「該跑卻跳」的 unsafe 方向，
#     單獨補上。LS-205 R2 merge-review R1 m1：`.ios-runtime` 是同款單一來源（CI runtime 釘住版），
#     沒補上時本 PR 自己在 worktree 實跑就重現——只改這個檔會被判定「無 Swift 變更」而整段跳過，
#     偏偏「CI runner 升版、只改 `.ios-runtime` 一行」正是最需要在新 runtime 上跑一次 unit tests 的
#     情境（CI 仍無條件全跑，這裡只是本機前置失守）。
#
#     LS-477（Android 前置 A3）：同一份 diff 另判兩個軸，合起來是三段路徑選擇——
#       iOS 軸（上面那組 regex，沿用）：命中才跑 SwiftLint／xcodegen 漂移／unit tests（skip_swift_steps）。
#       Android 軸（skip_android_steps）：diff 含 `android/**`、三個釘住檔（`.jdk-version`／`.android-api`／
#         `.gradle-version`）或 `.github/workflows/ci.yml`（android-lint／android-unit 的路徑過濾同一組，ci.yml 無法
#         區分「Android 相關片段」，與 CI 一致一律算）才跑下方 Android 段。只動 `android/**` 的 PR 因此兩軸一次到位：
#         iOS 軸 skip（不跑 SwiftLint／xcodegen／xcodebuild）＋Android 軸 run；只動 iOS 路徑的 PR 行為與改動前一致
#         （Android 段整段不進）。
#       契約軸（seg_contract，只用來印段落摘要）：diff 含 `supabase/**` 或 `docs/API.md`。契約對帳（步驟 3／4）本來就
#         無條件跑、且兩邊掃描器（Swift 錯誤碼／Kotlin RPC＋錯誤碼）都在裡面，所以「兩邊契約對帳都跑」不需要額外分支，
#         這個旗標只讓段落選擇在輸出裡看得見。
#     保護分支／detached／target ref 未 fetch：沒有「相對 target 的 diff」可判，兩軸都不跳過（同上述安全預設）。
skip_swift_steps=0
skip_android_steps=0
seg_contract=0
diff_branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo DETACHED)
case "$diff_branch" in
  main|test|development|DETACHED) ;;
  *)
    case "$diff_branch" in hotfix/*) diff_target_ref=origin/main ;; *) diff_target_ref=origin/development ;; esac
    if git rev-parse -q --verify "$diff_target_ref" >/dev/null; then
      diff_changed=$(git diff --name-only "$diff_target_ref"...HEAD)
      if ! printf '%s\n' "$diff_changed" | grep -qE '(^|/)LittleSprout/|(^|/)LittleSproutTests/|(^|/)LittleSproutUITests/|(^|/)project\.yml$|\.xcodeproj(/|$)|(^|/)Package\.resolved$|(^|/)\.swiftlint\.yml$|(^|/)Config/.*\.xcconfig$|(^|/)\.xcode-version$|(^|/)\.ios-runtime$'; then
        skip_swift_steps=1
      fi
      # 本軸（LS-477）用 here-string 而非 `printf | grep -q`：pipefail 下 grep -q 早退會讓 printf 吃 SIGPIPE、整條管線判失敗
      # （diff 檔數大時機率上升，LS-270 R2 B2 實測），條件會被誤判。上面 iOS 軸既有寫法不動。
      if ! grep -qE '^android/|^\.jdk-version$|^\.android-api$|^\.gradle-version$|^\.github/workflows/ci\.yml$' <<<"$diff_changed"; then
        skip_android_steps=1
      fi
      if grep -qE '^supabase/|^docs/API\.md$' <<<"$diff_changed"; then
        seg_contract=1
      fi
      echo "→ push gate：變更段落：iOS $([ "$skip_swift_steps" = 1 ] && echo 跳過 || echo 執行)／Android $([ "$skip_android_steps" = 1 ] && echo 跳過 || echo 執行)／契約對帳 $([ "$seg_contract" = 1 ] && echo '執行（含 supabase／API.md：Swift 錯誤碼＋Kotlin 掃描器兩邊都對）' || echo '照常（無條件跑）')（LS-477）"
    fi
    ;;
esac
android_only_diff=0   # 1＝Android 軸要跑、iOS 軸全跳過（只動 android/** 等）——步驟 1a 據此也跳過 xcodegen 漂移檢查
[ "$skip_swift_steps" = 1 ] && [ "$skip_android_steps" = 0 ] && android_only_diff=1

# LS-700：Apple 工具只存在於 macOS。macOS 上缺工具仍 fail loud；其他系統（雲端 Linux session）缺工具時印 ⚠ 略過、以 CI
# 為準——CI 的 lint／ci／ci-ui／ci-ipad 是必要 check，照樣擋得住。LS_HOST_OS 只給自測用。
host_os="${LS_HOST_OS:-$(uname -s)}"

# 1) SwiftLint（有 Swift 檔才要求；macOS 有檔沒工具 → fail loud；LS-76：無 Swift／專案檔變更則跳過）
if [ -n "$(git ls-files '*.swift')" ]; then
  if [ "$skip_swift_steps" = 1 ]; then
    echo "→ push gate：無 Swift 變更，跳過 SwiftLint（CI 仍跑）"
  else
    if command -v swiftlint >/dev/null 2>&1; then
      swiftlint lint --strict --quiet
    elif [ "$host_os" = Darwin ]; then
      echo "✗ push gate：repo 內有 Swift 檔但未安裝 SwiftLint（brew install swiftlint）。" >&2
      exit 1
    else
      echo "⚠ push gate：本機（${host_os}）沒有 SwiftLint，略過 Swift lint——以 CI 為準" >&2
    fi
  fi
fi

# scheme 名稱：1b／2 兩步都要用，提到最前面單一定義（Phase 0 建專案時如 scheme 不同請更新此處與 CI）
XCODE_SCHEME="${XCODE_SCHEME:-LittleSprout}"

# 1a) XcodeGen 漂移檢查（project.yml ↔ .xcodeproj；LS-106，前移到 xcodebuild 之前——同 LS-65
#     劃定的位置，便宜檢查排在昂貴的 xcodebuild 之前）。PR #165 head 4a3bfa9：commit 的 project.pbxproj
#     不是乾淨 xcodegen generate 產物（新檔 GUID 不同），本機兩次綠、CI 才紅——本機從未有一關會跑這個檢查。
#     比對「暫存目錄剛產生出來那份 .xcodeproj 的檔案集合」逐檔對 repo 側同路徑（R1 F1：舊版只比
#     project.pbxproj，漏掉 project.xcworkspace/xcshareddata、xcshareddata/xcschemes/*.xcscheme
#     這類同樣是 xcodegen 產物、CI 也會比對的檔案——實測改 project.yml 的 parallelizable 設定不
#     重跑 xcodegen，只有 .xcscheme 變、pbxproj 不變，本機因此漏放）。以「新產生側」的檔案集合為
#     準天然不含 project.xcworkspace/xcshareddata/swiftpm/**／Package.resolved（xcodebuild 解析
#     SPM 時才寫入、不是 xcodegen 產物，新產生的專案不會有這些檔案），不會像整目錄比對那樣假紅。
#     暫存目錄不能直接指到系統 tmp——xcodegen 以 spec 所在目錄為基準輸出**相對**路徑、且不解析
#     symlink（R1 I1 校正：與暫存目錄跟 repo 根的絕對深度是否一致無關，先前的說法把「輸出相對
#     路徑」的成因誤記成「深度需一致」）。解法：在暫存目錄內用符號連結鏡射 repo 根的每個項目
#     （排除 .git 與既有的 LittleSprout.xcodeproj——後者若被連結，xcodegen 寫入時會直接透過
#     符號連結覆寫到真正的專案，等於這個唯讀檢查偷偷改了工作目錄），讓 xcodegen 在暫存目錄內
#     產生時看到的相對路徑與 repo 根一致（本票實測：鏡射後的 project.pbxproj 與 repo 根生成的
#     版本逐位元組相同）。
if [ -f project.yml ] && [ "$android_only_diff" = 1 ]; then
  echo "→ push gate：diff 只動 Android 路徑（無 iOS 變更），跳過 XcodeGen 漂移檢查（LS-477；CI 仍跑）"
elif [ -f project.yml ] && [ "$host_os" != Darwin ] && ! command -v xcodegen >/dev/null 2>&1; then
  echo "⚠ push gate：本機（${host_os}）沒有 xcodegen，略過 XcodeGen 漂移檢查——以 CI 為準" >&2
elif [ -f project.yml ]; then
  if ! command -v xcodegen >/dev/null 2>&1; then
    echo "✗ push gate：repo 內有 project.yml 但未安裝 xcodegen（brew install xcodegen）。" >&2
    exit 1
  fi
  # LS-513：CI 用 `.xcodegen-version` 釘住的版本——本機版本不同只印提醒、不擋（版本差異若真的造成產物不同，
  # 會直接反映在下面的 diff 結果上；那時先把本機裝成釘住的版本再判斷是不是真的漂移）。
  xg_pin=$(sed -n 1p .xcodegen-version 2>/dev/null || true)
  echo "→ push gate：本機 xcodegen（$(xcodegen --version 2>/dev/null | tr '\n' ' ')）；CI 釘 ${xg_pin:-（無 .xcodegen-version）}——不同版本的產物可能不同" >&2
  xg_work=$(mktemp -d)
  # R1 I5：ln -s 中途失敗（set -e）或 Ctrl-C 時暫存目錄先前不會被清掉——trap 一設好就涵蓋接下來
  # 所有離開路徑；成功路徑結尾用 `trap - EXIT` 收掉，讓後面 section 2 的模擬器 shutdown trap
  # 可以乾淨接手同一個 EXIT slot（此時 xg_work 已經 rm -rf 過，即使沒清掉 trap 也只是多一次
  # 對已不存在目錄的 no-op rm -rf，不會有副作用）。
  trap 'rm -rf "$xg_work"' EXIT
  xg_repo_root="$(pwd)"
  for xg_entry in "$xg_repo_root"/* "$xg_repo_root"/.[!.]*; do
    [ -e "$xg_entry" ] || continue
    xg_base=$(basename "$xg_entry")
    case "$xg_base" in
      .git|LittleSprout.xcodeproj) continue ;;
    esac
    ln -s "$xg_entry" "$xg_work/$xg_base"
  done
  if ! (cd "$xg_work" && xcodegen generate --spec project.yml --project . -q); then
    echo "✗ push gate：xcodegen generate 失敗（漂移檢查）。" >&2
    exit 1
  fi
  # R1 F1：走訪暫存目錄剛產生出來的 .xcodeproj 裡的每個檔案，逐一與 repo 版比對（不是固定只比
  # project.pbxproj）——「新產生側」的檔案集合天生不含 CI 也不比的 swiftpm/**，不會假紅。
  xg_diff_files=""
  while IFS= read -r xg_rel; do
    [ -n "$xg_rel" ] || continue
    if ! diff -q "$xg_work/LittleSprout.xcodeproj/$xg_rel" "LittleSprout.xcodeproj/$xg_rel" >/dev/null 2>&1; then
      xg_diff_files="${xg_diff_files}${xg_rel}
"
    fi
  done < <(cd "$xg_work/LittleSprout.xcodeproj" && find . -type f | sed 's#^\./##')
  if [ -n "$xg_diff_files" ]; then
    # R1 F4：擋下時列出差異檔＋diff 摘要（不再丟 /dev/null），並提示未追蹤 .swift 檔這個常見誤擋
    # 成因（xcodegen 掃工作目錄，CI checkout 只有 tracked 檔——未追蹤的 .swift 會讓 pbxproj 改變、
    # 本機因此紅、CI 卻是綠）。
    echo "✗ push gate：project.yml 與 LittleSprout.xcodeproj 不同步——改 project.yml 後須重跑 xcodegen generate 一併 commit；若是在 Xcode GUI 改了設定，請把改動搬回 project.yml；有未追蹤／未 commit 的 Swift 檔也會造成這個結果（xcodegen 掃工作目錄、CI 只看 tracked 檔），請先 git add 或刪除" >&2
    echo "  差異檔：" >&2
    printf '%s' "$xg_diff_files" | sed 's/^/    /' >&2
    printf '%s' "$xg_diff_files" | while IFS= read -r xg_rel; do
      [ -n "$xg_rel" ] || continue
      echo "  --- ${xg_rel} ---" >&2
      diff -u "LittleSprout.xcodeproj/$xg_rel" "$xg_work/LittleSprout.xcodeproj/$xg_rel" 2>&1 | head -n 20 >&2
    done
    exit 1
  fi
  trap - EXIT
  rm -rf "$xg_work"
fi

# 3) API 契約對帳（docs/API.md ↔ supabase/migrations，LS-41）：有 migrations 才跑。
#    本機固定用文字模式（best-effort，不需要活資料庫）；CI 的 db job 另外用
#    --catalog 模式對套用完 migrations 的活資料庫做權威對帳（PR #58 review）。
#    LS-65：步驟 3／3b／4／5／6／7（本組秒級便宜檢查）前移到步驟 2（xcodebuild，分鐘級）之前——
#    原順序 1→2→3→4→5→6→7，改為 1→3→4→5→6→7→2；不衝突／不撞號才值得等測試跑完，衝突或票號
#    錯不必等數分鐘的 xcodebuild 才被擋（LS-50 PR #90 review I6）。步驟編號不變，只動物理順序。
if [ -d supabase/migrations ]; then
  bash "$(git rev-parse --show-toplevel)/scripts/gates/api-contract-check.sh"
fi

# 3b) 點擊目標畫面覆蓋對帳（LS-95 M1，merge-review R1）：純文字比對 Features/**/*View.swift
#     對 TapTargetGateScreenName／tap-target-exemptions.txt，不需要 Xcode／模擬器，無條件跑
#     （有 Features 目錄才跑——Phase 0-1 完成前這個目錄不存在）。跟第 2 步的 Features/ diff
#     判斷不同：那個是「這次要不要跑 XCUITest 量測」，這個是「畫面清單本身有沒有被靜默漏掉」，
#     兩者互補、不能互相取代。
if [ -d LittleSprout/Features ]; then
  bash "$(git rev-parse --show-toplevel)/scripts/gates/tap-target-registry-check.sh"
fi

# 3c) QADriver 全屏 gate 對帳（LS-232）：RootView*.swift 的 `// QA-GATE:` 標記（登入後全屏 gate
#     清單）對帳 QADriver*.swift 的 `// QA-GATE-HANDLED:` 標記（已處理清單），差集非空即紅——
#     LS-190 EULA、LS-217 推播前置頁兩次事故都是新增全屏 gate 後 QADriver 沒同步更新，讓
#     qa-e2e.sh browse／publish 對新帳號卡住。純文字掃描，不需要模擬器；同第 1 步 SwiftLint
#     共用 skip_swift_steps 判斷（無 Swift 變更則跳過，CI 仍無條件全跑）。
if [ -f LittleSprout/Navigation/RootView.swift ]; then
  if [ "$skip_swift_steps" = 1 ]; then
    echo "→ push gate：無 Swift 變更，跳過 QADriver 全屏 gate 對帳（CI 仍跑）"
  else
    bash "$(git rev-parse --show-toplevel)/scripts/gates/qa-driver-gate-check.sh"
  fi
fi

# 4) 錯誤碼三方對帳（docs/API.md §5 ↔ LSErrorCode ↔ migrations errcode，LS-54／LS-56）：
#    無條件跑——三個來源任一搬家就直接紅，逼著同 PR 更新這裡與 CI 的路徑，不靜默跳過。
bash "$(git rev-parse --show-toplevel)/scripts/gates/error-codes-check.sh"

# 5) Migration 分級（LS-53）：對「本分支相對 base 的 migrations 新增行」跑
#    scripts/gates/migration-breaking-check.sh（規則表見該檔檔頭）。PR 上的標記（核可標記——使用者本人的
#    PR comment 或 body，LS-123；BREAKING: 段落）只有 CI 看得到，這裡只印分級提醒；但 BREAKING 要求的「docs/API.md 同 PR 有變更」
#    本機就驗得到，直接擋，省一趟 CI 來回。base：hotfix/* 對 origin/main，其餘對 origin/development
#    （fetch 過才準；找不到 base ref 直接紅，不靜默跳過）。保護分支與 detached HEAD 不做——
#    沒有「相對 base 的變更」可言。
if [ -d supabase/migrations ]; then
  branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo DETACHED)
  case "$branch" in
    main|test|development|DETACHED) ;;
    *)
      case "$branch" in hotfix/*) base_ref=origin/main ;; *) base_ref=origin/development ;; esac
      if ! git rev-parse -q --verify "$base_ref" >/dev/null; then
        echo "✗ push gate：找不到 ${base_ref}（先 git fetch origin），無法做 migration 分級。" >&2
        exit 1
      fi
      # 4b) Migration 版本號撞號（LS-70）：本分支 tree 內版本號唯一、且不與 base_ref 既有版本撞號（同版本、
      #     不同檔名——LS-57／LS-66 同取 20260825030000，先併的把後併的擠掉）。放在分級之前：撞號的檔連套用
      #     順序都未定義，分級沒有意義。對 base 當前 tip 比、不是 merge-base（撞號正是別張票先併進去）；
      #     CI Migration rules step 對 origin/$BASE 再驗一次（伺服器端兜底）。
      bash "$(git rev-parse --show-toplevel)/scripts/gates/migration-version-check.sh" --target "$base_ref"
      # 4c) 已併入 base 的 migration 檔不可變（LS-80）：擋在分級之前——已被悄悄改掉內容的檔，分級／覆寫
      #     判斷都沒有意義。本機沒有 PR body 可驗，只驗 commit body 的逃生口宣告；CI Migration rules
      #     step 另外對 PR body／使用者本人 PR comment 再驗一次（伺服器端兜底，逃生口使用必須在 PR 可見；LS-123）。
      bash "$(git rev-parse --show-toplevel)/scripts/gates/migration-immutable-check.sh" --base "$base_ref"
      base_sha=$(git merge-base "$base_ref" HEAD)
      findings=$(bash "$(git rev-parse --show-toplevel)/scripts/gates/migration-breaking-check.sh" --base "$base_sha")
      if printf '%s\n' "$findings" | grep -q '^DESTRUCTIVE'; then
        echo "⚠ push gate：migration 含 DESTRUCTIVE 敘述——需使用者本人在 PR 留 comment 獨佔一行 DESTRUCTIVE-APPROVED（建議；PR body 亦可），CI 會擋（COLLABORATION §6，LS-123）：" >&2
        printf '%s\n' "$findings" | grep '^DESTRUCTIVE' | sed 's/^/    /' >&2
      fi
      if printf '%s\n' "$findings" | grep -q '^BREAKING'; then
        echo "⚠ push gate：migration 含 BREAKING 敘述——PR body 需行首 BREAKING: 段落，CI 會擋（COLLABORATION §6）；enum 加值（B7）另列 ENUM／CONSUMER 行，每個 CONSUMER 路徑都要在該段交代處置（LS-181）：" >&2
        printf '%s\n' "$findings" | grep -E '^(BREAKING|ENUM|CONSUMER)' | sed 's/^/    /' >&2
        if [ -z "$(git diff --name-only "$base_sha"...HEAD -- docs/API.md)" ]; then
          echo "✗ push gate：migration 被判 BREAKING 但本分支沒動 docs/API.md——契約文件須同 PR 更新（COLLABORATION §6）。" >&2
          exit 1
        fi
      fi
      ;;
  esac
fi

# 6) 分支起點乾淨度（LS-50）：工作分支自 merge-base 以來的每個非 merge commit，subject 票號必須等於分支票號
#    （scripts/gates/branch-ticket-check.sh，規則與逃生口見該檔檔頭）——LS-38 分支疊了 LS-31 三個從未開 PR 的
#    commit 而沒有任何 gate 攔到。刻意夾帶：本票 commit body 獨佔一行 `Bundles: LS-<m>`，PR body 同步宣告（CI 驗）。
# 7) 合併衝突預檢（LS-50，PR #77 事件）：`git merge-tree --write-tree origin/<target> HEAD` 有衝突即擋
#    （scripts/gates/merge-conflict-check.sh；本機 origin/<target> 落後遠端也擋，先 fetch）。GitHub 對不可合併的
#    PR 不觸發 pull_request workflow——CI 零紀錄、沒有任何機械訊號，這一關只有本機 push 前做得到。
# 兩步共用第 5 步的方向矩陣（hotfix/* 對 origin/main，其餘對 origin/development）；保護分支與 detached HEAD
# 跳過；找不到 origin/<target> 由腳本直接紅，不靜默跳過。
branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo DETACHED)
case "$branch" in
  main|test|development|DETACHED) ;;
  *)
    case "$branch" in hotfix/*) target_ref=origin/main ;; *) target_ref=origin/development ;; esac
    bash "$(git rev-parse --show-toplevel)/scripts/gates/branch-ticket-check.sh" --base "$target_ref"
    bash "$(git rev-parse --show-toplevel)/scripts/gates/merge-conflict-check.sh" --target "$target_ref"
    ;;
esac

# 2a) Android 段（LS-477，Android 前置 A3；iOS 對應物＝步驟 1／1a／2）：`android/` 存在且本分支 diff 含 Android 路徑
#     （見 0b 的 skip_android_steps）才進。順序：釘住檔缺檔即紅（同 `.xcode-version` 做法）→ android-env-check.sh
#     （JDK 版本＝釘住、SDK 有 platform-tools 與釘住 API 的 platform）→ 本機沒裝／不齊就印醒目 ⚠ 並**略過本段、不擋
#     push**（fail-open 到 CI 的 android-lint／android-unit，票文裁決；handoff 須記「Android 段略過：以 CI 為準」）→
#     齊了就 `./gradlew ktlintCheck detekt :app:testDebugUnitTest :core-supabase:testDebugUnitTest`（= CI 兩個 job 的合集）。
#     Gradle 全綠後寫 `<tree>.android` 同 tree 快取標記（與步驟 2 的 LS-306 快取同目錄、同 24h 過期、同
#     LS_PUSH_GATE_NO_CACHE／LS_PUSH_GATE_CACHE_ONLY 語意，LS-358：CACHE_ONLY 未命中＝exit 4）；env 不齊而略過的不寫快取
#     （略過是瞬間完成，且裝好環境後必須真的跑）。刻意不放在步驟 2 之後：Gradle 約數分鐘、xcodebuild 約 25 分，便宜的先紅。
#     LS-478 R2（merge-review M1）再補兩件，補上票文範圍 3「push gate Android 段與 CI connected 都跑 48dp gate」：
#       ① 48dp 登記對帳（android-tap-target-registry-check.sh，純文字、不需 SDK）**無條件跑**（釘住檔之後、env-check 之前）；
#       ② `:app:connectedDebugAndroidTest`（含 TapTargetGateTest／SelfTest）只在 env 齊且 detect-emulator.sh 找得到／建得起本票
#          專屬機時跑（`ANDROID_SERIAL` 釘死目標、包在 emulator-lock.sh 內）；detect-emulator 非 0（沒 emulator／沒 system image／
#          起機逾時）＝印 ⚠⚠⚠「略過：以 CI android-connected 為準」、不擋（android-connected 非 required，滿 10 次綠才升）。
#          自己 boot 的 emulator 跑完就 `detect-emulator.sh --stop`（只關本票那台）。鎖：emulator-lock 只包 Gradle 那一段，
#          與後面 simulator-lock（只包 xcodebuild）從不巢狀、不互相阻塞。快取標記 `<tree>.android-connected`（真跑綠才寫）；
#          略過寫 `<tree>.android-connected-skip`，只供 LS_PUSH_GATE_CACHE_ONLY=1 放行（否則 --confirm 在無 emulator 機器上永遠 exit 4），
#          一般重跑仍會再試一次 detect（裝好 emulator 後必須真的跑）。
# LS-478 R2 M1：connected test（含 TapTargetGateTest）——見上方註解 ②。只在 Android 段 env 齊（android-env-check exit 0）時被呼叫。
android_connected_gate() {
  local root tree cfile sfile detect_err detect_out detect_rc serial booted gradle_rc
  root="$(git rev-parse --show-toplevel)"
  tree="$(git rev-parse 'HEAD^{tree}')"
  cfile="${android_cache_dir}/${tree}.android-connected"
  sfile="${android_cache_dir}/${tree}.android-connected-skip"
  if [ "${LS_PUSH_GATE_NO_CACHE:-0}" != 1 ] && [ -f "$cfile" ] && [ -z "$(find "$cfile" -mmin +1440 2>/dev/null)" ]; then
    echo "✓ push gate：Android connected（含 48dp gate）已於 $(date -r "$cfile" '+%Y-%m-%d %H:%M:%S') 對同一 tree 通過，跳過（快取；LS-478）"
    return 0
  fi
  if [ "${LS_PUSH_GATE_CACHE_ONLY:-0}" = 1 ]; then
    if [ -f "$sfile" ] && [ -z "$(find "$sfile" -mmin +1440 2>/dev/null)" ]; then
      echo "⚠ push gate：Android connected 先前已判定略過（本機無可用 emulator），CACHE_ONLY 放行（以 CI android-connected 為準；LS-478）"
      return 0
    fi
    echo "✗ push gate：Android connected 快取未命中（LS_PUSH_GATE_CACHE_ONLY=1，不起 emulator；LS-358／LS-478）"
    exit 4
  fi
  detect_err="$(mktemp)"
  detect_rc=0
  detect_out="$(bash "${root}/scripts/gates/detect-emulator.sh" 2>"$detect_err")" || detect_rc=$?
  if [ "$detect_rc" -ne 0 ]; then
    echo "⚠⚠⚠ push gate：Android connected 略過：以 CI android-connected 為準——找不到／建不起本票專屬 emulator（detect-emulator.sh exit ${detect_rc}），48dp gate 與 instrumented 測試這次沒有在本機跑（LS-478；handoff 須記）：" >&2
    tail -n 8 "$detect_err" | sed 's/^/    /' >&2
    rm -f "$detect_err"
    mkdir -p "$android_cache_dir"
    : > "$sfile"
    return 0
  fi
  serial="$(printf '%s\n' "$detect_out" | awk '/^emulator: /{print $3; exit}')"
  booted=1
  grep -q '重用' "$detect_err" && booted=0
  rm -f "$detect_err"
  if [ -z "$serial" ]; then
    echo "✗ push gate：讀不到 detect-emulator.sh 印的 serial（輸出：${detect_out}）" >&2
    exit 1
  fi
  echo "→ push gate：Android connected 開始（$(date '+%H:%M:%S')，${detect_out}；./gradlew :app:connectedDebugAndroidTest，ANDROID_SERIAL=${serial}，emulator-lock 內）…"
  gradle_rc=0
  (cd "${root}/android" && ANDROID_SERIAL="$serial" bash "${root}/scripts/ops/emulator-lock.sh" --serial "$serial" -- ./gradlew --no-daemon :app:connectedDebugAndroidTest) || gradle_rc=$?
  if [ "$booted" = 1 ]; then
    bash "${root}/scripts/gates/detect-emulator.sh" --stop >/dev/null 2>&1 || echo "⚠ push gate：關本票 emulator（${serial}）失敗，請手動 adb -s ${serial} emu kill" >&2
  fi
  if [ "$gradle_rc" -ne 0 ]; then
    echo "✗ push gate：Android connected（instrumented 測試／48dp gate）失敗（exit ${gradle_rc}）。報告：android/app/build/reports/androidTests/（LS-478）" >&2
    exit 1
  fi
  mkdir -p "$android_cache_dir"
  : > "$cfile"
}

if [ -d android ] && [ "$skip_android_steps" = 0 ]; then
  for android_pin_file in .jdk-version .android-api .gradle-version; do
    if [ ! -f "$android_pin_file" ]; then
      echo "✗ push gate：缺 ${android_pin_file}，CI 的 android-lint／android-unit 會紅（單一來源釘住檔；LS-474／LS-477）。" >&2
      exit 1
    fi
  done
  # LS-478 R2 M1：48dp 登記對帳（純文字、不需 JDK／SDK／emulator，無條件跑；iOS 對應物＝步驟 3 的 tap-target-registry-check）
  if ! bash "$(git rev-parse --show-toplevel)/scripts/gates/android-tap-target-registry-check.sh"; then
    echo "✗ push gate：Android 48dp 登記對帳失敗（畫面未登記進 TapTargetGateScreens.kt／android/tap-target-exemptions.txt，或登記過期；LS-478）。" >&2
    exit 1
  fi
  android_env_rc=0
  android_env_out=$(bash "$(git rev-parse --show-toplevel)/scripts/gates/android-env-check.sh" 2>&1) || android_env_rc=$?
  case "$android_env_rc" in
    0)
      echo "→ push gate：${android_env_out}"
      android_cache_dir="$(git rev-parse --git-common-dir)/ls-push-gate"
      android_cache_file="${android_cache_dir}/$(git rev-parse HEAD^{tree}).android"
      if [ "${LS_PUSH_GATE_NO_CACHE:-0}" != 1 ] && [ -f "$android_cache_file" ] \
         && [ -z "$(find "$android_cache_file" -mmin +1440 2>/dev/null)" ]; then
        echo "✓ push gate：Android 段（ktlint／detekt／unit tests）已於 $(date -r "$android_cache_file" '+%Y-%m-%d %H:%M:%S') 對同一 tree 通過，跳過（快取；LS_PUSH_GATE_NO_CACHE=1 強制重跑；LS-477）"
      else
        if [ "${LS_PUSH_GATE_CACHE_ONLY:-0}" = 1 ]; then
          echo "✗ push gate：Android 段快取未命中（LS_PUSH_GATE_CACHE_ONLY=1，不跑 Gradle；LS-358／LS-477）"
          exit 4
        fi
        echo "→ push gate：Android 段開始（$(date '+%H:%M:%S')，./gradlew ktlintCheck detekt :app:testDebugUnitTest :core-supabase:testDebugUnitTest；冷啟動約數分鐘）…"
        (cd android && ./gradlew --no-daemon ktlintCheck detekt :app:testDebugUnitTest :core-supabase:testDebugUnitTest)
        mkdir -p "$android_cache_dir"
        : > "$android_cache_file"
      fi
      android_connected_gate
      ;;
    3)
      echo "⚠⚠⚠ push gate：Android 段略過：以 CI 為準（android-lint／android-unit）——本機 Android 環境不齊，ktlint／detekt／unit tests 這次沒有在本機跑（LS-477；handoff 須記）：" >&2
      printf '%s\n' "$android_env_out" | sed 's/^/    /' >&2
      ;;
    *)
      echo "✗ push gate：android-env-check.sh 失敗（exit ${android_env_rc}）：" >&2
      printf '%s\n' "$android_env_out" | sed 's/^/    /' >&2
      exit 1
      ;;
  esac
fi

# 2) Unit tests（Xcode 專案存在才跑；Phase 0 建專案時如 scheme 不同請更新此處與 CI；LS-76：無 Swift／
#    專案檔變更則跳過整段——省純文件 harness PR 吃模擬器 flake 的成本，CI 的 ci job 不受影響仍全跑）
#    LS-65：本步驟（xcodebuild，分鐘級）移到步驟 3／3b／4／5／6／7（秒級便宜檢查）之後執行，
#    理由與位置見上方步驟 3 註記。
if [ "$skip_swift_steps" = 1 ]; then
  echo "✓ push gate：無 Swift 變更，跳過 unit tests（CI 仍跑）"
elif [ "$host_os" != Darwin ] && ! command -v xcodebuild >/dev/null 2>&1; then
  echo "⚠ push gate：本機（${host_os}）沒有 Xcode，略過 unit tests 與點擊目標量測——以 CI 為準" >&2
elif ls -d ./*.xcodeproj >/dev/null 2>&1 || ls -d ./*.xcworkspace >/dev/null 2>&1; then
  # LS-306 A1：同 tree 快取——步驟 2（xcodebuild unit tests，含下方 LS-95／LS-209 的 tap-target／iPad
  # best-effort）全綠後在 git-common-dir（worktree 共用）寫一個以本分支 tree sha 為檔名的標記；同一個
  # tree 再跑直接秒過，不必再等一次 xcodebuild（push 前的暖快取／確認流程見 scripts/ops/push-gate-wait.sh，LS-358）。只跳步驟 2，
  # 其餘秒級檢查（步驟 1／3／3b／3c／4／5／6／7）照跑，不受影響。標記檔 24 h 過期（find -mmin +1440，
  # 避免長時間沒 push 時誤信舊快取）；`LS_PUSH_GATE_NO_CACHE=1` 強制重跑，不看快取也不寫入（除錯用）。
  push_gate_cache_dir="$(git rev-parse --git-common-dir)/ls-push-gate"
  push_gate_cache_key="$(git rev-parse HEAD^{tree})"
  push_gate_cache_file="${push_gate_cache_dir}/${push_gate_cache_key}"
  if [ "${LS_PUSH_GATE_NO_CACHE:-0}" != 1 ] && [ -f "$push_gate_cache_file" ] \
     && [ -z "$(find "$push_gate_cache_file" -mmin +1440 2>/dev/null)" ]; then
    echo "✓ push gate：unit tests 已於 $(date -r "$push_gate_cache_file" '+%Y-%m-%d %H:%M:%S') 對同一 tree（${push_gate_cache_key}）通過，跳過（快取；LS_PUSH_GATE_NO_CACHE=1 強制重跑；LS-306）"
  else
  # LS-358：`LS_PUSH_GATE_CACHE_ONLY=1`（scripts/ops/push-gate-wait.sh --confirm 專用）＝只確認快取——未命中就
  # 不跑 unit tests、印「快取未命中」直接 exit 4，讓 push 前的確認永遠是秒級、不會意外開跑一整輪 xcodebuild。
  if [ "${LS_PUSH_GATE_CACHE_ONLY:-0}" = 1 ]; then
    echo "✗ push gate：快取未命中（tree ${push_gate_cache_key}；LS_PUSH_GATE_CACHE_ONLY=1，不跑 unit tests；LS-358）"
    exit 4
  fi
  # LS-306 A2：開始前印一行進度。LS-358：時長口徑只留這一處（09-24 實測 log：僅 unit tests 2–4 分〈LS-346／348〉；
  # diff 含 Features／DesignSystem 另跑點擊目標 gate，合計 24–27 分〈LS-324／344／345 約 24 分、LS-358 probe 27 分〉）；提示依呼叫路徑分流（merge-review i1）——pre-push
  # （.githooks/pre-push 設 PUSH_GATE_VIA_PRE_PUSH=1）走到這裡＝git push 途中快取未命中、SSH 會閒置整段測試，
  # 要中止；其餘路徑（push-gate-wait.sh 脫離啟動、手動執行）照常跑完。
  push_gate_eta="僅 unit tests 約 2–4 分；diff 含 Features／DesignSystem 另跑點擊目標 gate，合計約 25–30 分"
  if [ "${PUSH_GATE_VIA_PRE_PUSH:-0}" = 1 ]; then
    echo "→ push gate：unit tests 開始（$(date '+%H:%M:%S')，${push_gate_eta}）——git push 途中快取未命中，SSH 會閒置整段測試：中止這次 push，改跑 bash scripts/ops/push-gate-wait.sh 暖快取（LS-358）"
  else
    echo "→ push gate：unit tests 開始（$(date '+%H:%M:%S')，${push_gate_eta}；Bash 工具內請改用 bash scripts/ops/push-gate-wait.sh 分段等待，勿直接 git push）"
  fi
  # 1b) Xcode 版本對齊（LS-106 R1 F2／F5；PR #165 head 8b7a0fa 同型：8b7a0fa 已修好 1a 的 xcodegen
  #     漂移，但 KeyboardHeightObserver.swift 仍留著 UIScreen.main.bounds，CI 用 .xcode-version
  #     釘住的 Xcode／SDK 對它的 MainActor 隔離判斷較嚴格判成編譯錯，本機當時裝的版本較寬鬆沒
  #     攔到——本機兩次綠、CI 才紅）。`.xcode-version` 是本機與 CI 共用的單一來源
  #     （`.github/workflows/ci.yml` 的 `ci` job 第一步 xcode-select 無條件讀它，缺檔直接紅）；
  #     本機比照 fail-closed，不再靜默略過整段（R1 F5）。
  #     舊版「版本不一致→額外跑一次 SWIFT_STRICT_CONCURRENCY=complete 的 build」對本專案是
  #     no-op（R1 F2：project.pbxproj 兩個 build config 的 SWIFT_VERSION 已是 6.0，語言模式本身
  #     就隱含 complete 且是 error；`swiftc` 對照 v6／v6+complete／v5／v5+complete 四組診斷逐字
  #     相同）——那個旗標分不出「本機工具鏈」跟「CI 工具鏈」，等於每次 push 白付一次全量重編、
  #     診斷卻是零。真正能讓本機重現 CI 那個工具鏈的診斷嚴格度，只有真的換掉 xcodebuild 用的
  #     工具鏈：pin 的 Xcode 若本機有裝（預設 `/Applications/Xcode_<pin>.app`，可用
  #     XCODE_APPS_DIR 覆寫路徑；已經是目前 xcode-select 選定版本的情況會在下面比對時直接顯示
  #     一致，不需要另外接 DEVELOPER_DIR），整支 push-gate 剩下的 xcodebuild 呼叫（SPM 解析／
  #     test）全部改用它的 DEVELOPER_DIR——這才是真的讓「8b7a0fa 本機轉紅」成立的做法。沒裝就
  #     只印一行警告＋安裝指引，不再跑那個沒有意義的替代 build（R1 F3 隨之自然解——沒有
  #     build-only 步驟需要顧慮是否佔用以 UDID 為鍵的模擬器鎖）。
  if [ ! -f .xcode-version ]; then
    echo "✗ push gate：缺 .xcode-version，CI 會紅（ci job 的 xcode-select 步驟讀不到單一來源）。" >&2
    exit 1
  fi
  xcode_pin="$(tr -d '[:space:]' < .xcode-version)"
  xcode_apps_dir="${XCODE_APPS_DIR:-/Applications}"
  xcode_pinned_dev_dir="${xcode_apps_dir}/Xcode_${xcode_pin}.app/Contents/Developer"
  if [ -d "$xcode_pinned_dev_dir" ]; then
    export DEVELOPER_DIR="$xcode_pinned_dev_dir"
    echo "→ push gate：pin 的 Xcode ${xcode_pin}（${xcode_pinned_dev_dir}）本機已安裝，本次 push gate 剩下的 xcodebuild 全部改用此版本執行（與 CI 對齊）"
  else
    local_xcode_ver="$(xcodebuild -version | awk 'NR==1{print $2}')"
    if [ "$local_xcode_ver" != "$xcode_pin" ]; then
      echo "⚠ push gate：Xcode 主次版號不一致（本機 ${local_xcode_ver}／.xcode-version 指定 ${xcode_pin}），且本機未安裝 pin 版本（找不到 ${xcode_pinned_dev_dir}）——本機驗證的嚴格度可能與 CI 不同。可執行 \`xcodes install ${xcode_pin}\` 或至 https://developer.apple.com/download/all/ 下載安裝後再 push。" >&2
    else
      echo "→ push gate：Xcode 主次版號一致，略過對齊（本機／.xcode-version 皆 ${local_xcode_ver}）"
    fi
  fi

  # LS-205：`.ios-runtime` 是本機與 CI 共用的模擬器 runtime 單一來源（比照 `.xcode-version`
  # 同款 fail-closed——缺檔代表下面「印出 pinned 版本」這件事本身就做不到，CI 的對應步驟
  # 也讀不到，寧可本機先擋）。detect-simulator.sh 自己另外讀這個檔決定建機／既有機比對的
  # fail-open 邏輯（見該腳本），這裡只用來組出下面的可見化那一行。
  if [ ! -f .ios-runtime ]; then
    echo "✗ push gate：缺 .ios-runtime，CI 會紅（ci job 對應步驟讀不到單一來源；LS-205）。" >&2
    exit 1
  fi
  ios_runtime_pin="$(tr -d '[:space:]' < .ios-runtime)"

  if dest=$(bash "$(git rev-parse --show-toplevel)/scripts/gates/detect-simulator.sh"); then
    :
  else
    ds_rc=$?
    # LS-236：detect-simulator.sh 自己也會做一次殘留 xcodebuild 檢查（exit 2）；牠已經把 ⚠ 診斷印到
    # stderr 了，這裡只需要原樣轉發 exit code，不要疊加一句無關的「模擬器偵測失敗」蓋過去。
    [ "$ds_rc" = 2 ] && exit 2
    echo "✗ push gate：模擬器偵測失敗。" >&2
    exit 1
  fi
  # LS-83 R2 F1：真正會併發撞台的是「執行 xcodebuild test」這一段，不是 detect-simulator.sh 印字那幾行
  # （R1 把鎖包在那裡等於沒鎖——鎖早釋放了，兩個 worktree 退回共用機時 xcodebuild 照樣同時打上去）。
  # 以 destination 帶的 UDID 為鍵包住整段 xcodebuild test：專屬機彼此 UDID 不同、鎖從不競爭；
  # 退回共用第一台時多個 worktree 才會真的排隊序列跑。
  sim_udid=$(printf '%s' "$dest" | sed -n 's/.*id=//p')
  [ -n "$sim_udid" ] || { echo "✗ push gate：解不出 destination 的 UDID（${dest}）。" >&2; exit 1; }
  # LS-100：模擬器用完必關——不論下面的 test 跑成功、跑失敗、或整支 push gate 途中被中斷，都要關掉這次
  # 用到的模擬器；機器空跑浪費資源，也會讓下一個 agent／patrol.sh 誤判「已有人在用」。用 EXIT trap 做
  # （涵蓋失敗：set -e 觸發的 exit 一樣算 EXIT，且涵蓋腳本本身之後任何一步失敗）；INT／TERM 另外顯式
  # trap 成 `exit <code>`——同 scripts/ops/simulator-lock.sh 檔頭理由，訊號不保證會讓還在等前景指令的
  # bash 立刻觸發 EXIT trap，顯式接成 exit 才可靠。KEEP_SIMULATOR=1 可跳過（除錯時想留著看畫面）。
  #
  # PR #164 R1 F1：只關「本 worktree 專屬機」，不分青紅皂白關掉 detect-simulator.sh:125 退回的共用
  # 第一台——共用機路徑上多個 worktree 可能拿到同一顆 UDID，鎖只包住下面「執行 xcodebuild test」那
  # 一段，EXIT trap 原本要等本腳本剩下的第 3～7 步（真環境好幾秒）跑完才觸發，那時鎖早已釋放：A 跑完自己
  # 剩下的 gate、trap 觸發關機時，B 可能正拿著同一顆共用機在鎖內跑測試，會被 A 關掉（stub 重現的時間
  # 軸見 PR #164 R1 F1）。LS-65：第 3～7 步已前移到本步驟之前執行，trap 觸發前不再等它們——只剩下面
  # 視 diff 而定的 LS-95 點擊目標量測（未觸發時幾乎是鎖一釋放就觸發），窗口因此大幅縮小，但不是歸零
  # （仍可能與其他 worktree 的鎖持有時間重疊）；共用機不設 trap、以及下面「shutdown 前查鎖目錄是否仍
  # 在」這第二道防線都仍然必要，不能因為窗口縮小就拿掉。設 trap 前先查這顆 UDID 對應的裝置名稱，只有
  # 專屬機（`<票號>-<機型>`，含主 checkout 用的 `main-`）才設；共用機／R1 F2 提到的 demo-* 常駐機都落在下面 pattern 之外，不設
  # trap、不關。第二道防線：即使是專屬機，shutdown 前若鎖目錄仍在就跳過並印一行——不在 trap 內重新
  # 取鎖，中斷情境下持鎖的子行程可能還活著，重新取鎖會卡到 simulator-lock.sh 的 timeout（該腳本檔頭
  # 理由）。
  # I2：鎖目錄路徑可用 SIMULATOR_LOCK_DIR 覆寫（自測用；預設仍是 /tmp/simulator-lock-<udid>），讓多份
  # push-gate.test.sh 併行時各自用 mktemp -d 出來的路徑，不會互刪對方的鎖目錄。
  sim_lock_dir="${SIMULATOR_LOCK_DIR:-/tmp/simulator-lock-${sim_udid}}"
  # LS-236：開跑前偵測同一顆 UDID 是否有殘留 xcodebuild（Bash 工具 timeout 600000 截斷後的自動背景化
  # 不會殺掉子行程，殘留會跟這裡即將執行的 xcodebuild test 搶同一台模擬器——LS-166 R2／LS-217 R4 兩起
  # 事故）。帶 sim_lock_dir 讓它能分辨「另一個呼叫合法持有鎖、正在排隊／執行中」（放行，交給下面的
  # simulator-lock.sh 自然序列化）與「真的沒有鎖保護的殘留」（exit 2 拒跑，`set -e` 下直接中止本腳本，
  # 不進入下面的 shutdown trap 設定，避免誤關別人正在用的模擬器）。PUSH_GATE_ALLOW_STALE_XCODEBUILD=1
  # 逃生口。detail 見 scripts/gates/stale-xcodebuild-check.sh 檔頭；自測見該腳本的 .test.sh。
  bash "$(git rev-parse --show-toplevel)/scripts/gates/stale-xcodebuild-check.sh" "$sim_udid" "$sim_lock_dir"
  # LS-205：名稱與所在 OS 分節一次查出來——下面「可見化」那行與 KEEP_SIMULATOR 判斷（原本各自
  # 查一次 sim_name）共用同一次 xcrun 呼叫，移到 KEEP_SIMULATOR 判斷之前變成無條件執行。
  sim_info=$(xcrun simctl list devices available 2>/dev/null | awk -v u="$sim_udid" '
    /^-- iOS / { os = $0; sub(/^-- iOS /, "", os); sub(/ --$/, "", os); next }
    { line = $0
      udid = line
      sub(/^[^(]*\(/, "", udid)
      sub(/\).*/, "", udid)
      if (udid != u) next
      nm = line
      sub(/^[ \t]*/, "", nm)
      sub(/ *\(.*/, "", nm)
      printf "%s\t%s", nm, os
      exit
    }
  ')
  sim_name=$(printf '%s' "$sim_info" | cut -f1)
  sim_ios_ver=$(printf '%s' "$sim_info" | cut -f2)
  echo "→ push gate：simulator: ${sim_name:-?} ${sim_udid} iOS ${sim_ios_ver:-?}（pinned ${ios_runtime_pin}）"
  if [ "${KEEP_SIMULATOR:-0}" != 1 ]; then
    if [[ "$sim_name" =~ ^(LS-[0-9]+|main)- ]]; then
      shutdown_dedicated_simulator() {
        if [ -d "$sim_lock_dir" ]; then
          echo "→ push gate：${sim_lock_dir} 仍在，跳過 shutdown ${sim_udid}（可能有其他呼叫使用中）" >&2
          return 0
        fi
        xcrun simctl shutdown "$sim_udid" >/dev/null 2>&1 || true
      }
      trap shutdown_dedicated_simulator EXIT
      trap 'exit 130' INT
      trap 'exit 143' TERM
    else
      echo "→ push gate：模擬器 ${sim_udid}（${sim_name:-未知裝置}）非本 worktree 專屬機，跳過 shutdown（避免關掉共用機／demo 常駐機，PR #164 R1 F1／F2）" >&2
    fi
  fi
  # LS-56：fresh worktree 首次 SPM 解析偶發瞬斷（xcodebuild「Could not resolve package
  # dependencies / Couldn't check out revision」，重跑即過——LS-54 back-merge 實測）。先單獨
  # 解析一次、失敗隔 10 秒再重試一次：LS-56 自己的首次 push 實測「立刻重試」3 秒後仍紅、
  # 隔一陣子再跑就綠，所以退避要有；解析步驟很快，不必把整套 test 重跑（也不會順手蓋掉
  # 真正的測試 flaky）。重試那次不帶 -quiet，再紅時才看得到是哪個 package 為什麼 checkout 失敗。
  if ! xcodebuild -resolvePackageDependencies -scheme "$XCODE_SCHEME" -quiet; then
    echo "⚠ push gate：SPM 解析失敗，10 秒後重試一次…" >&2
    sleep 10
    xcodebuild -resolvePackageDependencies -scheme "$XCODE_SCHEME"
  fi
  # LS-199：unit tests 看門狗。來源 LS-197 R2 push：測試宿主 app 啟動即 crash（`SupabaseClientFactory.makeClient()`
  # 的 XCTest 偵測 assert——XCTest 未注入、runner 沒連上），之後 xcodebuild 0% CPU 掛 28 分鐘，agent 只能乾等
  # 「背景 push 完成通知」，orchestrator 人工 kill 重跑即過（環境性 flake）。任何 lane 的 push 都走這條 gate，
  # 一卡就是整條 lane 停擺。兩條中止路徑：
  #   (1) 逾時：PUSH_GATE_XCODEBUILD_TIMEOUT_MIN（預設 25 分）；PUSH_GATE_XCODEBUILD_TIMEOUT_SEC 秒級覆寫（自測用）。
  #   (2) 早期偵測：xcodebuild 自己的輸出（-quiet 下掛住時什麼都不印）或本 worktree 的 xcresult session log
  #       （Xcode 在測試進行中把 Session-*.log 寫在 DerivedData/<專案>/Logs/Test/<xcresult>/Staging/ 底下、跑完才
  #       打包收掉；掛住的 run 就一直留在那裡——LS-197 的「Handling Crash: … Dropping test runner session call …
  #       because the test runner hasn't connected yet」就在這份 log；健康的 run 同一份 log 會有每個
  #       `Test Case '-[…]' started.`，實測 xcresult 匯出確認）出現 `test runner hasn't connected yet`／
  #       `Handling Crash:`／`Early unexpected exit` 任一樣式，之後 PUSH_GATE_CRASH_GRACE_SEC（預設 60）秒內兩處都
  #       沒有任何 `Test Case '-[` 開始 → 視為宿主 crash，不等到逾時。
  # session log 只認 info.plist 的 WorkspacePath 落在本 repo 根之下的 DerivedData 目錄（Xcode 為每個專案路徑各建
  # 一個 `LittleSprout-<hash>/`，info.plist 記 `<repo>/LittleSprout.xcodeproj`），且檔案須晚於看門狗啟動——多 worktree
  # 併發 push 是常態，拿整個 DerivedData 最新一份會把別票的 crash 誤判成自己的：對方 crash 時本 worktree 可能還在
  # 編譯，60 秒內看不到 test case 開始，殺掉的是一個健康的 run。對應不到目錄就只看 xcodebuild 輸出，診斷印「找不到」。
  # 中止流程：先抓 session log 尾（kill 之後 Staging 可能被收掉）→ 殺整棵行程樹（先收集子孫再 TERM、3 秒後 KILL
  # 殘留——先殺父會讓子孫被 launchd 收養、pgrep -P 再也找不到）→ 回收自己那把 simulator-lock（holder pid 是剛被殺
  # 的子孫才收；別人的鎖不動，讓上方 shutdown_dedicated_simulator 的「鎖仍在就跳過」照常保護共用機）→ 印診斷
  # （session log 尾 20 行、~/Library/Logs/DiagnosticReports 最新 LittleSprout*.ips 路徑與 exception／termination／
  # faultingThread 前三幀）＋「環境性 flake、建議 erase 後重跑」→ exit 124（timeout(1) 慣例，與 xcodebuild 測試
  # 失敗的 65 區分）；EXIT trap 照常關專屬機。CI（GITHUB_ACTIONS=true）有 workflow 級 timeout，不包看門狗。
  # 命令得放背景跑前景才能輪詢，而 bash 對背景命令預設忽略 SIGINT——使用者 Ctrl-C 只會打到本腳本、xcodebuild
  # 會活下來；看門狗期間把 INT／TERM 接成「先殺行程樹再 exit」，不留沒人管的 xcodebuild。完成與否看 rc 標記檔、
  # 不用 kill -0（未 wait 的子行程死了也是 zombie、kill -0 照樣成功）。
  wd_timeout_sec="${PUSH_GATE_XCODEBUILD_TIMEOUT_SEC:-}"
  wd_timeout_min="${PUSH_GATE_XCODEBUILD_TIMEOUT_MIN:-25}"
  wd_grace_sec="${PUSH_GATE_CRASH_GRACE_SEC:-60}"
  for wd_v in "$wd_timeout_min" "$wd_grace_sec" "${wd_timeout_sec:-1}"; do
    case "$wd_v" in ''|0|*[!0-9]*)
      echo "✗ push gate：PUSH_GATE_XCODEBUILD_TIMEOUT_MIN／PUSH_GATE_XCODEBUILD_TIMEOUT_SEC／PUSH_GATE_CRASH_GRACE_SEC 須為正整數（得到「${wd_v}」）" >&2
      exit 1 ;;
    esac
  done
  [ -n "$wd_timeout_sec" ] || wd_timeout_sec=$((wd_timeout_min * 60))
  wd_crash_re="test runner hasn't connected yet|Handling Crash:|Early unexpected exit"
  wd_repo_root=$(pwd -P)
  wd_pid=
  wd_descendants() { local c; for c in $(pgrep -P "$1" 2>/dev/null); do printf '%s ' "$c"; wd_descendants "$c"; done; }
  wd_kill_tree() {   # $1＝根 pid；設 wd_killed_pids（含根）；回傳時整棵樹已 TERM、殘留已 KILL
    local p alive i more
    wd_killed_pids="$1 $(wd_descendants "$1")"
    kill -TERM $wd_killed_pids 2>/dev/null || true
    for i in 1 2 3 4 5 6; do
      alive=0
      for p in $wd_killed_pids; do [ "$p" = "$1" ] && continue; kill -0 "$p" 2>/dev/null && alive=1; done
      [ "$alive" -eq 0 ] && break
      sleep 0.5
    done
    # LS-205（LS-96 池項 37a390d0 (3)）：TERM 之後、KILL 之前重新收集一次子孫——上面等待的 0～3 秒內，
    # 還沒死透的行程仍可能繼續 fork 新的子孫（例如收到 TERM 後才開始跑清理流程、清理過程中又起了一個
    # helper 行程），只用「送出 TERM 前那一刻」收集到的舊清單去 KILL 會漏殺這些晚生的子孫。
    # 只從根（$1）重走一次不夠：中間層沒接 trap 的行程（例如這裡的 xcodebuild 假身）一收到 TERM 就
    # 立刻死透，讓底下還活著、真的接了 trap 的行程（例如測試腳本本身）失去父行程、被 launchd 收養——
    # `pgrep -P "$1"` 的鏈路在半路就斷了，從根重新遞迴永遠到不了斷鏈之後才出生的新孫行程。改成對
    # **目前已知的每一個 pid**（不只根）各自再問一次 `pgrep -P`——這些 pid 在第一輪就已經藉由明確點名
    # `kill -TERM` 收過訊號，即使斷鏈也不影響「直接查它自己的子行程」這件事。
    # merge-review R1 m2（PLAUSIBLE）：這裡查的是「TERM 之後最多 3 秒」的舊 pid，理論上其中已經死透
    # 的那些若被 OS 回收給無關行程，`wd_descendants` 會查到那個無關行程的子孫、混進 KILL 名單。先
    # `kill -0` 確認還活著才查它的子孫——死透的 pid 本來就不會再有「我們自己的」子孫，跳過它不影響
    # 正確性，還順便避開這個 TOCTOU。沒有進一步比對 `ps -o lstart`（行程起始時間）核對身分：macOS pid
    # 空間近 10 萬、這裡的視窗只有 `kill -0` 那一行到 `wd_descendants` 實際查詢完成之間（同一次迴圈
    # 迭代內，微秒等級），比 reviewer 指出的原本 3 秒視窗又窄了幾個數量級，額外複雜度（存活時間需要
    # 在第一輪 TERM 前就先記錄、KILL 前再比對）換來的邊際效益不成比例。
    more=
    for p in $wd_killed_pids; do kill -0 "$p" 2>/dev/null && more="$more $(wd_descendants "$p")"; done
    wd_killed_pids="$wd_killed_pids $more"
    kill -KILL $wd_killed_pids 2>/dev/null || true
  }
  wd_session_logs() {   # 本 worktree 專案的 DerivedData 內、晚於看門狗啟動的 Staging Session-*.log，每行一個
    local d
    for d in "$HOME"/Library/Developer/Xcode/DerivedData/*/; do
      [ -f "${d}info.plist" ] || continue
      # LS-205（LS-96 池項 37a390d0 (1)）：改用 -qE 精確比對「WorkspacePath 落在本 repo 根之下的
      # .xcodeproj／.xcworkspace」，不是純字首 -qF——原本的字首比對從**主 checkout**跑 push gate
      # 時，會把「主 checkout 路徑」當成所有 worktree 路徑的字首命中（worktree 慣例上放在主 checkout
      # 底下的 .claude/worktrees/ 內），所有 worktree 的 DerivedData session log 都會被誤判成自己的。
      grep -qE "<string>${wd_repo_root}/[^/<]*\.xc(odeproj|workspace)<" "${d}info.plist" 2>/dev/null || continue
      # `|| true`：Logs/Test 在第一個測試 session 開始前還不存在，find 非 0 會讓 set -e 把這個掃描子殼整個結束
      find "${d}Logs/Test" -path '*.xcresult/Staging/*' -name 'Session-*.log' -newer "$wd_stamp" 2>/dev/null || true
    done
  }
  wd_latest_session_log() {
    local list; list=$(wd_session_logs)
    [ -n "$list" ] || return 0
    printf '%s\n' "$list" | tr '\n' '\0' | xargs -0 ls -t 2>/dev/null | head -n 1
  }
  wd_hit() {   # $@＝grep 旗標＋樣式；掃 xcodebuild 輸出與每份 session log，任一命中即 0
    local f
    grep -q "$@" "$wd_log" 2>/dev/null && return 0
    while IFS= read -r f; do
      [ -n "$f" ] && grep -q "$@" "$f" 2>/dev/null && return 0
    done < <(wd_session_logs)
    return 1
  }
  wd_run() {   # $@＝要包的命令；正常結束回傳其 exit code；逾時／宿主 crash → 殺樹、收鎖、印診斷、exit 124
    if [ "${GITHUB_ACTIONS:-}" = true ]; then "$@"; return; fi
    local started now crash_at= wd_reason= wd_rc session_log= session_tail= holder= ips=
    wd_tmp=$(mktemp -d); wd_log="$wd_tmp/xcodebuild.log"; wd_stamp="$wd_tmp/stamp"
    : > "$wd_log"; touch "$wd_stamp"
    echo "→ push gate：unit tests 看門狗啟用（逾時 ${wd_timeout_sec} 秒；宿主 crash 樣式後 ${wd_grace_sec} 秒無 test case 開始即中止；LS-199）"
    ( wd_rc=0; "$@" || wd_rc=$?; echo "$wd_rc" > "$wd_tmp/rc" ) > >(tee -a "$wd_log") 2>&1 &
    wd_pid=$!
    trap '[ -n "$wd_pid" ] && wd_kill_tree "$wd_pid"; exit 130' INT
    trap '[ -n "$wd_pid" ] && wd_kill_tree "$wd_pid"; exit 143' TERM
    started=$(date +%s); now=$started
    while [ ! -f "$wd_tmp/rc" ]; do
      sleep 1
      now=$(date +%s)
      if [ $((now - started)) -ge "$wd_timeout_sec" ]; then wd_reason=逾時; break; fi
      if [ -z "$crash_at" ] && wd_hit -E "$wd_crash_re"; then
        crash_at=$now
        echo "⚠ push gate：xcodebuild 輸出／session log 出現宿主 crash 樣式，${wd_grace_sec} 秒內沒有 test case 開始就中止…" >&2
      fi
      if [ -n "$crash_at" ]; then
        if wd_hit -F "Test Case '-["; then
          echo "→ push gate：已看到 test case 開始，取消宿主 crash 判定" >&2
          crash_at=
        elif [ $((now - crash_at)) -ge "$wd_grace_sec" ]; then
          wd_reason="宿主 crash"; break
        fi
      fi
    done
    if [ -z "$wd_reason" ]; then
      wait "$wd_pid" 2>/dev/null || true
      wd_rc=$(cat "$wd_tmp/rc"); wd_pid=
      rm -rf "$wd_tmp"
      return "$wd_rc"
    fi
    session_log=$(wd_latest_session_log)
    [ -n "$session_log" ] && session_tail=$(tail -n 20 "$session_log" 2>/dev/null)
    wd_kill_tree "$wd_pid"
    wait "$wd_pid" 2>/dev/null || true
    wd_pid=
    if [ -f "$sim_lock_dir/holder" ]; then
      holder=$(sed -n 's/^pid=//p' "$sim_lock_dir/holder" 2>/dev/null)
      case " $wd_killed_pids " in
        *" ${holder:-NONE} "*)
          if ! kill -0 "$holder" 2>/dev/null; then
            rm -rf "$sim_lock_dir"
            echo "→ push gate：回收看門狗中止後殘留的 simulator-lock（持有者 pid ${holder} 已被殺；${sim_lock_dir}）" >&2
          fi ;;
      esac
    fi
    echo "✗ push gate：unit tests ${wd_reason}（xcodebuild 已跑 $((now - started)) 秒、看門狗上限 ${wd_timeout_sec} 秒），已中止並殺掉整棵行程樹（LS-199）" >&2
    if [ -n "$session_log" ]; then
      echo "  最近的 xcresult session log 尾 20 行：${session_log}" >&2
      printf '%s\n' "$session_tail" | sed 's/^/    /' >&2
    else
      echo "  找不到本次的 xcresult session log（~/Library/Developer/Xcode/DerivedData/<本 worktree 專案>/Logs/Test/*.xcresult/Staging/**/Session-*.log，且須晚於看門狗啟動）" >&2
    fi
    # `|| true`：沒有任何 .ips 時 ls 非 0，pipefail 會讓這個賦值在 set -e 下直接結束腳本、診斷全沒印（自測 ㉙）。
    # 新舊判斷用 find -newer 而不是 [ -nt ]：bash 3.2（/bin/bash，pre-push hook 用的殼）的 -nt 只比到秒。
    ips=$(ls -t "$HOME"/Library/Logs/DiagnosticReports/LittleSprout*.ips 2>/dev/null | head -n 1 || true)
    if [ -n "$ips" ]; then
      if [ -n "$(find "$ips" -newer "$wd_stamp" 2>/dev/null)" ]; then
        echo "  最新 crash report：${ips}" >&2
      else
        echo "  最新 crash report：${ips}（早於本次看門狗啟動，可能不是這次的）" >&2
      fi
      python3 - "$ips" <<'PY' 2>&1 | sed 's/^/    /' >&2 || true
import json, sys
path = sys.argv[1]
try:
    with open(path, encoding="utf-8", errors="replace") as fh:
        head, _, body = fh.read().partition("\n")
    hdr = json.loads(head)
    rep = json.loads(body)
except Exception as e:  # 檔案格式不如預期就只報原因，不讓診斷本身炸掉
    print("（無法解析 .ips：%s）" % e)
    sys.exit(0)
print("時間 %s  app %s %s" % (hdr.get("timestamp", "?"), hdr.get("app_name", "?"), hdr.get("app_version", "?")))
exc = rep.get("exception") or {}
print("exception：%s (%s) codes=%s" % (exc.get("type", "?"), exc.get("signal", "?"), exc.get("codes", "?")))
term = rep.get("termination") or {}
print("termination：%s %s %s" % (term.get("namespace", "?"), term.get("code", "?"), term.get("indicator", "")))
ft = rep.get("faultingThread")
threads = rep.get("threads") or []
images = rep.get("usedImages") or []
if isinstance(ft, int) and 0 <= ft < len(threads):
    print("faultingThread：%d（前三幀）" % ft)
    for i, fr in enumerate((threads[ft].get("frames") or [])[:3]):
        idx = fr.get("imageIndex")
        img = images[idx].get("name", "?") if isinstance(idx, int) and 0 <= idx < len(images) else "?"
        loc = " %s:%s" % (fr.get("sourceFile"), fr.get("sourceLine")) if fr.get("sourceFile") else ""
        print("  #%d %s %s%s" % (i, img, fr.get("symbol", "?"), loc))
else:
    print("faultingThread：無")
PY
    else
      echo "  找不到 crash report（~/Library/Logs/DiagnosticReports/LittleSprout*.ips）" >&2
    fi
    echo "  可能是環境性 flake（LS-197 同型：宿主 app 啟動即 crash、runner 沒連上），建議先 xcrun simctl erase ${sim_udid} 再重跑 git push；重跑仍紅再依上面的摘要修 code" >&2
    rm -rf "$wd_tmp"
    exit 124
  }

  echo "→ push gate：執行 unit tests（scheme: ${XCODE_SCHEME}, destination: ${dest}）…"
  # LS-54 N8：與 CI 一致，明確序列執行（MockURLProtocol 全域 handler 不可平行）
  # LS-83 R2 F1：整段包進 simulator-lock.sh，鍵＝目的地 UDID（scripts/ops/simulator-lock.sh 檔頭注解）
  # LS-95：明確帶 -only-testing:LittleSproutTests——scheme 新增了 LittleSproutUITests
  # target（≥44pt 點擊目標 gate）之後，不帶篩選的話這裡會連 UI test 一起跑，讓每次 push
  # 都多付一次開 app 的成本；UI test 是否要跑另外由下面的 tap-target-check.sh 依 Features/
  # diff 決定，此處維持原本只跑 unit tests 的範圍與耗時不變。
  # LS-199：整段交給上方 wd_run 看門狗（背景執行＋輪詢；命令本身不變）。
  run_unit_tests() {
    bash "$(git rev-parse --show-toplevel)/scripts/ops/simulator-lock.sh" --dir "$sim_lock_dir" -- \
      xcodebuild test \
      -scheme "$XCODE_SCHEME" \
      -destination "$dest" \
      -only-testing:LittleSproutTests \
      -parallel-testing-enabled NO \
      -quiet
  }
  wd_run run_unit_tests

  # LS-95：≥44pt 點擊目標機械 gate。Swift diff 含 Features/ 或 DesignSystem/ 才跑（COLLABORATION
  # §4／§7）——非 UI 票的 Swift 變更（例如只動 Services/／Models/）不需要多付一次 XCUITest 開 app
  # 的成本。merge-review R1 m1：點擊區 padding 的 token（`AppSpacing`）與共用按鈕元件
  # （`PrimaryButton`／`AuthButtons`／`Pill`）都住在 `DesignSystem/`，只改那裡（例如把
  # `AppSpacing.item` 調小）原本不會觸發本機這一步——CI 的 `ci` job 無條件跑會兜住，但本機這裡
  # 該一併認列，不要讓「UI 票」的定義漏掉點擊區 token 的來源。復用第 5／7 步同一套方向矩陣
  # （hotfix/* 對 origin/main，其餘對 origin/development）；保護分支與 detached HEAD 跳過；找不到
  # target ref 就不跑（跟第 0b 步一致，這裡不是正確性把關，找不到就略過，不新增一個「找不到 ref」
  # 的失敗模式）。
  tap_target_branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo DETACHED)
  case "$tap_target_branch" in
    main|test|development|DETACHED) ;;
    *)
      case "$tap_target_branch" in hotfix/*) tap_target_base=origin/main ;; *) tap_target_base=origin/development ;; esac
      if git rev-parse -q --verify "$tap_target_base" >/dev/null; then
        tap_target_diff=$(git diff --name-only "$tap_target_base"...HEAD)
        if printf '%s\n' "$tap_target_diff" | grep -qE '(^|/)(Features|DesignSystem)/'; then
          echo "→ push gate：Swift diff 含 Features/ 或 DesignSystem/，執行 ≥44pt 點擊目標 gate（LS-95）…"
          bash "$(git rev-parse --show-toplevel)/scripts/ops/simulator-lock.sh" --dir "$sim_lock_dir" -- \
            bash "$(git rev-parse --show-toplevel)/scripts/gates/tap-target-check.sh" "$sim_udid" "$XCODE_SCHEME"
        fi

        # LS-209：iPad（regular 寬度）回歸的正式把關是 CI 的 ci-ipad job（票文範圍 3；本機通常沒有 CI 同版
        # runtime／機型，跑不出可信結果）。這裡只是 best-effort 補跑：diff 檔名含 IPad／Regular，或改到某個
        # `*IPadTests` 類別對應的 SUT（用 list-ipad-tests.sh 產生的整類別清單去掉 `IPadTests` 字尾猜檔名，如
        # `SettingsViewIPadTests` → `SettingsView.swift`）才觸發；本機找不到「iPad Air 11-inch (M3)」模擬器
        # 或 CI 同版 runtime（`.ios-runtime`）就印 ⚠ fail-open、不擋 push（同 LS-205 對 runtime 缺版的處理
        # 精神——這裡不是正確性紅線，正確性交給 CI required check `ci-ipad`）。
        ipad_list=$(bash "$(git rev-parse --show-toplevel)/scripts/gates/list-ipad-tests.sh" 2>/dev/null) || ipad_list=
        if [ -n "$ipad_list" ]; then
          ipad_sut_re=$(printf '%s\n' "$ipad_list" | awk -F/ 'NF==2{b=$2; sub(/IPadTests$/,"",b); if (b!="") print b}' | sed 's/[.[\*^$/]/\\&/g' | paste -sd'|' -)
          ipad_trigger=0
          printf '%s\n' "$tap_target_diff" | grep -qE '(IPad|Regular)' && ipad_trigger=1
          if [ "$ipad_trigger" -eq 0 ] && [ -n "$ipad_sut_re" ] && printf '%s\n' "$tap_target_diff" | grep -qE "(^|/)(${ipad_sut_re})\\.swift$"; then
            ipad_trigger=1
          fi
          if [ "$ipad_trigger" -eq 1 ]; then
            echo "→ push gate：diff 含 IPad／Regular 或其 SUT，嘗試本機跑一次 iPad 回歸測試（LS-209，best-effort；CI ci-ipad job 為正式把關）…"
            ios_runtime_pin=
            [ -f .ios-runtime ] && ios_runtime_pin=$(tr -d '[:space:]' < .ios-runtime)
            # merge-review R1 m3：literal 機型名「iPad Air 11-inch (M3)」比對在本機（唯一開發機）覆蓋率是 0——
            # 本機既有的 iPad 專屬機一律是 qa-* 前綴＋機型 slug（去空白／括號，如 `qa-test-iPadAir11M3`），
            # 沒有任何一台叫原生機型名。改成「literal 機型名」或「名稱含 slug」兩者皆可命中，同一台機器兩種
            # 命名都認得到，覆蓋現有 qa-* 慣例；UDID 一律抓標準 8-4-4-4-12 十六進位格式，不能用「取最外層括號
            # 內容」——機型名本身就帶括號，naive 取括號會把 "M3" 誤判成 UDID（自測 ㊴ 抓到）。
            # LS-211 I-a（來源 LS-96 池項 edbc460c）：slug 比對原本對「含 iPadAir11M3」不分青紅皂白全收，
            # 會命中 qa-*／demo-* 這類共用／demo 常駐機（今日只是被 runtime pin 意外擋掉，PLAUSIBLE）——
            # 這些不是本票（或主 checkout）的專屬機，被這段 best-effort 拉去跑一次 xcodebuild test 有跟其他
            # agent／QA 手上正在用的機器互踩的風險。改用與 :349 iPhone 專屬機判定同一套慣例：只認「未改名的
            # 預設機型名」（新建但沒改過名字的模擬器，line 直接以 literal 機型名開頭）或「本票／主 checkout
            # 專屬機命名」（`<票號>-`／`main-` 開頭），qa-*／demo-* 等其他前綴一律不算。
            ipad_ticket=$(printf '%s' "$tap_target_branch" | sed -nE 's#^(feature|fix|hotfix)/(LS-[1-9][0-9]*)-.*#\2#p')
            ipad_udid=$(xcrun simctl list devices available 2>/dev/null | awk -v pin="$ios_runtime_pin" -v ticket="$ipad_ticket" '
              /^-- iOS / { os=$0; sub(/^-- iOS /,"",os); sub(/ --$/,"",os); next }
              /iPad Air 11-inch \(M3\)|iPadAir11M3/ {
                line=$0
                is_default = (line ~ /^[ \t]*iPad Air 11-inch \(M3\) \(/)
                is_ticket = (ticket != "" && line ~ ("^[ \t]*" ticket "-"))
                is_main = (line ~ /^[ \t]*main-/)
                if (!is_default && !is_ticket && !is_main) next
                if (pin != "" && os != pin) next
                if (match(line, /[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}/)) {
                  print substr(line, RSTART, RLENGTH); exit
                }
              }
            ')
            if [ -z "$ipad_udid" ]; then
              echo "⚠ push gate：本機找不到「iPad Air 11-inch (M3)」（或名稱含 iPadAir11M3 的專屬機）模擬器${ios_runtime_pin:+（iOS ${ios_runtime_pin}）}，略過本機 iPad 測試（fail-open，同 LS-205 runtime 缺版處理；CI ci-ipad job 為正式把關）"
            else
              # LS-236：同一顆 UDID 的殘留 xcodebuild 防護，同上方 sim_udid 那段理由——iPad best-effort
              # 測試用的是另一台專屬機（ipad_udid），一樣可能有截斷後的自動背景化殘留；這段沿用同一個
              # sim_lock_dir（下面 run_ipad_best_effort 也是用它包 xcodebuild），合法持有中一樣放行。
              bash "$(git rev-parse --show-toplevel)/scripts/gates/stale-xcodebuild-check.sh" "$ipad_udid" "$sim_lock_dir"
              ipad_only_args=()
              while IFS= read -r t; do [ -n "$t" ] && ipad_only_args+=("-only-testing:${t}"); done <<< "$ipad_list"
              # merge-review R1 m2：本機 UI test 掛住／宿主 crash 是本 repo 有前科的失敗模式（LS-197／LS-199）；
              # unit tests 那段已包進 wd_run 看門狗（:588），這段 iPad best-effort 原本沒包，一旦踩到就無限卡在
              # git push、沒有摘要也沒有自動釋放鎖。包一層即可，函式化才能當 wd_run 的參數。
              run_ipad_best_effort() {
                bash "$(git rev-parse --show-toplevel)/scripts/ops/simulator-lock.sh" --dir "$sim_lock_dir" -- \
                  xcodebuild test -scheme "$XCODE_SCHEME" -destination "platform=iOS Simulator,id=${ipad_udid}" \
                  "${ipad_only_args[@]}" -parallel-testing-enabled NO -quiet
              }
              wd_run run_ipad_best_effort
            fi
          fi
        fi
      fi
      ;;
  esac
  # LS-306 A1：整段（unit tests＋觸發時的 tap-target／iPad best-effort）走到這裡都沒有非 0 結束
  # （set -euo pipefail），才算「全綠」，寫入同 tree 快取。
  mkdir -p "$push_gate_cache_dir"
  : > "$push_gate_cache_file"
  fi
else
  echo "⚠ push gate：尚未建立 Xcode 專案，跳過 unit tests（Phase 0-1 完成後自動生效）"
fi

echo "✓ push gate 通過"
