import Foundation
@testable import LittleSprout
import SwiftUI
import UIKit
import XCTest

/// LS-725：照片快取。簽名 URL 每次重簽 token 都不同——同一張照片不能因此重新下載、退回占位圖。
final class MediaImageLoaderTests: XCTestCase {
    /// 記下每次下載的網址，並回傳預設好的位元組。
    private actor Server {
        private(set) var requests: [URL] = []
        private var body: Data
        private let gate: AsyncGate?

        init(body: Data, gate: AsyncGate? = nil) {
            self.body = body
            self.gate = gate
        }

        func setBody(_ body: Data) { self.body = body }

        func respond(to url: URL) async -> Data {
            requests.append(url)
            await gate?.wait()
            return body
        }
    }

    private var directory: URL!

    override func setUp() {
        super.setUp()
        directory = FileManager.default.temporaryDirectory.appending(path: "MediaImageLoaderTests-\(UUID())")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    /// 每次呼叫都是全新的記憶體快取、共用同一個磁碟目錄＝模擬重新啟動 App。
    private func makeLoader(_ server: Server) -> MediaImageLoader {
        MediaImageLoader(disk: MediaDiskCache(directory: directory)) { await server.respond(to: $0) }
    }

    private static func png(side: CGFloat) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).pngData { context in
            UIColor.systemPink.setFill()
            context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        }
    }

    private static func photoURL(_ name: String = "a.jpg", token: String) -> URL {
        URL(string: "https://x.supabase.co/storage/v1/object/sign/media/family/2026/\(name)?token=\(token)")!
    }

    private static func avatarURL(token: String) -> URL {
        URL(string: "https://x.supabase.co/storage/v1/object/sign/media/family/avatars/child.jpg?token=\(token)")!
    }

    // MARK: - 鍵

    func test_key_ignoresTokenButKeepsPath() {
        let first = MediaImageKey(Self.photoURL(token: "1"))
        XCTAssertEqual(first, MediaImageKey(Self.photoURL(token: "2")))
        XCTAssertNotEqual(first, MediaImageKey(Self.photoURL("b.jpg", token: "1")))
        XCTAssertEqual(first.kind, .immutable)
        XCTAssertEqual(MediaImageKey(Self.avatarURL(token: "1")).kind, .replaceable)
        let external = MediaImageKey(URL(string: "https://example.com/a.jpg?v=1")!)
        XCTAssertEqual(external.kind, .external)
        XCTAssertNotEqual(external, MediaImageKey(URL(string: "https://example.com/a.jpg?v=2")!))
    }

    // MARK: - 照片

    func test_photo_resignedURL_isNotDownloadedAgain() async throws {
        let server = Server(body: Self.png(side: 8))
        let loader = makeLoader(server)
        _ = try await loader.image(for: Self.photoURL(token: "1"))

        let resigned = Self.photoURL(token: "2")
        XCTAssertNotNil(loader.cachedImage(for: resigned), "第一幀就要有圖")
        _ = try await loader.image(for: resigned)

        let count = await server.requests.count
        XCTAssertEqual(count, 1)
    }

    func test_photo_afterRelaunch_comesFromDisk() async throws {
        let server = Server(body: Self.png(side: 8))
        _ = try await makeLoader(server).image(for: Self.photoURL(token: "1"))

        _ = try await makeLoader(server).image(for: Self.photoURL(token: "2"))

        let count = await server.requests.count
        XCTAssertEqual(count, 1)
    }

    func test_concurrentRequests_shareOneDownload() async throws {
        let gate = AsyncGate()
        let server = Server(body: Self.png(side: 8), gate: gate)
        let loader = makeLoader(server)

        async let first = loader.image(for: Self.photoURL(token: "1"))
        await gate.waitForWaiters(count: 1)
        async let second = loader.image(for: Self.photoURL(token: "2"))
        try await Task.sleep(for: .milliseconds(100)) // 讓第二個請求在放行前進到 loader
        await gate.open()
        _ = try await (first, second)

        let count = await server.requests.count
        XCTAssertEqual(count, 1)
    }

    /// 搭到同一張照片的舊網址下載、而那個網址已過期：要用自己的網址再試，不能跟著失敗。
    func test_joinedDownloadFails_retriesWithOwnURL() async throws {
        let gate = AsyncGate()
        let expired = Self.photoURL(token: "expired")
        let body = Self.png(side: 8)
        let loader = MediaImageLoader(disk: MediaDiskCache(directory: directory)) { url in
            guard url == expired else { return body }
            await gate.wait()
            throw URLError(.badServerResponse)
        }
        let old = Task { try await loader.image(for: expired) }
        await gate.waitForWaiters(count: 1)
        let freshURL = Self.photoURL(token: "fresh")
        let fresh = Task { try await loader.image(for: freshURL) }
        try await Task.sleep(for: .milliseconds(100)) // 讓第二個請求先搭上第一個
        await gate.open()

        let image = try await fresh.value
        XCTAssertEqual(image.cgImage?.width, 8)
        let oldResult = await old.result
        XCTAssertThrowsError(try oldResult.get())
    }

    /// 搭著別人的下載時快取被清空（登出）：不能再用自己的網址重試、把照片寫回來。
    func test_joinedDownload_clearedMeanwhile_doesNotRetry() async throws {
        let gate = AsyncGate()
        let server = Server(body: Self.png(side: 8), gate: gate)
        let loader = makeLoader(server)
        let firstURL = Self.photoURL(token: "1")
        let secondURL = Self.photoURL(token: "2")
        let first = Task { try await loader.image(for: firstURL) }
        await gate.waitForWaiters(count: 1)
        let second = Task { try await loader.image(for: secondURL) }
        try await Task.sleep(for: .milliseconds(100)) // 讓第二個請求先搭上第一個

        await loader.claim(owner: "signed-out")
        await gate.open()
        _ = await first.result
        _ = await second.result

        let count = await server.requests.count
        XCTAssertEqual(count, 1)
        XCTAssertNil(loader.cachedImage(for: secondURL))
    }

    func test_largeImage_isDownscaled() async throws {
        let loader = makeLoader(Server(body: Self.png(side: CGFloat(MediaImageLoader.maxPixelSize + 200))))
        let image = try await loader.image(for: Self.photoURL(token: "1"))
        XCTAssertEqual(image.cgImage?.width, MediaImageLoader.maxPixelSize)
    }

    /// 沒有縮圖的舊影片會拿到影片原檔——解不出圖，也不能每次捲到就重抓整支。
    func test_undecodableBody_failsOnceWithoutRefetch() async {
        let server = Server(body: Data("not an image".utf8))
        let loader = makeLoader(server)
        for token in ["1", "2"] {
            do {
                _ = try await loader.image(for: Self.photoURL("clip.mov", token: token))
                XCTFail("應該失敗")
            } catch {}
        }
        let count = await server.requests.count
        XCTAssertEqual(count, 1)
    }

    // MARK: - 畫面

    /// 使用者看到的那一面：同一張照片換了簽名網址，畫面第一幀就是照片，不先畫占位圖。
    @MainActor
    func test_cachedAsyncImage_firstFrameShowsPhotoAfterResign() async throws {
        let loader = makeLoader(Server(body: Self.png(side: 8)))
        XCTAssertEqual(firstFrameShowsPhoto(Self.photoURL(token: "1"), loader: loader), false)
        _ = try await loader.image(for: Self.photoURL(token: "1"))
        XCTAssertEqual(firstFrameShowsPhoto(Self.photoURL(token: "2"), loader: loader), true)
    }

    /// `ImageRenderer` 同步畫出第一幀，`.task` 還沒有機會跑。
    @MainActor
    private func firstFrameShowsPhoto(_ url: URL, loader: MediaImageLoader) -> Bool? {
        var showsPhoto: Bool?
        let view = CachedAsyncImage(url: url) { phase in
            showsPhoto = showsPhoto ?? (phase.image != nil)
            return Color.clear.frame(width: 10, height: 10)
        }
        _ = ImageRenderer(content: view.environment(\.mediaImageLoader, loader)).cgImage
        return showsPhoto
    }

    // MARK: - 頭像

    /// 頭像路徑固定、內容會換：先給舊圖，網址換了要重抓。
    func test_avatar_showsOldImageAndRefetchesOnNewURL() async throws {
        let server = Server(body: Self.png(side: 8))
        let loader = makeLoader(server)
        _ = try await loader.image(for: Self.avatarURL(token: "1"))
        await server.setBody(Self.png(side: 16))

        let resigned = Self.avatarURL(token: "2")
        XCTAssertEqual(loader.cachedImage(for: resigned)?.cgImage?.width, 8)
        let refreshed = try await loader.image(for: resigned)
        XCTAssertEqual(refreshed.cgImage?.width, 16)

        _ = try await loader.image(for: resigned)
        let count = await server.requests.count
        XCTAssertEqual(count, 2, "同一個網址不再重抓")
    }

    func test_avatar_afterRelaunch_storedImageIsAvailable() async throws {
        let server = Server(body: Self.png(side: 8))
        _ = try await makeLoader(server).image(for: Self.avatarURL(token: "1"))

        let stored = await makeLoader(server).storedAvatar(for: Self.avatarURL(token: "2"))

        XCTAssertEqual(stored?.cgImage?.width, 8)
    }

    /// 舊網址的下載比新網址晚回來：快取要留新頭像。
    func test_avatar_lateOldDownload_doesNotReplaceNewer() async throws {
        let gate = AsyncGate()
        let oldURL = Self.avatarURL(token: "1")
        let old = Self.png(side: 8)
        let new = Self.png(side: 16)
        let loader = MediaImageLoader(disk: MediaDiskCache(directory: directory)) { url in
            guard url == oldURL else { return new }
            await gate.wait()
            return old
        }
        let slow = Task { try await loader.image(for: oldURL) }
        await gate.waitForWaiters(count: 1)
        _ = try await loader.image(for: Self.avatarURL(token: "2"))
        await gate.open()
        _ = try await slow.value

        XCTAssertEqual(loader.cachedImage(for: oldURL)?.cgImage?.width, 16)
        let stored = await loader.storedAvatar(for: oldURL)
        XCTAssertEqual(stored?.cgImage?.width, 16)
    }

    // MARK: - 清除

    func test_reset_clearsMemoryAndDisk() async throws {
        let server = Server(body: Self.png(side: 8))
        let loader = makeLoader(server)
        let url = Self.photoURL(token: "1")
        _ = try await loader.image(for: url)

        await loader.claim(owner: "signed-out")

        XCTAssertNil(loader.cachedImage(for: url))
        XCTAssertNil(MediaDiskCache(directory: directory).data(for: MediaImageKey(url).identity))
    }

    func test_claim_keepsCacheForSameOwnerAndClearsForAnother() async throws {
        let server = Server(body: Self.png(side: 8))
        let loader = makeLoader(server)
        let url = Self.photoURL(token: "1")
        await loader.claim(owner: "a")
        _ = try await loader.image(for: url)

        await loader.claim(owner: "a")
        XCTAssertNotNil(loader.cachedImage(for: url))
        await loader.claim(owner: "b")
        XCTAssertNil(loader.cachedImage(for: url))
    }

    /// 登出當下還在下載的照片，回來後不能寫回已清空的快取。
    func test_downloadInFlightDuringReset_isNotStored() async {
        let gate = AsyncGate()
        let server = Server(body: Self.png(side: 8), gate: gate)
        let loader = makeLoader(server)
        let url = Self.photoURL(token: "1")
        let task = Task { try await loader.image(for: url) }
        await gate.waitForWaiters(count: 1)

        await loader.claim(owner: "signed-out")
        await gate.open()

        let result = await task.result
        XCTAssertThrowsError(try result.get())
        XCTAssertNil(loader.cachedImage(for: url))
        XCTAssertNil(MediaDiskCache(directory: directory).data(for: MediaImageKey(url).identity))
    }

    // MARK: - 磁碟

    func test_disk_overLimit_dropsLeastRecentlySeenFirst() throws {
        var disk = MediaDiskCache(directory: directory, byteLimit: 100)
        disk.store(Data(count: 45), for: "old")
        disk.store(Data(count: 45), for: "new")
        let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        // 讀 "old" 之前先把兩個檔都改成很久以前看的，只有被讀的那個會更新時間。
        for file in files {
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: -3600)], ofItemAtPath: file.path
            )
        }
        XCTAssertNotNil(disk.data(for: "old"))

        disk.store(Data(count: 30), for: "latest")

        XCTAssertNil(disk.data(for: "new"), "最久沒看的先清")
        XCTAssertNotNil(disk.data(for: "old"))
        XCTAssertNotNil(disk.data(for: "latest"))
    }

    func test_disk_dropsFilesNotSeenForLong() {
        var disk = MediaDiskCache(directory: directory)
        disk.store(Data(count: 10), for: "stale")

        var relaunched = MediaDiskCache(directory: directory)
        relaunched.store(Data(count: 10), for: "fresh", now: Date(timeIntervalSinceNow: MediaDiskCache.maxIdle + 60))

        XCTAssertNil(relaunched.data(for: "stale"))
        XCTAssertNotNil(relaunched.data(for: "fresh"))
    }
}
