import Foundation
@testable import LittleSprout
import os
import XCTest

/// `SupabaseSignInMethodsService` 真正送出的請求與錯誤碼轉換（`MockURLProtocol`，不打真網路）。
final class SupabaseSignInMethodsServiceTests: XCTestCase {
    private static let userID = UUID()
    private static let googleID = UUID()
    private static let appleID = UUID()

    override func tearDown() {
        MockURLProtocol.setHandler(nil)
        super.tearDown()
    }

    func test_load_mapsIdentities() async throws {
        let (service, _) = try await makeService()

        let methods = try await service.load()

        XCTAssertEqual(methods.accountEmail, "chen@example.com")
        XCTAssertEqual(methods.identity(for: .google)?.id, Self.googleID)
        XCTAssertEqual(methods.identity(for: .google)?.email, "chen@example.com")
        XCTAssertEqual(methods.identity(for: .apple)?.id, Self.appleID)
    }

    func test_unlink_deletesThatIdentity() async throws {
        let (service, requests) = try await makeService()

        try await service.unlink(SignInIdentity(id: Self.googleID, provider: "google", email: nil))

        let deleted = requests.withLock { $0 }.filter { $0.hasPrefix("DELETE") }
        XCTAssertEqual(deleted.map { $0.lowercased() }, [
            "delete /auth/v1/user/identities/\(Self.googleID.uuidString.lowercased())"
        ])
    }

    /// 別的裝置已經解除過：不送刪除請求，也不算錯誤。
    func test_unlink_alreadyGone_isNotAnError() async throws {
        let (service, requests) = try await makeService()

        try await service.unlink(SignInIdentity(id: UUID(), provider: "google", email: nil))

        XCTAssertFalse(requests.withLock { $0 }.contains { $0.hasPrefix("DELETE") })
    }

    func test_linkApple_takenByAnotherAccount_keepsErrorCode() async throws {
        let (service, _) = try await makeService(linkFails: true)

        do {
            try await service.linkApple(idToken: "token", nonce: "nonce")
            XCTFail("應該要 throw")
        } catch {
            XCTAssertEqual((error as? AppError)?.code, SignInMethodErrorCode.identityAlreadyExists)
        }
    }

    func test_addEmail_requestsChangeThenVerifiesAsEmailChange() async throws {
        let (service, requests) = try await makeService()

        try await service.requestEmail("mei@example.com")
        try await service.confirmEmail("mei@example.com", token: "123456")

        let sent = requests.withLock { $0 }
        XCTAssertTrue(sent.contains("PUT /auth/v1/user email=mei@example.com"), "\(sent)")
        XCTAssertTrue(sent.contains("POST /auth/v1/verify email=mei@example.com type=email_change"), "\(sent)")
    }

    /// 已登入的服務，以及之後每個請求的「方法 路徑」（有帶時加上 email 與 type）。
    private func makeService(
        linkFails: Bool = false
    ) async throws -> (SupabaseSignInMethodsService, OSAllocatedUnfairLock<[String]>) {
        let requests = OSAllocatedUnfairLock<[String]>(initialState: [])
        let session = SessionFixture.json(userID: Self.userID, email: "chen@example.com")
        let user = try Self.userJSON(fromSession: session)
        let client = TestSupabaseClient.make { request in
            let body = request.bodyData.flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [String: Any]
            var line = "\(request.httpMethod ?? "") \(request.url?.path ?? "")"
            for key in ["email", "type"] {
                if let value = body?[key] as? String { line += " \(key)=\(value)" }
            }
            requests.withLock { [line] in $0.append(line) }

            if linkFails, body?["link_identity"] as? Bool == true {
                let error = #"{"error_code":"identity_already_exists","msg":"Identity is already linked"}"#
                return MockURLProtocol.StubResponse(statusCode: 422, body: Data(error.utf8))
            }
            let isUser = request.url?.path == "/auth/v1/user"
            return MockURLProtocol.StubResponse(statusCode: 200, body: isUser ? user : session)
        }
        _ = try await client.auth.signInWithIdToken(credentials: .init(provider: .google, idToken: "t"))
        requests.withLock { $0 = [] }
        return (SupabaseSignInMethodsService(client: client), requests)
    }

    private static func userJSON(fromSession session: Data) throws -> Data {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: session) as? [String: Any])
        var user = try XCTUnwrap(root["user"] as? [String: Any])
        user["identities"] = [("google", googleID), ("apple", appleID)].map { provider, id in
            [
                "id": "\(provider)-sub", "identity_id": id.uuidString, "user_id": userID.uuidString,
                "provider": provider, "identity_data": ["email": "chen@example.com"]
            ] as [String: Any]
        }
        return try JSONSerialization.data(withJSONObject: user)
    }
}
