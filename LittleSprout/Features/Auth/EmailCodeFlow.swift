import Foundation

/// 「輸入信箱 → 輸入驗證碼」兩頁共用的動作與文案：登入（LS-17）與替帳號加上 Email（LS-729）。
struct EmailCodeFlow {
    let title: String
    let message: String
    var footnote: String?
    let confirmTitle: String
    let send: @MainActor (_ email: String) async throws -> Void
    let verify: @MainActor (_ email: String, _ token: String) async throws -> Void
    var sendErrorMessage: (AppError) -> String = { $0.userFacingMessage }

    static func signIn(_ authStore: AuthStore) -> EmailCodeFlow {
        EmailCodeFlow(
            title: "用 Email 登入",
            message: "我們會寄一組 6 位數字的驗證碼到你的信箱，不用記密碼。",
            footnote: "沒有 Apple 帳號，或不方便用 Apple 登入時，用 Email 一樣可以登入。",
            confirmTitle: "確認登入",
            send: { try await authStore.sendEmailOTP(email: $0) },
            verify: { _ = try await authStore.verifyEmailOTP(email: $0, token: $1) }
        )
    }

    static func addEmail(_ service: any SignInMethodsService) -> EmailCodeFlow {
        EmailCodeFlow(
            title: "加上 Email",
            message: "加上後，也可以用這個 Email 收驗證碼，登入同一個帳號。",
            confirmTitle: "確認",
            send: { try await service.requestEmail($0) },
            verify: { try await service.confirmEmail($0, token: $1) },
            sendErrorMessage: { error in
                error.code == SignInMethodErrorCode.emailExists
                    ? "這個 Email 已經用在另一個 Sprout Day 帳號，沒有加上。"
                    : error.userFacingMessage
            }
        )
    }
}

extension OTPVerificationModel {
    convenience init(email: String, authStore: AuthStore, maxAttempts: Int = 5, cooldownSeconds: Int = 60) {
        self.init(email: email, flow: .signIn(authStore), maxAttempts: maxAttempts, cooldownSeconds: cooldownSeconds)
    }
}
