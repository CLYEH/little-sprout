import Foundation
@testable import LittleSprout
import os
import XCTest

final class SignInMethodsTests: XCTestCase {
    private let apple = SignInIdentity(id: UUID(), provider: "apple", email: "x1@privaterelay.appleid.com")
    private let google = SignInIdentity(id: UUID(), provider: "google", email: "Chen@gmail.com")
    private let email = SignInIdentity(id: UUID(), provider: "email", email: "chen@gmail.com")

    func test_canUnlink_needsAnotherIdentity() {
        XCTAssertFalse(SignInMethods(accountEmail: "chen@gmail.com", identities: [google]).canUnlink)
        XCTAssertTrue(SignInMethods(accountEmail: "chen@gmail.com", identities: [google, apple]).canUnlink)
    }

    func test_usableEmail_ignoresAppleRelayAndEmpty() {
        XCTAssertEqual(SignInMethods(accountEmail: "chen@gmail.com", identities: []).usableEmail, "chen@gmail.com")
        XCTAssertNil(SignInMethods(accountEmail: "x1@PrivateRelay.appleid.com", identities: []).usableEmail)
        XCTAssertNil(SignInMethods(accountEmail: "", identities: []).usableEmail)
        XCTAssertNil(SignInMethods(accountEmail: nil, identities: []).usableEmail)
    }

    func test_losesEmailSignIn_onlyWhenNoOtherIdentityHasThatEmail() {
        let onlyGoogle = SignInMethods(accountEmail: "chen@gmail.com", identities: [google, apple])
        XCTAssertTrue(onlyGoogle.losesEmailSignIn(unlinking: google))
        XCTAssertFalse(onlyGoogle.losesEmailSignIn(unlinking: apple))

        let alsoEmail = SignInMethods(accountEmail: "chen@gmail.com", identities: [google, email])
        XCTAssertFalse(alsoEmail.losesEmailSignIn(unlinking: google))

        // 主要 Email 不在任何一筆身分上：解除任一筆，後端都會換掉它。
        let drifted = SignInMethods(accountEmail: "old@example.com", identities: [google, apple])
        XCTAssertTrue(drifted.losesEmailSignIn(unlinking: apple))
        XCTAssertEqual(drifted.usableNames(unlinking: .apple), ["Google"])
    }

    func test_unlinkCopy_sameEmailElsewhere_saysItLinksBackOnNextSignIn() {
        let methods = SignInMethods(accountEmail: "chen@gmail.com", identities: [google, email])
        XCTAssertEqual(
            SignInMethodsCopy.unlinkBody(methods, provider: .google),
            "解除後，如果再用這個 Google 帳號登入，會自動綁回這個帳號。"
                + "\n\n你還可以用 Email 登入。照片、日記和家庭都不受影響。"
        )

        let drifted = SignInMethods(accountEmail: "old@example.com", identities: [google, email])
        XCTAssertTrue(
            SignInMethodsCopy.unlinkBody(drifted, provider: .google)
                .hasPrefix("解除後，如果再用這個 Google 帳號登入，會自動綁回這個帳號。但不能再用 old@example.com 收驗證碼登入。")
        )
    }

    func test_errorCopy_saysWhatToDo() {
        func error(_ code: String) -> AppError { .validationRetryable(message: "x", code: code) }
        func unlinkError(_ code: String, canAddEmail: Bool) -> String {
            SignInMethodsCopy.unlinkError(error(code), canAddEmail: canAddEmail)
        }
        let conflict = "email_conflict_identity_not_deletable"
        XCTAssertTrue(unlinkError(conflict, canAddEmail: true).contains("先加上別的 Email"))
        XCTAssertFalse(unlinkError(conflict, canAddEmail: false).contains("加上"), "沒有「加上」按鈕時不能叫人去加")
        XCTAssertTrue(unlinkError("single_identity_not_deletable", canAddEmail: false).contains("先再綁一種"))
        XCTAssertTrue(SignInMethodsCopy.addEmailError(error("over_email_send_rate_limit")).contains("請等一下"))
    }

    func test_unlinkCopy_saysWhichWaysAreLostAndLeft() {
        let methods = SignInMethods(accountEmail: "chen@gmail.com", identities: [google, apple])
        XCTAssertEqual(
            SignInMethodsCopy.unlinkBody(methods, provider: .google),
            "解除後，就不能再用這個 Google 帳號，也不能用 chen@gmail.com 收驗證碼登入。"
                + "\n\n你還可以用 Apple 登入。照片、日記和家庭都不受影響。"
        )
        XCTAssertEqual(
            SignInMethodsCopy.unlinkBody(methods, provider: .apple),
            "解除後，就不能再用這個 Apple 帳號登入。"
                + "\n\n你還可以用 Google、Email 登入。照片、日記和家庭都不受影響。"
        )
    }

    func test_footer_explainsWhyThereIsNoUnlinkButton() {
        func footer(_ identities: [SignInIdentity]) -> String? {
            SignInMethodsCopy.footer(SignInMethods(accountEmail: nil, identities: identities))
        }
        XCTAssertEqual(footer([google]), "Google 是目前唯一綁定的方式，要先再綁一種才能解除。")
        XCTAssertEqual(footer([google, apple]), "解除後至少要留一種綁定的登入方式。")
        XCTAssertNil(footer([email]))
    }

    func test_linkCallback_readsErrorFromQueryOrFragment() throws {
        let tail = "error=server_error&error_code=identity_already_exists&error_description=Identity+is+linked"
        for separator in ["?", "#"] {
            let url = try XCTUnwrap(URL(string: "sproutday://auth/callback\(separator)\(tail)"))
            XCTAssertEqual(LinkCallback.appError(from: url)?.code, "identity_already_exists")
        }
    }

    func test_linkCallback_successHasNoError() throws {
        let url = try XCTUnwrap(URL(string: "sproutday://auth/callback?code=abc"))
        XCTAssertNil(LinkCallback.appError(from: url))
    }
}

/// 「加上 Email」沿用登入的兩頁，但寄碼與驗證必須走帳號綁定的服務，不能變成登入另一個帳號。
@MainActor
final class AddEmailFlowTests: XCTestCase {
    func test_addEmail_sendsAndConfirmsThroughSignInMethodsService() async {
        let service = StubSignInMethodsService(loads: [])
        let flow = EmailCodeFlow.addEmail(service)
        let emailModel = EmailSignInModel(flow: flow)
        emailModel.updateEmail(" mei@example.com ")

        let sent = await emailModel.sendCode()
        XCTAssertTrue(sent)
        let otpModel = OTPVerificationModel(email: "mei@example.com", flow: flow)
        otpModel.updateCode("123456")
        let verified = await otpModel.verify()

        XCTAssertTrue(verified)
        XCTAssertEqual(service.emailCalls, ["request mei@example.com", "confirm mei@example.com 123456"])
    }

    func test_addEmail_usedByAnotherAccount_saysNothingWasAdded() async {
        let taken = AppError.validationRetryable(message: "taken", code: "email_exists")
        let model = EmailSignInModel(flow: .addEmail(StubSignInMethodsService(loads: [], emailError: taken)))
        model.updateEmail("mei@example.com")

        let sent = await model.sendCode()

        XCTAssertFalse(sent)
        XCTAssertEqual(model.errorMessage, "這個 Email 已經用在另一個 Sprout Day 帳號，沒有加上。")
    }
}

@MainActor
final class SignInMethodsModelTests: XCTestCase {
    private static let google = SignInIdentity(id: UUID(), provider: "google", email: "chen@gmail.com")
    private static let apple = SignInIdentity(id: UUID(), provider: "apple", email: nil)
    private static let before = SignInMethods(accountEmail: "chen@gmail.com", identities: [google])
    private static let after = SignInMethods(accountEmail: "chen@gmail.com", identities: [google, apple])
    private static let taken = AppError.validationRetryable(message: "taken", code: "identity_already_exists")

    func test_link_success_reloadsAndReportsLinked() async {
        let service = StubSignInMethodsService(loads: [.success(Self.after)])
        let model = SignInMethodsModel(service: service)

        await model.link(.apple) { try await $0.linkApple(idToken: "t", nonce: "n") }

        XCTAssertEqual(model.outcome, .linked(.apple))
        XCTAssertEqual(model.methods, Self.after)
        XCTAssertNil(model.inFlight)
    }

    func test_link_identityOnAnotherAccount_isNotLinked() async {
        let service = StubSignInMethodsService(loads: [.success(Self.before)], linkError: Self.taken)
        let model = SignInMethodsModel(service: service)

        await model.link(.apple) { try await $0.linkApple(idToken: "t", nonce: "n") }

        XCTAssertEqual(model.outcome, .usedByAnotherAccount(.apple))
        XCTAssertNil(model.methods?.identity(for: .apple))
    }

    func test_link_alreadyOnThisAccount_reportsLinked() async {
        let service = StubSignInMethodsService(loads: [.success(Self.after)], linkError: Self.taken)
        let model = SignInMethodsModel(service: service)

        await model.link(.apple) { try await $0.linkApple(idToken: "t", nonce: "n") }

        XCTAssertEqual(model.outcome, .linked(.apple))
    }

    /// 重讀失敗時不知道屬於誰，不能斷言是別的帳號。
    func test_link_takenButReloadFails_reportsFailure() async {
        let offline = AppError.network(message: "offline")
        let service = StubSignInMethodsService(loads: [.failure(offline)], linkError: Self.taken)
        let model = SignInMethodsModel(service: service)

        await model.link(.apple) { try await $0.linkApple(idToken: "t", nonce: "n") }

        XCTAssertEqual(model.outcome, .failed(Self.taken))
    }

    func test_link_cancelled_isSilent() async {
        let service = StubSignInMethodsService(loads: [], linkError: AppError.network(message: "closed"))
        let model = SignInMethodsModel(service: service)

        await model.link(.google, isCancellation: { _ in true }, using: { service in
            try await service.linkGoogle { $0 }
        })

        XCTAssertNil(model.outcome)
        XCTAssertNil(model.inFlight)
    }

    func test_unlink_lastIdentity_throwsWithoutCallingService() async {
        let service = StubSignInMethodsService(loads: [.success(Self.before)])
        let model = SignInMethodsModel(service: service)
        await model.load()

        do {
            try await model.unlink(.google)
            XCTFail("不能當成已解除")
        } catch {
            XCTAssertEqual(AppError.map(error).code, "single_identity_not_deletable")
        }
        XCTAssertEqual(service.unlinked, [])
    }

    func test_load_cancelled_isNotShownAsError() async {
        let service = StubSignInMethodsService(loads: [.failure(.network(message: "cancelled"))])
        let model = SignInMethodsModel(service: service)

        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            await model.load()
        }
        await task.value

        XCTAssertNil(model.loadError)
    }

    func test_unlink_clearsEarlierOutcome() async throws {
        let service = StubSignInMethodsService(loads: [.success(Self.after), .success(Self.before)])
        let model = SignInMethodsModel(service: service)
        await model.link(.apple) { try await $0.linkApple(idToken: "t", nonce: "n") }

        try await model.unlink(.apple)

        XCTAssertNil(model.outcome)
    }

    func test_unlink_success_reloads() async throws {
        let service = StubSignInMethodsService(loads: [.success(Self.after), .success(Self.before)])
        let model = SignInMethodsModel(service: service)
        await model.load()

        try await model.unlink(.apple)

        XCTAssertEqual(service.unlinked, [Self.apple])
        XCTAssertEqual(model.methods, Self.before)
        XCTAssertNil(model.outcome)
    }

    func test_unlink_failure_isThrownAndListReloaded() async {
        let service = StubSignInMethodsService(
            loads: [.success(Self.after), .success(Self.before)],
            unlinkError: .validationRetryable(message: "last", code: "single_identity_not_deletable")
        )
        let model = SignInMethodsModel(service: service)
        await model.load()

        do {
            try await model.unlink(.apple)
            XCTFail("失敗要拋出來，確認畫面才不會當成已解除")
        } catch {}

        XCTAssertEqual(model.methods, Self.before)
        XCTAssertNil(model.inFlight)
    }
}

private final class StubSignInMethodsService: SignInMethodsService, @unchecked Sendable {
    private struct Box {
        var loads: [Result<SignInMethods, AppError>]
        var unlinked: [SignInIdentity] = []
        var emailCalls: [String] = []
    }

    private let box: OSAllocatedUnfairLock<Box>
    private let linkError: AppError?
    private let unlinkError: AppError?
    private let emailError: AppError?

    init(
        loads: [Result<SignInMethods, AppError>], linkError: AppError? = nil,
        unlinkError: AppError? = nil, emailError: AppError? = nil
    ) {
        box = OSAllocatedUnfairLock(initialState: Box(loads: loads))
        self.linkError = linkError
        self.unlinkError = unlinkError
        self.emailError = emailError
    }

    var unlinked: [SignInIdentity] { box.withLock { $0.unlinked } }
    var emailCalls: [String] { box.withLock { $0.emailCalls } }

    func load() async throws -> SignInMethods {
        try box.withLock { $0.loads.removeFirst() }.get()
    }

    func linkApple(idToken: String, nonce: String) async throws {
        if let linkError { throw linkError }
    }

    func linkGoogle(launchFlow: @MainActor @Sendable (_ url: URL) async throws -> URL) async throws {
        if let linkError { throw linkError }
    }

    func unlink(_ identity: SignInIdentity) async throws {
        if let unlinkError { throw unlinkError }
        box.withLock { $0.unlinked.append(identity) }
    }

    func requestEmail(_ email: String) async throws {
        if let emailError { throw emailError }
        box.withLock { $0.emailCalls.append("request \(email)") }
    }

    func confirmEmail(_ email: String, token: String) async throws {
        box.withLock { $0.emailCalls.append("confirm \(email) \(token)") }
    }
}
