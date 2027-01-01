import SwiftUI

/// 家庭動態（app 首頁，LS-126；LS-712 改成柔粉版）——`get_family_timeline` 的日記、相簿、照片、食物卡片，
/// 由新到舊單欄排列，日期寫在每張卡的作者列；上方是 composer 卡（加入照片／寫日記）、寶貝篩選。
/// iPad 也是一欄，置中、最寬 640。
struct TimelineView: View {
    let familyStore: FamilyStore
    let childrenStore: ChildrenStore
    let timelineStore: TimelineStore
    let diaryAPIClient: DiaryAPIClient
    let mediaUploadService: MediaUploadService
    /// LS-189：轉手往下傳到 `DiaryDetailView`（內容操作表：檢舉／封鎖／Owner 移除／刪除）；
    /// LS-218：留言 sheet（`CommentsSheetView`）內的留言列操作表（檢舉／封鎖）也用得到，這裡
    /// 一併直接用。
    let safetyAPIClient: SafetyAPIClient
    /// LS-218：留言 sheet 用——`InteractionRow.onOpenComments` 開出的 `CommentsSheetView`。
    let commentAPIClient: CommentAPIClient

    @State private var selectedChildID: UUID?
    /// 從哪一顆按鈕進編輯器：決定標題、欄位順序、要不要先開相簿選擇器。
    @State private var editorEntry: DiaryEditorEntry?
    /// LS-218：`InteractionRow.onOpenComments`（三種卡片共用）開出的留言 sheet 目標——見
    /// `TimelineView+Comments.swift`（`commentsSheetHost`／`openComments(kind:refId:)`）。不是
    /// `private`：跨檔案 extension 需要 `$commentsSheetTarget`，同 `apiClient` 在
    /// `TimelineStore` 的既有存取層級理由。
    @State var commentsSheetTarget: CommentsSheetTarget?
    @State private var peopleRefreshedAt: Date?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.foodAPIClient) var foodAPIClient  // LS-383：食物卡目的地用，見 `TimelineView+Food.swift`

    /// 家庭與寶貝篩選任一改變都要重新整理時間軸——合成單一 Hashable key，避免家庭
    /// 未變、只是切換寶貝篩選時多打一次 `childrenStore.refresh`（那支另外用自己的
    /// `.task(id:)` 只綁 familyID，見下）。
    private struct TimelineRefreshKey: Hashable {
        let familyID: UUID?
        let childID: UUID?
    }

    var body: some View {
        feedLayout
        .appBackground()
        // QA 視覺對稿 FAIL（LS-126 comment `461bdc15`）：`SectionContentView.content` 對
        // 每個 tab 套 `.navigationTitle(section.title)`，這裡沒有另外覆寫時系統會在最上方
        // 疊一個 large title，跟 `header` 自己畫的「家庭動態」疊出兩個
        // 標題（4/4 變體：預設／深色／AX3／iPad 皆重現）。只在這個畫面覆寫隱藏系統 nav
        // bar，不動 `RootView`／`SectionContentView` 共用的 `.navigationTitle`（其他三個
        // tab 不受影響）；系統標題被隱藏後唯一的可見標題來源是 `header` 的自訂 Text，
        // 那裡補 `.accessibilityAddTraits(.isHeader)` 保留 heading 語意（不然 VoiceOver
        // 會少一個原本系統 large title 免費附帶的 heading landmark）。
        // LS-369：隱藏只套 compact——iPad detail 欄 nav bar 是「顯示側邊欄」鈕的容身處（LS-344 R1 M1
        // 同型死路）。regular 比照 `AlbumsView`（LS-355）：`.inline`＋零尺寸 principal 關掉系統標題，
        // 稿面 `go7f9` 只有自畫 Title `D67gr`；push 目的地皆自設 `.inline`。測試：`TimelineViewIPadTests`。
        .toolbar(horizontalSizeClass == .regular ? .automatic : .hidden, for: .navigationBar)
        .navigationBarTitleDisplayMode(horizontalSizeClass == .regular ? .inline : .automatic)
        .toolbar {
            if horizontalSizeClass == .regular {
                ToolbarItem(placement: .principal) { Color.clear.frame(width: 0, height: 0).accessibilityHidden(true) }
            }
        }
        // LS-328：批次匯入在時間軸不在畫面上時完成，回到畫面時補一次 refresh（見
        // `TimelineStore+Import.swift`）——`TabView`＋`.tabItem`（`RootView.SectionTabView`）
        // 切換分頁時，未選取分頁的根內容會收到 `onDisappear`／選回來時收到 `onAppear`，同
        // `screenDidAppear()`／`screenDidDisappear()` 這裡假設的觸發時機。
        // i4（merge-review R1）：跟下面 `.task(id:)` 有部分重疊——那顆本來就會在每次
        // `onAppear` 重新起跑（切分頁再切回來會重新 refresh），這裡真正補到的是
        // `.task(id:)` **不**重跑的情況（familyID／selectedChildID 都沒變、只是分頁切回
        // 來）；兩者若同時觸發會被既有 in-flight 合流成一次請求，不會重複發送，不要因為
        // 「看起來多打一次」就把這兩行拿掉。
        .onAppear { timelineStore.screenDidAppear() }
        .onDisappear { timelineStore.screenDidDisappear() }
        .task(id: familyStore.myFamily?.id) {
            guard let familyID = familyStore.myFamily?.id else { return }
            await childrenStore.refresh(familyID: familyID)
        }
        .task(id: TimelineRefreshKey(familyID: familyStore.myFamily?.id, childID: selectedChildID)) {
            guard let familyID = familyStore.myFamily?.id else { return }
            await timelineStore.refresh(familyID: familyID, childID: selectedChildID)
        }
        .navigationDestination(for: TimelineRoute.self) { route in
            switch route {
            case .diaryDetail(let diaryID):
                DiaryDetailView(
                    diaryID: diaryID, timelineStore: timelineStore, childrenStore: childrenStore,
                    familyStore: familyStore, safetyAPIClient: safetyAPIClient, diaryAPIClient: diaryAPIClient,
                    commentAPIClient: commentAPIClient
                )
            case .foodRecordDetail, .foodBook: foodDestination(for: route)
            }
        }
        .overlay(commentsSheetHost)
        .task(id: familyStore.myFamily?.id) { await refreshPeople() }
        // app 放在背景超過一小時再回來，畫面沒有重新進場，頭像網址卻已過期。
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await refreshPeople() } }
        }
        .navigationDestination(item: $editorEntry) { entry in
            if let familyID = familyStore.myFamily?.id {
                DiaryEditorView(
                    familyID: familyID, diaryAPIClient: diaryAPIClient, mediaUploadService: mediaUploadService,
                    childrenStore: childrenStore, familyStore: familyStore, entry: entry
                )
            }
        }
    }

    // MARK: - 版面

    private var feedLayout: some View {
        VStack(spacing: 0) {
            header.frame(maxWidth: FeedLayout.columnWidth)
            ScrollView {
                VStack(spacing: AppSpacing.group) {
                    LazyVStack(alignment: .leading, spacing: AppSpacing.group) {
                        FeedComposerCard(
                            avatarURL: familyStore.avatarDisplayURL(rawValue: familyStore.myProfile?.avatarURL),
                            onAddPhotos: { editorEntry = .photos }, onWriteDiary: { editorEntry = .write }
                        )
                        if !childrenStore.activeChildren.isEmpty {
                            ChildFilterBar(childrenStore: childrenStore, selectedChildID: $selectedChildID)
                        }
                        if renderableEntries.isEmpty {
                            emptyOrLoadingState
                        } else {
                            let lastID = lastCardID
                            ForEach(renderableEntries) { entry in
                                cardView(for: entry)
                                    .task(id: entry.id == lastID ? pagingKey : nil) {
                                        if entry.id == lastID { loadNextPageIfNeeded() }
                                    }
                            }
                        }
                    }
                    // 不能放回 `LazyVStack` 裡：大字級快滑到底時，轉圈進場又同時開始載入，`LazyVStack`
                    // 會一直重排停不下來，整個 app 卡死（LS-743，SwiftUI 內部行為）。
                    if !renderableEntries.isEmpty { loadMoreFooter }
                }
                .padding(.horizontal, AppSpacing.group)
                .padding(.top, AppSpacing.label)
                .padding(.bottom, AppSpacing.block)
                .frame(maxWidth: FeedLayout.columnWidth)
                .frame(maxWidth: .infinity)
            }
            .refreshable {
                guard let familyID = familyStore.myFamily?.id else { return }
                let people = Task { await refreshPeople(force: true) }
                await timelineStore.refresh(familyID: familyID, childID: selectedChildID)
                await people.value
            }
        }
    }

    /// 卡片與 composer 要顯示成員的名字與頭像。頭像網址一小時過期，快到期或下拉更新時才重抓；
    /// 每次進場都重簽的話，網址一變頭像就會重新下載。
    /// 包一層 `Task`：抓到一半離開這一頁不取消，不然詳情頁的作者會一直是「家人」。
    private func refreshPeople(force: Bool = false) async {
        guard familyStore.myFamily != nil else { return }
        let isFresh = peopleRefreshedAt.map { Date().timeIntervalSince($0) < 45 * 60 } ?? false
        await Task {
            guard force || !isFresh || familyStore.members.isEmpty else {
                // 名單還新：只補上次沒抓到的自己與頭像。
                if familyStore.myProfile == nil { await familyStore.refreshProfile() }
                return await familyStore.refreshAvatarSignedURLsIfStale()
            }
            async let members = familyStore.refreshMembers()
            if familyStore.myProfile == nil { await familyStore.refreshProfile() }
            _ = await members
            if familyStore.membersState == .success { peopleRefreshedAt = Date() }
        }.value
    }

    /// 標題固定在上方。
    private var header: some View {
        Text("家庭動態")
            .appFont(.display, weight: .bold)
            .foregroundStyle(Color.lsTextPrimary)
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .padding(.vertical, 4)
            .padding(.horizontal, AppSpacing.entryPad)
    }

    private var renderableEntries: [TimelineEntry] {
        timelineStore.entries.filter { $0.content != nil }
    }

    /// 真的畫得出來的最後一張卡片，它進場時載入下一頁。寶貝資料還沒到的食物卡什麼都不畫
    /// （見 `cardView(for:)`），掛在上面不會觸發，所以跳過。
    private var lastCardID: String? {
        timelineStore.entries.last { entry in
            if case .foodFirst(let food) = entry.content {
                return childrenStore.children.contains { $0.id == food.record.childID }
            }
            return entry.content != nil
        }?.id
    }

    /// 最後一張卡片還在畫面上時，什麼情況要再試一次載入下一頁：
    /// - 尾端換了：新的一頁可能整頁都畫不出來，最後一張卡片不會變。
    /// - 上一次載入結束：切換寶貝時舊的載入還沒回來，當下的觸發會被擋掉。
    /// - 又有下一頁了：剛好一整頁時捲到底才知道沒有了，重新整理會把它設回「可能還有」。
    private struct PagingKey: Hashable {
        let tailID: String?
        let isLoading: Bool
        let hasMorePages: Bool
    }

    private var pagingKey: PagingKey {
        PagingKey(
            tailID: timelineStore.entries.last?.id, isLoading: timelineStore.loadMoreState.isSubmitting,
            hasMorePages: timelineStore.hasMorePages
        )
    }

    /// 失敗後不自動重試，等使用者按「重新載入」。另開 `Task`：卡片捲出畫面或接上新的一頁時，
    /// 卡片的 `.task` 會被取消，不能連載入一起取消。
    private func loadNextPageIfNeeded() {
        if case .failure = timelineStore.loadMoreState { return }
        guard timelineStore.hasMorePages, !timelineStore.loadMoreState.isSubmitting else { return }
        Task { await timelineStore.loadMore() }
    }

    @ViewBuilder
    private var loadMoreFooter: some View {
        if timelineStore.hasMorePages {
            if case .failure(let error) = timelineStore.loadMoreState {
                VStack(spacing: AppSpacing.tight) {
                    Text(error.userFacingMessage)
                        .appFont(.note)
                        .foregroundStyle(Color.lsTextSecondary)
                    // merge-review R2-M2：純文字 Button 沒有 padding／contentShape 時命中區
                    // 只有文字外框（repo 內同構造 `OTPVerificationView` 重寄鈕實測過
                    // 163.0×22.0pt，遠低於 44pt），改用 label closure 加 padding 撐大點擊區
                    // （同 `80af9e2` 既有慣例）。merge-review R3 r3-m1：原本只用
                    // `AppSpacing.group`（12pt）垂直 padding，換算命中區 ≈44.3pt，離 44pt
                    // 下限只有 0.3pt 餘裕、又剛好在 tap-target gate 豁免路徑（見下方
                    // 「未完成」欄）沒有自動化覆蓋兜底——改用 `SettingsView` 登出鈕同一個
                    // token（`AppSpacing.item`，16pt，垂直＋水平都套），命中區拉高到
                    // ≈52.3pt，留足夠餘裕。
                    Button {
                        Task { await timelineStore.loadMore() }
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
                .padding(.vertical, AppSpacing.item)
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppSpacing.item)
            }
        }
    }
}

// MARK: - 空狀態／載入中／失敗

extension TimelineView {
    /// merge-review R1 m1：`refreshState == .failure` 之前跟「還沒有回憶」共用同一個空狀態
    /// 文案——離線或 RPC 500 會被呈現成「你家還沒有內容」，且沒有重試入口。失敗時改顯示
    /// 錯誤訊息＋「重新載入」，跟 `DiaryDetailView` 的行內錯誤提示一致（同一套語彙：
    /// `$text-primary` ＋ circle-alert，不用 danger，見 brand skill 規則 8）。
    @ViewBuilder
    private var emptyOrLoadingState: some View {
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
                // merge-review R2-M2：同 `loadMoreFooter` 的「重新載入」——label closure
                // 加 padding＋`contentShape`，不是裸 `Button(_:action:)`。merge-review R3
                // r3-m1：padding token 同上方 `loadMoreFooter` 的理由，改用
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

#if DEBUG
#Preview {
    NavigationStack {
        TimelineView(
            familyStore: .preview(), childrenStore: .preview(), timelineStore: .preview(),
            diaryAPIClient: PreviewDiaryAPIClient(), mediaUploadService: PreviewMediaUploadService(),
            safetyAPIClient: PreviewSafetyAPIClient(), commentAPIClient: PreviewCommentAPIClient()
        )
    }
}
#endif
