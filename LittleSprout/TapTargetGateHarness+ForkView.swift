#if DEBUG
import SwiftUI

extension TapTargetGateHarness {
    /// LS-685：進入流程畫面指定外觀——launch argument `-LSEntryScheme light|dark`（同 `foodRecordDarkKey`
    /// 手法）。不靠 `XCUIDevice.shared.appearance`：它在新建的模擬器上不會讓 app 變深（CI 每次都是新機）。
    static var entryColorScheme: ColorScheme? {
        switch UserDefaults.standard.string(forKey: "LSEntryScheme") {
        case "dark": .dark
        case "light": .light
        default: nil
        }
    }

    @MainActor
    static func entryHost(_ screen: TapTargetGateScreenName) -> some View {
        entryScreen(screen).preferredColorScheme(entryColorScheme)
    }

    /// cooldownSeconds: 0：一開畫面 `canResend` 就是 true，重寄 Button 立刻顯示
    /// （見 `OTPVerificationView.init` 文件註解），不必真的等 60 秒冷卻。
    @MainActor
    static var otpVerificationHost: some View {
        NavigationStack {
            OTPVerificationView(email: "grandma@example.com", authStore: .preview(), cooldownSeconds: 0) {}
        }
        .preferredColorScheme(entryColorScheme)
    }

    @MainActor
    @ViewBuilder
    private static func entryScreen(_ screen: TapTargetGateScreenName) -> some View {
        switch screen {
        case .forkViewNoFamily: ForkViewSignOutHost()
        case .familyLookupFailed: ForkViewSignOutHost(showsLookupFailed: true)
        case .emailSignIn: NavigationStack { EmailSignInView(authStore: .preview()) { _ in } }
        case .createFamily: NavigationStack { CreateFamilyView(familyStore: .preview()) }
        case .joinCode:
            NavigationStack { JoinCodeView(familyStore: .preview(), path: .constant([])) }
                // `-LSEntryPasteboard <字串>`：由 app 自己放剪貼簿，UITest 貼上時才不會跳權限框卡住主執行緒。
                .onAppear {
                    if let text = UserDefaults.standard.string(forKey: "LSEntryPasteboard") {
                        UIPasteboard.general.string = text
                    }
                }
        case .joinWaiting:
            NavigationStack {
                JoinWaitingView(
                    familyStore: .preview(), path: .constant([]), requestID: UUID(), familyID: UUID(),
                    familyName: "陳家", submittedAt: Date()
                )
            }
        default: welcomeHost
        }
    }
}

/// LS-505：已登入、無家庭的一般三岔路頁（或 `showsLookupFailed`＝家庭查詢失敗兜底頁）harness host。依 `authStore.session == nil` 切回
/// `WelcomeView`，鏡像 `RootView` 的 `.welcome` 分支，讓 UITest 能驗證「點登出 → 回到登入頁」。
struct ForkViewSignOutHost: View {
    var showsLookupFailed = false
    @State private var authStore = ForkViewSignOutHost.makeAuthStore()
    @State private var familyStore = ForkViewSignOutHost.makeFamilyStore()
    @State private var pendingInviteCode: String?

    var body: some View {
        if authStore.session == nil {
            WelcomeView(authStore: authStore)
        } else if showsLookupFailed {
            FamilyLookupFailedView(
                message: "伺服器發生問題，請稍後再試一次。",
                signOut: { try await authStore.signOut() },
                retry: {}
            )
        } else {
            ForkView(
                authStore: authStore, familyStore: familyStore, childrenStore: .preview(),
                timelineStore: .preview(), albumsStore: .preview(), eulaStore: .preview(shouldPresent: false),
                accountAPIClient: PreviewAccountAPIClient(), resumer: .preview(),
                pendingInviteCode: $pendingInviteCode
            )
        }
    }

    /// `-LSEntryForkSuspended YES`：帳號停權時的三岔路（底部多「登出／刪除帳號」，LS-697）。
    private static func makeFamilyStore() -> FamilyStore {
        let store = FamilyStore.preview()
        if UserDefaults.standard.bool(forKey: "LSEntryForkSuspended") {
            store.seedSuspendedForPreview()
        }
        return store
    }

    private static func makeAuthStore() -> AuthStore {
        let store = AuthStore.preview()
        store.seedSessionForPreview(
            AuthSession(userID: UUID(), email: "fork-harness@example.com", expiresAt: .distantFuture)
        )
        return store
    }
}
#endif
