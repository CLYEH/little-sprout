import Foundation
import Observation

/// `CommentsStore` 各非同步動作共用的狀態機——同 `ChildOperationState`／`FamilyStore.
/// FamilyOperationState`／`TimelineOperationState` 的角色（每個 store 各自持有一份，見那三個
/// 型別的既有先例；本檔同理不共用其中任何一個）。
enum CommentsOperationState: Equatable {
    case idle
    case submitting
    case success
    case failure(AppError)

    var isSubmitting: Bool { self == .submitting }
}

struct CommentsSnapshot: Equatable {
    let comments: [CommentRecord]
    let hasEarlier: Bool
}

/// 留言 sheet（LS-218，依 LS-177 稿 `FiBvh` 等七板）的 `@Observable` 狀態管理——單一 target
/// （一則日記／相簿／照片）的留言分頁、樂觀送出、Owner 移除／作者刪除後的本地同步。
///
/// **每次開啟 sheet 建一份新的**（不是像 `TimelineStore` 那樣隨 app 存活的單例）：留言 sheet
/// 關閉後沒有理由保留分頁狀態，下次開啟同一則內容的留言重新查一輪即可（同 `LikersListSheet`
/// 「每次開啟重查一次，不快取」的既有裁量，只是這裡的狀態多到需要一個獨立型別才測得清楚）。
///
/// **keyset 分頁與顯示順序**：`list_comments` 回傳 `created_at DESC, id DESC`（最新在前，同
/// `get_family_timeline` 既有 keyset 慣例）——首頁載入後**反轉**成畫面由舊到新（`FiBvh` 稿面
/// 由上到下是「2 小時前→1 小時前→剛剛」），最新的留言自然落在清單底部，符合聊天串／留言串的
/// 閱讀直覺，也讓「送出後捲到底」等於捲到最新一則。「載入更早的留言」（票文範圍 2）帶上目前
/// `comments.first`（畫面上最舊那一則）的 `(createdAt, id)` 當游標，拿到的下一批同樣反轉後
/// **插到最前面**。
///
/// **LS-725**：再次開啟時 `restore(_:)` 先放上次的最新一頁，`loadInitial()` 再換成最新的。清單在重抓期間就看得到，
/// 使用者可能同時送出或刪除，所以換掉清單時要併入這些改動（`sendingIDs`／`sentIDs`／`removedIDs`）。
@MainActor
@Observable
final class CommentsStore {
    /// `list_comments` 預設 20（`docs/API.md` §4），與後端預設值一致，不是隨意選的數字——同
    /// `TimelineStore.pageSize` 既有理由。
    static let pageSize = 20

    private let apiClient: CommentAPIClient
    let familyID: UUID
    /// `FeedKind.rawValue`（`"diary"`／`"album"`／`"media"`）——留言掛在哪個內容上，見
    /// `CommentAPIClient` 文件註解「兩個不同的語意軸」。
    let targetType: String
    let targetID: UUID

    private(set) var comments: [CommentRecord] = []
    private(set) var initialLoadState: CommentsOperationState = .idle
    private(set) var loadEarlierState: CommentsOperationState = .idle
    /// 首頁／載入更早那一批回傳筆數等於 `pageSize` 就假定「可能還有更早的」——同
    /// `TimelineStore.hasMorePages` 既有慣例（`pointers.count == Self.pageSize`）。
    private(set) var hasEarlier = true
    private(set) var sendState: CommentsOperationState = .idle
    /// 有清單可顯示（上次的，或已載入的；可能是空的）——畫面據此決定要不要畫骨架。
    private(set) var hasContent = false
    /// 這次開啟已成功載入過。
    private(set) var hasLoaded = false
    private var sendingIDs: Set<UUID> = []
    /// 這一輪重抓開始之後送出成功的留言，伺服器回應可能還沒有它們。
    private var sentIDs: Set<UUID> = []
    private var removedIDs: Set<UUID> = []

    /// merge-review R1 m2：`loadEarlier()`（載入更早的留言）與 `loadInitial()`（封鎖成功／
    /// 重試按鈕觸發，見 `CommentsSheetView+Actions.swift`／`+States.swift`）沒有世代守門時，
    /// `loadEarlier()` 進行中若 `loadInitial()` 換掉整份 `comments`（例如封鎖了某位作者、清單
    /// 改用過濾後的新首頁），稍後才回來的 `loadEarlier()` 舊回應只會拿「新的 `comments`」去算
    /// `existingIDs` 去重，把舊頁（可能含被封鎖者的留言）prepend 回一份已經是新世代的清單，也
    /// 用舊頁筆數覆蓋 `hasEarlier`——同 `TimelineStore.generation` 既有技法：只有「換掉整份
    /// 清單」的 `loadInitial()` 會遞增這個計數，`loadEarlier()` 只讀取＋比對，不遞增（同
    /// `TimelineStore.loadMore()` 不遞增 `generation`、只有 `refresh()` 遞增的既有分工——
    /// `loadInitial()` 才是會換掉 `comments` 這個「base」的操作）。
    ///
    /// **不需要另外加 `TimelineStore.loadMore()` 那種 `baseTailID` 身分核對**——那支額外核對
    /// 存在的理由是「`refresh()` 先開始（世代號先遞增）、`loadMore()` 後開始」這個順序下，
    /// `loadMore()` 捕捉到的世代號其實已經跟 `refresh()` 完成後的世代號相同（見
    /// `TimelineStoreTests.test_loadMore_startedDuringInFlightRefresh_discardsStaleResultsEvenWithSameGeneration`），
    /// 純世代號比對抓不到，需要另外核對 `entries` 的基底身分。這裡不會發生對應的反向順序：
    /// 「载入更早的留言」按鈕只在 `initialLoadState == .success` 且清單非空時渲染（`+List.swift`
    /// `commentsList`）；`loadInitial()` 一旦開始執行，`initialLoadState` 立刻變成
    /// `.submitting`，畫面同一幀切成 `skeletonList`（`+States.swift` `contentArea`），使用者
    /// 在那之後已經按不到「载入更早」——因此「`loadInitial()` 先開始、`loadEarlier()` 後開始」
    /// 這個會讓純世代號比對失效的順序，在這支 View 的實際互動路徑下不可達；反過來「
    /// `loadEarlier()` 先開始、`loadInitial()` 後開始」（m2 描述的封鎖／重試情境）則是
    /// `loadInitial()` 遞增世代號在後，`loadEarlier()` 捕捉到的仍是舊世代號，單純比對即可抓到。
    private var generation = 0

    init(apiClient: CommentAPIClient, familyID: UUID, targetType: String, targetID: UUID) {
        self.apiClient = apiClient
        self.familyID = familyID
        self.targetType = targetType
        self.targetID = targetID
    }

    var commentCount: Int { comments.count }

    /// merge-review R1 m1：`comments.count` 只有在 `hasEarlier == false`（清單已經載到底，
    /// 不管是首載一頁就裝得下、還是點了幾次「載入更早的留言」後翻完）時才等於伺服器上的真正
    /// 總數；`hasEarlier == true` 時只代表「至少這麼多」，不是總數，這裡不再假裝知道確切
    /// 總數。**LS-243 起 `list_comments` 已經回 `total_count`，但這裡刻意不接**（merge-review
    /// R1 i2 判定可接受的 scope 取捨，記入 LS-96 池）：本票驗收不依賴它，且落地後
    /// `hasEarlier == true`（留言 > pageSize）時互動列顯示的已經是 `TimelineStore.
    /// commentCounts` 的伺服器 `comment_count`（見下方一段），不是 0，嚴格優於這支函式
    /// 原本假設的「未知總數時只能維持舊值」情境——改接 `total_count` 會牽動下面既有測試
    /// 對 `hasEarlier` 語意的明確編碼，留給後續票。
    ///
    /// `CommentsSheetView` 只在這個值非 `nil` 時才把它同步回互動列（`TimelineStore.
    /// setCommentCount`）——效果等同「互動列既有計數 ± 本地送出／移除的增減」：只要
    /// `hasEarlier` 已經是 `false`，往後每次 `send()` 成功／`removeLocally()` 都會讓
    /// `comments.count`（進而這個值）正好 ±1，不需要另外維護一份增減簿記；`hasEarlier` 還是
    /// `true` 時這個值維持 `nil`，互動列既有數字（LS-243 起是 `get_family_timeline` 回傳的
    /// 真正 `comment_count`，不再是 LS-216 當時尚無總數來源時的預設 0）保持不動，不用這裡
    /// 「至少這麼多」的下界覆寫掉一個已經更精確的值。
    /// LS-725：只有上次的清單、還沒重抓成功時也不算確定。
    var knownExactCount: Int? { hasEarlier || !hasLoaded ? nil : comments.count }

    /// 給下次開啟用的最新一頁；還沒載入成功過就沒有。
    var snapshot: CommentsSnapshot? {
        guard hasLoaded else { return nil }
        let confirmed = comments.filter { !sendingIDs.contains($0.id) }
        return CommentsSnapshot(
            comments: Array(confirmed.suffix(Self.pageSize)), hasEarlier: hasEarlier || confirmed.count > Self.pageSize
        )
    }

    func restore(_ snapshot: CommentsSnapshot) {
        guard initialLoadState == .idle, !hasContent else { return }
        comments = snapshot.comments
        hasEarlier = snapshot.hasEarlier
        hasContent = true
    }

    /// 封鎖成員之後：舊清單可能有對方的留言，先清掉再重抓。
    func reloadFromScratch() async {
        comments.removeAll { !sendingIDs.contains($0.id) }
        hasContent = false
        hasLoaded = false
        hasEarlier = true
        await loadInitial()
    }

    func loadInitial() async {
        generation += 1
        let myGeneration = generation
        initialLoadState = .submitting
        sentIDs = []
        do {
            let page = try await apiClient.listComments(
                familyID: familyID, targetType: targetType, targetID: targetID, cursor: nil, limit: Self.pageSize
            )
            guard myGeneration == generation else { return }
            let pageIDs = Set(page.map(\.id))
            let localIDs = sendingIDs.union(sentIDs).subtracting(pageIDs)
            comments = page.reversed().filter { !removedIDs.contains($0.id) }
                + comments.filter { localIDs.contains($0.id) }
            hasEarlier = page.count == Self.pageSize
            hasContent = true
            hasLoaded = true
            initialLoadState = .success
        } catch {
            guard myGeneration == generation else { return }
            initialLoadState = .failure(AppError.map(error))
        }
    }

    /// 「載入更早的留言」——`comments.first` 是目前畫面上最舊的一則，拿它的 `(createdAt, id)`
    /// 當下一批的游標（同 `list_comments` 的 keyset 規則：兩個游標參數要嘛都給、要嘛都不給）。
    func loadEarlier() async {
        // 重抓中不接受（LS-725：上次的清單還在畫面上，世代號比對擋不住這個順序，見 `generation`）。
        guard !initialLoadState.isSubmitting else { return }
        guard hasEarlier, !loadEarlierState.isSubmitting, let oldest = comments.first else { return }
        let myGeneration = generation
        loadEarlierState = .submitting
        do {
            let cursor = CommentsCursor(createdAt: oldest.createdAt, id: oldest.id)
            let page = try await apiClient.listComments(
                familyID: familyID, targetType: targetType, targetID: targetID, cursor: cursor, limit: Self.pageSize
            )
            // merge-review R1 m2：世代已經被 `loadInitial()` 換過（封鎖成功／重試觸發）——
            // 這批回應是回答一份已經不存在的舊清單，整批丟棄，不寫入 `comments`／`hasEarlier`。
            // `loadEarlierState` 仍要收回 `.idle`（同 `TimelineStore.loadMore()` 的
            // discard-reset 慣例）：`loadInitial()` 不會碰 `loadEarlierState`，這個 in-flight
            // 呼叫自己是唯一有機會把它從 `.submitting` 收回的人，不收的話「載入更早的留言」
            // 鈕會卡在永久轉圈。
            guard myGeneration == generation else {
                loadEarlierState = .idle
                return
            }
            // 防禦性去重（票文「分頁合併去重」）：keyset 分頁理論上不會跟既有頁重疊，這裡仍
            // 用 `id` 過濾——同 `TimelineStore` 系列多處「防禦性去重不是信任伺服器一定不重疊」
            // 的既有哲學。
            let existingIDs = Set(comments.map(\.id))
            let deduped = page.filter { !existingIDs.contains($0.id) }
            comments = deduped.reversed() + comments
            hasEarlier = page.count == Self.pageSize
            loadEarlierState = .success
        } catch {
            guard myGeneration == generation else {
                loadEarlierState = .idle
                return
            }
            loadEarlierState = .failure(AppError.map(error))
        }
    }

    /// 送出留言——樂觀插入（暫時 `id`，立即出現在清單底部＋捲到底）＋失敗回滾＋成功後把暫時
    /// `id` 換成伺服器回傳的真正 `id`（`create_comment` 只回傳 `id`，不回傳完整列，見
    /// `CommentAPIClient` 文件註解）。空白（去除頭尾空白後）直接短路，不送出、不觸碰
    /// `sendState`——同輸入列送出鈕 `disabled`（空白時本來就按不下去）的雙重保險，防禦性處理
    /// 程式化呼叫（例如 UITest）繞過按鈕直接呼叫這支的情況。
    ///
    /// - Returns: 是否真的送出成功（呼叫端用來決定要不要清空輸入框並捲到底）。
    /// LS-345 R2：新增 `authorAvatarURL`（預設 nil，既有呼叫端不受影響）——樂觀插入的那一列
    /// 同 `authorDisplayName` 既有慣例，由呼叫端（`CommentsSheetView+Footer.sendTapped()`）從
    /// `familyStore.members` 查自己那一筆的 `avatarURL` 傳進來，送出當下就能顯示自己的真實頭像
    /// （不必等重開 sheet）。
    @discardableResult
    func send(body: String, authorID: UUID, authorDisplayName: String, authorAvatarURL: String? = nil) async -> Bool {
        let trimmed = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        sendState = .submitting
        let optimisticID = UUID()
        let optimistic = CommentRecord(
            id: optimisticID, authorID: authorID, authorDisplayName: authorDisplayName,
            authorAvatarURL: authorAvatarURL, body: trimmed, createdAt: Date()
        )
        comments.append(optimistic)
        sendingIDs.insert(optimisticID)
        defer { sendingIDs.remove(optimisticID) }
        do {
            let newID = try await apiClient.createComment(
                familyID: familyID, targetType: targetType, targetID: targetID, body: trimmed
            )
            sentIDs.insert(newID)
            if comments.contains(where: { $0.id == newID }) {
                comments.removeAll { $0.id == optimisticID } // 重抓的回應已經帶到這一則
            } else if let index = comments.firstIndex(where: { $0.id == optimisticID }) {
                comments[index] = CommentRecord(
                    id: newID, authorID: authorID, authorDisplayName: authorDisplayName,
                    authorAvatarURL: authorAvatarURL, body: trimmed, createdAt: optimistic.createdAt
                )
            }
            sendState = .idle
            return true
        } catch {
            comments.removeAll { $0.id == optimisticID }
            sendState = .failure(AppError.map(error))
            return false
        }
    }

    /// Owner 移除／作者刪除成功後——本地立即移除（不等下一次 `loadInitial`），同
    /// `DiaryDetailView+ContentActions.contentRemoved()` 的既有分工。
    func removeLocally(commentID: UUID) {
        removedIDs.insert(commentID)
        sentIDs.remove(commentID)
        comments.removeAll { $0.id == commentID }
    }

    #if DEBUG
    /// 只給 `#Preview`／`TapTargetGateHarness`／UITest harness 用：同步種子留言清單，不必真的
    /// 走一次 async `loadInitial()`——同 `TimelineStore.seedForPreview` 的角色與圍欄理由。
    func seedForPreview(_ seeded: [CommentRecord]) {
        comments = seeded
        initialLoadState = .success
        hasEarlier = false
        hasContent = true
        hasLoaded = true
    }
    #endif
}
