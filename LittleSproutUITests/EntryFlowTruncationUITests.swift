import XCTest

/// LS-697：進入流程各頁的按鈕與連結，在最大無障礙字級（AX5）下文字不可被截斷。
///
/// 截字不會改變 accessibility label，frame 只看得到尺寸：用同一套系統字型算出這行字在該控制項的可用寬度下
/// 要排幾行，要兩行以上而控制項裝不下就是字被截掉了。一行就排得完的不比高度：高度被壓不會讓單行字少字。
/// 各控制項的字重與內距照產品程式抄一份，改版面時兩邊一起改。Apple 登入鈕是系統元件，不量。
@MainActor
final class EntryFlowTruncationUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    func testEntryActionsNotTruncatedAtAX5() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        for page in Self.pages {
            let app = launch(page)
            assertNotTruncated(page, in: app, orientation: "直向")
            app.terminate()
        }
    }

    /// 方法名含 `Regular`，`list-ipad-tests.sh` 靠它把這支排進 CI `ci-ipad`。
    func testEntryActionsNotTruncatedAtAX5Regular() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad（regular 寬度）版面")
        defer { XCUIDevice.shared.orientation = .portrait }
        for page in Self.pages {
            XCUIDevice.shared.orientation = .portrait
            let app = launch(page)
            assertNotTruncated(page, in: app, orientation: "直向")
            // 只有這兩頁有 regular 版面（窄欄）；其他頁橫向只會更寬，不多花 ci-ipad 的時間。
            if page.screen == .welcome || page.screen == .forkViewNoFamily {
                XCUIDevice.shared.orientation = .landscapeLeft
                waitForLandscape(app)
                assertNotTruncated(page, in: app, orientation: "橫向")
            }
            app.terminate()
        }
    }

    // MARK: - 量測

    private func launch(_ page: EntryPage) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(
            page.screen, contentSizeCategory: "UICTContentSizeCategoryAccessibilityXXXL",
            extraLaunchArguments: ["-LSEntryScheme", "light"] + page.arguments
        )
        TapTargetMeasurement.assertScreenRendered(page.screen, in: app)
        return app
    }

    private func waitForLandscape(_ app: XCUIApplication) {
        let window = app.windows.firstMatch
        let rotated = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in window.frame.width > window.frame.height }, object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: UITestTimeouts.standard), .completed, "沒轉成橫向")
    }

    private func assertNotTruncated(_ page: EntryPage, in app: XCUIApplication, orientation: String) {
        for control in page.controls {
            let element = control.isLink ? app.links[control.label] : app.buttons[control.label]
            let name = "\(page.screen.rawValue)\(page.state) \(orientation)「\(control.label)」"
            guard element.waitForExistence(timeout: UITestTimeouts.standard) else {
                XCTFail("找不到 \(name)")
                continue
            }
            let frame = element.frame
            let needed = control.neededSize(frameWidth: frame.width)
            guard needed.lines > 1 else { continue }
            XCTAssertGreaterThanOrEqual(
                frame.height, needed.height,
                "TEXT-TRUNCATED: \(name) 量到 \(Int(frame.width))x\(Int(frame.height))pt，"
                    + "這行字要排 \(needed.lines) 行、至少 \(Int(needed.height.rounded(.up)))pt 高"
            )
        }
    }
}

// MARK: - 各頁要量的按鈕與連結

private struct EntryPage {
    let screen: TapTargetGateScreenName
    let controls: [EntryControl]
    /// 同一頁的另一個狀態：失敗訊息裡的名稱與啟動參數。
    var state = ""
    var arguments: [String] = []
}

private struct EntryControl {
    let label: String
    /// 畫面上實際排版的字串（歡迎頁兩顆鈕插了 U+2060，accessibility label 拿掉了）。
    var rendered: String?
    var isLink = false
    var weight: UIFont.Weight = .semibold
    /// 不隨字級縮放的左右內距加間距。
    var fixedInset: CGFloat = 0
    /// 隨字級縮放的圖示寬合計（基準 pt）。
    var iconWidth: CGFloat = 0
    var verticalInset: CGFloat = 0

    /// `cmp/Button Primary`／`Secondary` 的 AX 內距：左右 20、上下 16；有圖示多一個 22pt 圖示與 8pt 間距。
    static func filled(_ label: String, rendered: String? = nil, hasIcon: Bool = false) -> EntryControl {
        EntryControl(
            label: label, rendered: rendered, fixedInset: hasIcon ? 48 : 40,
            iconWidth: hasIcon ? 22 : 0, verticalInset: 32
        )
    }

    static func text(_ label: String, verticalInset: CGFloat = 0) -> EntryControl {
        EntryControl(label: label, verticalInset: verticalInset)
    }

    static func link(_ label: String) -> EntryControl {
        EntryControl(label: label, isLink: true)
    }

    static let back = EntryControl(label: "返回", fixedInset: 8, iconWidth: 18)

    func neededSize(frameWidth: CGFloat) -> (lines: Int, height: CGFloat) {
        let traits = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let metrics = UIFontMetrics(forTextStyle: .body)
        let font = UIFont.systemFont(ofSize: metrics.scaledValue(for: 17, compatibleWith: traits), weight: weight)
        let width = frameWidth - fixedInset - metrics.scaledValue(for: iconWidth, compatibleWith: traits)
        let bounds = ((rendered ?? label) as NSString).boundingRect(
            with: CGSize(width: max(width, 0) + 1, height: .greatestFiniteMagnitude),
            options: .usesLineFragmentOrigin, attributes: [.font: font], context: nil
        )
        let lines = max(1, Int((bounds.height / font.lineHeight).rounded()))
        // 每行讓 2pt：SwiftUI 與 UIKit 的行高捨入不同，截掉一整行的差距遠大於此。
        return (lines, CGFloat(lines) * (font.lineHeight - 2) + verticalInset)
    }
}

private extension EntryFlowTruncationUITests {
    static let pages: [EntryPage] = [
        EntryPage(screen: .welcome, controls: [
            // Google 鈕自成版面：左右內距 12、兩個 20pt 的 G 標佔位、兩段 12pt 間距、上下 10。
            EntryControl(
                label: "透過 Google 帳戶繼續操作", rendered: "透過 Google 帳\u{2060}戶繼\u{2060}續操\u{2060}作",
                weight: .medium, fixedInset: 48, iconWidth: 40, verticalInset: 20
            ),
            .filled("使用 Email 登入", rendered: "使用 Email 登\u{2060}入", hasIcon: true),
            .text("以帳號密碼登入", verticalInset: 24),
            .link("《使用條款》"), .link("《隱私權政策》")
        ]),
        EntryPage(screen: .passwordSignIn, controls: [.filled("登入", hasIcon: true)]),
        EntryPage(screen: .emailSignIn, controls: [.back, .filled("寄送驗證碼")]),
        EntryPage(screen: .otpVerification, controls: [
            .back, .text("重新寄一次驗證碼", verticalInset: 24), .filled("確認登入")
        ]),
        EntryPage(screen: .eulaConsent, controls: [
            .link("《使用條款》"), .link("《隱私權政策》"), .filled("我已閱讀並同意"), .text("不同意，登出")
        ]),
        EntryPage(screen: .forkViewNoFamily, controls: [
            .filled("輸入邀請碼"), .filled("我要自己建立家庭"), .text("登出")
        ]),
        // 帳號停權：底部多一組「登出／刪除帳號」，欄更高、壓縮落在別顆鈕上。
        EntryPage(
            screen: .forkViewNoFamily,
            controls: [.filled("輸入邀請碼"), .filled("我要自己建立家庭"), .text("登出"), .text("刪除帳號")],
            state: "（停權）", arguments: ["-LSEntryForkSuspended", "YES"]
        ),
        EntryPage(screen: .familyLookupFailed, controls: [.text("重試"), .text("登出")]),
        EntryPage(screen: .createFamily, controls: [.back, .filled("建立家庭")]),
        EntryPage(screen: .joinCode, controls: [.back, .filled("貼上邀請連結"), .filled("送出加入申請")]),
        EntryPage(screen: .joinWaiting, controls: [
            .filled("知道了，等通知", hasIcon: true),
            EntryControl(label: "撤回這次申請", fixedInset: 6, iconWidth: 18, verticalInset: 19)
        ])
    ]
}

// MARK: - 邀請碼頁：鍵盤開著時邀請碼欄看得到

/// LS-697：可視區放不下整段時，正在打字的欄位不能捲出去。量實際露出的範圍：`isHittable` 被釘底帶蓋住也會回 true。
@MainActor
final class JoinCodeKeyboardVisibilityUITests: XCTestCase {
    private static let ax2 = "UICTContentSizeCategoryAccessibilityL"
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"
    private static let ax4 = "UICTContentSizeCategoryAccessibilityXXL"
    private static let ax5 = "UICTContentSizeCategoryAccessibilityXXXL"
    private static let longHint = "剪貼簿裡沒看到邀請碼或連結，請確認家人傳的內容。"
    private static let shortHint = "沒有找到邀請碼"
    private static let large = "UICTContentSizeCategoryL"

    override func setUpWithError() throws {
        continueAfterFailure = true
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    func testTypedCodeStaysVisible_portrait() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        for size in [Self.ax3, Self.ax4, Self.ax5] {
            let app = typeCode(size: size, orientation: .portrait)
            assertInput(in: app, "直向 \(size)")
            assertJoinCodeActionsVisible(in: app, "直向鍵盤開著 \(size)")
            app.terminate()
        }
    }

    func testTypedCodeStaysVisible_landscape() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        for size in [Self.large, Self.ax2, Self.ax4, Self.ax5] {
            let app = typeCode(size: size, orientation: .landscapeLeft)
            assertInput(in: app, "橫向 \(size)")
            assertJoinCodeActionsVisible(in: app, "橫向鍵盤開著 \(size)")
            app.terminate()
        }
    }

    /// 方法名含 `Regular`，`list-ipad-tests.sh` 靠它把這支排進 CI `ci-ipad`。
    func testTypedCodeStaysVisible_landscapeRegular() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad（regular 寬度）版面")
        for size in [Self.ax3, Self.ax5] {
            let app = typeCode(size: size, orientation: .landscapeLeft)
            assertInput(in: app, "iPad 橫向 \(size)")
            assertJoinCodeActionsVisible(in: app, "iPad 橫向 \(size)")
            app.terminate()
        }
    }

    /// 貼上失敗的提示還在時鍵盤才升起來：系統詢問「允許貼上」會讓鍵盤先收再開，順序就是這樣。
    func testPasteFailureHint_keyboardArrivesLater_keepsInputVisible() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        assertInputVisibleWithPasteFailureHint(sizes: [Self.ax2, Self.ax3, Self.ax5], orientation: .portrait)
        assertInputVisibleWithPasteFailureHint(sizes: [Self.ax5], orientation: .landscapeLeft)
    }

    /// LS-699：鍵盤收著、完全沒捲動時，欄位與兩顆鈕就都看得到。
    func testFieldAndActionsVisibleWithoutScrolling() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            for size in [Self.large, Self.ax4, Self.ax5] {
                let app = launch(size: size)
                waitForOrientation(orientation, in: app)
                let name = "\(orientation.isLandscape ? "橫向" : "直向")鍵盤收著 \(size)"
                assertInput(in: app, name)
                assertJoinCodeActionsVisible(in: app, name)
                app.terminate()
            }
        }
    }

    /// LS-699：碼過期或打錯時鍵盤要收起來，原因整段露在返回列與按鈕之間。
    func testRejectedCode_dismissesKeyboardAndShowsReason() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        for (code, text) in [("LS011", "這組邀請碼已經過期了。"), ("LS010", "這個操作沒有成功，請確認內容後再試一次。")] {
            let app = launch(size: Self.ax5, arguments: ["-LSEntryJoinCodeError", code])
            input(in: app).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard), "鍵盤沒開")
            app.typeText("ABC234")
            app.buttons["送出加入申請"].tap()
            let reason = app.staticTexts[text]
            XCTAssertTrue(reason.waitForExistence(timeout: UITestTimeouts.standard), "\(code)：沒有說明原因")
            XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: UITestTimeouts.standard), "鍵盤沒收")
            let paste = app.buttons["貼上邀請連結"], back = app.buttons["返回"]
            let shown = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
                reason.frame.maxY <= paste.frame.minY + 1 && reason.frame.minY >= back.frame.maxY - 1
            }, object: nil)
            let result = XCTWaiter.wait(for: [shown], timeout: UITestTimeouts.standard)
            XCTAssertEqual(result, .completed, "\(code)：原因沒整段露出：\(reason.frame)、貼上 \(paste.frame)")
            keepScreenshot(of: app, "碼被拒 \(code)")
            if code == "LS011" {
                XCTAssertTrue(app.buttons["跟家人要新的"].exists, "主鈕沒換成跟家人要新的")
            } else { // 再點欄位要改碼：欄位不能捲出畫面
                scrollIntoView(input(in: app), in: app)
                input(in: app).tap()
                XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard), "鍵盤沒開")
                Thread.sleep(forTimeInterval: 1) // 等開鍵盤後的兩次捲動做完
                assertInput(in: app, "碼被拒後再點欄位")
            }
            app.terminate()
        }
    }

    func testPasteFailureHint_landscapeRegular_keepsInputVisible() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad（regular 寬度）版面")
        assertInputVisibleWithPasteFailureHint(sizes: [Self.ax3], orientation: .landscapeLeft)
    }

    // MARK: helpers

    private func assertInputVisibleWithPasteFailureHint(sizes: [String], orientation: UIDeviceOrientation) {
        XCUIDevice.shared.orientation = orientation
        for size in sizes {
            let app = launch(size: size, arguments: [
                "-LSEntryPasteboard", "沒有碼", "-LSEntryPasteFeedbackSeconds", "120"
            ])
            waitForOrientation(orientation, in: app)
            let paste = app.buttons["貼上邀請連結"]
            scrollIntoView(paste, in: app)
            paste.tap()
            // 最大兩級字級與 iPhone 橫向用短句。
            let usesShortHint = [Self.ax4, Self.ax5].contains(size)
                || (orientation.isLandscape && UIDevice.current.userInterfaceIdiom == .phone)
            let hint = app.staticTexts[usesShortHint ? Self.shortHint : Self.longHint]
            XCTAssertTrue(hint.waitForExistence(timeout: UITestTimeouts.standard), "\(size)：貼上失敗沒有提示")
            scrollIntoView(input(in: app), in: app)
            input(in: app).tap()
            XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard), "\(size)：鍵盤沒開")
            assertInput(in: app, "貼上失敗提示 \(size)")
            keepScreenshot(of: app, "貼上失敗 \(orientation.isLandscape ? "橫向" : "直向") \(size)")
            XCTAssertTrue(hint.exists, "\(size)：前提不成立，提示已經消失")
            // 跟鍵盤比，不跟主鈕比：iPad 空間不夠時提示與主鈕並排。
            XCTAssertLessThanOrEqual(hint.frame.maxY, app.keyboards.firstMatch.frame.minY, "\(size)：提示沒有露出來")
            XCTAssertGreaterThanOrEqual(hint.frame.minY, 0, "\(size)：提示上緣被切")
            app.terminate()
        }
    }

    private func launch(size: String, arguments: [String] = []) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(
            .joinCode, contentSizeCategory: size, extraLaunchArguments: ["-LSEntryScheme", "light"] + arguments
        )
        TapTargetMeasurement.assertScreenRendered(.joinCode, in: app)
        return app
    }

    private func input(in app: XCUIApplication) -> XCUIElement {
        app.otherElements["邀請碼輸入，共 6 位英數字"]
    }

    /// 鍵盤還沒開時，把元件的中心捲進返回列與主鈕之間。一次只拖一小段：橫向大字級的可視區很矮，整頁滑會滑過頭。
    private func scrollIntoView(_ element: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<15 {
            let top = app.buttons["返回"].frame.maxY
            let bottom = bottomBarTop(in: app)
            let middle = element.frame.midY
            guard middle < top + 10 || middle > bottom - 10 else { return }
            let step = min(80, (bottom - top) * 0.4) * (middle < top + 10 ? 1 : -1)
            let start = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: app.windows.firstMatch.frame.width / 3, dy: (top + bottom) / 2))
            // 放手前停一下：還在慣性捲動時，下一個點擊只會讓它停下來，不會點到欄位。
            start.press(
                forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: step)),
                withVelocity: .slow, thenHoldForDuration: 0.3
            )
        }
    }

    private func waitForOrientation(_ orientation: UIDeviceOrientation, in app: XCUIApplication) {
        let window = app.windows.firstMatch
        let rotated = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in (window.frame.width > window.frame.height) == orientation.isLandscape },
            object: nil
        )
        XCTAssertEqual(XCTWaiter.wait(for: [rotated], timeout: UITestTimeouts.standard), .completed, "方向沒轉過去")
    }

    private func typeCode(size: String, orientation: UIDeviceOrientation) -> XCUIApplication {
        XCUIDevice.shared.orientation = orientation
        let app = launch(size: size)
        waitForOrientation(orientation, in: app)
        let input = input(in: app)
        scrollIntoView(input, in: app)
        input.tap()
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: UITestTimeouts.standard), "\(size)：鍵盤沒開")
        app.typeText("AB3")
        let typed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", "A B 3"), object: input)
        XCTAssertEqual(
            XCTWaiter.wait(for: [typed], timeout: UITestTimeouts.standard), .completed, "\(size)：字沒打進去"
        )
        return app
    }

    private func assertInput(
        in app: XCUIApplication, _ name: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let input = input(in: app)
        let gap = {
            let frame = input.frame
            return min(frame.minY - app.buttons["返回"].frame.maxY, self.bottomBarTop(in: app) - frame.maxY)
        }
        let visible = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in gap() >= -1 }, object: nil)
        _ = XCTWaiter.wait(for: [visible], timeout: UITestTimeouts.standard)
        let measured = "欄位 \(input.frame)、返回 \(app.buttons["返回"].frame)、釘底帶上緣 \(bottomBarTop(in: app))"
        XCTAssertGreaterThanOrEqual(gap(), -1, "\(name)：看不到邀請碼欄。\(measured)", file: file, line: line)
        assertNoteNotCutOff(in: app, barTop: bottomBarTop(in: app), name, file: file, line: line)
    }

    /// iPhone 橫向按鈕在右欄，欄位的下界是鍵盤（收著就是畫面底）。其餘：釘底帶最上面那個元件的上緣，貼上鈕與提示整顆在主鈕上方就是釘上來了；跟著內容捲時在主鈕後面或下面，不算。
    private func bottomBarTop(in app: XCUIApplication) -> CGFloat {
        let window = app.windows.firstMatch.frame
        if UIDevice.current.userInterfaceIdiom == .phone, window.width > window.height {
            let keyboard = app.keyboards.firstMatch
            return keyboard.exists ? keyboard.frame.minY : window.maxY
        }
        let submit = app.buttons["送出加入申請"].frame
        let pinned = [app.buttons["貼上邀請連結"], app.staticTexts[Self.longHint], app.staticTexts[Self.shortHint]]
        .filter(\.exists).map(\.frame)
        .filter { $0.maxY <= submit.minY }
        return ([submit] + pinned).map(\.minY).min() ?? submit.minY
    }
}
