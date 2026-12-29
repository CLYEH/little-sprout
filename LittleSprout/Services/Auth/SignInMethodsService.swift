import Auth
import AuthenticationServices
import Foundation
import Supabase
import SwiftUI

/// LS-729：查看、綁定、解除登入方式。失敗一律是 `AppError`，唯一例外同 `AuthService.signInWithGoogle`：
/// 使用者關掉 Google 面板時，`ASWebAuthenticationSessionError` 原樣往上拋，由呼叫端靜默處理。
protocol SignInMethodsService: Sendable {
    func load() async throws -> SignInMethods
    func linkApple(idToken: String, nonce: String) async throws
    func linkGoogle(launchFlow: @MainActor @Sendable (_ url: URL) async throws -> URL) async throws
    func unlink(_ identity: SignInIdentity) async throws
    /// 寄驗證碼到要加上的 Email。
    func requestEmail(_ email: String) async throws
    /// 驗證後，這個 Email 成為帳號的主要 Email。
    func confirmEmail(_ email: String, token: String) async throws
}

extension EnvironmentValues {
    /// nil（未注入的 preview／harness）時設定頁不顯示「登入方式」列。
    @Entry var signInMethodsService: (any SignInMethodsService)?
}

/// 綁定與解除需要後端開啟 manual linking。session 變化由 SDK 的 `authStateChanges` 通知
/// `SupabaseAuthService`，這裡不另外寫快取。
final class SupabaseSignInMethodsService: SignInMethodsService {
    private static let redirectURL = URL(string: "sproutday://auth/callback")!

    private let client: SupabaseClient

    init(client: SupabaseClient) {
        self.client = client
    }

    func load() async throws -> SignInMethods {
        try await mapped {
            let user = try await self.client.auth.user()
            return SignInMethods(
                accountEmail: user.email,
                identities: (user.identities ?? []).map { identity in
                    SignInIdentity(
                        id: identity.identityId,
                        provider: identity.provider,
                        email: identity.identityData?["email"]?.stringValue
                    )
                }
            )
        }
    }

    func linkApple(idToken: String, nonce: String) async throws {
        try await mapped {
            _ = try await self.client.auth.linkIdentityWithIdToken(
                credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
            )
        }
    }

    func linkGoogle(launchFlow: @MainActor @Sendable (_ url: URL) async throws -> URL) async throws {
        do {
            let response = try await client.auth.getLinkIdentityURL(provider: .google, redirectTo: Self.redirectURL)
            let callback = try await launchFlow(response.url)
            if let error = LinkCallback.appError(from: callback) { throw error }
            _ = try await client.auth.session(from: callback)
        } catch let error as ASWebAuthenticationSessionError {
            throw error
        } catch {
            throw AppError.map(error)
        }
    }

    func unlink(_ identity: SignInIdentity) async throws {
        try await mapped {
            let user = try await self.client.auth.user()
            // 別的裝置已經解除過：結果就是使用者要的，不當成錯誤。
            guard let target = user.identities?.first(where: { $0.identityId == identity.id }) else { return }
            try await self.client.auth.unlinkIdentity(target)
        }
        // 解除可能換掉帳號的主要 Email，刷新讓本機 session 跟上；解除本身已成功，刷新失敗不回報。
        _ = try? await client.auth.refreshSession()
    }

    func requestEmail(_ email: String) async throws {
        try await mapped {
            _ = try await self.client.auth.update(user: UserAttributes(email: email))
        }
    }

    func confirmEmail(_ email: String, token: String) async throws {
        try await mapped {
            _ = try await self.client.auth.verifyOTP(email: email, token: token, type: .emailChange)
        }
    }

    private func mapped<Value: Sendable>(_ work: () async throws -> Value) async throws -> Value {
        do {
            return try await work()
        } catch {
            throw AppError.map(error)
        }
    }
}
