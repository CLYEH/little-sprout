import Foundation

/// LS-729：可以綁到帳號上的第三方登入方式。Email 驗證碼不在這裡——它看的是帳號的主要 Email
/// 收不收得到信（`SignInMethods.usableEmail`），不是一筆要綁定的身分。
enum LinkableProvider: String, CaseIterable, Identifiable, Sendable {
    case apple
    case google

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .apple: return "Apple"
        case .google: return "Google"
        }
    }
}

/// 帳號上已綁定的一筆身分（後端 `auth.identities` 的一列）。
struct SignInIdentity: Equatable, Identifiable, Sendable {
    let id: UUID
    let provider: String
    let email: String?
}

/// 目前帳號的登入方式。
struct SignInMethods: Equatable, Sendable {
    let accountEmail: String?
    let identities: [SignInIdentity]

    func identity(for provider: LinkableProvider) -> SignInIdentity? {
        identities.first { $0.provider == provider.rawValue }
    }

    /// 後端在只剩一筆身分時拒絕解除（`single_identity_not_deletable`），畫面用同一條規則決定要不要給按鈕。
    var canUnlink: Bool { identities.count >= 2 }

    /// 收得到驗證碼的 Email。後端用帳號的主要 Email 認人，所以不論當初用哪種方式註冊，只要它是真實
    /// 信箱就能登入；Apple「隱藏我的電子郵件」的轉寄地址使用者自己不知道，視為沒有。
    var usableEmail: String? {
        guard let accountEmail, !accountEmail.isEmpty, !Self.isAppleRelay(accountEmail) else { return nil }
        return accountEmail
    }

    /// 解除 `identity` 後，現在的 Email 還能不能收驗證碼登入：剩下的身分都沒有這個 Email 時，後端會把主要
    /// Email 換成其中一筆的，原本的 Email 就認不得了。解除前的確認畫面要先講。
    func losesEmailSignIn(unlinking identity: SignInIdentity) -> Bool {
        guard let email = usableEmail?.lowercased() else { return false }
        return !hasOther(than: identity, email: email)
    }

    /// 另一筆身分有同一個 Email 時，後端會在下次用 `identity` 登入時自動把它綁回這個帳號。
    func relinksOnNextSignIn(unlinking identity: SignInIdentity) -> Bool {
        guard let email = identity.email?.lowercased() else { return false }
        return hasOther(than: identity, email: email)
    }

    private func hasOther(than identity: SignInIdentity, email: String) -> Bool {
        identities.contains { $0.id != identity.id && $0.email?.lowercased() == email }
    }

    /// 現在能用來登入的方式，依畫面順序。
    var usableNames: [String] {
        let linked = LinkableProvider.allCases.filter { identity(for: $0) != nil }.map(\.displayName)
        return linked + (usableEmail == nil ? [] : ["Email"])
    }

    /// 解除 `provider` 之後還能用的方式。
    func usableNames(unlinking provider: LinkableProvider) -> [String] {
        let losesEmail = identity(for: provider).map(losesEmailSignIn) ?? false
        return usableNames.filter { $0 != provider.displayName && !(losesEmail && $0 == "Email") }
    }

    static func isAppleRelay(_ email: String) -> Bool {
        email.lowercased().hasSuffix("@privaterelay.appleid.com")
    }
}

/// 後端 Auth 錯誤碼裡，綁定流程要分開處理的幾個。
enum SignInMethodErrorCode {
    /// 這個 Apple／Google 已經綁在某個帳號上（可能是別的帳號，也可能就是目前這個）。
    static let identityAlreadyExists = "identity_already_exists"
    /// 要加上的 Email 已經屬於別的帳號。
    static let emailExists = "email_exists"
    /// 只剩一筆身分，不能解除。
    static let lastIdentity = "single_identity_not_deletable"
    /// 解除後主要 Email 要換成剩下那筆的，但那個 Email 是別的帳號的。
    static let remainingEmailTaken = "email_conflict_identity_not_deletable"
    static let emailRateLimited = "over_email_send_rate_limit"
}

/// OAuth 綁定回到 app 的網址。失敗時後端把 `error_code` 放在 query 或 fragment；SDK 解這種網址只會丟出
/// 流程錯誤、錯誤碼不保留，所以交給 SDK 前先自己讀。
enum LinkCallback {
    static func appError(from url: URL) -> AppError? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        var fragment = URLComponents()
        fragment.percentEncodedQuery = components.percentEncodedFragment
        let items = (components.queryItems ?? []) + (fragment.queryItems ?? [])
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        guard let error = value("error_code") ?? value("error") else { return nil }
        return .rejected(message: value("error_description") ?? error, code: error)
    }
}
