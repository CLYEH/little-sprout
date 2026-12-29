import SwiftUI

/// LS-17 / 03 Email 登入 · 輸入驗證碼（含 03b 驗證碼錯誤）。
struct OTPVerificationView: View {
    let email: String
    private let flow: EmailCodeFlow
    let onVerified: () -> Void

    @State private var model: OTPVerificationModel
    @State private var didPressSubmitEarly = false
    /// 每次提早送出加一：回話可能藏在鍵盤與釘底鈕後面（大字級），要把它捲進可視區。
    @State private var earlySubmitCount = 0

    private static let codeSectionID = "otp.codeSection"

    /// `cooldownSeconds` 只有 `TapTargetGateHarness`（LS-95）會覆寫成 0：重寄鈕預設在 60 秒
    /// 冷卻期間被「沒收到驗證碼？N 秒後可重新寄送」這段純文字取代（見 `resendRow`），不是
    /// Button、量不到 tap target；點擊目標 gate 要驗的正是那顆重寄 Button，這裡讓 harness
    /// 能直接生成「一開畫面 `canResend` 就是 true」的狀態，不必真的等 60 秒冷卻。所有正式呼叫
    /// 端（`WelcomeView`／`#Preview`）都省略這個參數，沿用預設 60 秒、行為不變。
    init(email: String, authStore: AuthStore, cooldownSeconds: Int = 60, onVerified: @escaping () -> Void) {
        self.init(email: email, flow: .signIn(authStore), cooldownSeconds: cooldownSeconds, onVerified: onVerified)
    }

    init(email: String, flow: EmailCodeFlow, cooldownSeconds: Int = 60, onVerified: @escaping () -> Void) {
        self.email = email
        self.flow = flow
        self.onVerified = onVerified
        _model = State(initialValue: OTPVerificationModel(
            email: email, flow: flow, cooldownSeconds: cooldownSeconds
        ))
    }

    var body: some View {
        ScrollViewReader { scroller in
            form
                .onChange(of: earlySubmitCount) { _, _ in scroller.scrollTo(Self.codeSectionID, anchor: .bottom) }
        }
        // LS-105：CTA 移出可捲動內容、固定在鍵盤上方（safeAreaInset）——AX3 數字鍵盤不隨
        // Dynamic Type 縮放、蓋住整個下半屏時，「確認登入」仍不需捲動就看得到（長輩是 AX
        // 字級主要使用者，可見優先於可捲動；EmailSignInView 同型同法）。LS-109：ScrollView 已自帶
        // 鍵盤 inset，不要再手動補鍵盤高度。
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: flow.confirmTitle, isLoading: model.isVerifying, action: verify)
                .entryBottomBar()
        }
        .entryBackHeader()
        .appBackground()
        .task { model.startCooldown() }
    }

    private var form: some View {
        ScrollableFillView {
            VStack(alignment: .leading, spacing: 0) {
                header
                otpSection
                    .id(Self.codeSectionID)
                    .padding(.top, AppSpacing.block + AppSpacing.label)
                Text(footerNoteText)
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
                    .padding(.top, AppSpacing.block)
                resendRow
                    .padding(.top, AppSpacing.block)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.entryPad)
            .padding(.top, AppSpacing.item)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.item) {
            EntryHeader(title: "輸入驗證碼")
            VStack(alignment: .leading, spacing: AppSpacing.group) {
                Text("6 位數字已寄到")
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextSecondary)
                Text(email)
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextPrimary)
            }
        }
    }

    private var otpSection: some View {
        VStack(alignment: .leading, spacing: AppSpacing.group) {
            OTPCodeField(
                code: Binding(get: { model.code }, set: { model.updateCode($0) }),
                isError: isOTPFieldError,
                isLocked: model.isLocked
            )
            .sensoryFeedback(.error, trigger: model.lockedInputFeedbackTick)
            // R3（LS-92 PR #155 review R2）F6：鎖定理由與「這次操作的結果」兩句併陳，不是
            // `??` 二選一——`model.visibleMessages` 已經處理好順序與是否同時出現，這裡只負責
            // 依 `tone` 選顏色與 icon（F7：verify 限流不是「碼錯」，用中性語氣，不用 danger
            // 紅框驚嘆號）。
            ForEach(model.visibleMessages, id: \.text) { message in
                HStack(spacing: AppSpacing.tight) {
                    Image(systemName: message.tone == .danger ? "exclamationmark.circle.fill" : "clock")
                        .appIconFrame(.small)
                        .foregroundStyle(message.tone == .danger ? Color.lsDanger : Color.lsTextPrimary)
                        .symbolEffect(.bounce, value: model.lockedInputFeedbackTick)
                    Text(message.text)
                        .appFont(.note)
                        .foregroundStyle(message.tone == .danger ? Color.lsDanger : Color.lsTextPrimary)
                }
            }
            // LS-694：未滿 6 碼就按「確認登入」要回話（同邀請碼頁）。次數用完時上面已有鎖定理由，不再催碼數。
            if didPressSubmitEarly, !model.isCodeComplete, !model.isLocked {
                HStack(spacing: AppSpacing.label) {
                    Image(systemName: "exclamationmark.circle.fill")
                        .appIconFrame(.small)
                        .accessibilityHidden(true)
                    Text(earlySubmitReply)
                        .appFont(.note, weight: .semibold)
                }
                .foregroundStyle(Color.lsTextPrimary)
            }
        }
    }

    private var earlySubmitReply: String { "還要再填 \(6 - model.code.count) 個數字" }

    // R3 F7：OTP 欄位紅框只在真的「danger」語氣（碼錯／次數用盡）時出現；verify 限流是
    // 中性語氣，不該讓欄位看起來像「這組碼打錯了」。
    private var isOTPFieldError: Bool {
        model.visibleMessages.contains { $0.tone == .danger }
    }

    private var footerNoteText: String {
        AuthCopy.otpFooterNote(hasMessages: !model.visibleMessages.isEmpty)
    }

    @ViewBuilder
    private var resendRow: some View {
        // LS-17 QA1 R2 F1：padding 移進 Button label（原本掛在外層 Group／Button 外面，
        // SwiftUI 的 padding 不參與 hit test，可點區量不到——merge-reviewer R1 blocker F1）；
        // `.contentShape(Rectangle())` 接在 `.padding()` 之後（I1）。倒數態 HStack 自留同一行
        // padding，一般字級下兩態高度仍一致；I2：這個「等高」只在一般字級成立，AX 字級下倒數
        // 態文案較長會多換一行、比可按態高，屬既有行為、非本次引入，不強求逐 px 相等。
        if model.canResend {
            Button(action: resend) {
                Text("重新寄一次驗證碼")
                    .appFont(.body, weight: .semibold)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, AppSpacing.group)
                    // LS-694：小字級時文字＋padding 只有 41–43pt；46 比 44 留一點捨入緩衝。
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
            }
            .foregroundStyle(Color.lsAccent)
            .disabled(model.isResending || model.isVerifying)
        } else {
            // 四個各自獨立的 Text 在 AX3 下會各自換行，逐行讀出來變成打散的欄位（R3 review
            // B4：「沒收到｜　｜秒後可」三欄式亂序）。併成單一 Text 讓它像一般段落那樣整段
            // 換行，數字段用 monospacedDigit 避免倒數時寬度跳動。I-3／R2（LS-92）：resend()
            // 自己的 429 沿用同一列版面，只在 `model.isResendRateLimited` 時換一句文案，
            // 有真實秒數（`resendRateLimitSecondsAreReal`）才顯示數字並倒數（R2 F3），
            // 不另畫新版面。
            HStack(spacing: AppSpacing.tight) {
                Image(systemName: "clock")
                    .appIconFrame(.medium)
                    .accessibilityHidden(true)
                Text(cooldownText)
                    .appFont(.body)
                    .monospacedDigit()
            }
            .foregroundStyle(Color.lsTextSecondary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.group)
            .frame(minHeight: 46)
            .accessibilityElement(children: .combine)
        }
    }

    private var cooldownText: String {
        guard model.isResendRateLimited else {
            return "沒收到驗證碼？\(model.resendCooldown) 秒後可重新寄送"
        }
        // R3 F8／R4 m1／m2：秒數 ≥90 換算成分鐘、≥3600 換算成小時，不逐秒報數字給長輩看；
        // `waitClause` 自己決定「請等」到數字之間該不該留空格，這裡不再自己組字串（R4 m1）。
        guard model.resendRateLimitSecondsAreReal else {
            return "寄送太頻繁了，請稍後再試"
        }
        return "寄太頻繁了，\(OTPVerificationModel.waitClause(seconds: model.resendCooldown))"
    }

    private func verify() {
        guard model.isCodeComplete || model.isLocked else {
            didPressSubmitEarly = true
            earlySubmitCount += 1
            AccessibilityNotification.Announcement(earlySubmitReply).post()
            return
        }
        Task {
            if await model.verify() {
                onVerified()
            }
        }
    }

    private func resend() {
        // 重寄會清空已打的碼，不要緊接著催「還要再填 6 個數字」。
        didPressSubmitEarly = false
        Task { await model.resend() }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        OTPVerificationView(email: "grandma@example.com", authStore: .preview()) {}
    }
}
#endif
