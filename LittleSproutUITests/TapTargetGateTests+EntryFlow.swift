import XCTest

/// LS-685／LS-694：進入流程各畫面。一般 gate 量 L 字級的按鈕；這些畫面另外在小字級把連結與輸入欄熱區
/// 一起量。文字撐出的高度隨字級變高，XS 是 XS–L 的下限，S／M 只在出過事的驗證碼頁與歡迎頁逐級量。
extension TapTargetGateTests {
    func testWelcomeViewSmallSizes() {
        assertEntryTappables(.welcome, sizes: ["XS", "S", "M"])
    }

    func testEmailSignInView() {
        assertAllTappablesMeetMinimum(.emailSignIn)
        assertEntryTappables(.emailSignIn, sizes: ["XS"])
    }

    func testCreateFamilyView() {
        assertAllTappablesMeetMinimum(.createFamily)
        assertEntryTappables(.createFamily, sizes: ["XS"])
    }

    func testJoinCodeView() {
        assertAllTappablesMeetMinimum(.joinCode)
        assertEntryTappables(.joinCode, sizes: ["XS"])
    }

    func testForkView() {
        assertAllTappablesMeetMinimum(.forkViewNoFamily)
        assertEntryTappables(.forkViewNoFamily, sizes: ["XS"])
    }

    func testJoinWaitingView() {
        assertAllTappablesMeetMinimum(.joinWaiting)
        assertEntryTappables(.joinWaiting, sizes: ["XS"])
    }

    func assertEntryTappables(
        _ screen: TapTargetGateScreenName, sizes: [String],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        for size in sizes {
            let app = TapTargetMeasurement.launch(screen, contentSizeCategory: "UICTContentSizeCategory\(size)")
            TapTargetMeasurement.assertScreenRendered(screen, in: app, file: file, line: line)
            let violations = TapTargetMeasurement.violations(in: app, includingLinks: true, file: file, line: line)
            XCTAssertTrue(
                violations.isEmpty,
                "\(screen.rawValue) \(size)：\n" + violations.joined(separator: "\n"), file: file, line: line
            )
            assertFieldHitArea(screen, size: size, in: app, file: file, line: line)
            app.terminate()
        }
    }

    /// 輸入欄的熱區是外面那個白框：原生 `TextField` 只有一行字高，量它的 frame 沒有意義。
    private func assertFieldHitArea(
        _ screen: TapTargetGateScreenName, size: String, in app: XCUIApplication,
        file: StaticString, line: UInt
    ) {
        let box: XCUIElement
        switch screen {
        case .emailSignIn, .createFamily:
            // 點欄位中線上方 20pt（落在白框留白、不在原生欄位上）要叫得出鍵盤。
            let field = app.textFields.firstMatch
            XCTAssertTrue(field.waitForExistence(timeout: UITestTimeouts.standard), file: file, line: line)
            field.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .withOffset(CGVector(dx: 0, dy: -20)).tap()
            XCTAssertTrue(
                app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard),
                "TAP-TARGET-FAIL: \(screen.rawValue) \(size) 欄位白框的留白點了叫不出鍵盤（熱區只剩一行字高）",
                file: file, line: line
            )
            return
        case .otpVerification:
            box = app.otherElements.matching(identifier: "qa.otp.codeField").firstMatch
        case .joinCode:
            box = app.otherElements["邀請碼輸入，共 6 位英數字"]
        default:
            return
        }
        XCTAssertTrue(box.waitForExistence(timeout: UITestTimeouts.standard), file: file, line: line)
        XCTAssertGreaterThanOrEqual(
            box.frame.height, 43.99, "TAP-TARGET-FAIL: \(screen.rawValue) \(size) 碼欄高度不足", file: file, line: line
        )
    }
}
