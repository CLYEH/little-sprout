import PhotosUI
import SwiftUI

/// 從哪裡進到編輯頁：決定標題、照片與文字的先後，以及要不要一進來就開相片選擇器。
enum DiaryEditorEntry: String, Hashable, Identifiable {
    case photos, write

    var id: String { rawValue }
    var title: String { self == .photos ? "加入照片" : "寫日記" }
}

/// 「加入照片」與「寫日記」共用的一頁（LS-712 核可稿；邏輯沿用 LS-125）：分享對象 → 照片／文字
/// （先後看入口）→ 寶貝與日期 → 釘底「分享給家人」。iPad 橫向且有照片時，照片在左、其餘在右。
/// 存成同一種日記，文字必填。
struct DiaryEditorView: View {
    // 不是 private：`+Photos.swift`／`+Fields.swift`／`+ActionBar.swift` 是同一個型別的 extension。
    @State var store: DiaryComposerStore
    let childrenStore: ChildrenStore
    let familyStore: FamilyStore
    let entry: DiaryEditorEntry

    @Environment(\.dismiss) var dismiss
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.verticalSizeClass) var verticalSizeClass
    @Environment(\.dynamicTypeSize) var dynamicTypeSize

    @State var showsDatePicker = false
    @State var showsAttributionSheet = false
    @State var showsPhotosPicker = false
    @State var pickerSelection: [PhotosPickerItem] = []
    @State var draggingPhotoID: UUID?
    @State var dragTranslationX: CGFloat = 0
    @State private var didOfferPhotosPicker = false
    @FocusState var isBodyFocused: Bool

    init(
        familyID: UUID, diaryAPIClient: DiaryAPIClient, mediaUploadService: MediaUploadService,
        childrenStore: ChildrenStore, familyStore: FamilyStore, entry: DiaryEditorEntry
    ) {
        _store = State(initialValue: DiaryComposerStore(
            familyID: familyID, diaryAPIClient: diaryAPIClient, mediaUploadService: mediaUploadService
        ))
        self.childrenStore = childrenStore
        self.familyStore = familyStore
        self.entry = entry
    }

    #if DEBUG
    /// 測試與截圖用的注入點：先把 `store` 佈置好（失敗過一次、已有照片…）再交給畫面。
    init(
        store: DiaryComposerStore, childrenStore: ChildrenStore, familyStore: FamilyStore,
        entry: DiaryEditorEntry = .write
    ) {
        _store = State(initialValue: store)
        self.childrenStore = childrenStore
        self.familyStore = familyStore
        self.entry = entry
    }
    #endif

    var body: some View {
        @Bindable var store = store
        VStack(spacing: 0) {
            if !headerScrolls { header }
            GeometryReader { proxy in
                columns(isSideBySide: isSideBySide(width: proxy.size.width))
            }
        }
        // 頁首跟著捲走時，內容不能露在狀態列的時間與電池後面。
        .overlay(alignment: .top) {
            Color.clear.frame(height: 0).background(Color.lsBackground.ignoresSafeArea(edges: .top))
        }
        .appBackground()
        // 頁首沒有系統導覽列，左緣滑動返回也跟著關閉：寫到一半不會被滑掉，只能按「取消」離開。
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $showsDatePicker) {
            DiaryDatePickerSheet(selection: $store.entryDate)
        }
        .sheet(isPresented: $showsAttributionSheet) {
            AttributionSheet(
                childrenStore: childrenStore, selectedChildIDs: $store.selectedChildIDs,
                title: "這則回憶是哪個寶貝的？"
            )
        }
        .photosPicker(
            isPresented: $showsPhotosPicker, selection: $pickerSelection,
            maxSelectionCount: max(1, store.remainingSlots), matching: .any(of: [.images, .videos])
        )
        .onChange(of: pickerSelection) { _, newItems in
            guard !newItems.isEmpty else { return }
            let itemsToLoad = newItems
            pickerSelection = []
            Task { await loadPicked(itemsToLoad) }
        }
        .task {
            guard entry == .photos, !didOfferPhotosPicker, store.photos.isEmpty else { return }
            // 等推入動畫走完再開，動畫中呈現會被系統丟掉。
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled else { return }
            didOfferPhotosPicker = true
            showsPhotosPicker = true
        }
        // 清理掛在 `.onDisappear` 而不是「取消」按鈕（LS-212）：不論畫面怎麼消失，已上傳但沒掛上日記的
        // 照片都會清掉。發佈成功後 `discardDraft()` 自己會略過；`Task` 持有 `store`，畫面消失後仍會跑完。
        .onDisappear {
            Task { await store.discardDraft() }
        }
    }

    // MARK: - 版面

    static let sideColumnWidth: CGFloat = 380

    /// 大字級或手機橫向高度不夠，頁首跟著內容捲走，把空間留給鍵盤上方的輸入框。
    private var headerScrolls: Bool { dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact }

    private var header: some View {
        // 傳送中不能取消：畫面關掉也不會中止上傳，日記照樣會送出。
        FeedPageHeader(
            title: entry.title, actionTitle: "取消", isActionDisabled: store.publishState.isInFlight
        ) { dismiss() }
    }

    /// 方向看螢幕、不看容器高度：鍵盤升起時容器會變矮，直向會被誤判成橫向。
    private func isSideBySide(width: CGFloat) -> Bool {
        let screen = UIScreen.main.bounds
        return horizontalSizeClass == .regular && screen.width > screen.height && width >= 720
            && !store.photos.isEmpty && !dynamicTypeSize.isAccessibilitySize
    }

    /// 單欄與左右兩欄用同一個 `HStack`，文字欄的位置不變，轉向時不會失去焦點。
    private func columns(isSideBySide: Bool) -> some View {
        HStack(alignment: .top, spacing: isSideBySide ? AppSpacing.block : 0) {
            if isSideBySide {
                ScrollView { photosCard(singlePhotoHeight: 500).padding(.vertical, AppSpacing.group) }
                    .scrollIndicators(.hidden)
            }
            ScrollView {
                VStack(alignment: .leading, spacing: AppSpacing.group) {
                    if headerScrolls { header.padding(.horizontal, -AppSpacing.group) }
                    form(isSideBySide: isSideBySide)
                    if isSideBySide { publishControls }
                }
                .padding(.horizontal, isSideBySide ? 0 : AppSpacing.group)
                .padding(.vertical, isSideBySide ? AppSpacing.group : AppSpacing.label)
                .frame(maxWidth: FeedLayout.columnWidth)
                .frame(maxWidth: .infinity)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if !isSideBySide { actionBar }
            }
            .frame(maxWidth: isSideBySide ? Self.sideColumnWidth : .infinity)
        }
        .padding(.horizontal, isSideBySide ? AppSpacing.block : 0)
    }

    @ViewBuilder
    private func form(isSideBySide: Bool) -> some View {
        recipientRow
        if entry == .photos, !isSideBySide { photosSection }
        wordsCard(minHeight: entry == .write || isSideBySide ? 168 : 68)
        if entry == .write, !isSideBySide { photosSection }
        detailChips
        privacyNote
    }
}

/// 「記錄日期」欄位的系統日期選擇器——同 `BirthdayPickerSheet` 的既有慣例（`.sheet` +
/// wheel `DatePicker`），這裡的日期不設上限也不設下限：日記可以補寫任何一天，不像生日只能
/// 選過去。
struct DiaryDatePickerSheet: View {
    @Binding var selection: Date
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(spacing: AppSpacing.block) {
            Text("選擇日期").appFont(.lead, weight: .bold).foregroundStyle(Color.lsTextPrimary)
            DatePicker("記錄日期", selection: $selection, displayedComponents: .date)
                .datePickerStyle(.wheel)
                .labelsHidden()
            // R1（模擬器實測抓到，兩層教訓）：① `ToolbarItem(placement: .confirmationAction)`
            // 同 `cancelButton` 的既有教訓——nav bar bar button item 熱區不受內層
            // padding/frame 影響。② 改成一般 body content 後，`Button("完成") { }.frame(...)`
            // 這種「字串初始化＋外掛 frame/padding」寫法熱區依然鎖死在文字天然大小（量到只有
            // 33×20pt）——`.frame`／`.padding` 加在 Button 外層只改版面佔位，不會反向撐大
            // 按鈕本身的 hit-test 形狀。改用 `Button { } label: { }` 把 padding/background
            // 都做在 label 內部、label 收工後再 `.contentShape(Rectangle())` 明確鎖定熱區
            // （同 `cancelButton`／`removeSelectedButton` 的修法），實測才真的撐到 44pt+。
            Button {
                dismiss()
            } label: {
                Text("完成")
                    .appFont(.body, weight: .bold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, PrimaryButton.verticalPadding(dynamicTypeSize))
                    .frame(minHeight: 48)
                    .secondaryButtonSurface()
                    .contentShape(Rectangle())
            }
        }
        .padding(AppSpacing.screenPad)
        .presentationDetents([.medium])
    }
}

#if DEBUG
#Preview("寫日記") {
    NavigationStack {
        DiaryEditorView(
            familyID: UUID(), diaryAPIClient: PreviewDiaryAPIClient(),
            mediaUploadService: PreviewMediaUploadService(), childrenStore: .preview(),
            familyStore: .preview(), entry: .write
        )
    }
}
#endif
