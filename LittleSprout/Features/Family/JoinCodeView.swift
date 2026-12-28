import SwiftUI
import UIKit

/// LS-18 / 06 輸入邀請碼（含 06b 已過期／06c 次數用盡）。版式依柔粉提案板「C / 19 輸入邀請碼」
/// （`utKde`，LS-685）：Header → 邀請碼欄 → 說明（依狀態切換）→ 貼上邀請連結 → 釘底主要動作。
/// 06b／06c 稿面沒有板，沿用同一版面：欄位下換成判決句、說明換成原因，主要動作換成「跟家人要新的」。
///
/// LS-699：貼上鈕一律跟主鈕釘在一起；iPhone 橫向左邊填碼、右邊按鈕；無障礙字級的格式說明併成一行放在欄位下方。
struct JoinCodeView: View {
    let familyStore: FamilyStore
    @Binding var path: [FamilyOnboardingRoute]

    @State private var code: String
    /// 碼沒填滿就按送出過——要回話「還要再填幾個字」（按鈕不變灰，全稿驗證型 disable＝0）。
    @State private var didPressSubmitEarly = false
    /// 每次提早送出加一：回話可能正藏在鍵盤與釘底鈕後面（大字級），要把它捲進可視區。
    @State private var earlySubmitCount = 0

    private static let codeSectionID = "joinCode.codeSection"
    private static let codeFieldID = "joinCode.codeField"
    @State private var pasteFeedback: String?
    /// 釘底帶照正常排法會讓邀請碼欄放不下（小螢幕或 iPad 橫向的大字級）：iPad 兩顆鈕改並排，
    /// 貼上失敗的提示顯示期間暫代貼上鈕的位置。
    @State private var isBarTight = false
    // 離開畫面時取消還沒到期的回饋 Task（同 InviteFamilyView copiedFeedbackTask）。
    @State private var pasteFeedbackTask: Task<Void, Never>?
    @State private var isKeyboardUp = false
    @State private var metrics = LayoutMetrics()
    /// 鍵盤開著、放不下整段時優先露出哪一個：正在打的字，還是剛按送出得到的回話。
    @State private var revealTarget = RevealTarget.field
    /// 橫向右欄的寬度跟著按鈕字走：六個字一行排得下（內文 17pt 的縮放值 × 6，加左右內距）。
    @ScaledMetric(relativeTo: .body) private var bodySize = AppFontToken.body.size
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(familyStore: FamilyStore, path: Binding<[FamilyOnboardingRoute]>, initialCode: String = "") {
        self.familyStore = familyStore
        self._path = path
        _code = State(initialValue: InviteCodeField.normalize(initialCode))
    }

    private var phase: JoinCodeFormPhase {
        JoinCodeFormPhase(requestJoinState: familyStore.requestJoinState)
    }

    private var isSubmitting: Bool {
        if case .submitting = phase { return true }
        return false
    }

    private var remainingCount: Int { max(0, 6 - code.count) }

    /// iPhone 橫向：高度放不下「欄位＋兩顆鈕」上下排，按鈕移到右欄。
    private var isSideBySide: Bool { verticalSizeClass == .compact }

    private var sideColumnWidth: CGFloat { max(280, bodySize * 6 + 48) }

    /// 最大兩級字級與橫向：貼上失敗的提示用一行的短句、暫代貼上鈕，欄位才不會被擠掉。
    private var usesShortHint: Bool { isSideBySide || dynamicTypeSize >= .accessibility4 }

    private var isRegularWidth: Bool { horizontalSizeClass == .regular }

    var body: some View {
        ScrollViewReader { scroller in
            form
                .onChange(of: earlySubmitCount) { _, _ in
                    revealTarget = .reply
                    reveal(with: scroller)
                }
                .onChange(of: phase.isError) { _, isError in
                    guard isError else { return }
                    revealTarget = .reply
                    if phase.needsNewCode { dismissKeyboard() }
                    reveal(with: scroller)
                    AccessibilityNotification.Announcement(phase.headline).post()
                }
                .onChange(of: code) { _, _ in
                    revealTarget = .field
                    guard isKeyboardUp else { return }
                    reveal(with: scroller)
                }
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    if !isKeyboardUp { revealTarget = .field }
                    isKeyboardUp = true
                }
                // 鍵盤升起、釘底帶變高（貼上鈕、提示）、轉向、欄位下方多一行字，都會改變看得到的範圍：等新尺寸排定才捲。
                // 當下就捲會用到舊的範圍；動畫中再捲同一個目標又會被忽略。所以排定後捲一次，動畫結束再對一次。
                .task(id: SettledLayout(
                    metrics: metrics, isKeyboardUp: isKeyboardUp, feedback: pasteFeedback, phase: phase
                )) {
                    guard isKeyboardUp || phase.needsNewCode, // 過期／用完時鍵盤已收起，仍要捲到原因
                          (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                    if isKeyboardUp, !isSideBySide, metrics.visibleHeight < metrics.inputHeight { isBarTight = true }
                    withAnimation(.easeOut(duration: 0.2)) { reveal(with: scroller) }
                    guard (try? await Task.sleep(for: .milliseconds(300))) != nil else { return }
                    reveal(with: scroller)
                }
                .onChange(of: pasteFeedback) { _, feedback in
                    if feedback != nil { revealTarget = .field } else if !isRegularWidth { isBarTight = false }
                }
        }
    }

    private var form: some View {
        ScrollableFillView {
            VStack(alignment: .leading, spacing: 0) {
                EntryHeader(title: "輸入邀請碼", message: headerMessage)
                codeSection
                    .id(Self.codeSectionID)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metrics.sectionHeight = $0 }
                    .padding(.top, AppSpacing.section)
                detailSection
                    .padding(.top, AppSpacing.section)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.entryPad)
            .padding(.top, AppSpacing.item)
            .padding(.bottom, AppSpacing.item)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 掛在 `safeAreaInset` 裡面：量到的是扣掉返回列、釘底帶與鍵盤之後真正看得到的高度。
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metrics.visibleHeight = $0 }
        .padding(.trailing, isSideBySide ? sideColumnWidth + AppSpacing.entryPad : 0)
        // 主要動作固定在鍵盤上方（同 Email／OTP）；ScrollView 已自帶鍵盤 inset，不要再手動補鍵盤高度（LS-109）。
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !isSideBySide {
                barLayout {
                    pasteSection
                    primaryAction
                }
                .entryBottomBar()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
            isBarTight = false
        }
        .entryBackHeader()
        // 疊在返回列外面：最大字級的兩顆鈕比返回列以下的高度還高，要用到返回列右邊的空位。
        .overlay(alignment: .bottomTrailing) {
            if isSideBySide { sideActions }
        }
        .appBackground()
        .onAppear { familyStore.resetRequestJoinState() }
        .onChange(of: code) { _, _ in
            // 開始修正輸入就清掉上一次的錯誤（同 CreateFamilyView `showsEmptyNameMessage`）。
            familyStore.resetRequestJoinState()
        }
        .onDisappear { pasteFeedbackTask?.cancel() }
    }

    // MARK: - Sections

    private var codeSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            InviteCodeField(code: $code, isError: phase.isError) { metrics.inputHeight = $0 }
                .id(Self.codeFieldID)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metrics.fieldHeight = $0 }
            if phase.isError {
                errorRow
            } else {
                let showsReply = remainingCount > 0 && (didPressSubmitEarly || !code.isEmpty)
                // 無障礙字級由回話取代說明：iPhone SE 鍵盤開著時，回話與欄位才能同時露出來。
                if !(showsReply && dynamicTypeSize.isAccessibilitySize) {
                    Text(dynamicTypeSize.isAccessibilitySize ? "6 位英數字，不分大小寫" : "英文字母不分大小寫")
                        .appFont(.note)
                        .foregroundStyle(Color.lsTextSecondary)
                }
                if showsReply {
                    pressReply
                }
            }
        }
    }

    @ViewBuilder
    private var detailSection: some View {
        switch phase {
        case .idle, .submitting, .genericError:
            explainSection
        case .expired, .exhausted:
            VStack(alignment: .leading, spacing: AppSpacing.label) {
                Text(phase.policyNote)
                Text(phase.prewrittenNote)
            }
            .appFont(.note)
            .foregroundStyle(Color.lsTextSecondary)
        }
    }

    private var errorRow: some View {
        HStack(spacing: AppSpacing.tight) {
            Image(systemName: "exclamationmark.circle.fill")
                .appIconFrame(.small)
                .foregroundStyle(Color.lsDanger)
            Text(phase.headline)
                .appFont(.note, weight: .semibold)
                .foregroundStyle(Color.lsDanger)
        }
    }

    private var explainSection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("請家人在 App 裡點「邀請家人」，把 6 位碼傳給你。")
            Text("送出後家人會收到通知，他核准你就進得來。")
        }
        .appFont(.body)
        .foregroundStyle(Color.lsTextSecondary)
    }

    private var pressReply: some View {
        HStack(spacing: AppSpacing.label) {
            Image(systemName: "exclamationmark.circle.fill")
                .appIconFrame(.small)
                .foregroundStyle(Color.lsTextPrimary)
            Text("還要再填 \(remainingCount) 個字")
                .appFont(.note, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
        }
    }

    @ViewBuilder
    private var primaryAction: some View {
        switch phase {
        case .idle, .submitting, .genericError:
            PrimaryButton(
                title: "送出加入申請",
                isLoading: isSubmitting,
                loadingTitle: isSideBySide || dynamicTypeSize.isAccessibilitySize ? "正在送出…" : "正在送出申請…",
                action: submit
            )
        case .expired, .exhausted:
            // 06b／06c 的主要動作是「跟家人要新的」（開訊息分享），不是重送同一支已經確定過期／用盡的碼
            // ——樣式用 `PrimaryButtonLabel`（LS-462，與 `PrimaryButton` 同一組常數）。
            ShareLink(item: phase.prewrittenMessage) {
                PrimaryButtonLabel(
                    icon: dynamicTypeSize.isAccessibilitySize ? nil : "paperplane.fill", title: "跟家人要新的"
                )
            }
        }
    }

    // MARK: - Actions

    private func submit() {
        guard code.count == 6 else {
            didPressSubmitEarly = true
            earlySubmitCount += 1
            AccessibilityNotification.Announcement("還要再填 \(remainingCount) 個字").post()
            return
        }
        guard !isSubmitting else { return }
        Task { await performSubmit() }
    }

    /// `request_join` 回傳 `.pending` 時只帶 `request_id`／`family_id`（見
    /// `SupabaseFamilyAPIClient.RequestJoinRow`），沒有 `family_name`——06d 的「等『陳家』核准」
    /// 需要這個名字，這裡多打一次 `get_my_join_request()`（申請成立當下已經寫入，查得到）拿
    /// 完整資訊，而不是另外幫 `request_join` 加一個回傳欄位（那支 RPC 的簽章不在本票改動範圍）。
    private func performSubmit() async {
        guard let outcome = await familyStore.requestJoin(code: code) else { return }
        switch outcome {
        case .joined:
            break // FamilyStore 已在內部呼叫 refreshMyFamily()，root routing 會自動離開三岔路。
        case .pending(let requestID, let familyID):
            let myRequest = await familyStore.refreshMyJoinRequest()
            path.append(.joinWaiting(
                requestID: requestID,
                familyID: familyID,
                familyName: myRequest?.familyName ?? "",
                submittedAt: myRequest?.createdAt ?? Date()
            ))
        }
    }

    private static var pasteFeedbackSeconds: Double {
        #if DEBUG
        // `-LSEntryPasteFeedbackSeconds <秒>`：UITest 量「提示還在時的版面」，3 秒不夠慢機器量完。
        let override = UserDefaults.standard.double(forKey: "LSEntryPasteFeedbackSeconds")
        if override > 0 { return override }
        #endif
        return 3
    }

    private func pasteFromClipboard() {
        guard let text = UIPasteboard.general.string, let parsed = InviteCodeParser.extractCode(from: text) else {
            showPasteFeedback(Self.pasteFailure)
            return
        }
        familyStore.resetRequestJoinState()
        code = InviteCodeField.normalize(parsed)
        showPasteFeedback(nil)
    }

    private func showPasteFeedback(_ message: String?) {
        pasteFeedbackTask?.cancel()
        pasteFeedback = message
        guard let message else { return }
        AccessibilityNotification.Announcement(message).post()
        pasteFeedbackTask = Task {
            try? await Task.sleep(for: .seconds(Self.pasteFeedbackSeconds))
            guard !Task.isCancelled else { return }
            pasteFeedback = nil
        }
    }
}

extension JoinCodeView {
    // MARK: - 釘底帶與捲動

    private var barLayout: AnyLayout {
        isBarTight && isRegularWidth
            ? AnyLayout(HStackLayout(alignment: .top, spacing: AppSpacing.label))
            : AnyLayout(VStackLayout(spacing: AppSpacing.label))
    }

    /// 橫向右欄：無障礙字級把鈕的上下內距收到 10，iPhone SE 鍵盤開著時兩顆才放得下。
    private var sideActions: some View {
        VStack(spacing: AppSpacing.label) {
            pasteSection
            primaryAction
        }
        .environment(\.buttonVerticalPadding, AppSpacing.controlPaddingCTA)
        .frame(width: sideColumnWidth)
        .padding(.trailing, AppSpacing.entryPad)
        .padding(.bottom, AppSpacing.group)
    }

    private var pasteSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            if pasteFeedback == nil || !(isBarTight || usesShortHint) {
                SecondaryButton(title: "貼上邀請連結", action: pasteFromClipboard)
            }
            if let pasteFeedback {
                Text(usesShortHint ? "沒有找到邀請碼" : pasteFeedback)
                    .appFont(.note, weight: usesShortHint ? .semibold : .regular)
                    .foregroundStyle(usesShortHint ? Color.lsTextPrimary : Color.lsTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 整段放得下就整段露出；放不下時依序退到「標題＋白框」、只有白框（貼著返回列下緣），連白框都放不下就讓
    /// 框裡的字置中。
    private func reveal(with scroller: ScrollViewProxy) {
        if phase.needsNewCode, metrics.sectionHeight <= metrics.visibleHeight {
            scroller.scrollTo(Self.codeSectionID, anchor: topAnchor(height: metrics.sectionHeight))
        } else if revealTarget == .reply || metrics.sectionHeight <= metrics.visibleHeight {
            scroller.scrollTo(Self.codeSectionID, anchor: .bottom)
        } else if metrics.fieldHeight <= metrics.visibleHeight {
            scroller.scrollTo(Self.codeFieldID, anchor: topAnchor(height: metrics.fieldHeight))
        } else {
            scroller.scrollTo(InviteCodeField.inputID, anchor: topAnchor(height: metrics.inputHeight))
        }
    }

    /// 上緣離可視區頂端 8pt；剩餘空間不到 16pt 就置中。
    private func topAnchor(height: CGFloat) -> UnitPoint {
        let slack = metrics.visibleHeight - height
        return slack > AppSpacing.label * 2 ? UnitPoint(x: 0.5, y: AppSpacing.label / slack) : .center
    }

    private func dismissKeyboard() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }

    // MARK: - Copy

    private static let pasteFailure = "剪貼簿裡沒看到邀請碼或連結，請確認家人傳的內容。"
    private var headerMessage: String? {
        phase.isError || dynamicTypeSize.isAccessibilitySize ? nil : "6 位英數字，分前三碼、後三碼。"
    }
}

private extension JoinCodeView {
    enum RevealTarget { case field, reply }

    struct LayoutMetrics: Equatable {
        var visibleHeight: CGFloat = 0
        var sectionHeight: CGFloat = 0
        var fieldHeight: CGFloat = 0
        var inputHeight: CGFloat = 0
    }

    struct SettledLayout: Equatable {
        let metrics: LayoutMetrics
        let isKeyboardUp: Bool
        let feedback: String?
        let phase: JoinCodeFormPhase
    }
}

#if DEBUG
#Preview("空") {
    NavigationStack {
        JoinCodeView(familyStore: .preview(), path: .constant([]))
    }
}
#endif
