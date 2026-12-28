import SwiftUI
import UIKit

/// LS-18 / 06 輸入邀請碼（含 06b 已過期／06c 次數用盡）。版式依柔粉提案板「C / 19 輸入邀請碼」
/// （`utKde`，LS-685）：Header → 邀請碼欄 → 說明（依狀態切換）→ 貼上邀請連結 → 釘底主要動作。
/// 06b／06c 稿面沒有板，沿用同一版面：欄位下換成判決句、說明換成原因，主要動作換成「跟家人要新的」。
struct JoinCodeView: View {
    let familyStore: FamilyStore
    @Binding var path: [FamilyOnboardingRoute]

    @State private var code: String
    /// 碼沒填滿就按送出過——要回話「還要再填幾個字」（按鈕不變灰，全稿驗證型 disable＝0）。
    @State private var didPressSubmitEarly = false
    /// 每次提早送出加一：回話可能正藏在鍵盤與釘底鈕後面（大字級），要把它捲進可視區。
    @State private var earlySubmitCount = 0

    private static let codeSectionID = "joinCode.codeSection"
    @State private var pasteFeedback: String?
    /// 釘底帶照正常排法會讓邀請碼欄放不下（小螢幕或 iPad 橫向的大字級）：iPad 兩顆鈕改並排，
    /// 貼上失敗的提示顯示期間暫代貼上鈕的位置。
    @State private var isBarTight = false
    // R1（同 InviteFamilyView copiedFeedbackTask）：離開畫面時取消還沒到期的回饋 Task，不要在
    // 使用者已經看不到這個畫面時還跑一個空等幾秒才清狀態的殘留 Task。
    @State private var pasteFeedbackTask: Task<Void, Never>?
    @State private var isKeyboardUp = false
    @State private var metrics = LayoutMetrics()
    /// 鍵盤開著、放不下整段時優先露出哪一個：正在打的字，還是剛按送出得到的回話。
    @State private var revealTarget = RevealTarget.field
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

    /// 鍵盤開著時內容區只剩半屏，貼上鈕會整顆落在釘底鈕後面（LS-697）——改跟主鈕一起釘在鍵盤上方。
    /// 更大的字級與 iPhone 橫向放不下兩顆鈕加邀請碼欄，維持原位跟著內容捲。
    private var pinsPasteSection: Bool {
        isKeyboardUp && verticalSizeClass != .compact && dynamicTypeSize <= .accessibility3
    }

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
                    reveal(with: scroller)
                    AccessibilityNotification.Announcement(errorHeadline).post()
                }
                .onChange(of: code) { _, _ in
                    revealTarget = .field
                    guard isKeyboardUp else { return }
                    reveal(with: scroller)
                }
                // 鍵盤到位後才把貼上鈕釘上去（提早釘會蓋住剛點的欄位）；欄位由下面的 `.task` 捲回來。
                .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
                    if !isKeyboardUp { revealTarget = .field }
                    withAnimation(.easeOut(duration: 0.2)) { isKeyboardUp = true }
                }
                // 鍵盤升起、釘底帶變高（貼上鈕、提示）、轉向、欄位下方多一行字，都會改變看得到的範圍：等新尺寸排定才捲。
                // 當下就捲會用到舊的範圍；同一個目標在前一次捲動動畫裡再捲又會被忽略，欄位就留在釘底帶後面。
                // 所以排定後只捲一次，動畫結束再對一次。
                // 貼上鈕沒釘著時提示在內容裡，出現時不捲：使用者正看著那裡。
                .task(id: SettledLayout(
                    metrics: metrics, isKeyboardUp: isKeyboardUp, pinnedFeedback: pinsPasteSection ? pasteFeedback : nil
                )) {
                    guard isKeyboardUp, (try? await Task.sleep(for: .milliseconds(50))) != nil else { return }
                    if pinsPasteSection, metrics.visibleHeight < metrics.inputHeight { isBarTight = true }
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
                EntryHeader(title: "輸入邀請碼", message: phase.isError ? nil : "6 位英數字，分前三碼、後三碼。")
                codeSection
                    .id(Self.codeSectionID)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metrics.sectionHeight = $0 }
                    .padding(.top, AppSpacing.section)
                detailSection
                    .padding(.top, AppSpacing.section)
                if !pinsPasteSection {
                    pasteSection
                        .padding(.top, AppSpacing.section)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.entryPad)
            .padding(.top, AppSpacing.item)
            .padding(.bottom, AppSpacing.item)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // 掛在 `safeAreaInset` 裡面：量到的是扣掉返回列、釘底帶與鍵盤之後真正看得到的高度。
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { metrics.visibleHeight = $0 }
        // 主要動作固定在鍵盤上方（同 Email／OTP）；ScrollView 已自帶鍵盤 inset，不要再手動補鍵盤高度（LS-109）。
        .safeAreaInset(edge: .bottom) {
            barLayout {
                if pinsPasteSection {
                    pasteSection
                }
                primaryAction
            }
            .entryBottomBar()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            isKeyboardUp = false
            isBarTight = false
        }
        .entryBackHeader()
        .appBackground()
        .onAppear { familyStore.resetRequestJoinState() }
        .onChange(of: code) { _, _ in
            // 使用者開始修正輸入就把上一次的錯誤視覺清掉——同 CreateFamilyView
            // `showsEmptyNameMessage` 隨輸入變動清除的既有慣例。
            familyStore.resetRequestJoinState()
        }
        .onDisappear { pasteFeedbackTask?.cancel() }
    }

    // MARK: - Sections

    private var codeSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            InviteCodeField(code: $code, isError: phase.isError) { metrics.inputHeight = $0 }
            if phase.isError {
                errorRow
            } else {
                Text("英文字母不分大小寫")
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
                if remainingCount > 0, didPressSubmitEarly || !code.isEmpty {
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
                Text(policyNoteText)
                Text(prewrittenNoteText)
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
            Text(errorHeadline)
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
                loadingTitle: "正在送出申請…",
                action: submit
            )
        case .expired, .exhausted:
            // 06b／06c 的主要動作是「傳訊息跟家人要新的」，不是重送同一支已經確定過期／用盡的碼
            // ——樣式用 `PrimaryButtonLabel`（LS-462，與 `PrimaryButton` 同一組常數）。
            ShareLink(item: prewrittenMessage) {
                PrimaryButtonLabel(icon: "paperplane.fill", title: "傳訊息跟家人要新的")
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
            showPasteFeedback("剪貼簿裡沒看到邀請碼或連結，請確認家人傳的內容。")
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

    private var pasteSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            if !isBarTight || pasteFeedback == nil {
                SecondaryButton(title: "改用貼上邀請連結", action: pasteFromClipboard)
            }
            if let pasteFeedback {
                Text(pasteFeedback)
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// 整段放得下就整段露出；放不下時露出邀請碼白框，連白框都放不下就讓框裡的字置中。
    private func reveal(with scroller: ScrollViewProxy) {
        if revealTarget == .reply || metrics.sectionHeight <= metrics.visibleHeight {
            scroller.scrollTo(Self.codeSectionID, anchor: .bottom)
        } else {
            scroller.scrollTo(
                InviteCodeField.inputID, anchor: metrics.inputHeight <= metrics.visibleHeight ? .bottom : .center
            )
        }
    }

    // MARK: - Copy

    private var errorHeadline: String {
        switch phase {
        case .expired: "這組邀請碼已經過期了。"
        case .exhausted: "這組邀請碼的次數用完了。"
        case .genericError(let error): error.userFacingMessage
        case .idle, .submitting: ""
        }
    }

    private var policyNoteText: String {
        switch phase {
        case .expired: "邀請碼從產生那天算 7 天。"
        case .exhausted: "一組邀請碼最多 5 位家人可以用，避免被轉傳出去。"
        case .idle, .submitting, .genericError: ""
        }
    }

    private var prewrittenMessage: String {
        switch phase {
        case .expired: "我的邀請碼過期了，可以再產生一組新的給我嗎？"
        case .exhausted: "邀請碼的名額用完了，可以再產生一組新的給我嗎？"
        case .idle, .submitting, .genericError: ""
        }
    }

    private var prewrittenNoteText: String {
        "按下後會開啟訊息，內容先幫你寫好：「\(prewrittenMessage)」"
    }
}

private extension JoinCodeView {
    enum RevealTarget { case field, reply }

    struct LayoutMetrics: Equatable {
        var visibleHeight: CGFloat = 0
        var sectionHeight: CGFloat = 0
        var inputHeight: CGFloat = 0
    }

    struct SettledLayout: Equatable {
        let metrics: LayoutMetrics
        let isKeyboardUp: Bool
        let pinnedFeedback: String?
    }
}

#if DEBUG
#Preview("空") {
    NavigationStack {
        JoinCodeView(familyStore: .preview(), path: .constant([]))
    }
}
#endif
