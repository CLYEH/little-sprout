import XCTest

/// LS-95：≥44pt 點擊目標機械 gate 的正式檢查——這是 `tap-target-check.sh` 真正倚賴的兩個
/// test method（`-only-testing:LittleSproutUITests` 會連 `TapTargetGateSelfTests` 一起跑，
/// 但只有這個檔案量測的是真正的產品畫面）。
///
/// 新增受測畫面：`TapTargetGateScreenName` 加一個 case、`TapTargetGateHarness.hostView(for:)`
/// 補對應分支，這裡再加一個 `test<畫面名>` 方法。
@MainActor
final class TapTargetGateTests: XCTestCase {
    func testOTPVerificationView() {
        assertAllTappablesMeetMinimum(.otpVerification)
        assertEntryTappables(.otpVerification, sizes: ["XS", "S", "M"])
    }

    func testSettingsView() {
        assertAllTappablesMeetMinimum(.settings)
    }

    /// merge-review R1 B1：iPad（regular 寬度）自繪 sidebar 是這次新增的可點元件（`Button`
    /// 包住的 `sidebarRow`），跟 compact 版面的列走的是不同版面路徑，需要單獨量測。
    func testSettingsViewRegular() {
        assertAllTappablesMeetMinimum(.settingsRegular)
    }

    /// merge-review R1 M5：改註冊進 harness，取代原本 `tap-target-exemptions.txt` 的具名排除。
    func testDiaryEditorView() {
        assertAllTappablesMeetMinimum(.diaryEditor)
    }

    /// LS-169：頭像欄從視覺佔位改成真的可點的 `PhotosPicker` 觸發鈕——改註冊進 harness，
    /// 取代原本 `tap-target-exemptions.txt` 的具名排除（同 `testDiaryEditorView` 的理由）。
    func testCreateChildView() {
        assertAllTappablesMeetMinimum(.createChild)
    }

    /// LS-126 delta 復審 m2：`TimelineView` 整體仍在 `tap-target-exemptions.txt`（其餘元件
    /// 需要 seed 資料），這裡只蓋 Header 兩顆鈕（`.preview()` 空狀態即可渲染）——LS-315 起
    /// 加上「匯入」鈕，與原本的「新增回憶」建立鈕一起量測。
    func testTimelineViewDefaultState() {
        assertAllTappablesMeetMinimum(.timelineDefaultState)
    }

    /// LS-343：390pt／375pt 窄寬度變體——沿用既有的最短邊 ≥44pt 通用檢查當基礎覆蓋；「寬 ≥ 高、
    /// 不被壓成直排」的專屬斷言在 `TimelineHeaderNarrowWidthUITests`（該檔文件註解說明為什麼
    /// 這支通用檢查測不出直排壓縮）。
    func testTimelineViewHeaderNarrow390() {
        assertAllTappablesMeetMinimum(.timelineHeaderNarrow390)
    }

    func testTimelineViewHeaderNarrow375() {
        assertAllTappablesMeetMinimum(.timelineHeaderNarrow375)
    }

    /// LS-136：`SectionTabBar`（`cmp/Tab Bar` 全字級純 icon）四顆 cell 的預設態點擊區。
    func testSectionTabView() {
        assertAllTappablesMeetMinimum(.sectionTabView)
    }

    /// LS-167：上傳佇列 sheet——重試（單列／整批）、查看儲存空間、在背景繼續關閉視窗，四類
    /// 按鈕都要 ≥44pt（`UploadQueueRowView` 的兩顆行內小字按鈕是本票刻意加高的對象，見該檔
    /// 文件註解）。
    func testUploadQueueSheetView() {
        assertAllTappablesMeetMinimum(.uploadQueueSheet)
    }

    /// merge-review R3 M1：常態樣本（無失敗、無續傳橫幅）——footer 鈕仍要 ≥44pt。
    func testUploadQueueSheetViewNormal() {
        assertAllTappablesMeetMinimum(.uploadQueueSheetNormal)
    }

    /// LS-165：`AlbumsView` 從 `ContentUnavailableView` 佔位換成正式內容——這裡只蓋 Header
    /// 「新增相簿」建立鈕（`.preview()` 空狀態即可渲染，同 `testTimelineViewDefaultState`
    /// 的既有理由）。
    func testAlbumsViewDefaultState() {
        assertAllTappablesMeetMinimum(.albumsDefaultState)
    }

    /// LS-165：`AlbumSummaryCardView` 的排除理由宣稱「導覽由外層 AlbumsView 的
    /// NavigationLink 負責，該處已走 tap-target-check 涵蓋的互動路徑」——這支測試讓那句話
    /// 成立：量測有相簿列表時每張卡片（`NavigationLink`）的點擊區。
    func testAlbumsViewPopulatedState() {
        assertAllTappablesMeetMinimum(.albumsPopulatedState)
    }

    /// LS-165：「新增相簿」sheet，初始態（姓名欄／寶貝標記欄／建立鈕）不需要任何 seed 資料。
    func testCreateAlbumView() {
        assertAllTappablesMeetMinimum(.createAlbum)
    }

    /// LS-166：相簿詳情 owner 視角——量測 Nav Row（自畫返回鍵／更多選單）與 Action Bar
    /// （加入照片）三顆可點元件。
    func testAlbumDetailViewOwner() {
        assertAllTappablesMeetMinimum(.albumDetailOwner)
    }

    /// LS-166：相簿詳情 member 視角——「更多」選單不渲染，這裡只剩返回鍵／加入照片兩顆。
    func testAlbumDetailViewMember() {
        assertAllTappablesMeetMinimum(.albumDetailMember)
    }

    /// LS-303：匯入整理頁——群卡（寶貝 chip／相簿列／略過鈕）＋釘底主鈕，固定 fixture 不需要
    /// 真的 `PHAsset`。
    func testImportOrganizeDefault() {
        assertAllTappablesMeetMinimum(.importOrganizeDefault)
    }

    /// LS-303：limited-library 疊加態——多一顆「管理可存取照片」鈕。
    func testImportOrganizeLimited() {
        assertAllTappablesMeetMinimum(.importOrganizeLimited)
    }

    /// LS-303：06b 拒絕權限空狀態——取消鈕／「開啟「照片」權限」主鈕。
    func testImportPermissionDenied() {
        assertAllTappablesMeetMinimum(.importPermissionDenied)
    }

    /// LS-304：04 匯入進度頁——「取消匯入」／「在背景繼續，關閉視窗」／逐列重試／整批重試。
    func testImportProgressDefault() {
        assertAllTappablesMeetMinimum(.importProgressDefault)
    }

    /// LS-304：04b 取消整批確認——「繼續匯入」／「取消匯入」雙鈕。
    func testImportProgressCancelConfirm() {
        assertAllTappablesMeetMinimum(.importProgressCancelConfirm)
    }

    /// LS-304：05 完成摘要（含失敗列）——「回到時間軸」／「重試失敗項」／逐列重試。
    func testImportSummaryWithFailures() {
        assertAllTappablesMeetMinimum(.importSummaryWithFailures)
    }

    /// LS-373：05 完成摘要疊寶貝沒有指定成功——內容區「補上寶貝（N）」（cmp/Button Text）。
    func testImportSummaryWithMarkingFailure() {
        assertAllTappablesMeetMinimum(.importSummaryWithMarkingFailure)
    }

    /// LS-166：「編輯相簿名稱」sheet，初始態（名稱欄／寶貝標記欄／儲存鈕）不需要任何 seed 資料。
    func testEditAlbumView() {
        assertAllTappablesMeetMinimum(.editAlbum)
    }

    /// LS-164：帳號密碼登入畫面，初始態（Email／密碼欄＋顯示密碼切換鈕＋登入鈕）不需要任何
    /// seed 資料。`.welcome` 不在這裡——WelcomeView 仍留在 tap-target-exemptions.txt（Apple
    /// 官方按鈕量測意義有限，理由未變），見該畫面 case 文件註解。
    func testPasswordSignInView() {
        assertAllTappablesMeetMinimum(.passwordSignIn)
    }

    /// LS-192：02 顯示名稱與頭像編輯——改註冊進 harness，取代原本 `tap-target-exemptions.txt`
    /// 的具名排除（同 `testCreateChildView` 的既有理由）。
    func testProfileEditView() {
        assertAllTappablesMeetMinimum(.profileEdit)
    }

    /// LS-192：03 家庭成員——同上，換掉原本的具名排除。`TapTargetGateHarness.familyMembersHost`
    /// 用 `seedOwnerUserIDForPreview`／`seedMembersForPreview` 同步佈置「呼叫者是 owner、
    /// 家庭還有另一位成員」，讓每一列的「…」選單（轉移 Owner 身份／移除成員）跟「退出家庭」
    /// 鈕一起被這裡量到，不需要留給 QA 模擬器另外覆蓋這個維度（實際的兩帳號流程驗證——真的
    /// 點下去轉移／移除／退出——仍由 QA 兩帳號實測負責，見票文驗收）。
    func testFamilyMembersView() {
        assertAllTappablesMeetMinimum(.familyMembers)
    }

    /// LS-193：刪除帳號流程——04a／04b／04d 三分流各自的可點元件（≥48pt，本票 sheet／push 內
    /// 元件統一給的緩衝值，見 `DeleteAccountDangerButton` 等共用元件文件註解）；04e／04g／04h
    /// 三態直接掛對應子畫面測；04f 無互動元件不需要量測。
    func testDeleteAccountFlowViewGeneralMember() {
        assertAllTappablesMeetMinimum(.deleteAccountGeneralMember)
    }

    func testDeleteAccountFlowViewMustTransfer() {
        assertAllTappablesMeetMinimum(.deleteAccountMustTransfer)
    }

    func testDeleteAccountFlowViewSoleMember() {
        assertAllTappablesMeetMinimum(.deleteAccountSoleMember)
    }

    func testDeleteAccountFlowViewFinalConfirm() {
        assertAllTappablesMeetMinimum(.deleteAccountFinalConfirm)
    }

    func testDeleteAccountFlowViewCompleted() {
        assertAllTappablesMeetMinimum(.deleteAccountCompleted)
    }

    func testDeleteAccountFlowViewFailed() {
        assertAllTappablesMeetMinimum(.deleteAccountFailed)
    }

    /// LS-191：法務文件檢視 sheet——Footer 關閉鈕（釘底）是唯一可點元件，固定顯示
    /// 《使用條款》即有代表性。
    func testLegalDocumentSheet() {
        assertAllTappablesMeetMinimum(.legalDocumentSheet)
    }

    /// R4：320pt 窄容器 proxy——即使內距降到下限 24，關閉鈕熱區仍須 ≥44pt（見
    /// `LegalDocumentSheetUITests` 的欄寬回歸測試，這裡只補 tap-target 覆蓋）。
    func testLegalDocumentNarrowContainer() {
        assertAllTappablesMeetMinimum(.legalDocumentNarrowContainer)
    }

    /// LS-190：EULA 同意頁——「我已閱讀並同意」／「不同意，登出」／零容忍卡內的法務連結
    /// （連結是 `XCUIElementTypeLink`，不算進 `.buttons`，不受本 gate 涵蓋，見
    /// `TapTargetMeasurement.violations` 文件註解）三顆按鈕都要 ≥44pt。
    func testEULAConsentView() {
        assertAllTappablesMeetMinimum(.eulaConsent)
        assertEntryTappables(.eulaConsent, sizes: ["XS"])
    }

    /// LS-190：刪除日記確認 sheet——「刪除這篇日記」（危險色外框）與「取消」兩顆按鈕。
    func testDeleteDiaryConfirmation() {
        assertAllTappablesMeetMinimum(.deleteDiaryConfirmation)
    }

    /// LS-190：刪除留言確認 sheet——同上，文案不同。
    func testDeleteCommentConfirmation() {
        assertAllTappablesMeetMinimum(.deleteCommentConfirmation)
    }

    /// LS-189：內容操作表（05）——三個動作列＋取消鈕（皆 `minHeight: 48`，見
    /// `ContentActionsSheet` 文件註解的 iOS 26.2+ sheet 縮放緩衝）。
    func testContentActionsSheet() {
        assertAllTappablesMeetMinimum(.contentActionsSheet)
    }

    /// LS-189：檢舉原因（05b）——六個原因列＋送出／取消兩顆按鈕。
    func testReportReasonSheet() {
        assertAllTappablesMeetMinimum(.reportReasonSheet)
    }

    /// LS-189：封鎖確認（05d）——重用 `DeleteConfirmationSheet` 通用版式。
    func testBlockConfirmSheet() {
        assertAllTappablesMeetMinimum(.blockConfirmSheet)
    }

    /// LS-189：Owner 移除內容確認（05e）——同上。
    func testOwnerRemoveContentConfirmSheet() {
        assertAllTappablesMeetMinimum(.ownerRemoveContentConfirmSheet)
    }

    /// LS-189：封鎖名單（06）——列上的「解除封鎖」鈕。
    func testBlockListView() {
        assertAllTappablesMeetMinimum(.blockList)
    }

    /// LS-729：登入方式——「解除」「綁定」「加上」。
    func testSignInMethodsView() {
        assertAllTappablesMeetMinimum(.signInMethods)
        assertAllTappablesMeetMinimum(.signInMethodsHiddenEmail)
    }

    /// LS-189：檢舉收件匣（07）——每張卡「查看內容」／「這則沒問題」／「移除內容」三顆按鈕。
    func testReportInboxView() {
        assertAllTappablesMeetMinimum(.reportInbox)
    }

    /// LS-189：`DiaryDetailView` 導覽列「⋯」內容操作表入口——取代原本的具名排除（見
    /// `TapTargetGateHarness.diaryDetailHost` 文件註解）。
    func testDiaryDetailView() {
        assertAllTappablesMeetMinimum(.diaryDetail)
    }

    /// LS-216：時間軸卡片互動列——三種卡片（日記／相簿／照片）底部各 3 顆按鈕（Like
    /// Toggle／Count Zone／Comment Button）共 9 顆，含已按讚／未按讚／計數 0 三態。
    func testTimelineViewInteractionRow() {
        assertAllTappablesMeetMinimum(.timelineInteractionRow)
    }

    /// LS-217：推播權限前置說明頁——CTA「開啟通知」（`PrimaryButton`）與「稍後再說」
    /// （`minHeight: 48`）兩顆。
    func testPushPrepromptView() {
        assertAllTappablesMeetMinimum(.pushPreprompt)
    }

    /// LS-218：留言 sheet（3 則常態）——輸入欄位＋送出鈕＋逐則留言列。
    func testCommentsSheetView() {
        assertAllTappablesMeetMinimum(.commentsSheet)
    }

    /// LS-312：01 寶貝詳情・成長區塊（populated）——最新值卡三格／曲線卡 Segmented／資料點／
    /// 「新增量測」／「查看全部紀錄」。
    func testChildGrowthDetailViewPopulated() {
        assertAllTappablesMeetMinimum(.growthDetailPopulated)
    }

    /// LS-312：04 空狀態——空狀態下「新增量測」鈕仍需 ≥44pt（品牌硬約束：不得 `.disabled(`）。
    func testChildGrowthDetailViewEmpty() {
        assertAllTappablesMeetMinimum(.growthDetailEmpty)
    }

    /// LS-382：01 寶貝詳情＋飲食圖鑑入口（38 筆）——三格吃過的 Food Cell＋「看整本飲食圖鑑」。
    func testChildGrowthDetailViewFood() {
        assertAllTappablesMeetMinimum(.foodEntry)
    }

    /// LS-382：01b 0 筆——三格空位（開第一次記錄）＋「打開飲食圖鑑」。
    func testChildGrowthDetailViewFoodEmpty() {
        assertAllTappablesMeetMinimum(.foodEntryEmpty)
    }

    /// LS-313：02 新增量測 sheet——日期欄／三個量測欄／Save／Cancel。
    func testGrowthMeasurementFormView() {
        assertAllTappablesMeetMinimum(.growthMeasurementForm)
    }

    /// LS-313：03 記錄列表——年份郵戳＋逐列滑動揭露（編輯／刪除）。
    func testGrowthRecordsListView() {
        assertAllTappablesMeetMinimum(.growthRecordsList)
    }

    /// LS-313：03c 列操作表（非手勢替代路徑）——編輯／刪除／取消三列。
    func testGrowthRecordActionsSheet() {
        assertAllTappablesMeetMinimum(.growthRecordActionsSheet)
    }

    /// LS-379：飲食圖鑑 02——返回鍵、8 顆分頁、16 格（吃過／還沒吃）。
    func testFoodBookView() {
        assertAllTappablesMeetMinimum(.foodBook)
    }

    /// LS-379：02c viewer——空位不是按鈕，剩下的分頁／吃過格子仍 ≥44pt。
    func testFoodBookViewViewer() {
        assertAllTappablesMeetMinimum(.foodBookViewer)
    }

    /// LS-380：03b 編輯記錄 sheet（一開就疊著）——日期欄、換一張／不用照片、反應三選一、儲存／取消／刪除這筆記錄。
    func testFoodRecordSheetEdit() {
        assertAllTappablesMeetMinimum(.foodRecordSheetEdit)
    }

    /// LS-312：populated（1 個寶貝）——`ChildrenManagementView` 取代原本 tap-target-exemptions.txt
    /// 的排除，量測「陳小安」列（進寶貝詳情）＋「新增寶貝」主鈕。
    func testChildrenManagementViewPopulated() {
        assertAllTappablesMeetMinimum(.childrenManagementPopulated)
    }

    /// LS-312 導覽入口接線：寶貝列 row 目的地改成「寶貝詳情」（`ChildGrowthDetailView`），不再
    /// 直接進 `EditChildView`（09b）——09b 改從詳情頁導覽列右上「編輯」進入。
    ///
    /// Mutation：把 `ChildrenManagementView.childRow` 的 `ChildrenRoute.detail(child.id)` 改回
    /// `.edit(child.id)` 會讓這支紅——tap 列之後會直接看到「編輯寶貝資料」，`編輯` 導覽鈕不存在
    /// （因為已經在編輯頁本身，不是詳情頁）。
    func testChildrenManagementViewRowOpensDetailNotEdit() {
        let app = TapTargetMeasurement.launch(.childrenManagementPopulated)
        let row = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "陳小安")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "寶貝列表上的「陳小安」列應該存在")
        row.tap()
        XCTAssertTrue(
            app.buttons["編輯"].waitForExistence(timeout: 10),
            "點寶貝列之後應該先進寶貝詳情頁，導覽列右上要有「編輯」入口"
        )
        XCTAssertFalse(
            app.staticTexts["編輯寶貝資料"].exists,
            "點寶貝列不應該直接落在編輯頁——目的地應該是寶貝詳情，「編輯」要另外點一次"
        )
        // `.childrenManagementPopulated` 這個 harness case 的 sentinel 是列表根畫面，
        // `assertAllTappablesMeetMinimum` 量不到推入後才出現的導覽列「編輯」鈕——這裡在推入
        // 之後再量一次，才是「編輯」鈕熱區唯一的機械覆蓋（`ChildrenManagementView+Detail
        // .swift` 的 `minWidth`／`minHeight: 44` 修正就是為了這裡）。
        for message in TapTargetMeasurement.violations(in: app) {
            XCTFail(message)
        }
    }

    /// LS-381：04 作者（「編輯這筆記錄」）／04b 空白沖印品（整張可點）／04c 非作者 owner（「刪除這筆記錄」，
    /// 稿面 41pt 高、實作補 minHeight 48）三種可點元件各量一次；viewer 沒有動作鈕，只剩返回鍵，不另量。
    func testFoodRecordDetailView() {
        assertAllTappablesMeetMinimum(.foodRecordDetail)
    }

    func testFoodRecordDetailViewNoPhoto() {
        assertAllTappablesMeetMinimum(.foodRecordDetailNoPhoto)
    }

    func testFoodRecordDetailViewOwner() {
        assertAllTappablesMeetMinimum(.foodRecordDetailOwner)
    }

    /// LS-383：食物卡（整張卡 `NavigationLink`＋卡內 Book Row）在真的時間軸裡量。
    func testFoodFirstCardView() {
        assertAllTappablesMeetMinimum(.foodFirstCard)
    }

    /// 任一元件 <44pt 就用 `XCTFail` 記一筆——逐一累計，不是遇到第一個違規就提前結束，讓
    /// `tap-target-check.sh` 能一次點名所有違規者（LS-17 QA1 就是同一畫面上不只一顆違規）。
    /// merge-review R1 B1：先斷言畫面真的渲染出來，harness 靜默失效不會被誤判成「這個畫面
    /// 沒有違規」。
    func assertAllTappablesMeetMinimum(_ screen: TapTargetGateScreenName) {
        let app = TapTargetMeasurement.launch(screen)
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        for message in TapTargetMeasurement.violations(in: app) {
            XCTFail(message)
        }
    }
}
