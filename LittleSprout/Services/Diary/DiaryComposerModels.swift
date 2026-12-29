import UIKit

/// 像素尺寸——`media.width`／`media.height`（`NOT NULL`）需要的原始像素值，跟裝置點數
/// （`CGSize` 慣例代表的 pt）無關，獨立型別避免跟其他地方的 `CGSize` 混用（也讓
/// `DiaryPhotoDraft`／`addPhoto`／`addVideo` 少一個參數，見 SwiftLint
/// `function_parameter_count`）。
struct PixelSize: Equatable {
    let width: Int
    let height: Int
}

/// 佇列縮圖的版面常數——`DiaryEditorView+Photos.swift`（縮圖 `frame`）、`PickedItemLoader`
/// （縮圖產生時的目標像素預算）、`DiaryPhotoReorderMath`（拖曳落點換算的格距）三處共用同一個
/// 值，避免各自硬寫字面值、改一處忘了改另一處時安靜地量錯（merge-review R1 m12）。
enum DiaryPhotoQueueLayout {
    /// 縮圖顯示尺寸（pt），佇列裡的照片／影片格用。
    static let thumbnailSize: CGFloat = 112
    /// 縮圖產生時的目標像素邊長——3× 顯示尺寸，涵蓋 3x Retina 螢幕不失真，遠低於原圖解析度
    /// （merge-review R1 M4：`previewImage` 不該是全解析度原圖）。
    static let thumbnailPixelBudget: CGFloat = thumbnailSize * 3
}

/// Storage 413（payload too large）映射出來的 `AppError.code`——client 自己合成的 sentinel，
/// **不是**後端 SQLSTATE／`LSErrorCode`（`AppError.swift` 檔頭契約：`code` 保留給「後端原始
/// 錯誤碼」）。刻意用 `client_` 前綴宣告這個區別：`error-codes-check.sh` 的三方對帳只掃
/// `LS[0-9]{3}` 形狀的碼，這個字面值不會被誤認成漏登記的後端自訂碼（merge-review R1 m3）。
enum DiaryMediaErrorCode {
    static let payloadTooLarge = "client_storage_413"
    /// LS-279：影片壓成 1080p 之後**本機量到**仍超過單檔上限——跟 `payloadTooLarge` 的差別
    /// 是它在上傳之前就發生（沒有打過網路），而且處置建議不同（不是「換一個小一點的檔案」，
    /// 而是「把這支影片裁短」），所以另給一個碼、另給一句文案。同樣是 client 合成的
    /// sentinel，不是後端錯誤碼，`client_` 前綴的理由見上。
    ///
    /// **碼帶一個數值 payload**（`client_video_too_large_after_export:36`）＝建議裁到幾秒。
    /// 這個秒數是對**這一支**影片算出來的（`VideoTrimmer.suggestedSeconds`：用它自己壓完的
    /// 平均位元率回推），不是全域常數——實測 1080p 匯出的位元率隨畫面內容差了一個數量級
    /// （LS-279 量到 2.4–47.9 Mbps），寫死一個秒數會出現「一支 40 秒的影片被要求裁到 40 秒
    /// 內」這種自相矛盾的回話（本票模擬器實測撞到）。走 `code` 而不是 `message`：`message`
    /// 依 `AppError.swift` 檔頭契約只供 log／除錯，不進畫面。
    static let videoTooLargeAfterExportPrefix = "client_video_too_large_after_export:"

    static func videoTooLargeAfterExport(suggestedSeconds: Int) -> String {
        "\(videoTooLargeAfterExportPrefix)\(suggestedSeconds)"
    }

    /// 從 `code` 取回建議秒數；不是這個碼（或 payload 壞掉）回 `nil`，呼叫端走其他分支。
    static func videoTooLargeSuggestedSeconds(fromCode code: String?) -> Int? {
        guard let code, code.hasPrefix(videoTooLargeAfterExportPrefix) else { return nil }
        return Int(code.dropFirst(videoTooLargeAfterExportPrefix.count))
    }
}

/// 上傳大小相關的客戶端常數——跟 Storage `media` bucket 的 `file_size_limit` 對齊
/// （`docs/API.md` §6、`supabase/migrations/20260823030000_storage_policies.sql`）。
enum MediaUploadLimits {
    /// 單檔 50 MiB。超過這個大小的 PUT 會被 Storage 以 413 擋下。
    static let maxObjectByteSize = 50 * 1024 * 1024
    /// 算不出「這支影片該裁到幾秒」時的後備建議秒數（`docs/API.md` §6「影片壓縮與長度
    /// 建議」）——只有在壓縮輸出的時長讀不到時才會用到，正常路徑是
    /// `VideoTrimmer.suggestedSeconds` 依實際位元率現算。值取 20 秒：1080p 匯出實測位元率
    /// 2.4–47.9 Mbps（LS-279），中高位元率（約 20 Mbps）下 50 MiB ≈ 21 秒，取 20 當保守後備。
    static let suggestedVideoSeconds = 20
}

/// 12c 失敗態螢幕上實際顯示的文案——依 `AppError.code` 分流（同 `JoinCodePhase.swift` 對
/// `LSErrorCode.inviteCodeExpired`／`inviteCodeExhausted` 的既有慣例）。抽成獨立、跟
/// SwiftUI 脫鉤的純函式（不是留在 `DiaryEditorView+ActionBar.swift` 裡的 private 方法），
/// 才能被單元測試直接釘住「螢幕上出現的字」——`AppError.userFacingMessage` 忽略
/// associated value，光測到 `AppError` 本身測不出這個問題（merge-review R1 M1／I4：先前
/// 測試只驗到 `message.contains("50MB")`，但那是 log 用的 `message` 欄位，從未出現在畫面上）。
///
/// QA 視覺對稿 FAIL（LS-125 comment `ed017e85`）：`peiRC` 稿面文案是「發佈失敗，請檢查網路
/// 連線後再試一次。」（LS-712 起改成「分享失敗」），但 `.network`（`AppError.map` 對 `URLError`——連線失敗／逾時等——的
/// 映射結果）先前沒有專屬分支，落到這裡最後的通用 fallback，顯示的是 `AppError.network` 自己
/// 那句更通用的「網路連線有問題，請檢查網路連線後再試一次。」，兩句不是逐字對稿。這裡補上
/// `.network` 專屬分支，改回稿面逐字文案。`.server`（後端 5xx／格式看不懂的回應）刻意**不**
/// 動：那是後端本身出錯，不是使用者這端的網路問題，繼續走 `AppError.server` 的通用句
/// 「伺服器發生問題，請稍後再試一次。」——兩種失敗對使用者而言是不同的處置建議（檢查自己的
/// 網路 vs 純粹等待重試），不該共用同一句文案。
enum DiaryPublishErrorMessage {
    static func displayText(for error: AppError) -> String {
        if case .validationRetryable(_, let code) = error, code == DiaryMediaErrorCode.payloadTooLarge {
            return "檔案超過 50MB 上限，請選擇較小的照片或影片再試一次。"
        }
        // LS-279：壓縮後仍超限走這一句——上傳根本沒發生，請使用者裁短是唯一有效的處置；
        // 秒數由碼的 payload 帶進來（見 `DiaryMediaErrorCode`），每支影片各自算。
        if case .validationRetryable(_, let code) = error,
           let seconds = DiaryMediaErrorCode.videoTooLargeSuggestedSeconds(fromCode: code) {
            return "影片太長，壓縮後仍超過 50MB 上限，請裁到 \(seconds) 秒內再試一次。"
        }
        if case .network = error {
            return "分享失敗，請檢查網路連線後再試一次。"
        }
        return error.userFacingMessage
    }
}

/// 日記編輯器照片佇列裡的一格草稿（尚未上傳）。`id` 是本機穩定識別碼，用來驅動選取／拖曳排序
/// ／VoiceOver 自訂動作（`design/littlesprout.pen` Handoff Notes `v0tLp`：`Set<PhotoID>`）。
struct DiaryPhotoDraft: Identifiable, Equatable {
    enum Kind: Equatable {
        case photo(data: Data, fileExtension: String)
        case video(fileURL: URL, fileExtension: String, duration: TimeInterval)
    }

    let id: UUID
    let kind: Kind
    /// 縮圖佇列顯示用；來源解碼失敗時允許是 nil（極端情況，UI 用系統圖示佔位）。
    let previewImage: UIImage?
    let pixelSize: PixelSize

    init(id: UUID = UUID(), kind: Kind, previewImage: UIImage?, pixelSize: PixelSize) {
        self.id = id
        self.kind = kind
        self.previewImage = previewImage
        self.pixelSize = pixelSize
    }

    static func == (lhs: Self, rhs: Self) -> Bool { lhs.id == rhs.id }

    var isVideo: Bool {
        if case .video = kind { return true }
        return false
    }

    var videoDuration: TimeInterval? {
        if case .video(_, _, let duration) = kind { return duration }
        return nil
    }

    /// R6 補的第④前提（`v0tLp`）：影片超過 60 秒只提示、不阻擋——這支旗標驅動 12g 那行
    /// 「這支影片 M:SS，分享時會保留前 60 秒」回話列。
    var exceedsPublishDuration: Bool {
        guard let videoDuration else { return false }
        return DiaryDurationFormat.exceedsMaxPublishDuration(videoDuration)
    }
}

/// 送出（`create_diary_entry`）進行中的狀態機——同 `ChildOperationState` 的角色，但多一個
/// `.uploading` 態區分「正在傳照片」與「照片傳完、正在寫 RPC」，兩者在 UI 上共用同一顆
/// `cmp/Button Working`（12b），差異只在文案（見 `DiaryEditorView`）。
enum DiaryPublishState: Equatable {
    case idle
    case uploading
    case success
    case failure(AppError)

    var isInFlight: Bool { self == .uploading }
}

/// 送出結果：`.capacityReached` 讓呼叫端知道「這張沒有真的被加進佇列」，但**不**是錯誤
/// ——佇列已滿時的回話（「最多 20 張，想放更多可以建相簿」）本來就常駐顯示，呼叫端不需要
/// 額外彈窗（十條之八：不因為「這次沒生效」就跳出額外的懲罰性 UI）。
enum DiaryPhotoAddOutcome: Equatable {
    case added
    case capacityReached
}

/// `DiaryComposerStore.resolveDiaryID` 的 memoized 分支比對用——`childIDs` 特意存成 `Set`
/// 而不是 `[UUID]`：`selectedChildIDs` 本身就是集合，兩次呼叫之間即使集合內容相同，`Array(
/// selectedChildIDs)` 的走訪順序也不保證一致，用陣列比較會有假陰性（誤判成「內容變了」，
/// 白白多打一次 `update_diary_entry`）（merge-review R2 N1）。`entryDate` 存的是
/// `BirthdayFormat.wireString(from:)` 算出來的字串、不是原始 `Date`（merge-review R3 q2）：
/// `SupabaseDiaryAPIClient` 送出去的本來就只有年月日（`entryDate: BirthdayFormat.wireString
/// (from: entryDate)`），比對全精度的 `Date` 會比實際送出的內容更嚴格——`DatePicker
/// (displayedComponents: .date)` 目前產不出「同一天、不同時刻」的兩個值，所以今天不會誤判，
/// 但比對範圍精準對齊「真正送出去的東西」，不留下未來漂移的空間。
struct DiaryContentSnapshot: Equatable {
    let body: String
    let entryDateWireString: String
    let childIDs: Set<UUID>
}
