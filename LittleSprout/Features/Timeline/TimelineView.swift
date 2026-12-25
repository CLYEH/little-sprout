import SwiftUI

/// 時間軸（app 首頁，LS-126 依 LS-119 核可稿）——`get_family_timeline` 卡片流三種 kind
/// （日記便箋卡／相簿卡／照片卡）、Day Divider 日分組、`ChildFilterBar` 篩選、下拉更新／
/// 捲底載入、Header 停靠「＋ 新增回憶」具名建立鈕、「匯入」相機膠卷入口鈕（LS-315）。
///
/// merge LS-125（日記編輯器）：`onCreateMemory` 閉包預留（LS-125 併入前的暫時做法，票文
/// 環境段「不得依賴其未併入的型別」）在 LS-125 併入後改直接持有 `diaryAPIClient`／
/// `mediaUploadService`、`showsDiaryEditor` 狀態與導覽——同 LS-125 原本（舊路徑
/// `Features/TimelineView.swift`）的做法，Header 的「新增回憶」具名鈕取代原本導覽列的暫時
/// 「+」鈕（已整顆移除）。
///
/// LS-315（依 LS-307 核可稿 head `dfb3865`，板 `e1cOqx`／`FUfqg`／`aGkJ1`）：Header 新增
/// 「匯入」鈕（`ImportEntryButton`，`cmp/Button Import`），沿 LS-303 既有 `ImportBatchFlowModifier`
/// ／`ImportEntrySource.timeline` 接上 PHPicker 匯入流程；任何入口預設不放相簿（C3a）；
/// `uploadCoordinator` R3 起改真的（見 `importUploadCoordinator`／擴充檔），細節見那兩處。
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
    /// LS-315：`.importBatchFlow` 需要——同 `AlbumDetailView` 既有呼叫端傳法。
    let albumsStore: AlbumsStore

    /// LS-328：改成非 `private`——搬去 `TimelineView+Import.swift` 的 `emptyOrLoadingState`
    /// 需要讀，理由同 `showsImportBatch` 既有跨檔案 extension 存取層級註解。
    @State var selectedChildID: UUID?
    @State private var showsDiaryEditor = false
    /// LS-315：Header「匯入」鈕觸發，見 `importEntryButton`（`TimelineView+Import.swift`）／
    /// `.importBatchFlow`。不是 `private`——`TimelineView+Import.swift` 需要讀寫，同
    /// `commentsSheetTarget` 既有跨檔案 extension 存取層級理由。
    @State var showsImportBatch = false
    @State var importUploadCoordinator: AlbumImportUploadCoordinator?
    /// LS-218：`InteractionRow.onOpenComments`（三種卡片共用）開出的留言 sheet 目標——見
    /// `TimelineView+Comments.swift`（`commentsSheetHost`／`openComments(kind:refId:)`）。不是
    /// `private`：跨檔案 extension 需要 `$commentsSheetTarget`，同 `apiClient` 在
    /// `TimelineStore` 的既有存取層級理由。
    @State var commentsSheetTarget: CommentsSheetTarget?
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.foodAPIClient) var foodAPIClient  // LS-383：食物卡目的地用，見 `TimelineView+Food.swift`

    /// merge-review R3（`add3f2c1` m1）：`feedScrollView` 內容區實際渲染寬度（已扣掉
    /// `screenPad`）——同 `DiaryDetailView.photoWallWidth` 既有量寬手法（`.background`
    /// 掛在 `.padding` 之前，量到的已經是扣掉 padding 後的內容寬）。`DiaryCardView` 曾經
    /// 自己用 `GeometryReader` 猜這個值，實測在 iPad `LazyVGrid` 兩欄時會被卡片內部
    /// `previewPhotosRow`（見該檔文件註解）的固定寬子節點污染，量到螢幕寬估計值而非真正
    /// 可用寬——改成在這裡（一個不含任何會自我膨脹的固定寬子節點的量測點）量一次，往下
    /// 傳給每張卡片，不再讓卡片自己量。初始值用螢幕寬估計，避免第一幀量到 0。
    @State private var feedContentWidth: CGFloat = UIScreen.main.bounds.width - 2 * AppSpacing.screenPad

    /// 家庭與寶貝篩選任一改變都要重新整理時間軸——合成單一 Hashable key，避免家庭
    /// 未變、只是切換寶貝篩選時多打一次 `childrenStore.refresh`（那支另外用自己的
    /// `.task(id:)` 只綁 familyID，見下）。
    private struct TimelineRefreshKey: Hashable {
        let familyID: UUID?
        let childID: UUID?
    }

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                feedLayout(columns: 2)
            } else {
                feedLayout(columns: 1)
            }
        }
        .appBackground()
        // QA 視覺對稿 FAIL（LS-126 comment `461bdc15`）：`SectionContentView.content` 對
        // 每個 tab 套 `.navigationTitle(section.title)`，這裡沒有另外覆寫時系統會在最上方
        // 疊一個 large title「時間軸」，跟 `headerRow` 自己畫的「時間軸」＋pill 疊出兩個
        // 標題（4/4 變體：預設／深色／AX3／iPad 皆重現）。只在這個畫面覆寫隱藏系統 nav
        // bar，不動 `RootView`／`SectionContentView` 共用的 `.navigationTitle`（其他三個
        // tab 不受影響）；系統標題被隱藏後唯一的可見標題來源是 `headerRow` 的自訂 Text，
        // 兩處都補 `.accessibilityAddTraits(.isHeader)` 保留 heading 語意（不然 VoiceOver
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
            await refreshChildrenAndEnsureImportCoordinator(familyID: familyID)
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
        .navigationDestination(isPresented: $showsDiaryEditor) {
            if let familyID = familyStore.myFamily?.id {
                DiaryEditorView(
                    familyID: familyID, diaryAPIClient: diaryAPIClient, mediaUploadService: mediaUploadService,
                    childrenStore: childrenStore
                )
            }
        }
        .importBatchFlow(
            isActive: $showsImportBatch, familyStore: familyStore, childrenStore: childrenStore,
            albumsStore: albumsStore, entrySource: .timeline,
            uploadCoordinator: Self.resolveUploadCoordinator(importUploadCoordinator)) // LS-396：頂 file_length 400
    }

    // MARK: - 版面

    private func feedLayout(columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            feedScrollView(columns: columns)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.item) {
            headerRow
            if !childrenStore.activeChildren.isEmpty {
                ChildFilterBar(childrenStore: childrenStore, selectedChildID: $selectedChildID)
            }
        }
        .padding(.horizontal, AppSpacing.screenPad)
        .padding(.top, AppSpacing.label)
    }

    /// Pen 對稿修正：LS-119 稿（`design/littlesprout.pen` frame `yXSht`／`Header Row` `FCiMS`）
    /// 標題與建立鈕同列（`justifyContent: space_between`），不是分開兩層；稿面 Body 頂距也是
    /// `$sp-label`（8pt）而非原本誤用的 `$sp-item`（16pt）。
    ///
    /// delta 復審 m1：AX3 下「時間軸」標題（`.display` 字級隨 Dynamic Type 放大到 40pt）＋
    /// pill 同列會溢出（reviewer 實測約需 396pt、可用寬只有 393-2×24=345pt）。稿面 AX3 變體
    /// （`lKoZG`／`HLXo3`）的 Header Row 節點本身帶了明確 `gap:8`——這個 gap 值只在「標題與
    /// pill 分兩列、上下堆疊」時才有意義（同列 space-between 排法不需要、也不會標一個獨立
    /// gap 值），但對稿當下沒有機會再往下一層讀 Header Row 在 AX3 的實際子節點排法確認
    /// （Pen 現在被 LS-125 佔用，不能切檔補讀）——用讀到的這個間接線索定調：AX3 下改堆疊兩列
    /// （標題在上、pill 靠左在下），列距用稿面同一個 `gap:8` 值（`AppSpacing.label`）。
    /// `ViewThatFits` 依實際量到的寬度自動切換，不綁 `dynamicTypeSize` 門檻值（門檻值本身
    /// 也沒有稿面依據）——中英文字數不同時的溢出點本來就該用實測寬度判斷，不是猜一個字級
    /// 級距分界。若稿面實際排法與此不同，MUST 待 Pen 釋放後另補一輪確認（見 PR body）。
    ///
    /// **LS-315**：新增「匯入」鈕（`importEntryButton`）——一般案（`e1cOqx`／`FUfqg`）在
    /// 「Header Actions Group」（`gap:$sp-item`）裡與「新增回憶」同列、Import 在左；不合列
    /// 時（`aGkJ1` AX3 板實測三列全帶文字）改三列堆疊，閱讀序 Title／匯入／新增回憶一致
    /// （Notes `orXbN` R4：VR R3 `7e36fccc` i-7 動作序對調，Import 領先 Create）。
    ///
    /// **LS-343**（merge-review R1 重現＋量測，b975e587）：iPhone 12 Pro（390pt）／iPhone SE
    /// （375pt）在 Dynamic Type **`S`／`XS`（比預設 `L` 小一級）**——不是舊 iOS、不是顯示縮放、
    /// 也不是候選 1/2 切換門檻改變——候選 1 的 `HStack` 在小字級下，按鈕群（右側那個內層
    /// `HStack`）的可壓縮幅度會掉到比標題小，於是先分到「剩餘寬 ÷ 子項數」的窄提案、中文逐字
    /// 換行，即使整列還空著一大段（重現截圖：標題與匯入鈕之間有可見空白）。`M`／`L`／`XL` 不
    /// 重現（原 R1 只掃了這段，漏網）。修法（`createMemoryButton`／`ImportEntryButton` 的
    /// `Text` 補 `lineLimit(1)`／`fixedSize(horizontal:)`）讓兩顆鈕永遠回報未換行的自然寬度，
    /// 不會被按鈕群的收縮順序坑到；真的放不下時交由候選 2（既有三列堆疊）接手。
    private var headerRow: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center) {
                Text("時間軸")
                    .appFont(.display, weight: .bold)
                    .foregroundStyle(Color.lsTextPrimary)
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                HStack(spacing: AppSpacing.item) {
                    importEntryButton
                    createMemoryButton
                }
            }
            VStack(alignment: .leading, spacing: AppSpacing.label) {
                Text("時間軸")
                    .appFont(.display, weight: .bold)
                    .foregroundStyle(Color.lsTextPrimary)
                    .accessibilityAddTraits(.isHeader)
                importEntryButton
                createMemoryButton
            }
        }
    }

    /// Header 停靠的具名建立鈕（Tab-root 慣例）——刻意**不**套 `motifs.md` 的釘底動作帶：
    /// 那個慣例服務「單一 CTA 貫穿全狀態、內容隨狀態變動」的表單類畫面，時間軸是內容持續
    /// 累積的 feed，CTA 屬於畫面「入口」而不是「收尾」，位置在上不在下。
    ///
    /// Pen 對稿修正：稿面 `cmp/Create Entry Button`（`zy3Ps`）是緊湊 pill（`cornerRadius:999`／
    /// `gap:6`／`padding:[9.5,16]`／icon 18×18 純加號，無外框圓），不是原本的全寬色塊——
    /// `padding-vertical` 對到既有 token `controlPaddingTap`（同一組值，`JoinWaitingView` 已有
    /// 相同 padding＋icon＋semibold 文字的先例）；icon 換成裸 `"plus"` `.small`（18pt）對應
    /// lucide 的純加號，不用會多畫一個圓的 `plus.circle.fill`（LS-343：390／375pt＋Dynamic
    /// Type S／XS 曾被壓縮換行，見 `headerRow` 文件註解「LS-343」段與下方 `Text` 修飾字；
    /// mutation 證據見 `TimelineHeaderNarrowWidthUITests`）。
    private var createMemoryButton: some View {
        Button { showsDiaryEditor = true } label: {
            HStack(spacing: AppSpacing.tight) {
                // delta 復審 m2：這顆現在被 `TapTargetGateScreenName.timelineDefaultState`
                // 正式量測，sentinel／違規訊息都靠 accessibility label 精準對到「新增回憶」
                // 這個字串——icon 若不隱藏，SF Symbol 預設的「Plus」會併進同一個 Button
                // 的合併 label，字串比對就對不上，隱藏成純裝飾（同 `PhotoCardView` 已有
                // 的 `accessibilityHidden` 先例：圖示旁邊已有文字時圖示本身不需要再唸一次）。
                Image(systemName: "plus").appIconFrame(.small).accessibilityHidden(true)
                Text("新增回憶").appFont(.body, weight: .semibold).lineLimit(1).fixedSize(horizontal: true, vertical: false)
            }
            .padding(.vertical, AppSpacing.controlPaddingTap)
            .padding(.horizontal, AppSpacing.item)
            .primaryButtonSurface(Capsule())
            // 稿面的 pill 純用內容高度（icon 18pt／17pt 字＋9.5pt 上下 padding）估算落在
            // 44pt 邊界附近——用不可見的 `minHeight` 撐大點擊區，不改變上面已經畫好的視覺
            // pill 尺寸（`.background` 掛在 `.frame` 之前，胖的是外層透明點擊區，不是看得到
            // 的色塊），同 `SettingsView` 登出鈕／`loadMoreTrigger` 重新載入鈕的既有手法。
            // delta 復審 m2：這顆本身已被 `TapTargetGateScreenName.timelineDefaultState`
            // 正式量測；LS-315 起 `importEntryButton` 同樣不需要 seed 資料就會出現，一併
            // 走出豁免路徑（不再是「唯一」）。同畫面其餘元件仍需要 seed 資料與捲動狀態，
            // 豁免理由不變。
            .frame(minHeight: AppSpacing.section)
            .contentShape(Rectangle())
        }
    }

    private func feedScrollView(columns: Int) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: AppSpacing.section) {
                if renderableEntries.isEmpty {
                    emptyOrLoadingState
                } else {
                    ForEach(dayGroups) { group in
                        daySection(group, columns: columns)
                    }
                    loadMoreTrigger
                }
            }
            // merge-review R3（`add3f2c1` m1）：量 `feedContentWidth`，見該 `@State` 文件
            // 註解——`.background` 必須掛在 `.padding` 之前（同 `DiaryDetailView.
            // photoWallWidth` 既有寫法），量到的才是扣掉 `screenPad` 後的內容寬。
            .background(
                GeometryReader { proxy in
                    Color.clear
                        .onAppear { feedContentWidth = proxy.size.width }
                        .onChange(of: proxy.size.width) { _, newValue in feedContentWidth = newValue }
                }
            )
            // Pen 對稿修正：稿面 ChildFilter 與 Feed 之間有獨立的 `Spacer Section`（44pt，
            // `yXSht` 節點 `H2Ga9h`）——原本這段落差全靠 `header` 的 16pt 底部 padding，
            // 稿面要求的 44pt「每畫面至少一次」地標間距沒有出現在這裡（只出現在 Day Group
            // 之間）。改成在這裡補上，並讓 `header` 不再自帶底部 padding，避免疊加。
            .padding(.horizontal, AppSpacing.screenPad)
            .padding(.top, AppSpacing.section)
            .padding(.bottom, AppSpacing.section)
        }
        .refreshable {
            guard let familyID = familyStore.myFamily?.id else { return }
            await timelineStore.refresh(familyID: familyID, childID: selectedChildID)
        }
    }

    /// 單張卡片實際可用的外部寬度——`columns == 1` 時就是整個 feed 內容寬；`columns > 1`
    /// （iPad `LazyVGrid`）時依 `GridItem(.flexible())` 的既有演算法（欄距 `AppSpacing.label`
    /// 均分扣除後平分欄數）反推，跟 `LazyVGrid` 自己算出的欄寬一致。不是 `private`——
    /// `TimelineView+Comments.swift` 的 `cardView(for:columns:)` 需要它，跨檔案 extension 碰
    /// 不到 `private`（同 `commentAPIClient` 等既有存取層級理由）。
    func cardOuterWidth(columns: Int) -> CGFloat {
        guard columns > 1 else { return feedContentWidth }
        let totalGap = AppSpacing.label * CGFloat(columns - 1)
        return max(0, (feedContentWidth - totalGap) / CGFloat(columns))
    }

    /// merge-review R1 m3：`content == nil`（指到的 diary／album／media 因硬刪或 RLS 讀不到、
    /// 批次組裝那支剛好失敗）的項目 `cardView` 畫的是 `EmptyView()`——濾掉這種項目再分組，
    /// 不然會出現「只有 Day Divider、底下沒有卡片」的一天，看起來像空狀態卻不是空狀態畫面。
    private var renderableEntries: [TimelineEntry] {
        timelineStore.entries.filter { $0.content != nil }
    }

    private var dayGroups: [TimelineDayGrouping.Group] {
        TimelineDayGrouping.group(renderableEntries)
    }

    /// Pen 對稿修正：iPhone 單欄版稿面 Day Group（`yXSht` 節點 `b6iPyc`）Day Divider 與卡片
    /// 區塊之間是 `$sp-label`（8pt），不是卡片彼此之間用的 `$sp-item`（16pt，見下方內層
    /// `VStack`，那層維持不變）。iPad 多欄版型本輪對稿範圍未涵蓋（見 PR body「未驗」），
    /// `columns > 1` 分支維持原值，不在本次一併調整。
    @ViewBuilder
    private func daySection(_ group: TimelineDayGrouping.Group, columns: Int) -> some View {
        VStack(alignment: .leading, spacing: columns > 1 ? AppSpacing.block : AppSpacing.label) {
            DayDividerView(date: group.day)
            if columns > 1 {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.flexible(), spacing: AppSpacing.label), count: columns),
                    spacing: AppSpacing.label
                ) {
                    ForEach(group.entries) { entry in cardView(for: entry, columns: columns) }
                }
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.item) {
                    ForEach(group.entries) { entry in cardView(for: entry, columns: columns) }
                }
            }
        }
    }

    /// 捲到最後幾筆時觸發載入下一頁——不是捲到絕對底部才觸發，避免使用者要等到看到
    /// 螢幕最底才補資料的空拍。merge-review R1 m2：失敗時不能只留一個轉不停也不會重試的
    /// `ProgressView`——`.task` 只在這個 view 第一次出現時跑一次，`loadMoreState` 變成
    /// `.failure` 後 `hasMorePages` 依然是 true，轉圈會停在畫面底部卡住。失敗時改顯示
    /// 錯誤訊息＋可點的「重新載入」，不再顯示轉圈（因此也沒有懸而不決的 `.task`）。
    @ViewBuilder
    private var loadMoreTrigger: some View {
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
                    .task {
                        await timelineStore.loadMore()
                    }
            }
        }
    }
}

#if DEBUG
extension TimelineView {
    /// LS-343（merge-review R1 m1）：`TapTargetGateHarness+Timeline.swift` 的
    /// `timelineButtonCompressionProxyHost` 用——同檔案內才能存取 `createMemoryButton`
    /// （維持 `private`，不為了 harness 放寬存取層級，同 `importMark` 這類元件內部拆分的
    /// 既有慣例）。`.frame(width: 60)` 遠小於兩顆鈕的自然寬度，見 harness 那支文件註解。
    var debugHeaderButtonsForCompressionProxy: some View {
        VStack(alignment: .leading, spacing: AppSpacing.item) {
            importEntryButton.frame(width: 60)
            createMemoryButton.frame(width: 60)
        }
    }
}

#Preview {
    NavigationStack {
        TimelineView(
            familyStore: .preview(), childrenStore: .preview(), timelineStore: .preview(),
            diaryAPIClient: PreviewDiaryAPIClient(), mediaUploadService: PreviewMediaUploadService(),
            safetyAPIClient: PreviewSafetyAPIClient(), commentAPIClient: PreviewCommentAPIClient(),
            albumsStore: .preview()
        )
    }
}
#endif
