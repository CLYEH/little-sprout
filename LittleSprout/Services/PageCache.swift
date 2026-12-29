import SwiftUI

/// 看過的頁面內容（LS-725）——詳情頁的資料原本是畫面級 `@State`，離開就丟、每次進來從空白重抓，整頁先轉圈。
/// 這裡留一份：再次進頁先顯示上次內容，同時在背景重抓最新的。
///
/// 由 `LittleSproutApp` 建一份、以 `\.pageCache` 注入（同 `\.foodAPIClient`），登出／換帳號／離開家庭時由它
/// 清空。沒注入（preview、harness、單元測試）＝`nil`，畫面照舊每次重抓。
@MainActor
final class PageCache {
    private var growthStores: [UUID: GrowthStore] = [:]
    private var foodBookStores: [UUID: FoodBookStore] = [:]
    /// 相簿 id → 相簿內頁的照片。
    private(set) var albumPhotos: [UUID: [MediaContent]] = [:]
    /// 日記 id → 日記詳情的全部附照。
    private(set) var diaryPhotos: [UUID: [MediaContent]] = [:]
    /// 飲食記錄詳情：照片 id → 簽名 URL、作者 id → 顯示名稱。
    private(set) var foodPhotoURLs: [UUID: URL] = [:]
    private(set) var foodAuthorNames: [UUID: String] = [:]

    /// 以下經 `write(ifCurrent:_:)` 寫入。留言與按讚名單的鍵同 `TimelineEntry.id(kind:refId:)`。
    var comments: [String: CommentsSnapshot] = [:]
    var reactors: [String: [ReactorRow]] = [:]
    var blockedUsers: [BlockedUserRecord]?
    var reports: [ReportCardItem]?
    /// 寶貝 id → 飲食記錄可挑的家庭照片。
    var familyPhotos: [UUID: FamilyPhotosSnapshot] = [:]

    private var owner: String?
    /// 每次清空就遞增。頁面打開時記下、寫回時帶著：清空之前打開的頁面不能把舊內容放回來。
    private(set) var generation = 0

    nonisolated init() {}

    /// 快取屬於哪個帳號與家庭；`nil`＝還不確定（session 還原中、家庭還沒查到），先不動快取。
    nonisolated static func owner(
        sessionRestored: Bool, userID: UUID?, familyID: UUID?, familyLookedUp: Bool
    ) -> String? {
        guard let userID else { return sessionRestored ? "signed-out" : nil }
        if let familyID { return "\(userID)/\(familyID)" }
        return familyLookedUp ? "\(userID)/no-family" : nil
    }

    func claim(owner: String) {
        guard self.owner != owner else { return }
        self.owner = owner
        removeAll()
    }

    /// 只查、不建——第一幀用。
    func existingGrowthStore(childID: UUID) -> GrowthStore? { growthStores[childID] }
    func existingFoodBookStore(childID: UUID) -> FoodBookStore? { foodBookStores[childID] }

    func growthStore(childID: UUID, apiClient: GrowthAPIClient) -> GrowthStore {
        if let store = growthStores[childID] { return store }
        let store = GrowthStore(childID: childID, apiClient: apiClient)
        growthStores[childID] = store
        return store
    }

    func foodBookStore(childID: UUID, apiClient: FoodAPIClient) -> FoodBookStore {
        if let store = foodBookStores[childID] { return store }
        let store = FoodBookStore(childID: childID, apiClient: apiClient)
        foodBookStores[childID] = store
        return store
    }

    func rememberAlbumPhotos(_ photos: [MediaContent], albumID: UUID, generation: Int?) {
        if generation == self.generation { albumPhotos[albumID] = photos }
    }

    func rememberDiaryPhotos(_ photos: [MediaContent], diaryID: UUID, generation: Int?) {
        if generation == self.generation { diaryPhotos[diaryID] = photos }
    }

    func write(ifCurrent generation: Int?, _ change: (PageCache) -> Void) {
        if generation == self.generation { change(self) }
    }

    func rememberFoodRecord(photo: FoodRecordDetailPhotoState, authorName: String?, of record: ChildFoodRecord) {
        if let mediaID = record.mediaID {
            if case .loaded(let url) = photo {
                foodPhotoURLs[mediaID] = url
            } else {
                foodPhotoURLs[mediaID] = nil
            }
        }
        if let authorID = record.authorID { foodAuthorNames[authorID] = authorName }
    }

    /// 封鎖／解除封鎖之後看得到的內容變了——不能先閃出封鎖前的照片、留言與名單。
    func forgetSharedContent() {
        generation += 1
        albumPhotos = [:]
        diaryPhotos = [:]
        comments = [:]
        reactors = [:]
        blockedUsers = nil
        reports = nil
        familyPhotos = [:]
    }

    func removeAll() {
        growthStores = [:]
        foodBookStores = [:]
        foodPhotoURLs = [:]
        foodAuthorNames = [:]
        forgetSharedContent()
    }
}

struct FamilyPhotosSnapshot {
    let photos: [FamilyPhoto]
    let urls: [String: URL]
}

extension EnvironmentValues {
    @Entry var pageCache: PageCache?
}
