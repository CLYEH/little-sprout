import Foundation

// MARK: - 逐表 wire row（`.from(...)` 直接讀，見 docs/API.md §2）

/// `diaries` 表可讀欄位子集。
struct DiaryRow: Decodable, Sendable, Equatable, Identifiable {
    let id: UUID
    let body: String
    let entryDate: Date
    let createdAt: Date
    /// LS-712：卡片顯示是誰寫的。作者刪帳號後為 `NULL`。
    var authorId: UUID?

    enum CodingKeys: String, CodingKey {
        case id, body
        case authorId = "author_id"
        case entryDate = "entry_date"
        case createdAt = "created_at"
    }

    /// `entry_date` 是 Postgres `date`（無時區）——同 `Child.birthday` 的理由，見
    /// `BirthdayFormat` 文件註解，這裡沿用同一支解析器（LS-126 票文 Scope 5：
    /// `ageDescription` 沿用 `BirthdayFormat`，日期解析同一套邏輯沒有理由另開一份）。
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        body = try container.decode(String.self, forKey: .body)
        let entryDateString = try container.decode(String.self, forKey: .entryDate)
        guard let entryDate = BirthdayFormat.date(fromWireString: entryDateString) else {
            throw DecodingError.dataCorruptedError(
                forKey: .entryDate, in: container, debugDescription: "無法解析 entry_date：\(entryDateString)"
            )
        }
        self.entryDate = entryDate
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        authorId = try container.decodeIfPresent(UUID.self, forKey: .authorId)
    }

    init(id: UUID, body: String, entryDate: Date, createdAt: Date, authorId: UUID? = nil) {
        self.id = id
        self.body = body
        self.entryDate = entryDate
        self.createdAt = createdAt
        self.authorId = authorId
    }
}

/// `album_summaries`（LS-200 view）欄位子集；LS-390 多帶 `visible_media_count` 給相簿卡「N 張相片」。
struct AlbumRow: Decodable, Sendable, Equatable, Identifiable {
    let id: UUID
    let title: String
    let coverMediaId: UUID?
    /// 預設 0 只為測試 init；解碼缺此欄仍 fail loud。
    var visibleMediaCount: Int = 0
    /// LS-712：建立者。帳號刪除後為 `NULL`。
    var createdBy: UUID?

    enum CodingKeys: String, CodingKey {
        case id, title
        case coverMediaId = "cover_media_id"
        case visibleMediaCount = "visible_media_count"
        case createdBy = "created_by"
    }
}

/// `media` 表可讀欄位子集。
struct MediaRow: Decodable, Sendable, Equatable, Identifiable {
    let id: UUID
    let storagePath: String
    let type: MediaType
    let width: Int
    let height: Int
    /// 縮圖三欄（LS-128，nullable，皆同為 `NULL` 或同為非 `NULL`，`media_thumb_dimensions_
    /// consistency` CHECK 保證，見 migration `20260902101842_media_thumb_path.sql`）——
    /// `thumbPath` 為 `NULL` 表示既有列或縮圖產生失敗，讀取端退回 `storagePath`（見
    /// `TimelineContentAssembler.displayPath`，docs/API.md §6「簽名 URL 與 egress 防線」）。
    let thumbPath: String?
    let thumbWidth: Int?
    let thumbHeight: Int?
    /// 影片時長（整數秒，`media.duration_seconds`，LS-134）——nullable：`type == .photo`
    /// 恆為 `NULL`；`type == .video` 時 LS-135 起由上傳端以 `AVAsset` 量測寫入，既有舊列
    /// （LS-135 之前上傳）仍是 `NULL`，讀取端退回 `TimelineStore.loadVideoDuration` 的
    /// client-side 查表（見 `MediaContent.needsVideoDurationLookup`）。`.select()` 不指定
    /// 欄位＝select *，這一欄不需要額外的 grant 或 RPC 改動就會隨既有查詢一起回來（見
    /// `20260902195055_media_duration_seconds.sql`：SELECT 是整表 grant，只有 UPDATE 才逐欄
    /// 列舉）。
    let durationSeconds: Int?
    /// LS-712：上傳者。帳號刪除後為 `NULL`。
    var uploadedBy: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case storagePath = "storage_path"
        case type, width, height
        case thumbPath = "thumb_path"
        case thumbWidth = "thumb_width"
        case thumbHeight = "thumb_height"
        case durationSeconds = "duration_seconds"
        case uploadedBy = "uploaded_by"
    }
}

/// `diary_media` 連結表一列（`diary_id`／`media_id`／`sort_order`）。
struct DiaryMediaLinkRow: Decodable, Sendable, Equatable {
    let diaryId: UUID
    let mediaId: UUID
    let sortOrder: Int

    enum CodingKeys: String, CodingKey {
        case diaryId = "diary_id"
        case mediaId = "media_id"
        case sortOrder = "sort_order"
    }
}
