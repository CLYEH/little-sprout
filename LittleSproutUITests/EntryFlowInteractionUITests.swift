import XCTest

/// LS-685：進入流程的互動——大字級開著鍵盤按主鈕要看得到回話、返回鈕與邊緣右滑、輸入框裡的右拖不能
/// 返回、最大字級的版面、匯入流程文字鈕顏色。版面與淺／深對比在 `EntryFlowUITests`，點擊目標在 `TapTargetGateTests`。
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
        let app = launch(.joinCode, size: Self.ax3, extraArguments: ["-LSEntryPasteboard", "k7m-2fd"])
        let code = app.otherElements["邀請碼輸入，共 6 位英數字"]
        XCTAssertTrue(code.waitForHittable(timeout: UITestTimeouts.standard))
        code.tap()
        // LS-697：剛聚焦（還沒打字、沒按送出）時，邀請碼欄不能被釘上來的貼上鈕蓋住。
        // 先等貼上鈕釘上來：它還在原位時「欄位在它上面」本來就成立。
        waitForPinnedPaste(in: app)
        assertCodeField(code, staysAbove: app.buttons["貼上邀請連結"])
        app.typeText("ABC")
        let submit = app.buttons["送出加入申請"]
        submit.tap()
        assertReply(app.staticTexts["還要再填 3 個字"], isVisibleAbove: submit, in: app)
        assertPasteButtonWorksWithKeyboard(in: app)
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

    func testOTP_accessibility3WithKeyboard_earlySubmitReplyIsVisible() {
        let app = launch(.otpVerification, size: Self.ax3)
        let code = app.otherElements.matching(identifier: "qa.otp.codeField").firstMatch
        XCTAssertTrue(code.waitForHittable(timeout: UITestTimeouts.standard))
        code.tap()
        app.typeText("12")
        let submit = app.buttons["確認登入"]
        XCTAssertTrue(submit.waitForHittable(timeout: UITestTimeouts.standard))
        submit.tap()
        assertReply(app.staticTexts["還要再填 4 個數字"], isVisibleAbove: submit, in: app)
    }

    /// LS-697：鍵盤開著時貼上失敗的提示把釘底帶撐高，邀請碼欄仍要整個看得到。
    func testJoinCode_accessibility3WithKeyboard_pasteFailureKeepsCodeFieldVisible() {
        let app = launch(
            .joinCode, size: Self.ax3,
            extraArguments: ["-LSEntryPasteboard", "沒有碼", "-LSEntryPasteFeedbackSeconds", "60"]
        )
        let code = app.otherElements["邀請碼輸入，共 6 位英數字"]
        XCTAssertTrue(code.waitForHittable(timeout: UITestTimeouts.standard))
        code.tap()
        waitForPinnedPaste(in: app)
        let paste = app.buttons["貼上邀請連結"]
        paste.tap()
        let feedback = app.staticTexts["剪貼簿裡沒看到邀請碼或連結，請確認家人傳的內容。"]
        XCTAssertTrue(feedback.waitForExistence(timeout: UITestTimeouts.standard), "貼上失敗沒有提示")
        // iPhone SE 放不下時提示會暫代貼上鈕，所以比提示、不比貼上鈕。
        assertCodeField(code, staysAbove: feedback)
        XCTAssertGreaterThanOrEqual(code.frame.minY, app.buttons["返回"].frame.maxY, "邀請碼欄捲到返回列後面")
    }

    // MARK: - 邀請碼欄只收英數

    /// 打進中文要濾掉、欄位還要能繼續用（LS-694：舊寫法濾字時 SwiftUI 丟掉回呼，欄位停在中文字上）。
    func testJoinCode_chineseInputIsDroppedAndTypingStillWorks() {
        let app = launch(.joinCode, extraArguments: ["-LSEntryPasteboard", "k7m-2fd"])
        let field = app.otherElements["邀請碼輸入，共 6 位英數字"]
        XCTAssertTrue(field.waitForHittable(timeout: UITestTimeouts.standard))
        field.tap()
        let delete = XCUIKeyboardKey.delete.rawValue
        for (typed, expected) in [
            ("中文邀請", "尚未輸入"), ("AB中2", "A B 2"), ("cdefg", "A B 2 C D E"), (delete, "A B 2 C D")
        ] {
            app.typeText(typed)
            let matches = NSPredicate(format: "value == %@", expected)
            let shown = XCTNSPredicateExpectation(predicate: matches, object: field)
            XCTAssertEqual(
                XCTWaiter.wait(for: [shown], timeout: UITestTimeouts.standard), .completed,
                "打「\(typed)」後欄位是 \(field.value ?? "")，應為 \(expected)"
            )
        }
        assertPasteButtonWorksWithKeyboard(in: app)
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

    // MARK: - 返回列

    /// 自畫「返回」列藏掉系統導覽列後，點按與邊緣右滑都要能回上一頁。
    func testBackHeader_buttonAndEdgeSwipeBothPop() {
        let app = launch(.welcome)
        let email = app.buttons["使用 Email 登入"]
        let title = app.staticTexts["用 Email 登入"]

        email.tap()
        XCTAssertTrue(title.waitForExistence(timeout: UITestTimeouts.standard))
        app.buttons["返回"].tap()
        XCTAssertTrue(title.waitForNonExistence(timeout: UITestTimeouts.standard), "「返回」要回到歡迎頁")

        email.tapWhenHittable()
        XCTAssertTrue(title.waitForExistence(timeout: UITestTimeouts.standard))
        let edge = app.coordinate(withNormalizedOffset: CGVector(dx: 0.0, dy: 0.5))
        // 慢慢滑、放手前停一下：CI 慢的時候頁面跟不上手指，太快放手時還沒過半，系統會取消返回、彈回原頁。
        edge.press(
            forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)),
            withVelocity: .slow, thenHoldForDuration: 0.3
        )
        XCTAssertTrue(title.waitForNonExistence(timeout: UITestTimeouts.standard), "邊緣右滑返回要保留")
    }

    // MARK: - 最大字級

    /// 同一次啟動做兩件事（CI 分片時間）：各畫面的文字不重疊、不超出左右緣；沒有導覽列的三頁捲動後，
    /// 狀態列那一條只能是畫布色（不能看到捲上去的內容）。
    func testLargestTextSize_contentDoesNotOverlapOrReachStatusBar() {
        continueAfterFailure = true
        for (screen, elements) in Self.largestTextScreens {
            let app = launch(screen, size: Self.ax5)
            assertContentFits(elements(app), screen: screen, in: app)
            if [.welcome, .forkViewNoFamily, .eulaConsent].contains(screen) {
                assertScrolledContentStaysBelowStatusBar(screen, in: app)
            }
            app.terminate()
        }
    }

    // MARK: - 匯入流程文字鈕（#681 R2 N2）

    func testImportTextButtons_useAccent() {
        for (screen, label) in [
            (TapTargetGateScreenName.importProgressDefault, "取消匯入"), (.importSummaryWithFailures, "完成")
        ] {
            let app = launch(screen)
            let button = app.buttons[label].firstMatch
            XCTAssertTrue(button.waitForExistence(timeout: UITestTimeouts.standard), "找不到「\(label)」")
            let pixels = ElementPixels(app.screenshot().image, in: button.frame.insetBy(dx: 4, dy: 4))
            guard let ink = pixels?.farthestFromBackground else {
                XCTFail("\(label)：截不到元素")
                continue
            }
            // accent（淺）#8E2447；改回墨色 text-primary #362B2F 紅色通道差 88。
            XCTAssertEqual(Double(ink.red), 0x8E, accuracy: 24, "「\(label)」字色不是 accent：\(ink)")
            XCTAssertEqual(Double(ink.green), 0x24, accuracy: 24, "「\(label)」字色不是 accent：\(ink)")
            app.terminate()
        }
    }

    // MARK: - helpers

    func launch(
        _ screen: TapTargetGateScreenName, size: String = "UICTContentSizeCategoryL", extraArguments: [String] = []
    ) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(
            screen, contentSizeCategory: size, extraLaunchArguments: ["-LSEntryScheme", "light"] + extraArguments
        )
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
    }

    /// 鍵盤開了、貼上鈕也釘到主鈕上方。
    private func waitForPinnedPaste(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(
            app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard),
            "前提不成立：鍵盤沒開", file: file, line: line
        )
        let paste = app.buttons["貼上邀請連結"]
        let submit = app.buttons["送出加入申請"]
        let pinned = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in paste.frame.maxY <= submit.frame.minY }, object: nil
        )
        _ = XCTWaiter.wait(for: [pinned], timeout: UITestTimeouts.standard)
        XCTAssertLessThanOrEqual(
            paste.frame.maxY, submit.frame.minY,
            "貼上鈕藏在釘底鈕後面：貼上 \(paste.frame)、主鈕 \(submit.frame)", file: file, line: line
        )
    }

    private func assertCodeField(
        _ code: XCUIElement, staysAbove paste: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        let clear = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in code.frame.maxY <= paste.frame.minY }, object: nil
        )
        _ = XCTWaiter.wait(for: [clear], timeout: UITestTimeouts.standard)
        XCTAssertLessThanOrEqual(
            code.frame.maxY, paste.frame.minY,
            "邀請碼欄被貼上鈕蓋住：欄 \(code.frame)、貼上 \(paste.frame)", file: file, line: line
        )
    }

    /// LS-697：鍵盤開著時「貼上邀請連結」要整顆露在返回列與主鈕之間、點下去真的填碼，邀請碼欄也要看得到。
    /// 不只看 `isHittable`：整顆藏在釘底鈕後面時它照樣回 true。
    private func assertPasteButtonWorksWithKeyboard(
        in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        waitForPinnedPaste(in: app, file: file, line: line)
        let paste = app.buttons["貼上邀請連結"]
        let code = app.otherElements["邀請碼輸入，共 6 位英數字"]
        let back = app.buttons["返回"]
        XCTAssertGreaterThanOrEqual(paste.frame.minY, back.frame.maxY, "貼上鈕捲到返回列後面", file: file, line: line)
        assertCodeField(code, staysAbove: paste, file: file, line: line)
        XCTAssertGreaterThanOrEqual(code.frame.minY, back.frame.maxY, "邀請碼欄捲到返回列後面", file: file, line: line)
        paste.tap()
        let expected = NSPredicate(format: "value == %@", "K 7 M 2 F D")
        let filled = XCTNSPredicateExpectation(predicate: expected, object: code)
        XCTAssertEqual(
            XCTWaiter.wait(for: [filled], timeout: UITestTimeouts.standard), .completed,
            "點了貼上鈕但欄位是 \(code.value ?? "")", file: file, line: line
        )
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

// MARK: - 最大字級的量測

private extension EntryFlowInteractionUITests {
    static var largestTextScreens: [(TapTargetGateScreenName, (XCUIApplication) -> [XCUIElement])] {
        [
            (.welcome, { [
                $0.images["萌芽日記"], $0.staticTexts["給家人的私密相簿"], $0.appleSignInButton,
                $0.buttons["透過 Google 帳戶繼續操作"], $0.buttons["使用 Email 登入"],
                $0.links["《使用條款》"], $0.links["《隱私權政策》"]
            ] }),
            (.emailSignIn, { [$0.staticTexts["用 Email 登入"], $0.staticTexts["Email 地址"], $0.textFields.firstMatch] }),
            (.otpVerification, { [
                $0.staticTexts["輸入驗證碼"], $0.staticTexts["6 位數字已寄到"],
                $0.staticTexts["grandma@example.com"], $0.buttons["重新寄一次驗證碼"]
            ] }),
            (.eulaConsent, { [
                $0.staticTexts["使用條款更新"], $0.staticTexts["對冒犯性內容零容忍"],
                $0.links["《使用條款》"], $0.links["《隱私權政策》"]
            ] }),
            (.forkViewNoFamily, { [
                $0.staticTexts["我有邀請碼"], $0.buttons["輸入邀請碼"], $0.buttons["我要自己建立家庭"], $0.buttons["登出"]
            ] }),
            (.createFamily, { [$0.staticTexts["家庭名稱"], $0.textFields.firstMatch] }),
            (.joinCode, { [
                // 說明會捲到釘底的貼上鈕後面，不列入互不重疊。
                $0.otherElements["邀請碼輸入，共 6 位英數字"], $0.buttons["貼上邀請連結"]
            ] })
        ]
    }

    func assertContentFits(_ elements: [XCUIElement], screen: TapTargetGateScreenName, in app: XCUIApplication) {
        let width = app.windows.firstMatch.frame.width
        for element in elements {
            XCTAssertTrue(
                element.waitForExistence(timeout: UITestTimeouts.standard),
                "\(screen.rawValue) AX5：找不到 \(element)"
            )
            XCTAssertGreaterThanOrEqual(element.frame.minX, 0, "\(screen.rawValue)「\(element.label)」超出左緣")
            XCTAssertLessThanOrEqual(element.frame.maxX, width, "\(screen.rawValue)「\(element.label)」超出右緣")
        }
        for (index, first) in elements.enumerated() {
            for second in elements.dropFirst(index + 1) {
                XCTAssertFalse(
                    first.frame.insetBy(dx: 1, dy: 1).intersects(second.frame.insetBy(dx: 1, dy: 1)),
                    "\(screen.rawValue) AX5：「\(first.label)」與「\(second.label)」重疊"
                )
            }
        }
    }

    func assertScrolledContentStaysBelowStatusBar(_ screen: TapTargetGateScreenName, in app: XCUIApplication) {
        // 有主畫面鈕的 iPhone（SE）狀態列只有 20pt，時間在正中間。
        let hasHomeButton = app.windows.firstMatch.frame.height < 700
        for step in 1...3 {
            app.swipeUp(velocity: .slow)
            let shot = app.screenshot().image
            // 避開時間與電量：一般在左右兩邊，SE 的時間在中間。
            let width = shot.size.width
            let strip = hasHomeButton
                ? CGRect(x: width * 0.62, y: 0, width: width * 0.16, height: 20)
                : CGRect(x: width * 0.3, y: 0, width: width * 0.35, height: 44)
            let contrast = ElementPixels(shot, in: strip)?.bestContrast ?? 0
            XCTAssertEqual(
                contrast, 1, accuracy: 0.05,
                "\(screen.rawValue) AX5 第 \(step) 次捲動後，內容疊進狀態列（對比 \(contrast)）"
            )
        }
    }
}
