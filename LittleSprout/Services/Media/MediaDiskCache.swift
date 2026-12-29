import CryptoKit
import Foundation

/// 照片的磁碟快取（LS-725）——只由 `MediaImageLoader`（actor）持有並同步呼叫，本身不處理併發。
///
/// 存的是 Storage 下載回來的原始位元組，檔名＝路徑的 SHA-256（不在檔案系統留下家庭／照片 id）。放 Caches
/// （不進備份、系統可回收）並加 `.completeFileProtection`（裝置鎖定時讀不到）。
struct MediaDiskCache {
    static let defaultByteLimit = 300 * 1024 * 1024
    /// 這麼久沒看過的照片在下一次掃描時清掉——家裡已刪除的照片不會無限期留在裝置上。
    static let maxIdle: TimeInterval = 30 * 24 * 60 * 60

    let directory: URL
    let byteLimit: Int
    /// 目前佔用；`nil`＝這次啟動還沒掃描過目錄。
    private var usedBytes: Int?

    init(directory: URL, byteLimit: Int = MediaDiskCache.defaultByteLimit) {
        self.directory = directory
        self.byteLimit = byteLimit
    }

    static func standard() -> MediaDiskCache {
        MediaDiskCache(directory: URL.cachesDirectory.appending(path: "MediaImages", directoryHint: .isDirectory))
    }

    func data(for identity: String) -> Data? {
        let url = fileURL(for: identity)
        guard let data = try? Data(contentsOf: url) else { return nil }
        // 修改時間當「最後看過」用，`trim` 依它決定先清誰。
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path)
        return data
    }

    /// 快取寫入失敗（空間不足、裝置剛鎖定）不影響顯示，下次再下載即可。
    mutating func store(_ data: Data, for identity: String, now: Date = Date()) {
        let url = fileURL(for: identity)
        var used = usedBytes ?? trim(to: byteLimit, now: now)
        let replaced = Self.byteCount(of: url)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try data.write(to: url, options: [.atomic, .completeFileProtection])
            used += data.count - replaced
        } catch {
            usedBytes = used
            return
        }
        usedBytes = used > byteLimit ? trim(to: byteLimit * 8 / 10, now: now) : used
    }

    mutating func removeAll() {
        try? FileManager.default.removeItem(at: directory)
        usedBytes = nil
    }

    // MARK: - 擁有者

    /// 這份快取屬於哪個帳號與家庭——App 在登出完成前被關掉、或沒開時被移出家庭，下一次啟動靠它發現換人了。
    var owner: String? {
        get { try? String(contentsOf: ownerURL, encoding: .utf8) }
        nonmutating set {
            guard let newValue else { return }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? Data(newValue.utf8).write(to: ownerURL, options: .atomic)
        }
    }

    private var ownerURL: URL { directory.appending(path: "owner") }

    // MARK: - 內部

    private struct StoredFile {
        let url: URL
        let bytes: Int
        let seen: Date
    }

    private func fileURL(for identity: String) -> URL {
        let digest = SHA256.hash(data: Data(identity.utf8)).map { String(format: "%02x", $0) }.joined()
        return directory.appending(path: "\(digest).img")
    }

    private static func byteCount(of url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    /// 先清閒置過久的，再由最久沒看的清到 `limit` 以下；回傳清完後的佔用。
    private func trim(to limit: Int, now: Date) -> Int {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: Array(keys)
        )) ?? []
        var files = urls.filter { $0.pathExtension == "img" }.map { url -> StoredFile in
            let values = try? url.resourceValues(forKeys: keys)
            let seen = values?.contentModificationDate ?? .distantPast
            return StoredFile(url: url, bytes: values?.fileSize ?? 0, seen: seen)
        }
        files.sort { $0.seen < $1.seen }
        var used = files.reduce(0) { $0 + $1.bytes }
        for file in files where used > limit || now.timeIntervalSince(file.seen) > Self.maxIdle {
            guard (try? FileManager.default.removeItem(at: file.url)) != nil else { continue }
            used -= file.bytes
        }
        return used
    }
}
