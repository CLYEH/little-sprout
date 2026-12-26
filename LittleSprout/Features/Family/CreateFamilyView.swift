import SwiftUI

/// LS-18 / 05 建立家庭（含 05b 送出中）。版式依柔粉提案板「C / 18 建立家庭」（`v9gr9`，LS-685）：
/// 單一欄位（家庭名稱）＋送出鈕上方的結果說明＋釘底主要送出鈕。
///
/// 空欄位不 disable CTA（Handoff Notes「05 建立家庭」R6 改寫）：按下去由欄位自己的說明列
/// 回話，不是把按鈕變灰——全稿驗證型 disable＝0，只有 in-flight（送出中）才鎖欄位。
struct CreateFamilyView: View {
    let familyStore: FamilyStore

    @State private var name: String
    @State private var showsEmptyNameMessage = false
    /// 每次空欄位送出加一：回話可能正藏在鍵盤與釘底鈕後面（大字級），要把它捲進可視區。
    @State private var emptySubmitCount = 0

    private static let nameFieldID = "createFamily.nameField"
    private static let emptyNameMessage = "還沒填家庭名稱。在上面打上名字，再按一次。"

    init(familyStore: FamilyStore, initialName: String = "") {
        self.familyStore = familyStore
        _name = State(initialValue: initialName)
    }

    var body: some View {
        ScrollViewReader { scroller in
            form
                .onChange(of: emptySubmitCount) { _, _ in scroller.scrollTo(Self.nameFieldID, anchor: .bottom) }
                .onChange(of: isFieldError) { _, isError in
                    guard isError else { return }
                    scroller.scrollTo(Self.nameFieldID, anchor: .bottom)
                    AccessibilityNotification.Announcement(fieldHelpText).post()
                }
        }
    }

    private var form: some View {
        ScrollableFillView {
            VStack(alignment: .leading, spacing: 0) {
                topSection
                Spacer(minLength: AppSpacing.section)
                Text(footerNoteText)
                    .appFont(isSubmitting ? .note : .body, weight: isSubmitting ? .semibold : .regular)
                    .foregroundStyle(isSubmitting ? Color.lsTextPrimary : Color.lsTextSecondary)
                    .padding(.bottom, AppSpacing.block)
            }
            .padding(.horizontal, AppSpacing.entryPad)
            .padding(.top, AppSpacing.item)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "建立家庭", isLoading: isSubmitting, loadingTitle: "正在建立…", action: submit)
                .entryBottomBar()
        }
        .entryBackHeader()
        .appBackground()
        // Store 層狀態隨 app 存活，不會像 View-local @State 一樣每次進畫面自動重置（見
        // `FamilyStore.resetCreateFamilyState` 文件）——離開這個畫面又回來時，先清掉上一次
        // 留下的失敗殘影。
        .onAppear { familyStore.resetCreateFamilyState() }
    }

    private var isSubmitting: Bool { familyStore.createFamilyState.isSubmitting }

    private var topSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.section) {
            EntryHeader(title: "建立家庭", message: "先給這個家庭取個名字，例如「陳家」或「阿嬤家」。")
            LabeledTextField(
                label: "家庭名稱",
                placeholder: "陳家",
                text: Binding(
                    get: { name },
                    set: { newValue in
                        name = newValue
                        showsEmptyNameMessage = false
                    }
                ),
                helpText: fieldHelpText,
                isError: isFieldError,
                submitLabel: .done,
                onSubmit: submit,
                accessibilityIdentifier: QAAccessibilityID.familyNameField,
                usesEntryMetrics: true
            )
            .disabled(isSubmitting)
            .id(Self.nameFieldID)
        }
    }

    /// 三個來源疊在同一個說明列：送出中的鎖定提示 > 空欄位壓測回話 > 後端錯誤 > 預設說明——
    /// 前兩者不算「錯誤」（`isFieldError` 對它們回 false，維持 `LabeledTextField` 的預設淺色
    /// 樣式，不套用 `$danger`），只有真正的後端失敗才走錯誤態文法。
    private var fieldHelpText: String {
        if isSubmitting { return "送出期間先不能修改。" }
        if showsEmptyNameMessage { return Self.emptyNameMessage }
        if case .failure(let error) = familyStore.createFamilyState { return error.userFacingMessage }
        return "家人加入後會看到這個名稱，之後可以再改。"
    }

    private var isFieldError: Bool {
        guard !isSubmitting, !showsEmptyNameMessage else { return false }
        if case .failure = familyStore.createFamilyState { return true }
        return false
    }

    private var footerNoteText: String {
        isSubmitting ? "正在建立你的家庭，請稍候幾秒鐘。" : "建立後你會是這個家庭的管理者，可以邀請家人、管理內容。"
    }

    private func submit() {
        guard !isSubmitting else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            showsEmptyNameMessage = true
            emptySubmitCount += 1
            AccessibilityNotification.Announcement(Self.emptyNameMessage).post()
            return
        }
        showsEmptyNameMessage = false
        Task { await familyStore.createFamily(name: trimmed) }
    }
}

#if DEBUG
#Preview("空欄位") {
    NavigationStack {
        CreateFamilyView(familyStore: .preview())
    }
}

#Preview("已輸入") {
    NavigationStack {
        CreateFamilyView(familyStore: .preview(), initialName: "陳家")
    }
}
#endif
