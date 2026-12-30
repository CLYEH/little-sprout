import Foundation

/// 「登入方式」畫面隨狀態變的文案。
enum SignInMethodsCopy {
    /// 清單下方說明；沒有綁 Apple／Google 的帳號（只用 Email）不需要。
    static func footer(_ methods: SignInMethods) -> String? {
        let linked = LinkableProvider.allCases.filter { methods.identity(for: $0) != nil }
        guard let first = linked.first else { return nil }
        return methods.canUnlink
            ? "解除後至少要留一種綁定的登入方式。"
            : "\(first.displayName) 是目前唯一綁定的方式，要先再綁一種才能解除。"
    }

    static func unlinkBody(_ methods: SignInMethods, provider: LinkableProvider) -> String {
        let name = provider.displayName
        var lost = "解除後，就不能再用這個 \(name) 帳號登入。"
        if let identity = methods.identity(for: provider) {
            if methods.relinksOnNextSignIn(unlinking: identity) {
                lost = "解除後，如果再用這個 \(name) 帳號登入，會自動綁回這個帳號。"
                if let email = methods.usableEmail, methods.losesEmailSignIn(unlinking: identity) {
                    lost += "但不能再用 \(email) 收驗證碼登入。"
                }
            } else if let email = methods.usableEmail, methods.losesEmailSignIn(unlinking: identity) {
                lost = "解除後，就不能再用這個 \(name) 帳號，也不能用 \(email) 收驗證碼登入。"
            }
        }
        let left = methods.usableNames(unlinking: provider).joined(separator: "、")
        let kept = left.isEmpty ? "" : "你還可以用 \(left) 登入。"
        return "\(lost)\n\n\(kept)照片、日記和家庭都不受影響。"
    }

    /// - Parameter canAddEmail: 畫面上有沒有「加上」Email 的按鈕；沒有就不能叫使用者去加。
    static func unlinkError(_ error: AppError, canAddEmail: Bool) -> String {
        switch error.code {
        case SignInMethodErrorCode.lastIdentity:
            return "這是目前唯一綁定的方式，要先再綁一種才能解除。"
        case SignInMethodErrorCode.remainingEmailTaken:
            return "剩下那種方式的 Email 已經用在另一個帳號，所以不能解除。" + (canAddEmail ? "請先加上別的 Email。" : "")
        default:
            return error.userFacingMessage
        }
    }

    static func addEmailError(_ error: AppError) -> String {
        switch error.code {
        case SignInMethodErrorCode.emailExists:
            return "這個 Email 已經用在另一個 Sprout Day 帳號，沒有加上。"
        case SignInMethodErrorCode.emailRateLimited:
            return "現在寄信太頻繁，請等一下再試一次。"
        default:
            return error.userFacingMessage
        }
    }
}
