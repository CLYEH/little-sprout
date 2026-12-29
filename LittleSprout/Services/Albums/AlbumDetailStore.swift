import Foundation
import Observation

/// `AlbumDetailStore` 各非同步動作共用的狀態機——同 `AlbumsOperationState`／`TimelineOperationState`
/// 的角色，見該檔文件註解，這裡不重複。
enum AlbumDetailOperationState: Equatable {
    case idle
    case submitting
    case success
    case failure(AppError)

    var isSubmitting: Bool { self == .submitting }
}

/// 相簿詳情（LS-166，`design/littlesprout.pen` `LS-142 / 15 相簿詳情`）的 `@Observable`
/// 狀態管理——畫面等級的 store（每次推入詳情頁建立一份新的，同 `DiaryComposerStore` 的角色分工，
/// 不像 `AlbumsStore` 那樣隨 app 存活），負責：
///   1. 載入這本相簿的全部照片（`album_media` 連結列 → `media` 列 → 簽名 URL，見 `refresh()`）；
///   2. 「加入照片」上傳成功後、**若使用者還留在這個畫面**，讓照片牆立即出現新格
///      （`reflectUploadedMedia(_:)`）——實際把照片掛進相簿（`album_media` INSERT）已經
///      由 `AlbumsStore.attachUploadedMedia`（app 層存活，不隨這支 View-scoped store 存活
///      與否而定）完成，merge-review R2 M2：這支 store 不再負責寫入，只負責「如果我還在，
///      幫忙即時反映」，見該方法文件註解；
///   3. 編輯相簿名稱＋多寶貝標記（`submitEdit`，見該方法文件註解——兩者合併成單一提交動作，
///      對應「編輯相簿名稱」sheet 同時承載這兩件事，見 `EditAlbumView` 文件註解）。
///   4. 刪除相簿**不**在這支 store——`AlbumDeleteConfirmationSheet` 直接呼叫
///      `AlbumsAPIClient.setAlbumDeleted`，不需要經過這裡的任何狀態（同 `DiaryDeleteConfirmationSheet`
///      直接呼叫 `DiaryAPIClient.setDiaryDeleted` 的既有分工，`DeleteConfirmationSheet` 本身已經有
///      一套完整的 `isSubmitting`／`error` 狀態，這裡疊一份是不必要的重複狀態）。
@MainActor
@Observable
final class AlbumDetailStore {
    let albumID: UUID
    let familyID: UUID
    private let apiClient: AlbumsAPIClient

    private(set) var title: String
    private(set) var childIDs: [UUID]
    private(set) var photos: [MediaContent] = []
    private(set) var loadState: AlbumDetailOperationState = .idle
    private(set) var editState: AlbumDetailOperationState = .idle

    /// `refresh()`／`reflectUploadedMedia(_:)` 交錯呼叫時的世代守門——同 `AlbumsStore.refresh`
    /// 既有設計，理由不重複。
    private var generation = 0

    var photoCount: Int { photos.count }

    /// `cachedPhotos`（LS-725）：上次看這本相簿時的照片，先顯示；`refresh()` 回來後以伺服器為準（已移除的會消失）。
    init(
        albumID: UUID, familyID: UUID, title: String, childIDs: [UUID], apiClient: AlbumsAPIClient,
        cachedPhotos: [MediaContent] = []
    ) {
        self.albumID = albumID
        self.familyID = familyID
        self.title = title
        self.childIDs = childIDs
        self.apiClient = apiClient
        photos = cachedPhotos
    }

    /// 載入（或重新載入）這本相簿的全部照片——不分頁，票文壓測上限 34 張，一次抓齊。
    ///
    /// **LS-237 R2 修（merge-review R1 F1 major）**：`photosAtStart` 記下呼叫當下（第一個
    /// `await` 之前）`photos` 已有哪些 id——收尾時只把「這次 `refresh()` 飛行期間才新出現」
    /// 的項目（不在 `photosAtStart`、也不在這次查到的 `newPhotos` 裡）保留並疊在最前面，
    /// 其餘一律以這次查到的 `newPhotos` 為準。理由：`reflectUploadedMedia(_:)` 不再靠
    /// `generation` 擋（見該方法文件註解），若這裡整批覆蓋，飛行期間插入的新照片會被這次
    /// 查詢（發起時還沒查到它）的舊快照蓋掉；但也不能無條件保留 `photos` 裡所有查無的
    /// id——那樣會讓「`refresh()` 開始之前就已經存在、這次查詢後才發現已被移除」的舊項目
    /// 復活。只有「開始之前不存在、現在查無」這個交集才是「飛行期間新插入」，才需要保留。
    @discardableResult
    func refresh() async -> Bool {
        generation += 1
        let myGeneration = generation
        let photosAtStart = Set(photos.map(\.id))
        loadState = .submitting
        do {
            let links = try await apiClient.fetchAlbumMediaLinks(albumID: albumID)
            let mediaRows = try await apiClient.fetchMedia(ids: links.map(\.mediaId))
            let signed = try await Self.signedURLs(for: mediaRows, apiClient: apiClient)
            let rowsByID = Dictionary(uniqueKeysWithValues: mediaRows.map { ($0.id, $0) })
            // merge-review R2 m4：`sorted` 不保證穩定，`sortOrder` 一旦有重複（跨裝置同時
            // 加照片、或現查現算的 `AlbumsStore.attachUploadedMedia` 剛好算出同一個值），同分
            // 的照片順序會在每次 `refresh()` 之間跳動。加 `mediaId` 當 tie-break，讓同分時的
            // 排序結果是確定性的（不影響「新加入的排最前」這個主要規則，只決定同分時的次序）。
            let newestFirstLinks = links.sorted {
                $0.sortOrder != $1.sortOrder
                    ? $0.sortOrder > $1.sortOrder
                    : $0.mediaId.uuidString > $1.mediaId.uuidString
            }
            let newPhotos = newestFirstLinks.compactMap { link in
                Self.content(for: link.mediaId, in: rowsByID, signed: signed)
            }
            guard myGeneration == generation else { return false }
            let newIDs = Set(newPhotos.map(\.id))
            let insertedDuringFlight = photos.filter { !photosAtStart.contains($0.id) && !newIDs.contains($0.id) }
            photos = insertedDuringFlight + newPhotos
            loadState = .success
            return true
        } catch {
            guard myGeneration == generation else { return false }
            guard !Task.isCancelled else {
                loadState = .idle
                return false
            }
            loadState = .failure(AppError.map(error))
            return false
        }
    }

    /// `UploadQueueStore.onUploadSucceeded` 掛鉤的 **UI-only** 收尾（merge-review R2 M2 修正）
    /// ——原本這支方法自己打 `apiClient.attachMedia` 把照片寫進 `album_media`，但呼叫端
    /// （`AlbumDetailView+Actions.makeUploadQueueStore`）弱引用這支 store，使用者在上傳飛行
    /// 中離開詳情頁時 store 會先 deinit，寫入永遠不會發生（media 列建立成功、卻沒有連結，
    /// 見 `AlbumsStore.attachUploadedMedia` 文件註解）。真正的寫入現在由 `AlbumsStore
    /// .attachUploadedMedia`（app 層存活，不隨這支 View-scoped store 存活與否而定）負責，
    /// 保證「上傳成功＝一定掛進相簿」；這裡只在「使用者還留在這個相簿詳情頁」時把新照片插進
    /// 畫面上的 `photos` 陣列，不重複打一次 `attachMedia`（重複打會多一次網路呼叫，且兩邊
    /// 各自現查一次連結數當 `sortOrder`，同時發生時可能算出同一個值）。
    ///
    /// **LS-237 修（池 `4fafaa19`(c)，PLAUSIBLE；R2 依 merge-review R1 F1 major 訂正）**：
    /// 這裡完成兩次 `await`（`fetchMedia`／`signedURLs`）才寫 `photos`——R1 版本插入前遞增
    /// `generation`，原意是擋掉一個較早開始、稍後才收尾的 `refresh()` 用插入前的舊快照覆蓋
    /// 這裡剛插入的結果；但 reviewer 用 gated stub 重現：這正是票文 1(b) 的主場景（上傳飛行中
    /// 離開再進），新 `AlbumDetailStore` 的**首次** `refresh()` 若跟這裡的插入交錯，會被自己的
    /// `generation` 守門整批丟棄——相簿既有的照片全部從畫面消失、`loadState` 卡在
    /// `.submitting`，比「只丟剛上傳那 1 張」的舊行為更差。**改用不動 `generation` 的作法**：
    /// 這裡只管插入，`refresh()` 收尾時改成以 id 去重合併（見該方法文件註解），不管
    /// `reflectUploadedMedia` 跟它交錯幾次都不會整批覆蓋。
    func reflectUploadedMedia(_ mediaID: UUID) async {
        guard let row = (try? await apiClient.fetchMedia(ids: [mediaID]))?.first else { return }
        let signed = (try? await Self.signedURLs(for: [row], apiClient: apiClient)) ?? [:]
        guard let content = Self.content(for: mediaID, in: [mediaID: row], signed: signed) else { return }
        guard !photos.contains(where: { $0.id == content.id }) else { return }
        photos.insert(content, at: 0)
    }

    /// 「編輯相簿名稱」sheet 的單一提交動作（`EditAlbumView`）——名稱與多寶貝標記合併成一次
    /// 提交，只有真的改過的那一半才會打對應的網路請求（未改動的一半維持原值，不重打一次
    /// 語意上的 no-op 請求）。**兩者皆非交易性**（`updateAlbumTitle`／`setAlbumChildren` 是
    /// 兩個獨立呼叫，不像 `AlbumsStore.createAlbum` 那樣需要補償——這裡是編輯既有相簿，前者
    /// 成功、後者失敗時相簿本身仍是合法狀態，只是標記沒改成，不會留下孤兒或半殘留的相簿）。
    /// 兩者權限相同（`docs/API.md` §4：僅建立者本人，且仍是該家庭 owner/member）——
    /// `AlbumDetailView` 把「更多」選單整體限定 owner 可見（依 Notes `OHMPk`），owner
    /// 若不是這本相簿的建立者送出時會收到 `42501`（`setAlbumChildren`）或
    /// `SupabaseAlbumsAPIClient.updateAlbumTitle` 明確轉出的錯誤（merge-review R2 M1——
    /// `albums.title` 直接 `.update()` 原本會靜默影響 0 列，現在已在該實作內把「0 列受影響」
    /// 轉成明確 `AppError`，不再是「靜默 0 列」），`editState.failure` 會呈現對應文案，
    /// 兩者皆不會靜默失敗（Rule 11 fail loud），這個已知落差記入 handoff。
    @discardableResult
    func submitEdit(title newTitle: String, childIDs newChildIDs: [UUID]) async -> Bool {
        editState = .submitting
        do {
            if newTitle != title {
                try await apiClient.updateAlbumTitle(albumID: albumID, title: newTitle)
                title = newTitle
            }
            // merge-review R2 m3：呼叫端（`EditAlbumView.submit()`）把 `Set<UUID>` 轉回
            // `Array` 傳進來——`Set` 沒有穩定的走訪順序，同一組選擇每次轉出來的陣列順序可能
            // 不同。用陣列相等（`!=`）判斷「有沒有改」會把「順序剛好不一樣但內容其實沒變」
            // 誤判成改過，多打一次不必要的 `set_album_children`。改用集合比較，只看內容
            // 差異，不管陣列順序。
            if Set(newChildIDs) != Set(childIDs) {
                try await apiClient.setAlbumChildren(albumID: albumID, childIDs: newChildIDs)
                childIDs = newChildIDs
            }
            editState = .success
            return true
        } catch {
            editState = .failure(AppError.map(error))
            return false
        }
    }

    func resetEditState() {
        editState = .idle
    }

    private static func content(
        for mediaID: UUID, in rowsByID: [UUID: MediaRow], signed: [String: URL]
    ) -> MediaContent? {
        guard let row = rowsByID[mediaID] else { return nil }
        return MediaContent(
            id: row.id, type: row.type, width: row.width, height: row.height,
            thumbWidth: row.thumbWidth, thumbHeight: row.thumbHeight,
            storagePath: row.storagePath, isThumbnail: row.thumbPath != nil,
            signedURL: signed[displayPath(row)], durationSeconds: row.durationSeconds
        )
    }

    /// 列表情境要簽的路徑——`thumb_path` 優先、`NULL` 時退回 `storage_path`，同
    /// `TimelineContentAssembler.displayPath` 既有理由（這裡不重複貼一遍，見該檔文件註解）。
    private static func displayPath(_ row: MediaRow) -> String {
        row.thumbPath ?? row.storagePath
    }

    private static func signedURLs(for rows: [MediaRow], apiClient: AlbumsAPIClient) async throws -> [String: URL] {
        guard !rows.isEmpty else { return [:] }
        return try await apiClient.signedURLs(forStoragePaths: rows.map(displayPath))
    }

    #if DEBUG
    /// UI test／harness／`#Preview` 用：直接灌照片，不經過真正的載入流程，同
    /// `AlbumsStore.seedForPreview` 的角色。
    func seedForPreview(photos: [MediaContent]) {
        self.photos = photos
        loadState = .success
    }

    /// Preview／harness 共用建構捷徑——重用 `AlbumsStore.preview()` 已經佈好的假
    /// `AlbumsAPIClient`，不需要另外定義一份重複的 preview stub。
    static func preview(title: String = "上禮拜的動物園一日遊", childIDs: [UUID] = []) -> AlbumDetailStore {
        AlbumDetailStore(
            albumID: UUID(), familyID: UUID(), title: title, childIDs: childIDs,
            apiClient: AlbumsStore.preview().apiClient
        )
    }
    #endif
}
