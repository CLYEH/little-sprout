import Foundation
@testable import LittleSprout
import SwiftUI
import UIKit
import XCTest

/// 動態捲到最後一張卡片時載入下一頁。轉圈不能放在 `LazyVStack` 裡（大字級快滑會卡死，見
/// `TimelineView.feedLayout`），所以觸發點在卡片上；這裡把真的 `TimelineView` 掛上視窗捲到底來驗。
@MainActor
final class TimelinePagingTests: XCTestCase {
    private var window: UIWindow?

    override func tearDown() async throws {
        window?.isHidden = true
        window = nil
    }

    func test_doesNotLoadNextPageBeforeLastCardAppears() async throws {
        let feed = Feed(pageSizes: [TimelineStore.pageSize, 1])
        try await show(feed)

        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(feed.stub.fetchPointersCalls.count, 1, "還停在最上面，不該先載入下一頁")
    }

    func test_scrollingToLastCard_loadsNextPage() async throws {
        let feed = Feed(pageSizes: [TimelineStore.pageSize, 1])
        try await show(feed)

        await scrollToBottom { feed.store.entries.count == TimelineStore.pageSize + 1 }
        XCTAssertEqual(feed.store.entries.count, TimelineStore.pageSize + 1)
        XCTAssertFalse(feed.store.hasMorePages)
    }

    /// 第二頁整頁都查不到內容：最後一張卡片沒有換，還是要接著載入第三頁。
    func test_pageWithNothingToShow_keepsLoading() async throws {
        let feed = Feed(pageSizes: [TimelineStore.pageSize, TimelineStore.pageSize, 1], emptyPages: [1])
        try await show(feed)

        await scrollToBottom { !feed.store.hasMorePages }
        XCTAssertEqual(feed.store.entries.count, TimelineStore.pageSize * 2 + 1)
        XCTAssertFalse(feed.store.hasMorePages, "中間一頁畫不出來時，不該停在那裡一直轉圈")
    }

    func test_failedPage_waitsForManualRetry() async throws {
        let feed = Feed(pageSizes: [TimelineStore.pageSize, 1], failingPages: [1])
        try await show(feed)

        await scrollToBottom {
            if case .failure = feed.store.loadMoreState { return true }
            return false
        }
        try await Task.sleep(for: .milliseconds(500))
        XCTAssertEqual(feed.stub.fetchPointersCalls.count, 2, "失敗後要等使用者按重新載入，不該自己一直重打")
    }

    /// 切換寶貝時舊的下一頁還在路上：新清單的最後一張卡片已經在畫面上、觸發被擋掉，舊的回來後要補載。
    func test_lastCardShownWhileOldPageStillLoading_loadsAfterItEnds() async throws {
        let feed = Feed(pageSizes: [TimelineStore.pageSize, 1])
        let filtered = Feed(pageSizes: [TimelineStore.pageSize, 1])
        let gate = AsyncGate()
        let childID = UUID()
        feed.stub.setFetchPointersHandler { [pages = feed.pages, new = filtered.stub] familyID, child, cursor, limit in
            if child == childID {
                return try await new.fetchTimelinePointers(
                    familyID: familyID, childID: nil, cursor: cursor, limit: limit
                )
            }
            if cursor != nil { await gate.wait() }
            return cursor == nil ? pages[0] : pages[1]
        }
        try await show(feed)
        await scrollToBottom { feed.store.loadMoreState.isSubmitting }
        // 沒觸發就先紅在這裡，不要卡在下一行等到 CI 逾時。
        guard feed.store.loadMoreState.isSubmitting else { return XCTFail("捲到底應該開始載入下一頁") }
        await gate.waitForWaiters(count: 1)

        let familyID = try XCTUnwrap(feed.store.familyID)
        await feed.store.refresh(familyID: familyID, childID: childID)
        await scrollToBottom(for: .seconds(2)) { false }
        XCTAssertEqual(feed.store.entries.count, TimelineStore.pageSize, "舊的還沒回來，新清單的下一頁還不能載")

        await gate.open()
        await wait { !feed.store.hasMorePages }
        XCTAssertEqual(feed.store.entries.count, TimelineStore.pageSize + 1, "舊的回來後，要替新清單補載下一頁")
    }

    /// 剛好一整頁：捲到底才知道沒有下一頁。停在底部重新整理後又可能有，最後一張卡片沒變也要再載一次。
    func test_refreshAtBottomOfExactlyFullPage_loadsAgain() async throws {
        let feed = Feed(pageSizes: [TimelineStore.pageSize, 0])
        try await show(feed)
        await scrollToBottom { !feed.store.hasMorePages }
        XCTAssertFalse(feed.store.hasMorePages)
        XCTAssertEqual(feed.stub.fetchPointersCalls.count, 2)

        let familyID = try XCTUnwrap(feed.store.familyID)
        await feed.store.refresh(familyID: familyID, childID: nil)
        await wait { feed.stub.fetchPointersCalls.count == 4 && !feed.store.hasMorePages }
        XCTAssertEqual(feed.stub.fetchPointersCalls.count, 4, "重新整理後要再確認一次有沒有下一頁，不能一直轉圈")
        XCTAssertFalse(feed.store.hasMorePages)
    }

    // MARK: - 畫面

    private func show(_ feed: Feed) async throws {
        let family = Family(id: UUID(), name: "測試家庭", createdBy: UUID(), createdAt: Date(), requireApproval: true)
        let view = NavigationStack {
            TimelineView(
                familyStore: .preview(withFamily: family), childrenStore: .preview(), timelineStore: feed.store,
                diaryAPIClient: PreviewDiaryAPIClient(), mediaUploadService: PreviewMediaUploadService(),
                safetyAPIClient: PreviewSafetyAPIClient(), commentAPIClient: PreviewCommentAPIClient()
            )
        }
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: view)
        window.makeKeyAndVisible()
        self.window = window
        await wait { feed.store.entries.count == TimelineStore.pageSize }
        XCTAssertEqual(feed.store.entries.count, TimelineStore.pageSize, "第一頁應該載入完成")
    }

    /// `LazyVStack` 的高度邊捲邊算，要一直捲到條件成立。
    private func scrollToBottom(for limit: Duration = .seconds(10), until condition: () -> Bool) async {
        await wait(for: limit) {
            if condition() { return true }
            if let scrollView = window.flatMap({ Self.tallestScrollView(in: $0) }) {
                let bottom = scrollView.contentSize.height - scrollView.bounds.height
                scrollView.setContentOffset(CGPoint(x: 0, y: max(0, bottom)), animated: false)
            }
            return false
        }
    }

    private func wait(for limit: Duration = .seconds(10), until condition: () -> Bool) async {
        let deadline = ContinuousClock.now + limit
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    private static func tallestScrollView(in view: UIView) -> UIScrollView? {
        var candidates = view.subviews.compactMap { tallestScrollView(in: $0) }
        if let scrollView = view as? UIScrollView { candidates.append(scrollView) }
        return candidates.max { $0.contentSize.height < $1.contentSize.height }
    }
}

/// 依序回傳幾頁照片的假資料來源；頁碼由游標時間推得。
@MainActor
private final class Feed {
    let stub = StubTimelineAPIClient()
    let store: TimelineStore
    let pages: [[TimelineFeedPointer]]

    init(pageSizes: [Int], emptyPages: Set<Int> = [], failingPages: Set<Int> = []) {
        let start = Date()
        var pages: [[TimelineFeedPointer]] = []
        for size in pageSizes {
            let offset = pages.joined().count
            pages.append((0..<size).map { index in
                TimelineFeedPointer(
                    kind: .media, refId: UUID(),
                    occurredAt: start.addingTimeInterval(TimeInterval(-(offset + index) * 60)), childIds: []
                )
            })
        }
        let hidden = Set(emptyPages.flatMap { pages[$0].map(\.refId) })
        let allPages = pages
        self.pages = pages
        stub.setFetchPointersHandler { _, _, cursor, _ in
            let previous = cursor.flatMap { cursor in allPages.firstIndex { $0.last?.refId == cursor.refId } }
            let page = previous.map { $0 + 1 } ?? 0
            if failingPages.contains(page) { throw URLError(.notConnectedToInternet) }
            return page < allPages.count ? allPages[page] : []
        }
        stub.setFetchMediaHandler { ids in
            ids.filter { !hidden.contains($0) }.map { id in
                MediaRow(
                    id: id, storagePath: "test/\(id).jpg", type: .photo, width: 4, height: 3,
                    thumbPath: nil, thumbWidth: nil, thumbHeight: nil, durationSeconds: nil
                )
            }
        }
        store = TimelineStore(apiClient: stub)
    }
}
