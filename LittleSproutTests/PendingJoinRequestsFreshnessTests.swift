import Foundation
@testable import LittleSprout
import XCTest

/// LS-727：「有家人等待核准」的提示靠定時重查，查詢會跟登出、核准、離開家庭交錯——晚到的結果不能把舊資料放回來。
@MainActor
final class PendingJoinRequestsFreshnessTests: XCTestCase {
    private func makePendingRequest(displayName: String = "阿公") -> PendingJoinRequest {
        PendingJoinRequest(
            requestID: UUID(), familyID: UUID(), applicantID: UUID(), displayName: displayName,
            avatarURL: nil, role: .member, createdAt: Date()
        )
    }

    func test_refreshPendingJoinRequests_resultArrivingAfterReset_isDiscarded() async {
        let stub = StubFamilyAPIClient()
        let gate = AsyncGate()
        let request = makePendingRequest()
        stub.setListJoinRequestsHandler {
            await gate.wait()
            return [request]
        }
        let store = FamilyStore(apiClient: stub, avatarUploadService: StubChildAvatarUploadService())
        let refresh = Task { await store.refreshPendingJoinRequests() }
        await gate.waitForWaiters(count: 1)

        store.reset()
        await gate.open()
        _ = await refresh.value

        XCTAssertTrue(store.pendingJoinRequests.isEmpty, "登出或換帳號後，前一個帳號的待審申請不能再冒出來")
        XCTAssertEqual(store.listJoinRequestsState, .idle)
    }

    func test_refreshPendingJoinRequests_staleResultAfterApprove_doesNotBringRequestBack() async {
        let stub = StubFamilyAPIClient()
        let gate = AsyncGate()
        let request = makePendingRequest()
        let other = makePendingRequest(displayName: "外婆")
        stub.setListJoinRequestsHandler { [request, other] }
        stub.setApproveJoinHandler { _ in }
        let store = FamilyStore(apiClient: stub, avatarUploadService: StubChildAvatarUploadService())
        _ = await store.refreshPendingJoinRequests()
        stub.setListJoinRequestsHandler {
            await gate.wait()
            return [request, other]
        }
        let refresh = Task { await store.refreshPendingJoinRequests() }
        await gate.waitForWaiters(count: 1)

        _ = await store.approveJoinRequest(request.requestID)
        await gate.open()
        _ = await refresh.value

        XCTAssertEqual(store.pendingJoinRequests, [other], "核准前送出的查詢晚到，不能讓已處理的申請重新出現")
    }

    func test_refreshRequestedWhileInFlight_queriesAgainAfterwards() async {
        let stub = StubFamilyAPIClient()
        let gate = AsyncGate()
        let request = makePendingRequest()
        stub.setListJoinRequestsHandler {
            await gate.wait()
            return [request]
        }
        let store = FamilyStore(apiClient: stub, avatarUploadService: StubChildAvatarUploadService())
        let refresh = Task { await store.refreshPendingJoinRequests() }
        await gate.waitForWaiters(count: 1)

        // 舊碼被撤銷，申請在後端消失；這時要求的重查不能被進行中的舊查詢吃掉。
        stub.setListJoinRequestsHandler { [] }
        await store.refreshPendingJoinRequests()
        await gate.open()
        _ = await refresh.value

        XCTAssertTrue(store.pendingJoinRequests.isEmpty)
    }

    func test_approve_alreadyHandledElsewhere_removesRow() async {
        let stub = StubFamilyAPIClient()
        let request = makePendingRequest()
        stub.setListJoinRequestsHandler { [request] }
        let store = FamilyStore(apiClient: stub, avatarUploadService: StubChildAvatarUploadService())
        _ = await store.refreshPendingJoinRequests()
        stub.setListJoinRequestsHandler { [] }
        stub.setApproveJoinHandler { _ in
            throw AppError.rejected(message: "", code: LSErrorCode.requestNotFoundOrProcessed.rawValue)
        }

        let succeeded = await store.approveJoinRequest(request.requestID)

        XCTAssertFalse(succeeded)
        XCTAssertTrue(store.pendingJoinRequests.isEmpty, "已被別台裝置處理的申請要立刻從提示消掉")
    }

    func test_clearMyFamilyAfterLeaving_clearsPendingRequests() async {
        let stub = StubFamilyAPIClient()
        let request = makePendingRequest()
        stub.setListJoinRequestsHandler { [request] }
        let store = FamilyStore(apiClient: stub, avatarUploadService: StubChildAvatarUploadService())
        _ = await store.refreshPendingJoinRequests()
        XCTAssertEqual(store.pendingJoinRequestsSummary, "1 位家人等你核准")

        store.clearMyFamilyAfterLeaving()

        XCTAssertTrue(store.pendingJoinRequests.isEmpty)
        XCTAssertNil(store.pendingJoinRequestsSummary)
    }
}
