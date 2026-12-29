#if DEBUG
import Foundation
import os

extension SignInMethods {
    static let previewLinked = SignInMethods(accountEmail: "chen@example.com", identities: [
        SignInIdentity(id: UUID(), provider: "apple", email: nil),
        SignInIdentity(id: UUID(), provider: "google", email: "chen@example.com")
    ])

    static let previewHiddenEmail = SignInMethods(accountEmail: "x1@privaterelay.appleid.com", identities: [
        SignInIdentity(id: UUID(), provider: "apple", email: "x1@privaterelay.appleid.com")
    ])
}

/// `#Preview` 與 UITest harness 用的假服務：解除與加上 Email 會真的改變清單；綁定一律回「已經屬於另一個帳號」。
final class PreviewSignInMethodsService: SignInMethodsService {
    private let methods: OSAllocatedUnfairLock<SignInMethods>

    init(methods: SignInMethods) {
        self.methods = OSAllocatedUnfairLock(initialState: methods)
    }

    func load() async throws -> SignInMethods { methods.withLock { $0 } }

    func linkApple(idToken: String, nonce: String) async throws { throw Self.taken }

    func linkGoogle(launchFlow: @MainActor @Sendable (_ url: URL) async throws -> URL) async throws {
        throw Self.taken
    }

    func unlink(_ identity: SignInIdentity) async throws {
        methods.withLock { current in
            let left = current.identities.filter { $0.id != identity.id }
            let email = current.losesEmailSignIn(unlinking: identity) ? left.first?.email : current.accountEmail
            current = SignInMethods(accountEmail: email, identities: left)
        }
    }

    func requestEmail(_ email: String) async throws {}

    func confirmEmail(_ email: String, token: String) async throws {
        methods.withLock { $0 = SignInMethods(accountEmail: email, identities: $0.identities) }
    }

    private static let taken = AppError.validationRetryable(
        message: "Identity is already linked to another user", code: SignInMethodErrorCode.identityAlreadyExists
    )
}
#endif
