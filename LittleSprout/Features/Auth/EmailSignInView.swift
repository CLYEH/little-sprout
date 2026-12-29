import SwiftUI

/// LS-17 / 02 Email 登入 · 輸入信箱（含 02b 格式錯誤）。
///
/// 設計稿的「Email Print」裝飾卡（相片沖印品母題延伸到 Email 畫面，顯示信箱網域）純屬視覺
/// 裝飾、與登入功能無關，本票聚焦「Email OTP 完整流程可用」這條驗收條件，先不做——
/// 詳見 handoff 未完成欄。
struct EmailSignInView: View {
    private let flow: EmailCodeFlow
    let onCodeSent: (String) -> Void

    @State private var model: EmailSignInModel

    init(authStore: AuthStore, onCodeSent: @escaping (String) -> Void) {
        self.init(flow: .signIn(authStore), onCodeSent: onCodeSent)
    }

    init(flow: EmailCodeFlow, onCodeSent: @escaping (String) -> Void) {
        self.flow = flow
        self.onCodeSent = onCodeSent
        _model = State(initialValue: EmailSignInModel(flow: flow))
    }

    var body: some View {
        ScrollableFillView {
            VStack(alignment: .leading, spacing: 0) {
                EntryHeader(title: flow.title, message: flow.message)

                LabeledTextField(
                    label: "Email 地址",
                    placeholder: "yourname@example.com",
                    text: Binding(get: { model.email }, set: { model.updateEmail($0) }),
                    helpText: model.errorMessage ?? AuthCopy.emailHelpText,
                    isError: model.errorMessage != nil,
                    keyboardType: .emailAddress,
                    textContentType: .emailAddress,
                    submitLabel: .send,
                    onSubmit: send,
                    accessibilityIdentifier: QAAccessibilityID.emailField,
                    usesEntryMetrics: true
                )
                .padding(.top, AppSpacing.section)

                if let footnote = flow.footnote {
                    Text(footnote)
                        .appFont(.body)
                        .foregroundStyle(Color.lsTextSecondary)
                        .padding(.top, AppSpacing.block)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, AppSpacing.entryPad)
            .padding(.top, AppSpacing.item)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        // LS-105：CTA 固定在鍵盤上方（safeAreaInset），理由同 OTPVerificationView。LS-109：ScrollView
        // 已自帶鍵盤 inset，不要再手動補鍵盤高度。
        .safeAreaInset(edge: .bottom) {
            PrimaryButton(title: "寄送驗證碼", isLoading: model.isSending, action: send)
                .entryBottomBar()
        }
        .entryBackHeader()
        .appBackground()
    }

    private func send() {
        Task {
            // LS-156 R2（merge-review R1 F1）：用 model 回報的 `lastSentEmail`，不是事後重讀
            // `trimmedEmail`——`await` 之後 `email` 可能已被使用者改寫，`lastSentEmail` 才是
            // 真正寄碼用的那個值，讓下一頁 OTPVerificationView／verifyEmailOTP 收到同一個值。
            if await model.sendCode(), let sentEmail = model.lastSentEmail {
                onCodeSent(sentEmail)
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        EmailSignInView(authStore: .preview()) { _ in }
    }
}
#endif
