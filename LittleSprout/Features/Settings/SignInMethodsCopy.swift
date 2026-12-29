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
        if let identity = methods.identity(for: provider), let email = methods.usableEmail,
           methods.losesEmailSignIn(unlinking: identity) {
            lost = "解除後，就不能再用這個 \(name) 帳號，也不能用 \(email) 收驗證碼登入。"
        }
        let left = methods.usableNames(unlinking: provider).joined(separator: "、")
        let kept = left.isEmpty ? "" : "你還可以用 \(left) 登入。"
        return "\(lost)\n\n\(kept)照片、日記和家庭都不受影響。"
    }
}
