import ImageIO
import SwiftUI
import UIKit

/// 一個圖片網址在快取裡的身分（LS-725）。
///
/// 簽名 URL 每次重簽 token 都不同，拿整條網址當鍵（`AsyncImage`／`URLCache` 的做法）等於每次進頁都是新圖、
/// 全部重新下載，下載期間退回縮寫或灰底。這裡只取 Storage 路徑。
struct MediaImageKey: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// 照片／影片縮圖：路徑含 `media_id`，內容不會變——有快取就不必再問伺服器。
        case immutable
        /// 頭像：路徑固定、換照片時內容會變（docs/API.md §6）——先顯示舊圖，網址換了就在背景重抓。
        case replaceable
        /// 不是我們的 Storage（OAuth 頭像、測試用 file URL）：只放記憶體，磁碟交給系統的 `URLCache`。
        case external
    }

    let identity: String
    let kind: Kind

    init(_ url: URL) {
        guard url.path.contains("/storage/v1/object/sign/") else {
            identity = url.absoluteString
            kind = .external
            return
        }
        identity = (url.host() ?? "") + url.path
        kind = url.pathComponents.contains("avatars") ? .replaceable : .immutable
    }
}

/// 全 App 共用的照片載入與快取（LS-725）：記憶體（已解碼）→ 裝置磁碟 → 網路。畫面一律經
/// `CachedAsyncImage` 使用。
///
/// - 同一張圖同時只下載一次；畫面離開不取消下載，回來時已在快取裡。
/// - 解碼在背景做好，並把長邊縮到 `maxPixelSize`（沒有縮圖的舊照片會退回原檔，整張解開很吃記憶體）。
/// - `claim(owner:)`：換帳號、登出、離開家庭時清掉（呼叫端見 `LittleSproutApp`）。
actor MediaImageLoader {
    static let shared = MediaImageLoader(disk: .standard())

    static let memoryByteLimit = 96 * 1024 * 1024
    static let maxPixelSize = 2048

    typealias Fetch = @Sendable (URL) async throws -> Data

    private let memory = MediaMemoryCache(byteLimit: memoryByteLimit)
    private var disk: MediaDiskCache
    private let fetch: Fetch
    private struct Download {
        let url: URL
        let task: Task<UIImage, Error>
    }

    private var inFlight: [String: Download] = [:]
    /// 每個頭像最後一次要的網址——較早發出、較晚回來的下載不能蓋掉新頭像。
    private var latestAvatarURL: [String: URL] = [:]
    /// 下載成功但不是圖片（沒有縮圖的舊影片會拿到 `.mov` 原檔）——記住，不要每次捲到都重抓整支影片。
    private var undecodable: Set<String> = []
    /// `reset(owner:)` 遞增；清除前就在飛的下載回來時不寫回快取。
    private var epoch = 0

    init(disk: MediaDiskCache, fetch: @escaping Fetch = MediaImageLoader.download) {
        self.disk = disk
        self.fetch = fetch
    }

    /// 同步查記憶體——讓看過的圖在第一幀就出現。頭像可能是舊版本，仍要接著呼叫 `image(for:)`。
    nonisolated func cachedImage(for url: URL) -> UIImage? {
        memory.entry(for: MediaImageKey(url).identity)?.image
    }

    /// 磁碟上的舊頭像，供重新下載期間先顯示；其他種類回 `nil`（`image(for:)` 自己會先讀磁碟）。
    func storedAvatar(for url: URL) async -> UIImage? {
        let key = MediaImageKey(url)
        guard key.kind == .replaceable, let data = disk.data(for: key.identity) else { return nil }
        return await Self.decode(data)
    }

    func image(for url: URL) async throws -> UIImage {
        let key = MediaImageKey(url)
        if let entry = memory.entry(for: key.identity), key.kind != .replaceable || entry.source == url {
            return entry.image
        }
        guard !undecodable.contains(key.identity) else { throw URLError(.cannotDecodeContentData) }
        if key.kind == .replaceable { latestAvatarURL[key.identity] = url }
        // 照片內容不變，不同 token 也共用同一次下載。
        let download = key.kind == .immutable ? key.identity : url.absoluteString
        if let running = inFlight[download] {
            let joinedEpoch = epoch
            do {
                return try await running.task.value
            } catch {
                // 搭到的可能是已過期的舊簽名網址：改用自己的網址再試一次。
                guard running.url != url, joinedEpoch == epoch else { throw error }
                if inFlight[download]?.task == running.task { inFlight[download] = nil }
                return try await image(for: url)
            }
        }
        let task = Task { [epoch] in try await load(url, key: key, epoch: epoch) }
        inFlight[download] = Download(url: url, task: task)
        defer { if inFlight[download]?.task == task { inFlight[download] = nil } }
        return try await task.value
    }

    /// 記下快取屬於哪個帳號與家庭（見 `PageCache.owner`）；跟上次不同就先清空。
    func claim(owner: String) {
        guard disk.owner != owner else { return }
        reset(owner: owner)
    }

    private func reset(owner: String) {
        epoch += 1
        inFlight.values.forEach { $0.task.cancel() }
        inFlight = [:]
        latestAvatarURL = [:]
        undecodable = []
        memory.removeAll()
        disk.removeAll()
        // LS-725 之前 `AsyncImage` 把家庭照片留在系統共用快取裡，一併清掉。
        URLCache.shared.removeAllCachedResponses()
        disk.owner = owner
    }

    private func load(_ url: URL, key: MediaImageKey, epoch: Int) async throws -> UIImage {
        if key.kind == .immutable, let data = disk.data(for: key.identity), let image = await Self.decode(data) {
            guard epoch == self.epoch else { throw CancellationError() }
            memory.store(image, source: url, for: key.identity)
            return image
        }
        let data = try await fetch(url)
        let decoded = await Self.decode(data)
        guard epoch == self.epoch else { throw CancellationError() }
        guard let decoded else {
            if key.kind == .immutable { undecodable.insert(key.identity) }
            throw URLError(.cannotDecodeContentData)
        }
        if key.kind == .replaceable, latestAvatarURL[key.identity] != url { return decoded }
        memory.store(decoded, source: url, for: key.identity)
        if key.kind != .external { disk.store(data, for: key.identity) }
        return decoded
    }

    // MARK: - 下載與解碼

    /// 家庭照片不經 `URLSession.shared`：它的 `URLCache` 會以帶 token 的網址再存一份，登出也清不到。
    private static let storageSession: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        return URLSession(configuration: configuration)
    }()

    static let download: Fetch = { url in
        let session = MediaImageKey(url).kind == .external ? URLSession.shared : storageSession
        let (data, response) = try await session.data(from: url)
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            throw URLError(.badServerResponse)
        }
        return data
    }

    private static func decode(_ data: Data) async -> UIImage? {
        await Task.detached(priority: .userInitiated) {
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceShouldCacheImmediately: true,
                kCGImageSourceThumbnailMaxPixelSize: maxPixelSize
            ]
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary).map(UIImage.init(cgImage:))
        }.value
    }
}

/// `NSCache` 本身執行緒安全，包一層讓 `MediaImageLoader.cachedImage(for:)` 能從主執行緒同步讀。
private final class MediaMemoryCache: @unchecked Sendable {
    final class Entry {
        let image: UIImage
        let source: URL

        init(image: UIImage, source: URL) {
            self.image = image
            self.source = source
        }
    }

    private let cache = NSCache<NSString, Entry>()

    init(byteLimit: Int) {
        cache.totalCostLimit = byteLimit
    }

    func entry(for identity: String) -> Entry? {
        cache.object(forKey: identity as NSString)
    }

    func store(_ image: UIImage, source: URL, for identity: String) {
        let cost = image.cgImage.map { $0.bytesPerRow * $0.height } ?? 0
        cache.setObject(Entry(image: image, source: source), forKey: identity as NSString, cost: cost)
    }

    func removeAll() {
        cache.removeAllObjects()
    }
}

extension EnvironmentValues {
    @Entry var mediaImageLoader: MediaImageLoader = .shared
}
