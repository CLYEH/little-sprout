import Foundation
@testable import LittleSprout
import XCTest

/// LS-725：再次進頁先顯示上次內容，並在背景重抓。
@MainActor
final class PageCacheTests: XCTestCase {
    private static func photo(_ id: UUID = UUID()) -> MediaContent {
        MediaContent(
            id: id, type: .photo, width: 4, height: 3, thumbWidth: nil, thumbHeight: nil,
            storagePath: "orig/\(id).jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
        )
    }

    private static func growthRecord(id: UUID = UUID(), childID: UUID, heightCm: Double = 78.5) -> GrowthRecord {
        let date = BirthdayFormat.date(fromWireString: "2026-08-20")!
        return GrowthRecord(
            id: id, familyID: UUID(), childID: childID, authorID: UUID(), measuredOn: date,
            heightCm: heightCm, weightKg: nil, headCm: nil, note: nil, createdAt: date, updatedAt: date
        )
    }

    private static func foodRecord(_ foodID: String, childID: UUID, id: UUID = UUID()) -> ChildFoodRecord {
        let date = BirthdayFormat.date(fromWireString: "2026-08-20")!
        return ChildFoodRecord(
            id: id, familyID: UUID(), childID: childID, foodID: foodID, authorID: nil, firstTriedOn: date,
            mediaID: nil, note: nil, reaction: nil, createdAt: date, updatedAt: date
        )
    }

    // MARK: - PageCache

    func test_stores_areReusedPerChildAndDroppedOnRemoveAll() {
        let cache = PageCache()
        let childID = UUID()
        XCTAssertNil(cache.existingGrowthStore(childID: childID))
        let growth = cache.growthStore(childID: childID, apiClient: PreviewGrowthAPIClient())
        XCTAssertTrue(cache.growthStore(childID: childID, apiClient: PreviewGrowthAPIClient()) === growth)
        XCTAssertFalse(cache.growthStore(childID: UUID(), apiClient: PreviewGrowthAPIClient()) === growth)

        cache.removeAll()

        XCTAssertNil(cache.existingGrowthStore(childID: childID))
    }

    func test_forgetSharedContent_dropsAlbumAndDiaryPhotos() {
        let cache = PageCache()
        let id = UUID()
        cache.rememberAlbumPhotos([Self.photo()], albumID: id, generation: cache.generation)
        cache.rememberDiaryPhotos([Self.photo()], diaryID: id, generation: cache.generation)
        XCTAssertEqual(cache.albumPhotos[id]?.count, 1)

        cache.forgetSharedContent()

        XCTAssertNil(cache.albumPhotos[id])
        XCTAssertNil(cache.diaryPhotos[id])
    }

    /// 清空之前打開的頁面，之後才寫回：不收。
    func test_rememberAfterClear_isIgnored() {
        let cache = PageCache()
        let id = UUID()
        let opened = cache.generation
        cache.forgetSharedContent()

        cache.rememberAlbumPhotos([Self.photo()], albumID: id, generation: opened)
        cache.rememberDiaryPhotos([Self.photo()], diaryID: id, generation: opened)

        XCTAssertNil(cache.albumPhotos[id])
        XCTAssertNil(cache.diaryPhotos[id])
    }

    func test_claim_clearsOnlyWhenOwnerChanges() {
        let cache = PageCache()
        cache.claim(owner: "a")
        let childID = UUID()
        _ = cache.growthStore(childID: childID, apiClient: PreviewGrowthAPIClient())
        cache.claim(owner: "a")
        XCTAssertNotNil(cache.existingGrowthStore(childID: childID))
        cache.claim(owner: "b")
        XCTAssertNil(cache.existingGrowthStore(childID: childID))
    }

    /// 沒開 App 時被移出家庭：啟動後查到沒有家庭，擁有者要跟原本不同；還沒查到之前不能先判定換人。
    func test_owner_changesWithAccountAndFamily_unknownWhileLoading() {
        let user = UUID()
        func owner(restored: Bool = true, user: UUID?, family: UUID?, lookedUp: Bool) -> String? {
            PageCache.owner(sessionRestored: restored, userID: user, familyID: family, familyLookedUp: lookedUp)
        }
        XCTAssertNil(owner(restored: false, user: nil, family: nil, lookedUp: false))
        XCTAssertNil(owner(user: user, family: nil, lookedUp: false))
        let known = [
            owner(user: nil, family: nil, lookedUp: false), owner(user: user, family: nil, lookedUp: true),
            owner(user: user, family: UUID(), lookedUp: true), owner(user: user, family: UUID(), lookedUp: true),
            owner(user: UUID(), family: nil, lookedUp: true)
        ]
        XCTAssertEqual(Set(known.compactMap { $0 }).count, known.count)
    }

    // MARK: - 相簿內頁

    func test_albumDetailStore_showsCachedPhotosThenDropsRemovedOnes() async {
        let albumID = UUID()
        let cached = Self.photo()
        let apiClient = StubAlbumsAPIClient()
        apiClient.setFetchAlbumMediaLinksHandler { _ in [] }
        apiClient.setFetchMediaHandler { _ in [] }
        apiClient.setSignedURLsHandler { _ in [:] }
        let store = AlbumDetailStore(
            albumID: albumID, familyID: UUID(), title: "相簿", childIDs: [], apiClient: apiClient,
            cachedPhotos: [cached]
        )
        XCTAssertEqual(store.photos.map(\.id), [cached.id])

        let succeeded = await store.refresh()

        XCTAssertTrue(succeeded)
        XCTAssertTrue(store.photos.isEmpty, "已從相簿移除的照片重抓後要消失")
    }

    // MARK: - 重抓期間的本地改動

    /// 第一次查詢卡在 `gate`，回傳改動前的清單；之後的查詢回傳伺服器現況。
    private final class GatedGrowthAPIClient: GrowthAPIClient, @unchecked Sendable {
        let gate = AsyncGate()
        var stale: [GrowthRecord] = []
        var current: [GrowthRecord] = []
        private(set) var listCount = 0

        func listGrowthRecords(childID: UUID, limit: Int) async throws -> [GrowthRecord] {
            listCount += 1
            guard listCount == 1 else { return current }
            let result = stale
            await gate.wait()
            return result
        }

        func upsertGrowthRecord(childID: UUID, input: GrowthMeasurementInput) async throws -> GrowthRecord {
            throw AppError.network(message: "unused")
        }

        func deleteGrowthRecord(id: UUID) async throws {}
    }

    func test_growthStore_deleteDuringRefresh_isNotUndoneByStaleList() async {
        let childID = UUID()
        let kept = Self.growthRecord(childID: childID)
        let deleted = Self.growthRecord(childID: childID, heightCm: 80)
        let client = GatedGrowthAPIClient()
        client.stale = [kept, deleted]
        client.current = [kept]
        let store = GrowthStore(childID: childID, apiClient: client)
        store.seedForPreview(records: [kept, deleted])

        let refresh = Task { await store.refresh() }
        await client.gate.waitForWaiters(count: 1)
        let succeeded = await store.delete(id: deleted.id)
        XCTAssertTrue(succeeded)
        XCTAssertFalse(store.hasLoaded, "首次載入完成前不能當成已載入")
        await client.gate.open()
        _ = await refresh.value

        XCTAssertEqual(store.records.map(\.id), [kept.id])
        XCTAssertEqual(client.listCount, 2)
        XCTAssertTrue(store.hasLoaded)
    }

    private final class GatedFoodAPIClient: FoodAPIClient, @unchecked Sendable {
        let gate = AsyncGate()
        var current: [ChildFoodRecord] = []
        private var listCount = 0

        func listFoodCatalog() async throws -> [FoodCatalogItem] { [] }

        func listChildFoodRecords(childID: UUID) async throws -> [ChildFoodRecord] {
            listCount += 1
            guard listCount == 1 else { return current }
            await gate.wait()
            return []
        }

        func upsertChildFoodRecord(_ input: FoodRecordUpsert) async throws -> ChildFoodRecord { throw Unused() }
        func deleteChildFoodRecord(id: UUID) async throws { throw Unused() }
        func listFamilyPhotos(childID: UUID) async throws -> [FamilyPhoto] { throw Unused() }
        func fetchFamilyPhoto(id: UUID) async throws -> FamilyPhoto? { throw Unused() }
        func signedURLs(forStoragePaths paths: [String]) async throws -> [String: URL] { throw Unused() }
        func uploadPhoto(childID: UUID, data: Data, fileExtension: String, pixelSize: PixelSize) async throws -> UUID {
            throw Unused()
        }
        func softDeleteMedia(mediaIDs: [UUID]) async throws { throw Unused() }
    }

    private struct Unused: Error {}

    func test_foodBookStore_saveDuringRefresh_isNotLost() async {
        let childID = UUID()
        let saved = Self.foodRecord("pumpkin", childID: childID)
        let client = GatedFoodAPIClient()
        client.current = [saved]
        let store = FoodBookStore(childID: childID, apiClient: client)

        let refresh = Task { await store.refresh() }
        await client.gate.waitForWaiters(count: 1)
        store.applySaved(saved)
        await client.gate.open()
        _ = await refresh.value

        XCTAssertEqual(store.records.map(\.id), [saved.id])
    }
}
