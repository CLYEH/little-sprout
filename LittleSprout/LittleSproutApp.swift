import SwiftUI

@main
struct LittleSproutApp: App {
    @State private var authStore: AuthStore
    // LS-107：`familyStore` 跟 `authStore` 一樣在 App 層建一次、隨 app 存活——root routing
    // 依賴它的 `myFamily` 判斷要不要進三岔路，若每次重繪都重建會遺失狀態、也違反 LS-18
    // comment `1fce1645`「不可重建 store 而不重建 service」。
    @State private var familyStore: FamilyStore
    // LS-113：跟 `familyStore` 同理，隨 app 存活——09／10 畫面依它的 `children`／`myRole`
    // 判斷要不要重查，若每次重繪都重建會遺失狀態。
    @State private var childrenStore: ChildrenStore
    // LS-126：跟 `childrenStore` 同理，隨 app 存活——時間軸的 keyset 分頁狀態（`entries`／
    // `hasMorePages`／游標）若每次重繪都重建會遺失，切分頁再切回來會整頁重新從第一頁載入。
    @State private var timelineStore: TimelineStore
    // LS-165：跟 `timelineStore` 同理，隨 app 存活——相簿 tab 首頁的 keyset 分頁狀態若每次
    // 重繪都重建會遺失，切分頁再切回來會整頁重新從第一頁載入。
    @State private var albumsStore: AlbumsStore
    // LS-190：跟 `familyStore` 同理，隨 app 存活——`RootView.AuthenticatedGate` 依它的
    // `shouldPresent` 判斷要不要擋在 EULA 同意頁，若每次重繪都重建會遺失剛檢查完的結果、
    // 每次都重新問一次伺服器。
    @State private var eulaStore: EULAStore
    /// LS-125：日記編輯器（`DiaryEditorView`）用的 client——不是 `@State`：兩者都是不可變的
    /// 純 service 物件（同 `familyStore` 內部包的 `SupabaseFamilyAPIClient`），本身不 Observable
    /// 也不需要跨重繪保留可變狀態，草稿狀態的持久性由 `DiaryComposerStore`（畫面等級，見該檔）
    /// 負責，不需要在這裡另外包一層 store。
    let diaryAPIClient: DiaryAPIClient
    /// LS-312：寶貝詳情・成長區塊（`ChildGrowthDetailView`）用的 client——同 `diaryAPIClient`
    /// 的既有理由（不可變的純 service 物件，本身不 Observable）。
    let growthAPIClient: GrowthAPIClient
    /// LS-379：飲食圖鑑 client——同 `growthAPIClient` 的既有理由（不可變的純 service 物件）；以
    /// `.environment(\.foodAPIClient, …)` 注入而非逐層 init 參數，理由見 `FoodAPIClient.swift`。
    let foodAPIClient: FoodAPIClient
    /// LS-381：記錄詳情的照片簽名／記錄者名稱——同 `foodAPIClient` 以 environment 注入，理由見
    /// `FoodRecordDetailAPIClient.swift`（刻意不併進 `FoodAPIClient`）。
    let foodRecordDetailAPIClient: FoodRecordDetailAPIClient
    /// LS-729：設定頁「登入方式」——同 `foodAPIClient` 以 environment 注入，免得每一層都多一個參數。
    let signInMethodsService: SignInMethodsService
    let mediaUploadService: MediaUploadService
    /// LS-725：看過的頁面內容，見 `PageCache`。
    private let pageCache = PageCache()
    /// LS-193：`SettingsView`→`DeleteAccountFlowView` 用，同 `diaryAPIClient`／
    /// `mediaUploadService` 的既有角色分工（不隨 app 存活的無狀態 client）。
    let accountAPIClient: AccountAPIClient
    /// merge-review R2 B2：`PendingAccountDeletionResumer` 是「續傳呼叫」的唯一擁有者，
    /// 需要跨 `AuthenticatedGate`（登入完成／回前景觸發）與多個 `DeleteAccountFlowView`
    /// 實例（畫面呈現）共用同一份、持續追蹤 `state` 變化——同 `familyStore`／`eulaStore`
    /// 等既有 app 層 store 的角色，`@State` 讓它隨 app 存活、不會每次重繪都重建。
    @State private var resumer: PendingAccountDeletionResumer
    /// LS-189：內容操作表（檢舉／封鎖／Owner 移除）用的 client——不是 `@State`，同
    /// `diaryAPIClient` 的既有理由（不可變的純 service 物件，本身不 Observable）。
    let safetyAPIClient: SafetyAPIClient
    /// LS-218：留言 sheet（清單／送出／刪除）用的 client——同 `safetyAPIClient` 的既有理由。
    let commentAPIClient: CommentAPIClient
    /// LS-217：推播權限與裝置 token 註冊——跟 `familyStore` 同理隨 app 存活，見
    /// `PushNotificationStore` 文件註解。
    @State private var pushNotificationStore: PushNotificationStore
    /// LS-217：`UIApplicationDelegateAdaptor` 橋接（見 `AppDelegate` 文件註解）——收
    /// `didRegisterForRemoteNotificationsWithDeviceToken` 這類 UIKit-only 回呼，SwiftUI `App`
    /// 沒有原生管道能收到。
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate: AppDelegate
    /// LS-108：`sproutday://invite/<code>` deep link（LS-39 已註冊 scheme）冷／熱啟動皆走
    /// `.onOpenURL`——寫進這裡，`ForkView` 是唯一消費者（見該檔文件）。這一層只負責接住 URL、
    /// 解析出碼，不判斷「現在該不該導頁」，那是 `ForkView` 才知道的事（是否已登入、是否已有
    /// 家庭）。
    @State private var pendingInviteCode: String?

    init() {
        // LS-212：App 啟動時清掉上一個行程留下的日記編輯器影片暫存檔孤兒——
        // `DiaryComposerStore` 不跨重啟持久化，這個目錄裡的任何殘留在這個時間點都必定是
        // 孤兒（見 `MediaDraftTempStorage` 文件註解）。呼叫時機早於任何畫面／新草稿寫入。
        MediaDraftTempStorage.purgeStaleFiles()
        let client = SupabaseClientFactory.makeClient()
        _authStore = State(initialValue: AuthStore(authService: SupabaseAuthService(client: client)))
        _familyStore = State(initialValue: FamilyStore(
            apiClient: SupabaseFamilyAPIClient(client: client),
            // LS-192：個人頭像重用 LS-169 的服務（見 `ChildAvatarUploadService
            // .uploadProfileAvatar` 文件註解）——輕量、無狀態，跟下面 `childrenStore` 各自持有
            // 一份互不影響（同 `SupabaseFamilyAPIClient`／`SupabaseChildAPIClient` 各自對同一個
            // `client` 建一份 wrapper 的既有慣例）。
            avatarUploadService: SupabaseChildAvatarUploadService(client: client)
        ))
        _childrenStore = State(initialValue: ChildrenStore(
            apiClient: SupabaseChildAPIClient(client: client),
            avatarUploadService: SupabaseChildAvatarUploadService(client: client)
        ))
        let timelineStore = TimelineStore(apiClient: SupabaseTimelineAPIClient(client: client))
        _timelineStore = State(initialValue: timelineStore)
        let albumsStore = AlbumsStore(apiClient: SupabaseAlbumsAPIClient(client: client))
        // LS-328：批次匯入完成後通知時間軸自動刷新，見 `AlbumsStore.timelineStore` 文件註解。
        albumsStore.timelineStore = timelineStore
        // LS-397：共用上傳佇列落盤（未完成項在 app 被回收後仍可續傳），見 `UploadQueuePersistence`。
        albumsStore.uploadQueuePersistenceFactory = UploadQueuePersistence.standard(familyID:)
        _albumsStore = State(initialValue: albumsStore)
        _eulaStore = State(initialValue: EULAStore(apiClient: SupabaseEULAAPIClient(client: client)))
        diaryAPIClient = SupabaseDiaryAPIClient(client: client)
        growthAPIClient = SupabaseGrowthAPIClient(client: client)
        foodAPIClient = SupabaseFoodAPIClient(client: client)
        foodRecordDetailAPIClient = SupabaseFoodRecordDetailAPIClient(client: client)
        signInMethodsService = SupabaseSignInMethodsService(client: client)
        mediaUploadService = SupabaseMediaUploadService(client: client)
        accountAPIClient = SupabaseAccountAPIClient(client: client)
        _resumer = State(initialValue: PendingAccountDeletionResumer(accountAPIClient: accountAPIClient))
        safetyAPIClient = SupabaseSafetyAPIClient(client: client)
        commentAPIClient = SupabaseCommentAPIClient(client: client)
        let pushNotificationStore = PushNotificationStore(
            authorizationService: SystemPushAuthorizationService(),
            deviceTokenAPIClient: SupabasePushDeviceTokenAPIClient(client: client)
        )
        _pushNotificationStore = State(initialValue: pushNotificationStore)
        // `UIApplicationDelegateAdaptor` 的 `appDelegate` 在這裡已經可以安全讀寫（見
        // `AppDelegate` 文件註解）——把兩個 store 原樣指派過去，AppDelegate 收到 UIKit
        // 回呼時才讀得到「當下」的登入者與 push store。
        appDelegate.authStore = authStore
        appDelegate.pushNotificationStore = pushNotificationStore
    }

    var body: some Scene {
        WindowGroup {
            // LS-95：≥44pt 點擊目標機械 gate 的掛載點——`TapTargetGateHarness.activeScreen`
            // 只有在 `TapTargetGateTests`／`TapTargetGateSelfTests` 設了
            // `LS_TAP_TARGET_GATE_SCREEN` 這個 launch environment 變數時才非 nil，一般使用者
            // 啟動 app 一定走下面的 `RootView` 路徑，行為與這行加入前完全一致（見該檔文件註解）。
            #if DEBUG
            if let screen = TapTargetGateHarness.activeScreen {
                TapTargetGateHarness.hostView(for: screen)
            } else {
                rootView
            }
            #else
            rootView
            #endif
        }
    }

    @ViewBuilder
    private var rootView: some View {
        RootView(
            authStore: authStore,
            familyStore: familyStore,
            childrenStore: childrenStore,
            timelineStore: timelineStore,
            albumsStore: albumsStore,
            eulaStore: eulaStore,
            diaryAPIClient: diaryAPIClient,
            growthAPIClient: growthAPIClient,
            mediaUploadService: mediaUploadService,
            accountAPIClient: accountAPIClient,
            resumer: resumer,
            safetyAPIClient: safetyAPIClient,
            commentAPIClient: commentAPIClient,
            pushNotificationStore: pushNotificationStore,
            pendingInviteCode: $pendingInviteCode
        )
        .onOpenURL { url in
            if let code = InviteCodeParser.code(fromDeepLink: url) {
                pendingInviteCode = code
            }
        }
        .environment(\.foodAPIClient, foodAPIClient)
        .environment(\.foodRecordDetailAPIClient, foodRecordDetailAPIClient)
        .environment(\.signInMethodsService, signInMethodsService)
        .environment(\.pageCache, pageCache)
        // LS-725：照片與頁面快取只屬於目前的帳號與家庭。登出、刪帳號、換帳號、離開或被移出家庭（含 App 沒開
        // 時發生的，啟動後查到才知道）都反映在這個值上，掛在這裡就不必逐一在每個入口清。
        .onChange(of: cacheOwner, initial: true) { _, owner in
            guard let owner else { return }
            pageCache.claim(owner: owner)
            Task { await MediaImageLoader.shared.claim(owner: owner) }
        }
    }

    private var cacheOwner: String? {
        PageCache.owner(
            sessionRestored: authStore.restoreState == .settled, userID: authStore.session?.userID,
            familyID: familyStore.myFamily?.id, familyLookedUp: familyStore.lookupState == .success
        )
    }
}
