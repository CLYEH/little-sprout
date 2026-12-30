import Foundation
import os

/// 把 `get_family_timeline` 的指標（`kind`／`ref_id`）組裝成完整內容（`TimelineEntry`）。
///
/// 刻意是一個**沒有 actor 隔離的自由 enum**，不是 `TimelineStore`（`@MainActor`）的方法：
/// docs/API.md `get_family_timeline` 文件明確要求三支批次查詢（diary／album／media）用
/// `withThrowingTaskGroup` 平行發出、不要序列 `await`——若這些方法掛在 `@MainActor` 類別上，
/// 每次呼叫都會先跳回 MainActor 才能執行，實質上仍是序列。這裡讓三支查詢各自在背景
/// task 裡直接呼叫 `apiClient`（`Sendable` 協定），互不等待對方，只有最後收集結果那段
/// （`for try await batch in group`）在呼叫端所在的 context 執行。
enum TimelineContentAssembler {
    private enum ContentBatch {
        case diaries([UUID: DiaryContent])
        case albums([UUID: AlbumContent])
        case media([UUID: MediaContent])
        case foodFirst([UUID: FoodFirstContent])
    }

    /// 各 kind 批次查詢的結果——獨立命名型別而不是 tuple（SwiftLint `large_tuple` 只准 2 個
    /// 成員）。
    private struct ContentMaps {
        var diaries: [UUID: DiaryContent] = [:]
        var albums: [UUID: AlbumContent] = [:]
        var media: [UUID: MediaContent] = [:]
        var foodFirst: [UUID: FoodFirstContent] = [:]
    }

    /// LS-329：`FeedKind` 尚無法辨識的值（見該型別文件註解）——`subsystem` 用 bundle id，
    /// 找不到時退回硬編字面值，同 `PushNotificationStore.logger` 既有理由。
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? AppConfig.bundleIDFallback, category: "timeline"
    )

    static func assemble(
        pointers: [TimelineFeedPointer], apiClient: TimelineAPIClient
    ) async throws -> [TimelineEntry] {
        // LS-329：`.unknown` kind 的指標在這裡就濾掉、記一行 log（只含 kind 字串，不含
        // 使用者內容）——不進入下面的分組／批次查詢，也不會以任何形式出現在 `entries`
        // 裡，確保它不會走進 `openComments`／`InteractionRow` 等需要 ref 詳情的路徑。
        let knownPointers = pointers.filter { pointer in
            guard case .unknown(let rawKind) = pointer.kind else { return true }
            logger.warning("LS-329 時間軸略過未知 feed kind：\(rawKind, privacy: .public)")
            return false
        }
        guard !knownPointers.isEmpty else { return [] }
        let byKind = Dictionary(grouping: knownPointers, by: \.kind)
        let maps = try await fetchContentMaps(byKind: byKind, apiClient: apiClient)
        return buildEntries(pointers: knownPointers, maps: maps)
    }

    /// LS-329 merge-review R1：抓一頁指標並組裝。`assemble` 會濾掉 `.unknown` kind，整頁
    /// `limit` 筆全是未知 kind 時組裝結果為空、但後面仍可能有已知內容——以該頁**最後一個
    /// 指標**當游標繼續往下翻，直到拿到至少一筆或到底；否則 `TimelineStore` 第一頁全未知會
    /// 停在空狀態、`loadMore` 撞上整頁未知會用同一個 `entries.last` 游標原地踏步。
    static func fetchAssembledPage(
        familyID: UUID, childID: UUID?, cursor: TimelineCursor?, limit: Int, apiClient: TimelineAPIClient
    ) async throws -> (entries: [TimelineEntry], isFullPage: Bool) {
        var cursor = cursor
        while true {
            let pointers = try await apiClient.fetchTimelinePointers(
                familyID: familyID, childID: childID, cursor: cursor, limit: limit
            )
            let entries = try await assemble(pointers: pointers, apiClient: apiClient)
            let isFullPage = pointers.count == limit
            guard entries.isEmpty, isFullPage, let last = pointers.last else { return (entries, isFullPage) }
            cursor = TimelineCursor(occurredAt: last.occurredAt, refId: last.refId)
        }
    }

    /// 各 kind 批次查詢（diary／album／media／food_first，LS-383）用 `withThrowingTaskGroup` 平行發出，見
    /// docs/API.md `get_family_timeline` 文件與本檔頂端註解。
    private static func fetchContentMaps(
        byKind: [FeedKind: [TimelineFeedPointer]], apiClient: TimelineAPIClient
    ) async throws -> ContentMaps {
        var maps = ContentMaps()
        try await withThrowingTaskGroup(of: ContentBatch.self) { group in
            if let ids = byKind[.diary]?.map(\.refId) {
                group.addTask { .diaries(try await fetchDiaryContents(ids: ids, apiClient: apiClient)) }
            }
            if let ids = byKind[.album]?.map(\.refId) {
                group.addTask { .albums(try await fetchAlbumContents(ids: ids, apiClient: apiClient)) }
            }
            if let ids = byKind[.media]?.map(\.refId) {
                group.addTask { .media(try await fetchMediaContents(ids: ids, apiClient: apiClient)) }
            }
            if let ids = byKind[.foodFirst]?.map(\.refId) {
                group.addTask { .foodFirst(try await fetchFoodFirstContents(ids: ids, apiClient: apiClient)) }
            }
            // 收集端序列（同一個 for-await），但三支查詢本身已經平行發出——這裡只是
            // 把各自的結果寫回各自對應的字典，不是重新序列化查詢本身。
            for try await batch in group {
                switch batch {
                case .diaries(let value): maps.diaries = value
                case .albums(let value): maps.albums = value
                case .media(let value): maps.media = value
                case .foodFirst(let value): maps.foodFirst = value
                }
            }
        }
        return maps
    }

    private static func buildEntries(pointers: [TimelineFeedPointer], maps: ContentMaps) -> [TimelineEntry] {
        pointers.map { pointer in
            let content: TimelineEntry.Content?
            switch pointer.kind {
            case .diary: content = maps.diaries[pointer.refId].map(TimelineEntry.Content.diary)
            case .album: content = maps.albums[pointer.refId].map(TimelineEntry.Content.album)
            case .media: content = maps.media[pointer.refId].map(TimelineEntry.Content.media)
            case .foodFirst: content = maps.foodFirst[pointer.refId].map(TimelineEntry.Content.foodFirst)
            // LS-329：`assemble` 已經把 `.unknown` 的指標濾掉，不會有 pointer 帶著
            // `.unknown` 的 kind 走到這裡——這個分支只是滿足編譯器窮舉要求（`FeedKind`
            // 加了 `.unknown` case 之後這個 switch 若不補分支不會過編譯）。
            case .unknown: content = nil
            }
            return TimelineEntry(
                kind: pointer.kind, refId: pointer.refId, occurredAt: pointer.occurredAt,
                childIds: pointer.childIds, commentCount: pointer.commentCount, content: content
            )
        }
    }

    /// 日記詳情的瀑布流用——`diaryID` 這篇日記**全部**附照（依 `sort_order` 排序），不是
    /// 時間軸卡片只露的前 3 張。
    ///
    /// LS-130 簽名策略調整：這裡簽的是縮圖（`displayPath`，thumb 優先／NULL 退回原圖），
    /// 供瀑布流格內顯示；全尺寸原檔**不**在這裡簽——放大檢視／播放影片才由呼叫端另外呼叫
    /// `TimelineStore.signFullSizeURL(storagePath:)` 現簽（`MediaContent.storagePath` 留著
    /// 供那個時機用），見 docs/API.md §6「簽名 URL 與 egress 防線」。
    static func fetchDiaryPhotos(diaryID: UUID, apiClient: TimelineAPIClient) async throws -> [MediaContent] {
        let links = try await apiClient.fetchDiaryMediaLinks(diaryIds: [diaryID])
        let sortedLinks = links.sorted { $0.sortOrder < $1.sortOrder }
        let mediaIds = sortedLinks.map(\.mediaId)
        guard !mediaIds.isEmpty else { return [] }
        let rows = try await apiClient.fetchMedia(ids: mediaIds)
        let signed = try await signedURLs(for: rows, apiClient: apiClient)
        let rowById = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        return sortedLinks.compactMap { link in
            guard let row = rowById[link.mediaId] else { return nil }
            return MediaContent(
                id: row.id, type: row.type, width: row.width, height: row.height,
                thumbWidth: row.thumbWidth, thumbHeight: row.thumbHeight,
                storagePath: row.storagePath, isThumbnail: row.thumbPath != nil,
                signedURL: signed[displayPath(row)], durationSeconds: row.durationSeconds
            )
        }
    }

    // MARK: - 逐 kind 批次查詢

    /// merge-review R1 M3：只抓每篇日記前 3 張（sort_order 排序）的完整 media 列＋簽名 URL
    /// ——時間軸卡片本來就只露前 3 張（`DiaryCardView`），不需要為了算「還有 N 張」的總數
    /// 把整頁所有日記的**全部**附照都抓齊再簽名。一頁 20 篇日記、每篇上限 20 張附照時，
    /// 舊寫法會產生上百個 media id 塞進 `.in()` 的 GET query string，超過 proxy 的請求長度
    /// 上限會讓整頁組裝直接失敗。`diary_media` 連結表本身很輕量（僅 3 欄），全部抓來分組、
    /// 只在其中挑前 3 名去查／簽真正的 `media` 列＋Storage URL；`totalPhotoCount` 直接用
    /// 連結表的列數，不依賴抓到多少張 `media` 列。
    private static func fetchDiaryContents(
        ids: [UUID], apiClient: TimelineAPIClient
    ) async throws -> [UUID: DiaryContent] {
        // m5：兩者互不依賴（都只吃 `ids`），平行發出省一個 RTT。
        async let diariesTask = apiClient.fetchDiaries(ids: ids)
        async let linksTask = apiClient.fetchDiaryMediaLinks(diaryIds: ids)
        let (diaries, links) = try await (diariesTask, linksTask)

        let linksByDiary = Dictionary(grouping: links, by: \.diaryId)
        var previewLinksByDiary: [UUID: [DiaryMediaLinkRow]] = [:]
        previewLinksByDiary.reserveCapacity(linksByDiary.count)
        for (diaryId, diaryLinks) in linksByDiary {
            previewLinksByDiary[diaryId] = Array(diaryLinks.sorted { $0.sortOrder < $1.sortOrder }.prefix(3))
        }
        let previewMediaIds = Array(Set(previewLinksByDiary.values.flatMap { $0.map(\.mediaId) }))
        let mediaRows = previewMediaIds.isEmpty ? [] : try await apiClient.fetchMedia(ids: previewMediaIds)
        let signed = try await signedURLs(for: mediaRows, apiClient: apiClient)
        let mediaById = Dictionary(uniqueKeysWithValues: mediaRows.map { ($0.id, $0) })

        var result: [UUID: DiaryContent] = [:]
        for diary in diaries {
            let previewLinks = previewLinksByDiary[diary.id] ?? []
            let photos: [MediaContent] = previewLinks.compactMap { link in
                guard let row = mediaById[link.mediaId] else { return nil }
                return MediaContent(
                    id: row.id, type: row.type, width: row.width, height: row.height,
                    thumbWidth: row.thumbWidth, thumbHeight: row.thumbHeight,
                    storagePath: row.storagePath, isThumbnail: row.thumbPath != nil,
                    signedURL: signed[displayPath(row)], durationSeconds: row.durationSeconds
                )
            }
            result[diary.id] = DiaryContent(
                body: diary.body, entryDate: diary.entryDate,
                previewPhotos: photos, totalPhotoCount: linksByDiary[diary.id]?.count ?? 0,
                authorID: diary.authorId
            )
        }
        return result
    }

    private static func fetchAlbumContents(
        ids: [UUID], apiClient: TimelineAPIClient
    ) async throws -> [UUID: AlbumContent] {
        let albums = try await apiClient.fetchAlbums(ids: ids)
        let coverIds = Array(Set(albums.compactMap(\.coverMediaId)))
        let mediaRows = coverIds.isEmpty ? [] : try await apiClient.fetchMedia(ids: coverIds)
        let signed = try await signedURLs(for: mediaRows, apiClient: apiClient)
        let mediaById = Dictionary(uniqueKeysWithValues: mediaRows.map { ($0.id, $0) })

        var result: [UUID: AlbumContent] = [:]
        for album in albums {
            let cover: MediaContent? = album.coverMediaId.flatMap { mediaById[$0] }.map { row in
                MediaContent(
                    id: row.id, type: row.type, width: row.width, height: row.height,
                    thumbWidth: row.thumbWidth, thumbHeight: row.thumbHeight,
                    storagePath: row.storagePath, isThumbnail: row.thumbPath != nil,
                    signedURL: signed[displayPath(row)], durationSeconds: row.durationSeconds
                )
            }
            result[album.id] = AlbumContent(
                title: album.title, photoCount: album.visibleMediaCount, cover: cover, authorID: album.createdBy
            )
        }
        return result
    }

    private static func fetchMediaContents(
        ids: [UUID], apiClient: TimelineAPIClient
    ) async throws -> [UUID: MediaContent] {
        let rows = try await apiClient.fetchMedia(ids: ids)
        let signed = try await signedURLs(for: rows, apiClient: apiClient)
        return Dictionary(uniqueKeysWithValues: rows.map { row in
            (row.id, MediaContent(
                id: row.id, type: row.type, width: row.width, height: row.height,
                thumbWidth: row.thumbWidth, thumbHeight: row.thumbHeight,
                storagePath: row.storagePath, isThumbnail: row.thumbPath != nil,
                signedURL: signed[displayPath(row)], durationSeconds: row.durationSeconds,
                authorID: row.uploadedBy
            ))
        })
    }

    /// LS-383：`food_first` 卡片內容。記錄一次批次查回來後，目錄項（名稱／類別）與照片兩支互不依賴、
    /// 平行發出（同 `fetchDiaryContents` m5 的理由）。照片**複用時間軸既有的 media 縮圖簽名路徑**
    /// （`fetchMediaContents`：`thumb_path` 優先、整批一次 `createSignedURLs`），不走記錄詳情那支單張
    /// `FoodRecordDetailAPIClient.photoURL`——一頁多張食物卡不會變成逐張簽名。
    ///
    /// 目錄項查不到（理論上不會：`food_id` 有外鍵）＝這筆沒有 content，`TimelineView` 不畫；照片查不到
    /// （已軟刪，`media_select` 對非上傳者藏起）＝`photo` 為 nil，卡片照樣畫、只是沒有照片區。
    private static func fetchFoodFirstContents(
        ids: [UUID], apiClient: TimelineAPIClient
    ) async throws -> [UUID: FoodFirstContent] {
        let records = try await apiClient.fetchFoodRecords(ids: ids)
        guard !records.isEmpty else { return [:] }
        let foodIDs = Array(Set(records.map(\.foodID)))
        let mediaIDs = Array(Set(records.compactMap(\.mediaID)))
        async let itemsTask = apiClient.fetchFoodCatalogItems(ids: foodIDs)
        async let photosTask = mediaIDs.isEmpty ? [:] : fetchMediaContents(ids: mediaIDs, apiClient: apiClient)
        let (items, photos) = try await (itemsTask, photosTask)
        let itemByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })

        var result: [UUID: FoodFirstContent] = [:]
        for record in records {
            guard let item = itemByID[record.foodID] else { continue }
            result[record.id] = FoodFirstContent(
                record: record, item: item, photo: record.mediaID.flatMap { photos[$0] }
            )
        }
        return result
    }

    /// 列表／詳情情境要簽的路徑——`thumb_path` 優先、`NULL` 時退回 `storage_path`（過渡期
    /// 既有列、縮圖產生失敗的列），見 docs/API.md §6「簽名 URL 與 egress 防線」。全尺寸原檔
    /// 不透過這支函式簽——只在放大檢視／影片播放時由呼叫端另外呼叫
    /// `TimelineStore.signFullSizeURL(storagePath:)` 現簽。
    private static func displayPath(_ row: MediaRow) -> String {
        row.thumbPath ?? row.storagePath
    }

    private static func signedURLs(
        for mediaRows: [MediaRow], apiClient: TimelineAPIClient
    ) async throws -> [String: URL] {
        guard !mediaRows.isEmpty else { return [:] }
        return try await apiClient.signedURLs(forStoragePaths: mediaRows.map(displayPath))
    }
}
