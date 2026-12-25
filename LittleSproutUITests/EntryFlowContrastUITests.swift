import XCTest

/// LS-685：進入流程各畫面淺／深的對比，量的是**畫出來的像素**（`ElementPixels`：元素截圖裡占最多的亮度
/// 當底，最遠的像素當字墨，要 ≥4.5:1）。深色用 `XCUIDevice.shared.appearance`，`tearDown` 還原淺色。
@MainActor
final class EntryFlowContrastUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
        XCUIDevice.shared.appearance = .light
    }

    override func tearDown() {
        XCUIDevice.shared.appearance = .light
        super.tearDown()
    }

    // MARK: - 對比（淺／深）

    func testWelcome_contrast() {
        assertReadable(.welcome) { app in [
            app.images["萌芽日記"], app.staticTexts["給家人的私密相簿"], app.staticTexts["只有你邀請的家人看得到"].firstMatch,
            appleButton(app), app.buttons["透過 Google 帳戶繼續操作"], app.buttons["使用 Email 登入"],
            app.buttons["以帳號密碼登入"], app.staticTexts["登入即表示你同意"], app.links["《使用條款》"]
        ] }
    }

    func testEmailSignIn_contrast() {
        assertReadable(.emailSignIn) { app in [
            app.buttons["返回"], app.staticTexts["用 Email 登入"], app.staticTexts["Email 地址"],
            app.staticTexts["沒有 Apple 帳號，或不方便用 Apple 登入時，用 Email 一樣可以登入。"], app.buttons["寄送驗證碼"],
            app.textFields.firstMatch
        ] }
    }

    func testOTP_contrast() {
        assertReadable(.otpVerification) { app in [
            app.buttons["返回"], app.staticTexts["輸入驗證碼"], app.staticTexts["6 位數字已寄到"],
            app.staticTexts["grandma@example.com"], app.buttons["重新寄一次驗證碼"], app.buttons["確認登入"]
        ] }
    }

    func testEULA_contrast() {
        assertReadable(.eulaConsent) { app in [
            app.staticTexts["使用條款更新"], app.staticTexts["對冒犯性內容零容忍"],
            app.staticTexts["你可以封鎖任何成員；對方不會收到通知，也不會受到任何影響。"], app.staticTexts["查看完整"],
            app.links["《隱私權政策》"], app.buttons["我已閱讀並同意"], app.buttons["不同意，登出"]
        ] }
    }

    func testFork_contrast() {
        assertReadable(.forkViewNoFamily) { app in [
            app.staticTexts["我有邀請碼"], app.buttons["輸入邀請碼"], app.buttons["我要自己建立家庭"],
            app.staticTexts["之後也可以再建立或加入其他家庭。"], app.buttons["登出"]
        ] }
    }

    func testCreateFamily_contrast() {
        assertReadable(.createFamily) { app in [
            app.buttons["返回"], app.staticTexts["家庭名稱"],
            app.staticTexts["建立後你會是這個家庭的管理者，可以邀請家人、管理內容。"], app.buttons["建立家庭"],
            app.textFields.firstMatch
        ] }
    }

    func testJoinCode_contrast() {
        assertReadable(.joinCode) { app in [
            app.buttons["返回"], app.staticTexts["輸入邀請碼"],
            app.otherElements["邀請碼輸入，共 6 位英數字"], app.staticTexts["英文字母不分大小寫"],
            app.buttons["改用貼上邀請連結"], app.buttons["送出加入申請"]
        ] }
    }

    // MARK: - 匯入流程文字鈕（#681 R2 N2）

    func testImportTextButtons_useAccent() {
        for (screen, label) in [
            (TapTargetGateScreenName.importProgressDefault, "取消匯入"), (.importSummaryWithFailures, "完成")
        ] {
            let app = launch(screen)
            let button = app.buttons[label].firstMatch
            guard let ink = ElementPixels(button)?.farthestFromBackground else {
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

    private func launch(_ screen: TapTargetGateScreenName) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(screen)
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
    }

    /// 官方 `.continue` 鈕的標籤由系統給（zh-Hant：「透過 Apple 繼續」，空白寫法不固定）。
    private func appleButton(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label MATCHES %@", "透過\\s?Apple\\s?繼續")).firstMatch
    }

    private func assertReadable(
        _ screen: TapTargetGateScreenName, file: StaticString = #filePath, line: UInt = #line,
        elements: (XCUIApplication) -> [XCUIElement]
    ) {
        for appearance in [XCUIDevice.Appearance.light, .dark] {
            XCUIDevice.shared.appearance = appearance
            let app = launch(screen)
            let scheme = appearance == .dark ? "深" : "淺"
            // 模擬器偶爾沒有真的切到深色（量到淺色還照樣綠）：先確認左緣那條畫布的亮度對得上再量。
            let canvas = app.screenshot().image
            let strip = CGRect(x: 2, y: canvas.size.height * 0.3, width: 6, height: canvas.size.height * 0.3)
            let luminance = ElementPixels(canvas, in: strip)?.background ?? -1
            XCTAssertTrue(
                appearance == .dark ? (0..<0.05).contains(luminance) : luminance > 0.8,
                "\(screen.rawValue)（\(scheme)）畫布亮度 \(luminance) 不是這個外觀——以下對比量的不是\(scheme)色",
                file: file, line: line
            )
            for element in elements(app) {
                XCTAssertTrue(
                    element.waitForExistence(timeout: UITestTimeouts.standard), "找不到 \(element)",
                    file: file, line: line
                )
                let attachment = XCTAttachment(screenshot: element.screenshot())
                attachment.name = "\(screen.rawValue)-\(scheme)-\(element.label)"
                add(attachment)
                let ratio = ElementPixels(element)?.bestContrast ?? 0
                XCTAssertGreaterThanOrEqual(
                    ratio, 4.5,
                    "\(screen.rawValue)（\(scheme)）「\(element.label)」對比 \(String(format: "%.2f", ratio)):1",
                    file: file, line: line
                )
            }
            app.terminate()
        }
    }
}
