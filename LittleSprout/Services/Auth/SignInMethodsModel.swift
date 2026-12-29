import Foundation
import Observation

/// LS-729：「登入方式」畫面的狀態。
@MainActor
@Observable
final class SignInMethodsModel {
    enum Outcome: Equatable {
        case linked(LinkableProvider)
        /// 這個 Apple／Google 已經屬於另一個 Sprout Day 帳號：沒有綁定，也不合併。
        case usedByAnotherAccount(LinkableProvider)
        case failed(AppError)
    }

    private(set) var methods: SignInMethods?
    private(set) var loadError: AppError?
    /// 正在綁定或解除的登入方式；非 nil 時其他按鈕暫時不可按。
    private(set) var inFlight: LinkableProvider?
    var outcome: Outcome?

    @ObservationIgnored
    let service: SignInMethodsService

    init(service: SignInMethodsService) {
        self.service = service
    }

    func load() async {
        do {
            methods = try await service.load()
            loadError = nil
        } catch {
            // 換頁時前一頁的載入會被取消，不是連線問題。
            guard !Task.isCancelled else { return }
            loadError = AppError.map(error)
        }
    }

    /// - Parameter isCancellation: 判斷錯誤是不是使用者自己關掉登入面板；是的話不顯示任何訊息。
    func link(
        _ provider: LinkableProvider,
        isCancellation: (Error) -> Bool = { _ in false },
        using work: (SignInMethodsService) async throws -> Void
    ) async {
        guard inFlight == nil else { return }
        outcome = nil
        inFlight = provider
        defer { inFlight = nil }
        do {
            try await work(service)
            await load()
            outcome = .linked(provider)
        } catch {
            guard !isCancellation(error) else { return }
            let appError = AppError.map(error)
            guard appError.code == SignInMethodErrorCode.identityAlreadyExists else {
                outcome = .failed(appError)
                return
            }
            // 同一個錯誤碼也涵蓋「早就綁在目前帳號上」（例如另一台裝置剛綁好）：重讀一次才分得出來。
            await load()
            if loadError != nil {
                outcome = .failed(appError)
            } else if methods?.identity(for: provider) != nil {
                outcome = .linked(provider)
            } else {
                outcome = .usedByAnotherAccount(provider)
            }
        }
    }

    /// 失敗由確認畫面自己顯示，所以往上拋。
    func unlink(_ provider: LinkableProvider) async throws {
        guard inFlight == nil, let methods, let identity = methods.identity(for: provider) else { return }
        guard methods.canUnlink else {
            throw AppError.validationRetryable(message: "last identity", code: SignInMethodErrorCode.lastIdentity)
        }
        outcome = nil
        inFlight = provider
        defer { inFlight = nil }
        do {
            try await service.unlink(identity)
        } catch {
            // 例如另一台裝置剛解除另一種，這筆變成最後一種：重讀讓清單跟上。
            await load()
            throw error
        }
        await load()
    }
}
