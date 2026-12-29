import SwiftUI

/// 01 設定頁 root（LS-188，`design/littlesprout.pen` `t5wI4`/`Rx5mP`/`z9tytH`/`B2DckT`，依
/// LS-152 稿實作）：五區——個人／家庭／內容與安全／法律／帳號。取代 LS-17 的最小占位
/// （`ContentUnavailableView` ＋邀請家人＋登出）。
///
/// 各區入口在對應票（LS-24 家庭成員／刪除帳號、LS-23 封鎖／檢舉、LS-133 法務 in-app sheet）
/// 併入前指向占位（`ProfileEditView`／`FamilyMembersView`／`DeleteAccountFlowView`／
/// `BlockListView`／`ReportInboxView`，Notes 板約定檔名）——後續票只替換這些檔案的內容，不動
/// 這支 root（票文範圍 3）。「退出家庭」沒有另外拆一支占位檔：LS-24「多 owner 轉移」把它跟
/// 成員管理歸在同一個未來畫面，見 `FamilyMembersView` 文件註解。
///
/// 垂直置中（使用者 2026-09-05 核可 LS-152 稿的唯一意見，本票直接落地）：見
/// `SettingsRowView` 文件註解。
struct SettingsView: View {
    let authStore: AuthStore
    let familyStore: FamilyStore
    let childrenStore: ChildrenStore
    /// LS-193：刪除帳號流程（`DeleteAccountFlowView`）呼叫 `delete_my_account()`／Edge
    /// Function `delete-account` 用——同 `diaryAPIClient`／`mediaUploadService` 的既有角色分工
    /// （不隨 app 存活的無狀態 client，`LittleSproutApp` 建一次原樣往下傳）。
    let accountAPIClient: AccountAPIClient
    /// LS-126 merge-review R1 M5：登出時歸零，同 `familyStore`／`childrenStore` 的理由——
    /// `TimelineStore` 隨 app 存活，不清掉的話，下一位在同一台裝置登入的使用者會先看到
    /// 上一個家庭殘留的時間軸（簽名 URL 1 小時內仍可讀，見該 store `reset()` 文件註解）。
    let timelineStore: TimelineStore
    /// LS-165：跟 `timelineStore` 同理，登出時歸零——相簿 tab 首頁隨 app 存活，不清掉的話
    /// 下一位在同一台裝置登入的使用者會先看到上一個家庭殘留的相簿列表。
    let albumsStore: AlbumsStore
    /// LS-190 R2（merge-review R1 B2(a)）：同上，登出時歸零——不清掉會讓同機換帳號的新使用者
    /// 沿用上一位的 `EULAStore.shouldPresent`、繞過 EULA 閘門。
    let eulaStore: EULAStore
    /// merge-review R2 B2：`DeleteAccountFlowView`／`DeleteAccountFlowModel` 續傳呼叫的唯一
    /// 擁有者，見 `PendingAccountDeletionResumer` 文件註解；`SettingsView+Account.swift` 轉手
    /// 往下傳。
    let resumer: PendingAccountDeletionResumer
    /// LS-189：轉手往下傳到 `BlockListView`／`ReportInboxView`（封鎖名單／檢舉收件匣，取代
    /// LS-188 的最小佔位），這裡不直接使用。
    let safetyAPIClient: SafetyAPIClient
    /// LS-217：「推播通知」列的狀態來源——`AuthenticatedRootView` 已經在 `.task(id:)` 查過一次
    /// `authorizationStatus`（進場／回前景都會更新，見該檔），這裡只讀不重查。
    let pushNotificationStore: PushNotificationStore

    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// LS-217：「推播通知」列——邏輯拆到 `SettingsView+Push.swift`（理由同
    /// `SettingsView+Account.swift`／`SettingsView+Profile.swift` 既有先例：加完這段內容後
    /// `SettingsView.swift` 超過 SwiftLint `file_length`／`type_body_length` 上限）。不標
    /// `private`：跨檔案 extension 存取不到（同 `regularSelection` 屬性宣告處的既有理由）。
    ///
    /// `presentsPushPreprompt`：`.notDetermined` 態被點擊時走「第 1 項流程」——重新呈現
    /// `PushPrepromptView`（不受「已看過」旗標限制，見該檔文件註解）。
    @State var presentsPushPreprompt = false
    /// `.denied` 態被點擊時的確認 alert（票文範圍 3）。
    @State var showsPushDeniedAlert = false
    /// 已授權態被點擊（=想關閉）時的確認 alert——取消則不做任何事，Toggle 視覺直接讀
    /// `pushNotificationStore.authorizationStatus`，沒有另外的本地「待定」狀態，取消後自然
    /// 維持原本的「開」（Notes `Z7vNe`：「取消則 Toggle 彈回開啟」）。
    @State var showsPushDisableConfirm = false
    /// merge-review R2 B3：`signOut()` 拆去 `SettingsView+SignOut.swift`（理由同
    /// `SettingsView+Sidebar.swift`／`SettingsView+Profile.swift` 既有先例）。不標 `private`：
    /// 跨檔案 extension 存取不到（同 `regularSelection` 屬性宣告處的既有理由）。
    @State var isSigningOut = false
    @State var errorMessage: String?
    /// Regular（iPad）左側五區導覽選取——同 `AuthenticatedRootView` 的既有理由（selection
    /// 存在容器層而非各自子視圖），這裡範圍縮小到「這個畫面內的五區」，跟 app 層的
    /// `AppSection` selection 是兩層不同的導覽狀態，互不相干。
    /// 不標 `private`：`SettingsView+Sidebar.swift`（跨檔案 extension）需要讀寫它，見該檔
    /// 文件註解。
    @State var regularSelection: SettingsSection = .profile
    /// LS-210：法律區兩列改開 in-app sheet，同 `WelcomeView.presentedLegalDocument`（LS-191）寫法。
    @State private var presentedLegalDocument: LegalDocumentKind?
    /// LS-404：上傳佇列入口列（`UploadQueueEntryCard.swift`）的顯示態與 sheet／儲存空間導覽旗標；
    /// 不標 `private`：`SettingsView+UploadQueue.swift`／`SettingsView+Sidebar.swift` 要讀。
    @State var uploadQueueEntry = UploadQueueEntryModel()

    var body: some View {
        Group {
            if horizontalSizeClass == .regular {
                regularBody
            } else {
                compactBody
            }
        }
        // LS-188：「檢舉紀錄」列只有 Owner 看得到，判斷依據是 `childrenStore.isOwner`——那份
        // 角色目前只在 `ChildrenManagementView` 進場時才會查（`ChildrenStore.refresh
        // (familyID:)`），直接從別的分頁導覽到設定頁的使用者可能還沒查過。`myRole == nil`
        // 才補查一次：`ChildrenStore` 隨 app 存活，已經查過（不論從哪個畫面查到）就不重打
        // 一次網路。
        .task(id: familyStore.myFamily?.id) {
            guard let familyID = familyStore.myFamily?.id else { return }
            guard childrenStore.myRole == nil else { return }
            await childrenStore.refresh(familyID: familyID)
        }
        // merge-review R1 m1：「儲存空間」列的「2.1／5 GB」摘要（`storageRowValue`）需要
        // `familyStore.quota` 有值——跟上面的角色補查同一個理由：09 頁自己也有 `.task` 會查
        // 一次，但使用者可能還沒點進 09 頁就想在 root 看到這個數字。`quota == nil` 才查一次，
        // 不重打——已經查過（不論是這裡還是 09 頁查到的）就沿用，兩處共用同一份
        // `FamilyStore.quota`。
        .task(id: familyStore.myFamily?.id) {
            guard familyStore.myFamily?.id != nil else { return }
            guard familyStore.quota == nil else { return }
            await familyStore.refreshQuota()
        }
        // LS-192：「個人」列改讀真正的 `profiles.display_name`（見 `displayName` 文件註解）；
        // 同 `isOwner`／`quota` 補查的既有理由——直接從別的分頁導覽到設定頁的使用者可能還沒查過。
        .task(id: familyStore.ownerUserID) {
            guard familyStore.ownerUserID != nil else { return }
            guard familyStore.myProfile == nil else { return }
            await familyStore.refreshProfile()
        }
        // LS-192：「家庭成員」列的「N 位」摘要——同上，補查一次，不重打已經查過的。
        .task(id: familyStore.myFamily?.id) {
            guard familyStore.myFamily?.id != nil else { return }
            guard familyStore.members.isEmpty else { return }
            await familyStore.refreshMembers()
        }
        .alert(
            "登出失敗",
            isPresented: Binding(get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }),
            presenting: errorMessage
        ) { _ in
            Button("好", role: .cancel) {}
        } message: { message in
            Text(message)
        }
        .sheet(item: $presentedLegalDocument) { kind in
            LegalDocumentSheet(kind: kind)
        }
        .modifier(UploadQueueEntryLifecycle(
            model: uploadQueueEntry, albumsStore: albumsStore, familyStore: familyStore
        ))
    }

    // MARK: - Compact（iPhone，`t5wI4`/`Rx5mP`/`z9tytH`）

    /// LS-344：`header`（`SettingsView+Header.swift`）自畫標題曾與系統 large title 重複，理由
    /// 同 `AlbumsView` 文件註解；只在 compact 隱藏系統 nav bar——`regularBody` 是本檔既有的
    /// iPad 已知限制（merge-review R1 B1／R2），iPad 是否同病記入 handoff「未完成」。
    private var compactBody: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                VStack(spacing: AppSpacing.block) {
                    uploadQueueEntryCard
                    profileSection
                    if familyStore.myFamily != nil {
                        familySection
                    }
                    contentSafetySection
                    legalSection
                    accountSection
                }
                .padding(.top, AppSpacing.section)
            }
            .padding(.horizontal, AppSpacing.screenPad)
            .padding(.top, 8)
            .padding(.bottom, AppSpacing.block)
        }
        .background(Color.lsBackground)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: - Regular（iPad，`B2DckT`）
    //
    // 稿面 `B2DckT` 畫的是「設定」自己的 sidebar＋detail 兩欄，但 app 層在 regular 寬度已經有
    // 一層 `SectionSplitView`（`RootView.swift`：時間軸／相簿／寶貝／設定四個 tab 的 sidebar，
    // 整個 `SettingsView` 是那層 detail 欄裡、包在它 `NavigationStack` 內的內容，不是整個
    // 畫面）。兩層 sidebar 疊起來的實際可用寬度比稿面單獨畫的 834pt 版心窄，是本票已知的稿面
    // ↔既有導覽架構落差，記入 handoff「未完成」——不動 `RootView` 的既有四分頁架構（那是本票
    // 範圍之外的改動）。
    //
    // merge-review R1 B1（blocker）：這裡原本用內層 `NavigationSplitView` 疊在外層
    // `NavigationStack` 裡還原稿面兩欄樣貌，實測整個 `SettingsView` 子樹（含 base 上原本
    // 可用的「邀請家人」）在 iPad 上全部按不動——`NavigationSplitView` 的 detail 欄有自己一套
    // 導覽狀態管理，疊在別人的 `NavigationStack` 裡會讓兩層互相搶奪 push 的目的地，`NavigationLink`
    // 找到的「最近的導覽容器」變得不可預期。orchestrator 裁定採 reviewer 修法 2：拿掉內層
    // `NavigationSplitView`，改用普通 `HStack` 自己畫兩欄（sidebar 是一排 `Button`，不是
    // `List(selection:)`），視覺上維持稿面兩欄樣貌，但不再引入第二層「導覽容器」語意。
    //
    // merge-review R2 informational 1（訂正 R2 的錯誤記載）：R2 這裡原本寫「detail 欄自帶
    // 一個獨立 `NavigationStack`，sidebar 永遠可見、push 只發生在右側欄」——實測（截圖＋
    // XCUITest tree）並非如此：`NavigationLink` 仍然摔到最外層的 `NavigationStack`（app 層
    // 是 `SectionSplitView`、測試 harness 是 `settingsRegularHost` 自己包的那層），push 後
    // sidebar 跟著消失、整個畫面被目的地畫面蓋掉——跟 compact 版面「push 蓋掉全螢幕」是同一
    // 種行為，不是文件曾經宣稱的「只有右欄變化」。R2 加的 `NavigationStack`／`.id
    // (regularSelection)` 因此形同虛設（從未真的攔到任何 push、也就沒有「切區時重置內層
    // push 堆疊」這件事要做），已經拿掉；`.navigationTitle` 直接掛在 detail 內容本身，
    // 使用哪一層 `NavigationStack` 顯示都一樣正確地隨 `regularSelection` 更新。
    //
    // 這代表 iPad（regular）上目前的實際行為＝跟 compact 相同的「push 蓋全螢幕」，不是稿面
    // `B2DckT` 暗示的「sidebar 常駐、只有右側變化」——這是已知限制，記入 handoff；真的要做到
    // 後者需要 sidebar／detail 兩欄各自的導覽狀態互不干擾（例如兩欄各自綁定不同的
    // `NavigationPath`），是比這張票的範圍更大的導覽層改動，留給下一張真的需要它的票。
    private var regularBody: some View {
        HStack(spacing: 0) {
            sidebar
                .frame(width: 280)
            Divider()
            ScrollView {
                sectionContent(for: regularSelection)
                    .padding(AppSpacing.screenPad)
            }
            .background(Color.lsBackground)
            .navigationTitle(regularSelection.title)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    @ViewBuilder
    private func sectionContent(for section: SettingsSection) -> some View {
        switch section {
        case .profile:
            profileSection
        case .family:
            if familyStore.myFamily != nil {
                familySection
            }
        case .contentSafety:
            contentSafetySection
        case .legal:
            legalSection
        case .account:
            accountSection
        }
    }

    // MARK: - 個人

    private var profileSection: some View {
        SettingsSectionBlock(title: "個人") {
            NavigationLink {
                if let familyID = familyStore.myFamily?.id {
                    ProfileEditView(familyStore: familyStore, familyID: familyID)
                }
            } label: {
                profileSummaryRowWithAvatarRefresh(displayName: displayName)
            }
            // LS-188：垂直置中 UITest 用（多行副標樣本）——整列合併成一顆 button，label 會
            // 隨姓名變，同 `QAAccessibilityID.timelineDiaryCard` 的既有理由。
            .accessibilityIdentifier(QAAccessibilityID.settingsProfileRow)
        }
    }

    /// LS-192：改讀真正的 `profiles.display_name`（`FamilyStore.myProfile`，`.task(id:
    /// familyStore.ownerUserID)` 進場補查一次，見上方）——`myProfile` 還沒查回來之前，沿用
    /// LS-188 原本的 email 本地部分當佔位，避免這一列在查詢完成前顯示空白。
    private var displayName: String {
        familyStore.myProfile?.displayName ?? EmailDisplayName.derive(fromEmail: authStore.session?.email) ?? "我"
    }

    // MARK: - 家庭

    private var familySection: some View {
        SettingsSectionBlock(title: "家庭") {
            NavigationLink {
                FamilyMembersView(
                    familyStore: familyStore, childrenStore: childrenStore,
                    timelineStore: timelineStore, albumsStore: albumsStore
                )
            } label: {
                // LS-192：`familyStore.members` 由本畫面的 `.task(id:)` 補查（見上方），還沒
                // 查回來時 `value` 是 nil，`SettingsRowView` 不顯示副標——同「儲存空間」列
                // 「查詢中不顯示摘要」的既有慣例。
                SettingsRowView(
                    icon: "person.2.fill", label: "家庭成員",
                    value: familyStore.members.isEmpty ? nil : "\(familyStore.members.count) 位"
                )
            }
            SettingsRowDivider()
            // LS-107：07 邀請家人本身有 LS-46 核可的設計稿，這顆列只是導航入口，沿用既有
            // 畫面，不需要另外走設計 gate。
            NavigationLink {
                InviteFamilyView(familyStore: familyStore)
            } label: {
                SettingsRowView(
                    icon: "person.badge.plus", label: "邀請家人", value: familyStore.pendingJoinRequestsSummary,
                    badgeCount: familyStore.pendingJoinRequests.count
                )
            }
            // LS-188：垂直置中 UITest 用（單行列樣本）。
            .accessibilityIdentifier(QAAccessibilityID.settingsInviteRow)
            SettingsRowDivider()
            NavigationLink {
                FamilyMembersView(
                    familyStore: familyStore, childrenStore: childrenStore,
                    timelineStore: timelineStore, albumsStore: albumsStore
                )
            } label: {
                SettingsRowView(icon: "door.left.hand.open", label: "退出家庭")
            }
        }
    }

    // MARK: - 內容與安全

    /// 列組成（含「檢舉紀錄」是否顯示）交給 `SettingsContentSafetyComposition.rows(isOwner:)`
    /// 判斷——那支是純函式，XCTest 直接覆蓋，這裡只負責依清單把對應的列畫出來。
    private var contentSafetySection: some View {
        SettingsSectionBlock(title: "內容與安全") {
            let rows = SettingsContentSafetyComposition.rows(isOwner: childrenStore.isOwner)
            ForEach(Array(rows.enumerated()), id: \.offset) { index, row in
                if index > 0 {
                    SettingsRowDivider()
                }
                contentSafetyRow(row)
            }
        }
    }

    @ViewBuilder
    private func contentSafetyRow(_ row: SettingsContentSafetyRow) -> some View {
        switch row {
        case .blockList:
            NavigationLink {
                BlockListView(familyStore: familyStore, safetyAPIClient: safetyAPIClient, timelineStore: timelineStore)
            } label: {
                SettingsRowView(icon: "person.fill.xmark", label: "封鎖名單")
            }
        case .reportInbox:
            NavigationLink {
                ReportInboxView(familyStore: familyStore, safetyAPIClient: safetyAPIClient)
            } label: {
                SettingsRowView(icon: "flag.fill", label: "檢舉紀錄")
            }
        case .storage:
            NavigationLink {
                StorageUsageView(familyStore: familyStore)
            } label: {
                SettingsRowView(
                    icon: "internaldrive", label: "儲存空間",
                    value: familyStore.quota.map(StorageUsageView.compactUsageSummary)
                )
            }
            // merge-review R1 m1：label 會隨 `quota` 是否載入完成而變，同 `settingsInviteRow`
            // 的既有理由改用 identifier。
            .accessibilityIdentifier(QAAccessibilityID.settingsStorageRow)
        case .push:
            pushRow
        }
    }

    // MARK: - 推播通知（`pushRow`／`handlePushRowTapped`／`openSystemNotificationSettings`
    // 拆到 `SettingsView+Push.swift`——見該檔文件註解）

    // MARK: - 法律

    private var legalSection: some View {
        SettingsSectionBlock(title: "法律") {
            Button {
                presentedLegalDocument = .termsOfService
            } label: {
                SettingsRowView(icon: "doc.text", label: "使用條款")
            }
            SettingsRowDivider()
            Button {
                presentedLegalDocument = .privacyPolicy
            } label: {
                SettingsRowView(icon: "shield", label: "隱私權政策")
            }
        }
    }

    // MARK: - 帳號（`accountSection`，拆到 `SettingsView+Account.swift`——見該檔文件註解）
}

#if DEBUG
#Preview("Compact") {
    NavigationStack {
        SettingsView(
            authStore: .preview(),
            familyStore: .preview(withFamily: Family(
                id: UUID(), name: "陳家", createdBy: UUID(), createdAt: Date(), requireApproval: true
            )),
            childrenStore: .preview(), accountAPIClient: PreviewAccountAPIClient(),
            timelineStore: .preview(),
            albumsStore: .preview(), eulaStore: .preview(shouldPresent: false), resumer: .preview(),
            safetyAPIClient: PreviewSafetyAPIClient(), pushNotificationStore: .preview()
        )
    }
}

#Preview("Regular") {
    NavigationStack {
        SettingsView(
            authStore: .preview(),
            familyStore: .preview(withFamily: Family(
                id: UUID(), name: "陳家", createdBy: UUID(), createdAt: Date(), requireApproval: true
            )),
            childrenStore: .preview(), accountAPIClient: PreviewAccountAPIClient(),
            timelineStore: .preview(),
            albumsStore: .preview(), eulaStore: .preview(shouldPresent: false), resumer: .preview(),
            safetyAPIClient: PreviewSafetyAPIClient(), pushNotificationStore: .preview()
        )
    }
    .environment(\.horizontalSizeClass, .regular)
}
#endif
