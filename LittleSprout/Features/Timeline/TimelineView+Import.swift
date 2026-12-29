import SwiftUI

/// 「匯入舊照片」（LS-315）與空狀態——抽到獨立檔案，`TimelineView.swift` 才不會超過 SwiftLint `file_length`。
extension TimelineView {
    /// 接上 LS-303 的 PHPicker 批次匯入流程（任何入口預設不放相簿）。
    func startImport() {
        showsImportBatch = true
        // merge-review R2 M2：時間軸這條路徑上沒有任何人載過相簿清單（唯一填值來源
        // `AlbumsStore.refresh`／`loadMore` 只有 `AlbumsView` 呼叫）——冷啟動直接停在
        // 時間軸、沒逛過相簿 tab 就點「匯入」，整理頁每群的相簿選單只剩「不放相簿」。
        // R3（merge-review R2 m1／m2）：守門邏輯下沉到 `AlbumsStore.refreshIfEmpty(familyID:)`
        // （空且非 in-flight 才打）——`@Observable` 讓晚到的清單自動更新整理頁選單，不需要
        // 額外訂閱。
        if let familyID = familyStore.myFamily?.id {
            Task { await albumsStore.refreshIfEmpty(familyID: familyID) }
        }
    }

    /// R3（merge-review R2 M1）：`.importBatchFlow` 的 `uploadCoordinator` 引數解析——抽出成
    /// 純函式，讓「NoOp 只在 `importUploadCoordinator` 還沒建立好之前當保底」這件事可以用
    /// 型別斷言驗證（`TimelineImportUploadCoordinatorTests`），不必靠原始碼字串比對（同
    /// `AlbumsStoreTests.test_refreshIfEmpty_*` 取代原始碼字面守衛的理由——這裡一開始就換成
    /// 能做到行為測試的寫法）。
    static func resolveUploadCoordinator(_ real: AlbumImportUploadCoordinator?) -> ImportUploadCoordinator {
        real ?? NoOpImportUploadCoordinator()
    }

    /// `.task(id: familyStore.myFamily?.id)` 用（`TimelineView.swift`）——把 R3 新增的
    /// coordinator 建立塞進既有的那顆 `.task`，不另外疊一個（同一個 familyID 只需要跑一次）。
    /// guard 同 `AlbumDetailView.loadDetailStoreIfNeeded()` 既有寫法，避免同一個家庭時反覆
    /// 重建（`TimelineView` 是 tab-root，跟 `AlbumDetailView` 每次進場才建立一次不同壽命）。
    func refreshChildrenAndEnsureImportCoordinator(familyID: UUID) async {
        if importUploadCoordinator == nil {
            importUploadCoordinator = AlbumImportUploadCoordinator(
                familyID: familyID, mediaUploadService: mediaUploadService, albumsStore: albumsStore
            )
        }
        await childrenStore.refresh(familyID: familyID)
    }

    /// LS-328：搬自 `TimelineView.swift`（同檔頭理由，`TimelineView.swift` 已頂 SwiftLint
    /// `file_length` 上限，抽這支騰出空間給批次匯入 `onAppear`／`onDisappear` 兩行）——內容
    /// 本身未改動。不是 `private`：跨檔案 extension 存取層級，同 `importEntryButton`。
    ///
    /// merge-review R1 m1：`refreshState == .failure` 之前跟「還沒有回憶」共用同一個空狀態
    /// 文案——離線或 RPC 500 會被呈現成「你家還沒有內容」，且沒有重試入口。失敗時改顯示
    /// 錯誤訊息＋「重新載入」，跟 `DiaryDetailView` 的行內錯誤提示一致（同一套語彙：
    /// `$text-primary` ＋ circle-alert，不用 danger，見 brand skill 規則 8）。
    @ViewBuilder
    var emptyOrLoadingState: some View {
        switch timelineStore.refreshState {
        case .submitting:
            ProgressView()
                .frame(maxWidth: .infinity)
                .padding(.vertical, AppSpacing.section)
        case .failure(let error):
            VStack(spacing: AppSpacing.item) {
                HStack(spacing: AppSpacing.tight) {
                    Image(systemName: "exclamationmark.circle").appIconFrame(.small)
                    Text(error.userFacingMessage).appFont(.note)
                }
                .foregroundStyle(Color.lsTextPrimary)
                // merge-review R2-M2：同 `loadMoreTrigger` 的「重新載入」——label closure
                // 加 padding＋`contentShape`，不是裸 `Button(_:action:)`。merge-review R3
                // r3-m1：padding token 同上方 `loadMoreTrigger` 的理由，改用
                // `AppSpacing.item`（同 `SettingsView` 登出鈕），命中區 ≈52.3pt。
                Button {
                    Task {
                        guard let familyID = familyStore.myFamily?.id else { return }
                        await timelineStore.refresh(familyID: familyID, childID: selectedChildID)
                    }
                } label: {
                    Text("重新載入")
                        .appFont(.body, weight: .semibold)
                        .foregroundStyle(Color.lsAccent)
                        .padding(.vertical, AppSpacing.item)
                        .padding(.horizontal, AppSpacing.item)
                        .contentShape(Rectangle())
                }
            }
            .frame(maxWidth: .infinity)
        case .idle, .success:
            FeedEmptyState()
        }
    }
}

/// 還沒有任何回憶：不另外放按鈕，上方的 composer 卡就是入口。
private struct FeedEmptyState: View {
    var body: some View {
        VStack(spacing: AppSpacing.group) {
            Image(systemName: "photo.on.rectangle.angled")
                .font(.system(size: 36))
                .foregroundStyle(Color.lsAccent)
                .frame(width: 88, height: 88)
                .background(Color.lsAccentSoft, in: Circle())
                .accessibilityHidden(true)
            Text("這裡還沒有任何回憶")
                .appFont(.display, weight: .bold)
                .foregroundStyle(Color.lsTextPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("從一張照片、幾句話開始，\n家人都看得到。")
                .appFont(.body)
                .foregroundStyle(Color.lsTextSecondary)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.horizontal, AppSpacing.group)
        .padding(.vertical, AppSpacing.section)
    }
}
