import XCTest

/// LS-685：進入流程的互動——大字級開著鍵盤按主鈕要看得到回話、輸入框裡的右拖不能返回、小字級的
/// 點擊目標。邊緣右滑與「返回」鈕在 `EntryFlowUITests`。
@MainActor
final class EntryFlowInteractionUITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"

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

    // MARK: - 輸入框裡的右拖

    /// 在欄位裡往右拖（移游標、捲長字串）不能把人帶回上一頁、打好的字要還在。
    func testEmailField_rightwardDrag_staysOnPageAndKeepsText() {
        let app = launch(.welcome, size: "UICTContentSizeCategoryL")
        app.buttons["使用 Email 登入"].tap()
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForHittable(timeout: UITestTimeouts.standard))
        field.tap()
        let text = "grandma.with.a.very.long.address@example.com"
        app.typeText(text)
        let start = field.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5))
        start.press(forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 220, dy: 0)))

        // uitest-wait-ok: 反向斷言，視窗期內不得返回
        XCTAssertFalse(app.buttons["使用 Email 登入"].waitForExistence(timeout: 2), "欄位裡右拖不該返回")
        XCTAssertTrue(field.waitForExistence(timeout: UITestTimeouts.standard))
        XCTAssertEqual(field.value as? String, text, "打好的字要還在")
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
