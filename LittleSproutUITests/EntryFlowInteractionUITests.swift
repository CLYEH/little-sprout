import XCTest

/// LS-685：進入流程的互動——大字級開著鍵盤按主鈕要看得到回話、自畫返回列之後的右滑返回、小字級的
/// 點擊目標。
@MainActor
final class EntryFlowInteractionUITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"
    private static let ax5 = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUpWithError() throws {
        continueAfterFailure = false
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
    }

    // MARK: - 按下去的回話要看得到（按鈕不變灰，全靠回話）

    func testJoinCode_accessibility3WithKeyboard_earlySubmitReplyIsVisible() {
        let app = launch(.joinCode, size: Self.ax3)
        let code = app.otherElements["邀請碼輸入，共 6 位英數字"]
        XCTAssertTrue(code.waitForHittable(timeout: UITestTimeouts.standard))
        code.tap()
        app.typeText("ABC")
        let submit = app.buttons["送出加入申請"]
        submit.tap()
        assertReply(app.staticTexts["還要再填 3 個字"], isVisibleAbove: submit, in: app)
    }

    func testCreateFamily_accessibility3WithKeyboard_emptyNameReplyIsVisible() {
        let app = launch(.createFamily, size: Self.ax3)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForHittable(timeout: UITestTimeouts.standard))
        field.tap()
        let submit = app.buttons["建立家庭"]
        submit.tap()
        assertReply(app.staticTexts["還沒填家庭名稱。在上面打上名字，再按一次。"], isVisibleAbove: submit, in: app)
    }

    // MARK: - 右滑返回

    func testContentSwipe_fromMiddleOfScreen_popsBack() throws {
        try skipIfNoContentPopGesture()
        let app = pushEmail()
        drag(app, from: CGVector(dx: 0.35, dy: 0.6), to: CGVector(dx: 0.95, dy: 0.6))
        XCTAssertTrue(
            app.staticTexts["用 Email 登入"].waitForNonExistence(timeout: UITestTimeouts.standard),
            "iOS 26 從內容區右滑要能返回（系統導覽列原本就有）"
        )
    }

    /// 短短一劃（不到返回距離）劃在主鈕上：不返回、也不能當成按了主鈕（空白 Email 按下會換成格式提示）。
    func testContentSwipe_startingOnPrimaryButton_doesNotPressIt() throws {
        try skipIfNoContentPopGesture()
        let app = pushEmail()
        let start = app.buttons["寄送驗證碼"].coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)))
        let help = app.staticTexts["驗證碼會寄到這個信箱，1 小時內有效。"]
        XCTAssertFalse(help.waitForNonExistence(timeout: 2), "右滑劃過主鈕不該按下它") // uitest-wait-ok: 反向斷言
        XCTAssertTrue(app.staticTexts["用 Email 登入"].waitForExistence(timeout: UITestTimeouts.standard), "不到返回距離不該返回")
    }

    func testVerticalAndLeftwardDrags_doNotPop() throws {
        try skipIfNoContentPopGesture()
        let app = pushEmail(size: Self.ax5)
        let title = app.staticTexts["用 Email 登入"]
        let top = title.frame.minY
        drag(app, from: CGVector(dx: 0.5, dy: 0.7), to: CGVector(dx: 0.5, dy: 0.45))
        XCTAssertTrue(title.waitForExistence(timeout: UITestTimeouts.standard), "直向拖曳不該返回")
        XCTAssertLessThan(title.frame.minY, top, "直向拖曳要照常捲動")
        drag(app, from: CGVector(dx: 0.8, dy: 0.6), to: CGVector(dx: 0.1, dy: 0.6))
        // uitest-wait-ok: 反向斷言，視窗期內不得返回
        XCTAssertFalse(app.buttons["使用 Email 登入"].waitForExistence(timeout: 2), "向左拖曳不該返回")
    }

    // MARK: - 小字級的點擊目標

    /// 歡迎頁不在 tap-target 量測內（Apple 官方鈕），字級調小時在這裡量。
    func testWelcome_smallTextSizes_loginButtonsStayAtLeast44() {
        for size in ["UICTContentSizeCategoryXS", "UICTContentSizeCategoryS", "UICTContentSizeCategoryM"] {
            let app = launch(.welcome, size: size)
            for label in ["Apple", "Google", "Email 登入"] {
                let button = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
                XCTAssertTrue(button.waitForExistence(timeout: UITestTimeouts.standard), "找不到 \(label) 鈕")
                // 0.01：版面座標的浮點誤差（實測 43.99999999999994）。
                XCTAssertGreaterThanOrEqual(button.frame.height, 43.99, "\(size)「\(button.label)」高度不足 44pt")
            }
            app.terminate()
        }
    }

    // MARK: - helpers

    private func launch(_ screen: TapTargetGateScreenName, size: String) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(screen, contentSizeCategory: size)
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
    }

    private func pushEmail(size: String = "UICTContentSizeCategoryL") -> XCUIApplication {
        let app = launch(.welcome, size: size)
        let email = app.buttons["使用 Email 登入"]
        var attempts = 0
        while !email.isHittable && attempts < 5 {
            app.swipeUp()
            attempts += 1
        }
        email.tap()
        XCTAssertTrue(app.staticTexts["用 Email 登入"].waitForExistence(timeout: UITestTimeouts.standard))
        // 等推入轉場結束，手勢才掛上。
        XCTAssertTrue(app.buttons["返回"].waitForHittable(timeout: UITestTimeouts.standard))
        return app
    }

    private func drag(_ app: XCUIApplication, from: CGVector, to end: CGVector) {
        app.coordinate(withNormalizedOffset: from)
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: end))
    }

    private func skipIfNoContentPopGesture() throws {
        guard #available(iOS 26.0, *) else {
            throw XCTSkip("內容區右滑返回是 iOS 26 起的系統行為")
        }
    }

    /// 回話要整段落在返回列與主鈕之間（鍵盤在主鈕下面，看得到才算）。
    private func assertReply(
        _ reply: XCUIElement, isVisibleAbove submit: XCUIElement, in app: XCUIApplication,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(reply.waitForExistence(timeout: UITestTimeouts.standard), "按下去沒有回話", file: file, line: line)
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard),
            "前提不成立：鍵盤沒開", file: file, line: line
        )
        let visible = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in reply.frame.maxY <= submit.frame.minY }, object: nil
        )
        _ = XCTWaiter.wait(for: [visible], timeout: UITestTimeouts.standard)
        XCTAssertLessThanOrEqual(
            reply.frame.maxY, submit.frame.minY,
            "回話藏在釘底鈕後面：回話 \(reply.frame)、主鈕 \(submit.frame)", file: file, line: line
        )
        XCTAssertGreaterThanOrEqual(
            reply.frame.minY, app.buttons["返回"].frame.maxY, "回話捲到返回列後面", file: file, line: line
        )
    }
}
