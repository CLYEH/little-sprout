import XCTest

/// LS-216／LS-712：動態卡片與回憶詳情共用的喜歡／留言列（`InteractionRow`）。
/// 種子（`seededInteractionRowTimelineStore`）：日記卡 3 人喜歡（自己沒有）、相簿卡 5 人（自己有）、照片卡 0 人。
@MainActor
final class InteractionRowUITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"

    func testAllThreeCardTypesHaveInteractionRow() {
        let app = launch()
        for (kind, likeLabel) in [("diary", "喜歡"), ("album", "已喜歡"), ("media", "喜歡")] {
            let likeToggle = element(kind, "likeToggle", in: app)
            reveal(likeToggle, in: app)
            XCTAssertTrue(likeToggle.waitForHittable(timeout: UITestTimeouts.standard))
            XCTAssertEqual(likeToggle.label, likeLabel, "\(kind) 卡的喜歡狀態")
            XCTAssertTrue(
                element(kind, "commentButton", in: app).waitForExistence(timeout: UITestTimeouts.standard),
                "\(kind) 卡應該有留言按鈕"
            )
        }
    }

    /// 已經有人喜歡時，切換只改字，按鈕不移動。
    func testLikeToggleTap_doesNotMoveButtonsOrNavigate() {
        let app = launch()
        let likeToggle = element("diary", "likeToggle", in: app)
        reveal(likeToggle, in: app)
        let commentButton = element("diary", "commentButton", in: app)
        let frameBefore = commentButton.frame

        likeToggle.tap()

        // 先等切換真的發生，再比位置與有沒有誤觸整張卡的連結。
        let liked = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "label == %@", "已喜歡"), object: likeToggle
        )
        XCTAssertEqual(XCTWaiter().wait(for: [liked], timeout: 10), .completed, "點擊後應該切換成已喜歡")
        XCTAssertEqual(commentButton.frame, frameBefore, "切換前後留言按鈕不該移動")
        XCTAssertTrue(app.staticTexts["家庭動態"].exists, "點喜歡不應該離開動態頁")
    }

    func testCount_hiddenWhenZero_opensLikersSheetWhenPositive() {
        let app = launch()
        let albumCount = element("album", "countZone", in: app)
        reveal(albumCount, in: app)
        XCTAssertTrue(albumCount.waitForHittable(timeout: UITestTimeouts.standard))
        XCTAssertEqual(albumCount.label, "5 位家人喜歡")
        let mediaToggle = element("media", "likeToggle", in: app)
        reveal(mediaToggle, in: app)
        XCTAssertFalse(element("media", "countZone", in: app).exists, "沒有人喜歡時不顯示人數")

        app.swipeDown()
        reveal(albumCount, in: app)
        albumCount.tap()
        // 假 client 的名單是空的，載入完標題人數會變，只認標題的字。
        let heading = app.staticTexts.matching(NSPredicate(format: "label ENDSWITH %@", "位家人喜歡")).firstMatch
        XCTAssertTrue(heading.waitForExistence(timeout: 10), "應開啟喜歡名單")
    }

    /// AX3：同一張卡的按鈕都點得到、夠高、不重疊。
    func testInteractionRow_ax3_reachableAndDoNotOverlap() {
        let app = launch(size: Self.ax3)
        for (kind, names) in [
            ("diary", ["countZone", "likeToggle", "commentButton"]),
            ("album", ["countZone", "likeToggle", "commentButton"]),
            ("media", ["likeToggle", "commentButton"])
        ] {
            let buttons = names.map { element(kind, $0, in: app) }
            reveal(buttons[buttons.count - 1], in: app)
            for button in buttons {
                XCTAssertGreaterThanOrEqual(button.frame.height, 44, "\(kind) 的「\(button.label)」不到 44pt")
            }
            assertNoOverlap(buttons)
        }
    }

    func testDiaryCardIdentifier_stillFindableAndNavigates() {
        let app = TapTargetMeasurement.launch(.timelineInteractionRow)
        TapTargetMeasurement.assertScreenRendered(.timelineInteractionRow, in: app)

        // LS-237 修（池 `08cad41e`(2)，PLAUSIBLE）：原本 `count` 斷言排在 `waitForExistence`
        // 之前——畫面若還沒渲染完成，`.count` 這個一次性查詢可能量到 0，讓斷言用錯誤的理由
        // 失敗（不是「命中超過一個元素」，是「還沒渲染出來」）。先等至少一個元素存在（確定畫面
        // 已經渲染），再做精確的數量比對。
        let diaryCards = app.buttons.matching(identifier: QAAccessibilityID.timelineDiaryCard)
        let diaryCard = diaryCards.firstMatch
        XCTAssertTrue(diaryCard.waitForExistence(timeout: 10))
        XCTAssertEqual(diaryCards.count, 1, "同一頁只有一張日記卡，qa.timeline.diaryCard 應該剛好命中一個元素")

        diaryCard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.1)).tap()

        // LS-230（merge-review R4 `4be70111` m3）：原本 tap 後立即 `XCTAssertFalse(app.staticTexts["時間軸"]
        // .exists, …)` 沒有任何等待——`exists` 是一次性快照，CI runner 負載高、導覽轉場尚未完成時「時間軸」
        // 標題仍在 hierarchy 裡，就會誤判失敗（兩度命中：LS-216 R3 PR run／09-12 development push run
        // 34668565895）。改成正向等待目的頁（`DiaryDetailView`）的識別元素出現——語意更貼近測試想證的事
        // 「點卡片本體會導覽到日記詳情」，也是決定性同步點（成功即代表轉場已完成，不受 runner 負載影響）。
        let diaryDetailBody = app.staticTexts[QAAccessibilityID.diaryDetailBody]
        XCTAssertTrue(
            diaryDetailBody.waitForExistence(timeout: 10),
            "點擊日記卡本體（非互動列按鈕）應該正常導覽到日記詳情頁"
        )
    }

    // MARK: - Helpers

    private func launch(size: String = "UICTContentSizeCategoryL") -> XCUIApplication {
        let app = TapTargetMeasurement.launch(.timelineInteractionRow, contentSizeCategory: size)
        TapTargetMeasurement.assertScreenRendered(.timelineInteractionRow, in: app)
        return app
    }

    private func element(_ kind: String, _ name: String, in app: XCUIApplication) -> XCUIElement {
        app.buttons[QAAccessibilityID.interactionRowElement(kind: kind, element: name)]
    }

    /// 卡片是延遲建立的，畫面外的要往下捲才會出現。
    private func reveal(
        _ element: XCUIElement, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        _ = element.waitForExistence(timeout: 5)
        var attempts = 0
        while !(element.exists && element.isHittable), attempts < 10 {
            app.swipeUp(velocity: .slow)
            attempts += 1
        }
        XCTAssertTrue(element.exists && element.isHittable, "捲不到 \(element)", file: file, line: line)
    }
}
