import SwiftUI

/// 相簿 tab 首頁（LS-165，依 LS-142 稿）——取代原本的 `ContentUnavailableView` 佔位：卡片列表
/// （封面沖印品＋張數＋署名列＋扇影厚度分級）、空狀態（Blank Print）、「新增相簿」入口。
///
/// 標題比照時間軸（`design/littlesprout.pen` `puHZ5` Notes `Jembn`）：不是系統
/// `navigationTitle`，是 Header Row 內的自畫 Title。
///
/// LS-344 訂正：本檔文件註解原本寫「仍不隱藏系統 nav bar」，理由是讓
/// `SectionContentView.content` 既有的 `.navigationTitle(section.title)` 供應
/// entry-conditions.md ⑬ 的非手勢替代路徑——但這樣系統 large title「相簿」與
/// `headerRow` 自畫的「相簿」會同時疊在畫面最上緣（實機 iPhone 12 Pro／iOS 26.5.2
/// 與模擬器 iOS 26.5 皆可重現，跟 OS 版本無關，是本檔一直以來的邏輯錯誤）。改成跟
/// `TimelineView` 同一種寫法：隱藏系統 nav bar，`titleText` 自己的
/// `.accessibilityAddTraits(.isHeader)`（見下）才是唯一的 heading 訊號來源，一樣滿足
/// entry-conditions.md ⑬（`SectionTabBarTests.testAlbumsRootShowsAlbumsHeadingExactlyOnce`
/// 已隨之改寫）。
///
/// **LS-344 R2（merge-review R1 M1）**：只在 compact 隱藏——iPad（regular）的
/// `RootView.SectionSplitView` detail 欄用同一個 `NavigationStack` 顯示這支畫面，無條件隱藏
/// nav bar 會連「顯示側邊欄」鈕一起藏掉，收起側邊欄後整個 iPad 相簿頁沒有可點的路徑回其他
/// 分頁（只剩左緣右滑手勢，違反 entry-conditions.md ⑬「非手勢替代路徑」）。同
/// `ChildrenManagementView`／`SettingsView` 既有的 compact-only 慣例，`AlbumsView` 用單一
/// `body`（不像那兩檔分 `compactLayout`／`regularLayout`），改用
/// `horizontalSizeClass == .compact` 條件式 `Visibility`。
///
/// **LS-355**：上面 R2 留下的 iPad 副作用——nav bar 沒隱藏，系統 large title「相簿」與
/// `headerRow` 自畫的「相簿」又疊成兩個。稿面 `X9PfG`（14-iPad 相簿）Content Pane 只有
/// Header Row 的自畫 Title（`Zztlt`）＋「新增相簿」鈕，沒有系統標題，所以保留自畫、關掉系統
/// 那顆：regular 時標題改 `.inline`（不再有 large title 區），再用零尺寸的 `.principal` 項目佔掉
/// inline 標題的位置（不能用 `EmptyView()`——實測 iOS 26.5 會把它當成沒有 principal 項目，
/// inline「相簿」照樣出現）——nav bar 本身仍在，側欄開關鈕不受影響（不走無條件 `.toolbar(.hidden)`，
/// 那是 LS-344 R1 M1 被退的原因）。`.navigationTitle("相簿")`（`SectionContentView`）不動，
/// 只是不顯示。iOS 18 的 `.toolbar(removing: .title)` 語意更直接，但部署目標是 iOS 17。
/// 回歸測試：`AlbumsViewIPadTests.testAlbumsRootShowsAlbumsTitleExactlyOnceInSplitView`。
///
/// Tab Bar 顯示／隱藏由 `RootView.SectionTabView` 統一處理（掛在每個分頁的根內容上），這裡
/// 不需要另外處理。
struct AlbumsView: View {
    let familyStore: FamilyStore
    let childrenStore: ChildrenStore
    let albumsStore: AlbumsStore
    /// LS-166：`AlbumDetailView`「加入照片」上傳需要——同 `TimelineView`／`DiaryEditorView`
    /// 既有的注入路徑（`RootView.SectionContentView` 一路往下傳，不隨 app 存活的無狀態
    /// client）。
    let mediaUploadService: MediaUploadService

    @State private var showsCreateAlbum = false
    @State private var contentWidth: CGFloat = UIScreen.main.bounds.width - 2 * AppSpacing.screenPad
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerRow
                .padding(.horizontal, AppSpacing.screenPad)
                .padding(.top, AppSpacing.label)
            scrollArea(columns: horizontalSizeClass == .regular ? 2 : 1)
        }
        .appBackground()
        // LS-344 R2：見上方型別文件註解——只在 compact 隱藏系統 nav bar，iPad（regular）保留
        // 給「顯示側邊欄」鈕（merge-review R1 M1）。
        .toolbar(horizontalSizeClass == .compact ? .hidden : .automatic, for: .navigationBar)
        // LS-355：iPad（regular）nav bar 留著，但不顯示系統標題——見上方型別文件註解。
        .navigationBarTitleDisplayMode(horizontalSizeClass == .regular ? .inline : .automatic)
        .toolbar {
            if horizontalSizeClass == .regular {
                ToolbarItem(placement: .principal) {
                    Color.clear.frame(width: 0, height: 0).accessibilityHidden(true)
                }
            }
        }
        .task(id: familyStore.myFamily?.id) {
            guard let familyID = familyStore.myFamily?.id else { return }
            await albumsStore.refresh(familyID: familyID)
        }
        .navigationDestination(for: AlbumRoute.self) { route in
            switch route {
            case .detail(let albumID):
                AlbumDetailView(
                    albumID: albumID, albumsStore: albumsStore, familyStore: familyStore,
                    childrenStore: childrenStore, mediaUploadService: mediaUploadService
                )
            }
        }
        .sheet(isPresented: $showsCreateAlbum) {
            if let familyID = familyStore.myFamily?.id {
                CreateAlbumView(familyID: familyID, albumsStore: albumsStore, childrenStore: childrenStore)
            }
        }
    }

    // MARK: - Header

    /// 同 `TimelineView.headerRow`：`ViewThatFits` 依實際量到的寬度在「標題與＋新增相簿鈕
    /// 同列」與「標題在上、鈕在下」之間自動切換（AX3 核可頁截圖 `IjWOp.png` 即為堆疊態）。
    private var headerRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                titleText
                Spacer()
                addAlbumButton
            }
            VStack(alignment: .leading, spacing: AppSpacing.label) {
                titleText
                addAlbumButton
            }
        }
    }

    private var titleText: some View {
        Text("相簿")
            .appFont(.display, weight: .bold)
            .foregroundStyle(Color.lsTextPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private var addAlbumButton: some View {
        Button {
            showsCreateAlbum = true
        } label: {
            HStack(spacing: AppSpacing.tight) {
                Image(systemName: "plus").appIconFrame(.small).accessibilityHidden(true)
                Text("新增相簿").appFont(.body, weight: .semibold)
            }
            .padding(.vertical, AppSpacing.controlPaddingTap)
            .padding(.horizontal, AppSpacing.item)
            .primaryButtonSurface(Capsule())
            .frame(minHeight: AppSpacing.section)
            .contentShape(Rectangle())
        }
    }

    // MARK: - 內容區（可捲動）

    private func scrollArea(columns: Int) -> some View {
        ScrollableFillView {
            contentBody(columns: columns)
                .background(widthMeasurement)
                .padding(.horizontal, AppSpacing.screenPad)
                .padding(.top, AppSpacing.section)
                .padding(.bottom, AppSpacing.section)
        }
        .refreshable {
            guard let familyID = familyStore.myFamily?.id else { return }
            await albumsStore.refresh(familyID: familyID)
        }
    }

    @ViewBuilder
    private func contentBody(columns: Int) -> some View {
        if albumsStore.albums.isEmpty {
            emptyOrLoadingState
        } else if columns > 1 {
            VStack(alignment: .leading, spacing: AppSpacing.block) {
                grid(columns: columns)
                loadMoreTrigger
            }
        } else {
            VStack(alignment: .leading, spacing: AppSpacing.block) {
                list
                loadMoreTrigger
            }
        }
    }

    /// 同 `TimelineView.emptyOrLoadingState`（該檔文件註解 merge-review R1 m1 教訓，這裡是
    /// R2 修法）：第一頁載入中／失敗／真的沒有相簿三態，不能共用同一個空狀態文案——離線或
    /// RPC 500 會被誤呈現成「還沒有相簿」，且沒有重試入口。
    @ViewBuilder
    private var emptyOrLoadingState: some View {
        switch albumsStore.refreshState {
        case .submitting:
            ProgressView()
                .frame(maxWidth: .infinity)
        case .failure(let error):
            VStack(spacing: AppSpacing.item) {
                HStack(spacing: AppSpacing.tight) {
                    Image(systemName: "exclamationmark.circle").appIconFrame(.small)
                    Text(error.userFacingMessage).appFont(.note)
                }
                .foregroundStyle(Color.lsTextPrimary)
                Button {
                    Task {
                        guard let familyID = familyStore.myFamily?.id else { return }
                        await albumsStore.refresh(familyID: familyID)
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
            emptyState
        }
    }

    /// 卡間可見淨空（LS-142 Handoff Notes `EBlnw`）＝6：扇影最高可見裝飾頂在卡片自身頂緣之上
    /// 18pt（`AlbumFanGhostLayer.ghost1`／`ghost3` 皆 y −18），LazyVStack 間距 24
    /// （`AppSpacing.block`）扣掉扇影上探的 18，剛好留下 6pt 可見淨空——不是隨意選
    /// `AppSpacing.block`，是這個公式反推出來剛好對上既有 token 的結果。
    private var list: some View {
        LazyVStack(alignment: .leading, spacing: AppSpacing.block) {
            ForEach(albumsStore.albums) { album in
                albumCard(album, cardWidth: contentWidth)
            }
        }
    }

    /// iPad 兩欄，欄距 24（票文 Scope 4／LS-142 Notes `zGp4y`）——卡片本身用
    /// `.frame(maxWidth: .infinity)`（見 `AlbumSummaryCardView` 文件註解），`GridItem
    /// .flexible()` 已經保證每欄實際寬度相同，`columnWidth` 只餵給扇影幾何換算用。
    private func grid(columns: Int) -> some View {
        let columnWidth = max(0, (contentWidth - AppSpacing.block * CGFloat(columns - 1)) / CGFloat(columns))
        return LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.block), count: columns),
            spacing: AppSpacing.block
        ) {
            ForEach(albumsStore.albums) { album in
                albumCard(album, cardWidth: columnWidth)
            }
        }
    }

    private func albumCard(_ album: AlbumSummary, cardWidth: CGFloat) -> some View {
        NavigationLink(value: AlbumRoute.detail(album.id)) {
            AlbumSummaryCardView(album: album, taggedChildren: taggedChildren(for: album), cardWidth: cardWidth)
        }
        .buttonStyle(.plain)
        // LS-407 R2 M1：`.isImage` 必須掛在 `NavigationLink` 本身。VoiceOver 焦點落在這顆 button，內層
        // `AlbumSummaryCardView` 的 trait 被吞（reviewer 探針：button traits 只有 button）。有封面才加、占位圖不加。
        .accessibilityAddTraits(album.cover != nil ? .isImage : [])
    }

    private func taggedChildren(for album: AlbumSummary) -> [Child] {
        childrenStore.children.filter { album.childIds.contains($0.id) }
    }

    private var widthMeasurement: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear { contentWidth = proxy.size.width }
                .onChange(of: proxy.size.width) { _, newValue in contentWidth = newValue }
        }
    }

    // MARK: - 空狀態（Blank Print）

    /// 核可頁截圖 `LTDYH.png`（空狀態）：空白沖印品＋「還沒有相簿」＋引導文案，垂直置中在
    /// Header 下緣與 Tab Bar 頂之間——`ScrollableFillView`（`scrollArea` 已包一層）負責
    /// 一般字級撐滿、AX 字級改可捲動的兩態切換，這裡只需要 `frame(maxHeight: .infinity)`
    /// 讓內容在可用高度內置中。
    private var emptyState: some View {
        VStack(spacing: AppSpacing.item) {
            Spacer(minLength: 0)
            blankPrint
            VStack(spacing: AppSpacing.label) {
                Text("還沒有相簿")
                    .appFont(.lead, weight: .bold)
                    .foregroundStyle(Color.lsTextPrimary)
                Text("點右上角的「＋新增相簿」建立第一本相簿，把珍貴的回憶收藏起來。")
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextSecondary)
                    .multilineTextAlignment(.center)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, minHeight: 320)
        .accessibilityElement(children: .combine)
    }

    /// merge-review R1 N1：原本只有一個 `Rectangle` 子節點，`VStack` 因此沒有實際堆疊作用
    /// （少一列），跟真正的 `AlbumSummaryCardView.printCard`（照片＋Caption 兩行）結構不一致
    /// ——補一行留白 Caption（`.foregroundStyle(.clear)` 保留高度但不顯示文字，同零寶貝卡
    /// 「保留高度」的既有慣例，見 `AlbumSignatureFormatter` 文件註解），`VStack` 現在有兩個
    /// 子節點，堆疊才有意義。
    private var blankPrint: some View {
        VStack(alignment: .leading, spacing: 7) {
            Rectangle().fill(Color.lsSurface2).frame(height: 184)
            Text(" ")
                .appNumericFont(.body, weight: .semibold)
                .foregroundStyle(.clear)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, AppSpacing.printEdge)
        .padding(.horizontal, AppSpacing.printEdge)
        .padding(.bottom, AppSpacing.printEdgeBottom)
        .lsCardShell()
        .frame(maxWidth: 260)
        .accessibilityHidden(true)
    }

    // MARK: - 載入下一頁

    /// 「重新載入」的點擊區同 `TimelineView.loadMoreFooter`；這裡不在 `LazyVStack` 裡，由轉圈自己載入。
    @ViewBuilder
    private var loadMoreTrigger: some View {
        if albumsStore.hasMorePages {
            if case .failure(let error) = albumsStore.loadMoreState {
                VStack(spacing: AppSpacing.tight) {
                    Text(error.userFacingMessage)
                        .appFont(.note)
                        .foregroundStyle(Color.lsTextSecondary)
                    Button {
                        Task { await albumsStore.loadMore() }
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
                    .task {
                        await albumsStore.loadMore()
                    }
            }
        }
    }
}

#if DEBUG
#Preview("有相簿") {
    let store = AlbumsStore.preview()
    store.seedForPreview(albums: [
        AlbumSummary(id: UUID(), title: "上禮拜的動物園一日遊", photoCount: 12, cover: nil, childIds: [], createdAt: Date()),
        AlbumSummary(id: UUID(), title: "跨年連假出遊", photoCount: 62, cover: nil, childIds: [], createdAt: Date())
    ])
    return NavigationStack {
        AlbumsView(
            familyStore: .preview(), childrenStore: .preview(), albumsStore: store,
            mediaUploadService: PreviewMediaUploadService()
        )
    }
}

#Preview("空狀態") {
    NavigationStack {
        AlbumsView(
            familyStore: .preview(), childrenStore: .preview(), albumsStore: .preview(),
            mediaUploadService: PreviewMediaUploadService()
        )
    }
}
#endif
