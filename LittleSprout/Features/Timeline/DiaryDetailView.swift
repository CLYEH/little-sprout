import SwiftUI

/// 回憶詳情（LS-126；LS-712 改成柔粉版）——誰寫的、全文、照片牆、喜歡，留言直接接在同一頁下面、
/// 留言欄固定在頁尾。留言的載入與送出全部交給 `CommentsSheetView` 的整頁模式。
///
/// 只帶 `diaryID`：內文從 `timelineStore.entries` 依 id 查目前最新的一筆，避免推入時捕捉到的舊資料
/// 在使用者停留期間過期。
///
/// LS-245／LS-246：「⋯」內容操作表與影片播放共用一個 `activeSheet`。兩者都是「先點、資料回來才呈現」，
/// 各自一個狀態時會同時想呈現，SwiftUI 會丟掉其中一個、之後再點也沒反應。`.sheet` 與 `.fullScreenCover`
/// 沒辦法掛在同一個 modifier 上，所以用兩個只認自己 case 的 `Binding`（`sheetBinding`／`videoBinding`）。
/// 內容操作表之後的確認鏈（檢舉／封鎖／Owner 移除／刪除）依序接力，維持各自的狀態。
enum DiaryDetailSheet: Identifiable {
    case contentActions(DiaryContentActionsContext)
    case video(PlayingVideo)

    var id: String {
        switch self {
        case .contentActions(let context): "contentActions-\(context.id)"
        case .video(let video): "video-\(video.id)"
        }
    }
}

struct DiaryDetailView: View {
    let diaryID: UUID
    let timelineStore: TimelineStore
    let childrenStore: ChildrenStore
    /// LS-189：內容操作表需要「我是誰」「我是不是家庭管理者」「這篇日記是誰的」——
    /// `familyStore.ownerUserID`（其實是「我自己」的 user id，非家庭 owner 的 id，見該屬性
    /// 文件註解）／`familyStore.myFamily?.id`／`familyStore.members`（解析作者顯示名稱）。
    let familyStore: FamilyStore
    let safetyAPIClient: SafetyAPIClient
    /// LS-189：內容操作表「刪除」→ `DiaryDeleteConfirmationSheet`（LS-190）需要的既有 client。
    let diaryAPIClient: DiaryAPIClient
    let commentAPIClient: CommentAPIClient

    @State var loadedPhotos: [MediaContent]?
    @Environment(\.pageCache) var pageCache
    @State private var loadState: TimelineOperationState = .idle
    /// R2-m1（merge-review `b7ecfbf4`）：`playVideo` 現簽全尺寸 URL 前的 in-flight 去重旗標
    /// ——鍵是 `MediaContent.id`，同一支影片快速連點時第二次以後的 tap 直接忽略，不會對
    /// 同一支影片重複發 `POST /object/sign`（見 `playVideo` 文件註解）。
    @State var preparingVideoIDs: Set<UUID> = []
    /// R2-m1：現簽全尺寸失敗時的行內錯誤——沿用 `photoWallSection` 既有的「附照載入失敗」
    /// 錯誤語彙（icon＋`Text(error.userFacingMessage)`），不是新設計；下次成功播放或再次
    /// 嘗試時清掉，不會一直卡在畫面上。
    @State private var videoPrepareError: AppError?
    // LS-189：內容操作表整條流程的狀態，見 `DiaryDetailView+ContentActions.swift`——不標
    // `private`：跨檔案 extension 存取不到（同 `SettingsView.regularSelection` 既有理由）。
    @State var isResolvingContentActions = false
    @State var reportFlowTarget: ContentActionTarget?
    @State var showsReportSent = false
    @State var blockConfirmContext: DiaryBlockConfirmContext?
    @State var removeConfirmTarget: ContentActionTarget?
    @State var showsDeleteConfirmation = false
    /// LS-245／LS-246：留言 sheet／「⋯」內容操作表（05）／影片播放三個呈現來源的單一狀態，
    /// 取代原本各自獨立的 `showsCommentsSheet`／`contentActionsContext`／`playingVideo`——見
    /// 檔頭文件註解、`DiaryDetailSheet`。不標 `private`：`DiaryDetailView+ContentActions.swift`
    /// （跨檔案 extension）需要寫入（同上面幾個內容操作表狀態的既有理由）。
    @State var activeSheet: DiaryDetailSheet?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.dynamicTypeSize) var dynamicTypeSize
    @Environment(\.dismiss) var dismiss

    // LS-189：不標 `private`——`DiaryDetailView+ContentActions.swift`（跨檔案 extension）需要
    // 讀取目前這篇日記的內文才能組出操作表的 headline（同 `regularSelection` 既有理由）。
    var entry: TimelineEntry? {
        timelineStore.entries.first { $0.kind == .diary && $0.refId == diaryID }
    }

    var diaryContent: DiaryContent? {
        guard case .diary(let content) = entry?.content else { return nil }
        return content
    }

    private var taggedChildren: [Child] {
        guard let entry else { return [] }
        return childrenStore.children.filter { entry.childIds.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            FeedPageHeader(title: "回憶", actionTitle: "返回", actionIcon: "chevron.left") { dismiss() }
            if let diaryContent {
                GeometryReader { proxy in
                    contentLayout(
                        diaryContent, isSideBySide: isSideBySide(width: proxy.size.width), width: proxy.size.width
                    )
                }
            } else {
                missingOrLoadingState.frame(maxHeight: .infinity)
            }
        }
        .background(Color.lsBackground.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .background(SwipeBackEnabler())
        .overlay(contentActionsSheetHost)
        .overlay(activeSheetHost)
        .task(id: diaryID) {
            loadState = .submitting
            let generation = pageCache?.generation
            do {
                let fetched = try await timelineStore.loadDiaryPhotos(diaryID: diaryID)
                loadedPhotos = fetched
                pageCache?.rememberDiaryPhotos(fetched, diaryID: diaryID, generation: generation)
                loadState = .success
            } catch {
                loadState = .failure(AppError.map(error))
            }
        }
        .fullScreenCover(item: videoBinding) { video in
            VideoPlayerScreen(url: video.url).ignoresSafeArea()
        }
    }

    // MARK: - 版面

    private static let sideColumnWidth: CGFloat = 420

    /// iPad 橫向：照片在左、文字與留言在右。沒有照片就維持單欄。
    /// 方向看螢幕、不看容器高度：鍵盤升起時容器會變矮，直向會被誤判成橫向。
    private func isSideBySide(width: CGFloat) -> Bool {
        let screen = UIScreen.main.bounds
        return horizontalSizeClass == .regular && screen.width > screen.height && width >= 760
            && !photos.isEmpty && !dynamicTypeSize.isAccessibilitySize
    }

    /// 單欄與左右兩欄用同一個 `HStack`，留言頁的位置不變——轉向時打到一半的留言才不會不見。
    private func contentLayout(_ content: DiaryContent, isSideBySide: Bool, width: CGFloat) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.block) {
            if isSideBySide {
                ScrollView {
                    photoSection(
                        containerWidth: max(0, width - Self.sideColumnWidth - 3 * AppSpacing.block),
                        cornerRadius: AppSpacing.radiusLarge
                    )
                    .padding(.bottom, AppSpacing.block)
                }
                .scrollIndicators(.hidden)
            }
            commentsPage(content, showsPhotos: !isSideBySide, width: min(width, FeedLayout.columnWidth))
                .background(Color.lsSurface)
                // 單欄不裁切（往外放大），頁尾留言欄的底色才能延伸到螢幕最下緣。
                .clipShape(
                    RoundedRectangle(cornerRadius: isSideBySide ? AppSpacing.radiusLarge : 0)
                        .inset(by: isSideBySide ? 0 : -200)
                )
                .frame(maxWidth: isSideBySide ? Self.sideColumnWidth : FeedLayout.columnWidth)
                .frame(maxWidth: isSideBySide ? Self.sideColumnWidth : .infinity)
        }
        .padding(.horizontal, isSideBySide ? AppSpacing.block : 0)
        .padding(.top, isSideBySide ? AppSpacing.group : 0)
        .padding(.bottom, isSideBySide ? AppSpacing.block : 0)
    }

    @ViewBuilder
    private func commentsPage(_ content: DiaryContent, showsPhotos: Bool, width: CGFloat) -> some View {
        if let familyID = familyStore.myFamily?.id {
            CommentsSheetView(
                kind: .diary, refId: diaryID, familyID: familyID, timelineStore: timelineStore,
                familyStore: familyStore, childrenStore: childrenStore,
                commentAPIClient: commentAPIClient, safetyAPIClient: safetyAPIClient,
                pageHeader: { focusInput in
                    AnyView(memory(content, showsPhotos: showsPhotos, width: width, onComment: focusInput))
                },
                isContentPaused: isResolvingContentActions || !preparingVideoIDs.isEmpty
            )
        } else {
            ScrollView { memory(content, showsPhotos: showsPhotos, width: width, onComment: {}) }
        }
    }

    private func memory(
        _ content: DiaryContent, showsPhotos: Bool, width: CGFloat, onComment: @escaping () -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            FeedAuthorRow(
                author: familyStore.feedAuthor(id: content.authorID),
                meta: FeedCardMeta.text(
                    date: BirthdayFormat.localMidnight(from: content.entryDate), children: taggedChildren,
                    ageAsOf: content.entryDate, ageTimeZone: .gmt
                )
            ) { contentActionsButton }
            Text(content.body)
                .appFont(.body)
                .foregroundStyle(Color.lsTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier(QAAccessibilityID.diaryDetailBody)
                .padding(.horizontal, AppSpacing.cardPadding)
                .padding(.bottom, AppSpacing.cardPadding)
            if showsPhotos { photoSection(containerWidth: width, cornerRadius: 0) }
            photoErrorRow
            InteractionRow(
                kind: .diary, refId: diaryID, timelineStore: timelineStore, familyStore: familyStore,
                onOpenComments: onComment
            )
        }
    }

    /// 一張照片滿版，多張用瀑布流、左右留 12。
    @ViewBuilder
    private func photoSection(containerWidth: CGFloat, cornerRadius: CGFloat) -> some View {
        if !photos.isEmpty {
            let inset = photos.count > 1 && cornerRadius == 0 ? AppSpacing.cardPadding : 0
            MasonryPhotoWallView(
                photos: photos, containerWidth: max(0, containerWidth - 2 * inset), timelineStore: timelineStore,
                onTapVideo: playVideo, singlePhotoCornerRadius: cornerRadius
            )
            .padding(.horizontal, inset)
            .padding(.bottom, inset)
        }
    }

    /// 影片播放簽名失敗，或附照沒載齊：文字照樣看得到，錯誤說在照片下面。
    @ViewBuilder
    private var photoErrorRow: some View {
        if let videoPrepareError {
            inlineErrorRow(videoPrepareError)
        } else if case .failure(let error) = loadState {
            inlineErrorRow(error)
        }
    }

    private func inlineErrorRow(_ error: AppError) -> some View {
        HStack(spacing: AppSpacing.tight) {
            Image(systemName: "exclamationmark.circle").appIconFrame(.small)
            Text(error.userFacingMessage).appFont(.note)
        }
        .foregroundStyle(Color.lsTextPrimary)
        .padding(AppSpacing.cardPadding)
    }

    /// merge-review R1 m4：簽名失敗（`signedURL == nil`）的影片格不該還能點開一個播不出
    /// 東西的全螢幕播放器——原寫法 `?? URL(string: "about:blank")!` 會讓這種格仍然可點。
    ///
    /// LS-130：`media.signedURL` 現在是縮圖優先的顯示用 URL（見 `TimelineContentAssembler.
    /// fetchDiaryPhotos`），不能直接拿來播放——縮圖是 JPEG（影片來源時取首幀），不是可播放
    /// 的影片檔。播放當下改現簽 `media.storagePath`（全尺寸原檔）；簽名失敗時同樣不播放。
    ///
    /// R2-m1（merge-review `b7ecfbf4`）：加 in-flight 去重（`preparingVideoIDs`）——同一支
    /// 影片快速連點原本會每次都起新 `Task`、各發一次簽名請求，先後回來的 URL 不同會讓
    /// `PlayingVideo.id`（＝URL）跟著變，`fullScreenCover(item:)` 拿到新 item 時輕則忽略、
    /// 重則整個重開播放器（影片從頭播）。簽名失敗（`throw` 或回傳 `nil`）時寫
    /// `videoPrepareError`，讓使用者看得到「點了但沒反應」的原因，不再是純靜默失敗。
    private func playVideo(_ media: MediaContent) {
        // 左右兩欄時照片在留言頁外面，不受 `isContentPaused` 限制：正在準備別的影片或操作表時，這裡自己擋。
        // 只擋操作表：影片的呈現萬一被系統丟掉，`activeSheet` 會停在 `.video`，再點一次要能重開。
        if case .contentActions = activeSheet { return }
        guard preparingVideoIDs.isEmpty, !isResolvingContentActions else { return }
        preparingVideoIDs.insert(media.id)
        videoPrepareError = nil
        Task {
            defer { preparingVideoIDs.remove(media.id) }
            do {
                guard let url = try await timelineStore.signFullSizeURL(storagePath: media.storagePath) else {
                    // 簽名沒 throw、但回傳 nil（同 signFullSizeURL 文件註解：檔案剛好被硬刪
                    // 這類情況）——不是可以「換個輸入再試」就會成功的狀態，歸 .rejected，
                    // `userFacingMessage` 自動給「無法完成這個操作」，不必自訂文案。
                    videoPrepareError = .rejected(message: "signFullSizeURL 回傳 nil：\(media.storagePath)", code: nil)
                    return
                }
                // LS-246：改寫共用的 `activeSheet`（不再是獨立的 `playingVideo`）——見
                // `DiaryDetailSheet`、`videoBinding` 文件註解。
                activeSheet = .video(PlayingVideo(url: url))
            } catch {
                videoPrepareError = AppError.map(error)
            }
        }
    }

    /// 「⋯」內容操作表；影片走 `videoBinding`／`.fullScreenCover`。
    private var activeSheetHost: some View {
        EmptyView()
            // LS-246：改用 `sheetBinding`——`.video` case 的呈現交給 `videoBinding`／
            // `.fullScreenCover(item:)`（見 body），這裡不會真的收到 `.video`。
            .sheet(item: sheetBinding) { sheet in
                switch sheet {
                case .contentActions(let context):
                    ContentActionsSheet(headline: context.target.headline, actions: context.actions) { action in
                        handleContentAction(action, context: context)
                    }
                case .video:
                    // 不可達：`sheetBinding` 的 getter 只回傳 `.contentActions`
                    // （見該屬性文件註解），只是滿足 `DiaryDetailSheet` 窮舉 switch 的編譯要求。
                    EmptyView()
                }
            }
    }

    @ViewBuilder
    private var missingOrLoadingState: some View {
        // LS-189：`entry == nil` 原本無條件併進「還在載入」分支，會被 `loadState.isSubmitting
        // || entry == nil` 這個 `||` 永遠短路成 true——`entry` 從有變 nil（Owner 移除／自己
        // 刪除，見 `DiaryDetailView+ContentActions.swift` 的 `contentRemoved()` 呼叫
        // `timelineStore.removeDiaryEntryLocally`）之後，畫面會卡在無限轉圈，而不是顯示「找不到
        // 這篇日記」（UITest `testDiaryDetail_removeAsOwnerFlow_removesEntryLocally` 實測抓到）。
        // 改成：只有「這支 `.task(id: diaryID)` 從未跑過任何一輪」（`loadState == .idle`，涵蓋
        // 首次進場、`entry` 可能因為時序還沒同步的邊界情況）才視為「還在載入」；一旦跑過至少一輪
        // （`.submitting`／`.success`／`.failure` 皆是），`entry == nil` 就是「這篇日記真的不在
        // `timelineStore.entries` 裡了」，該顯示「找不到」而不是繼續轉圈。
        //
        // **隱性前提**（LS-189 R2，merge-review R1 m3，PLAUSIBLE）：`loadState` 是這支 view 自己
        // 的照片載入狀態機（`loadDiaryPhotos`），跟 `entry`（來自 `timelineStore.entries`）本身
        // 沒有因果關係——目前唯一入口是時間軸列表（進場時 `entry` 必非 nil），
        // `TimelineStore.refresh` 是 `entries = newEntries` 原子替換（見該檔文件註解）不會有
        // 中間空窗，所以現況下這個耦合不會被觸發。**但**日後若加 deep link／推播直接進日記
        // 詳情（`entry` 尚未載入就進場、`.task` 先把 `loadState` 推離 `.idle`），會秒顯示「找不
        // 到這篇日記」而不是轉圈——目前沒有可達路徑能寫出真的會失敗的回歸測試（reviewer 與
        // 實作者皆確認），記入待辦池 LS-96，等真的有 deep link 入口落地時一併補測試。
        if entry == nil && loadState != .idle {
            ContentUnavailableView(
                "找不到這篇日記",
                systemImage: "questionmark.circle",
                description: Text("這篇日記可能已經被移除。")
            )
        } else {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}
