import XCTest

@MainActor
extension XCUIApplication {
    /// 官方 `.continue` 鈕的標籤由系統給（zh-Hant：「透過 Apple 繼續」，空白寫法不固定）。
    var appleSignInButton: XCUIElement {
        buttons.matching(NSPredicate(format: "label MATCHES %@", "透過\\s?Apple\\s?繼續")).firstMatch
    }
}

/// LS-685：進入流程照柔粉提案重做版面後的結構與淺／深對比測試。畫面經 `TapTargetGateHarness` 直接啟動
/// （`.preview()` store，不打網路）。同一畫面的淺色結構與對比共用一次啟動（CI 分片時間）；外觀由啟動參數
/// `-LSEntryScheme` 指定。
@MainActor
final class EntryFlowUITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"
    private static let ax5 = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
    }

    // MARK: - 版面結構（稿面由上而下的順序與釘底帶）＋淺／深對比

    func testWelcome_layoutAndContrast() {
        let app = launch(.welcome)
        assertReadable(welcomeTexts(app), dark: false, screen: .welcome, in: app)
        let apple = app.appleSignInButton
        let google = app.buttons["透過 Google 帳戶繼續操作"]
        let email = app.buttons["使用 Email 登入"]
        assertTopToBottom([
            app.images["祖母抱著嬰兒在晨光中的合照"], app.images["萌芽日記"], app.staticTexts["給家人的私密相簿"],
            app.staticTexts["只有你邀請的家人看得到"].firstMatch, apple, google, email, app.buttons["以帳號密碼登入"],
            app.staticTexts["登入即表示你同意"], app.links["《使用條款》"]
        ])
        XCTAssertEqual(apple.frame.width, google.frame.width, accuracy: 1, "三顆登入鈕同寬")
        XCTAssertEqual(email.frame.width, google.frame.width, accuracy: 1, "三顆登入鈕同寬")
        for element in [apple, google, email, app.links["《使用條款》"], app.links["《隱私權政策》"]] {
            XCTAssertGreaterThanOrEqual(element.frame.height, 44, "「\(element.label)」命中區 <44pt")
        }
        assertLandscapePhotoKeepsFaceRatio(app.images["祖母抱著嬰兒在晨光中的合照"])
        assertDarkReadable(.welcome, welcomeTexts)
    }

    func testEmailSignIn_layoutAndContrast() {
        let app = launch(.emailSignIn)
        assertReadable(emailSignInTexts(app), dark: false, screen: .emailSignIn, in: app)
        let submit = app.buttons["寄送驗證碼"]
        let note = app.staticTexts["沒有 Apple 帳號，或不方便用 Apple 登入時，用 Email 一樣可以登入。"]
        assertTopToBottom([
            app.buttons["返回"], app.staticTexts["用 Email 登入"], app.staticTexts["Email 地址"],
            app.textFields.firstMatch, note, submit
        ])
        assertPinnedBottom(submit, above: note, in: app)
        assertDarkReadable(.emailSignIn, emailSignInTexts)
    }

    func testOTP_layoutAndContrast() {
        let app = launch(.otpVerification)
        assertReadable(otpVerificationTexts(app), dark: false, screen: .otpVerification, in: app)
        let resend = app.buttons["重新寄一次驗證碼"]
        let submit = app.buttons["確認登入"]
        assertTopToBottom([
            app.buttons["返回"], app.staticTexts["輸入驗證碼"], app.staticTexts["6 位數字已寄到"],
            app.staticTexts["grandma@example.com"],
            app.otherElements.matching(identifier: "qa.otp.codeField").firstMatch,
            app.staticTexts["驗證碼 1 小時內有效。找不到信時，請看一下垃圾郵件匣。"], resend, submit
        ])
        // 重寄在內容區，不跟主鈕擠在釘底帶（稿 `QzTQi` y=436 vs `qSH1X` y=748）。
        assertPinnedBottom(submit, above: resend, in: app)
        let reply = app.staticTexts["還要再填 6 個數字"]
        XCTAssertFalse(reply.exists, "還沒按送出時不催碼數")
        submit.tap()
        XCTAssertTrue(reply.waitForExistence(timeout: UITestTimeouts.standard), "未滿 6 碼就按「確認登入」要回話")
        resend.tap()
        XCTAssertTrue(reply.waitForNonExistence(timeout: UITestTimeouts.standard), "重寄之後不催碼數")
        assertDarkReadable(.otpVerification, otpVerificationTexts)
    }

    func testEULA_layoutAndContrast() {
        let app = launch(.eulaConsent)
        assertReadable(eulaConsentTexts(app), dark: false, screen: .eulaConsent, in: app)
        let terms = app.links["《使用條款》"]
        let agree = app.buttons["我已閱讀並同意"]
        assertTopToBottom([
            app.staticTexts["使用條款更新"], app.staticTexts["對冒犯性內容零容忍"], terms, agree,
            app.buttons["不同意，登出"]
        ])
        XCTAssertLessThanOrEqual(agree.frame.minY - terms.frame.maxY, 24, "法務列要緊貼在同意鈕上方（釘底帶）")
        XCTAssertGreaterThanOrEqual(terms.frame.height, 44, "法務連結命中區 <44pt")
        assertDarkReadable(.eulaConsent, eulaConsentTexts)
    }

    /// LS-511 D2a：卡片本身不可點，只有卡內的「輸入邀請碼」鈕會導頁。
    func testFork_layoutCardButtonAndContrast() {
        let app = launch(.forkViewNoFamily)
        assertReadable(forkViewNoFamilyTexts(app), dark: false, screen: .forkViewNoFamily, in: app)
        let cardTitle = app.staticTexts["我有邀請碼"]
        let join = app.buttons["輸入邀請碼"]
        let create = app.buttons["我要自己建立家庭"]
        let signOut = app.buttons["登出"]
        assertTopToBottom([
            app.images["家人在客廳裡團聚的合照"], cardTitle, join, create,
            app.staticTexts["之後也可以再建立或加入其他家庭。"], signOut
        ])
        XCTAssertGreaterThan(signOut.frame.minY, app.windows.firstMatch.frame.height * 0.8, "「登出」釘在底部")

        cardTitle.tap()
        // uitest-wait-ok: 反向斷言，視窗期內不得出現下一頁
        XCTAssertFalse(
            app.buttons["送出加入申請"].waitForExistence(timeout: 2), "點卡片標題不該導頁（D2a：卡內獨立按鈕）"
        )
        app.images["家人在客廳裡團聚的合照"].tap()
        // uitest-wait-ok: 反向斷言，視窗期內不得出現下一頁
        XCTAssertFalse(app.buttons["送出加入申請"].waitForExistence(timeout: 2), "點卡片照片不該導頁（D2a）")
        join.tap()
        XCTAssertTrue(app.buttons["送出加入申請"].waitForExistence(timeout: UITestTimeouts.standard), "卡內「輸入邀請碼」鈕要進邀請碼頁")
        assertDarkReadable(.forkViewNoFamily, forkViewNoFamilyTexts)
    }

    /// `D6cYC`：大字級藏家人照片、「登出」接在捲動內容末端。
    func testFork_accessibility3_hidesPhotoAndKeepsSignOutInContent() {
        let app = launch(.forkViewNoFamily, size: Self.ax3)
        XCTAssertFalse(app.images["家人在客廳裡團聚的合照"].exists, "AX3 應藏家人照片")
        assertTopToBottom([
            app.buttons["輸入邀請碼"], app.buttons["我要自己建立家庭"],
            app.staticTexts["之後也可以再建立或加入其他家庭。"], app.buttons["登出"]
        ])
    }

    func testCreateFamily_layoutAndContrast() {
        let app = launch(.createFamily)
        assertReadable(createFamilyTexts(app), dark: false, screen: .createFamily, in: app)
        let hint = app.staticTexts["家人加入後會看到這個名稱，之後可以再改。"]
        let footnote = app.staticTexts["建立後你會是這個家庭的管理者，可以邀請家人、管理內容。"]
        let submit = app.buttons["建立家庭"]
        assertTopToBottom([app.buttons["返回"], app.textFields.firstMatch, hint, footnote, submit])
        assertPinnedBottom(submit, above: hint, in: app)
        XCTAssertLessThanOrEqual(submit.frame.minY - footnote.frame.maxY, 48, "結果說明要貼在送出鈕上方")
        assertDarkReadable(.createFamily, createFamilyTexts)
    }

    func testJoinCode_layoutAndContrast() {
        let app = launch(.joinCode)
        assertReadable(joinCodeTexts(app), dark: false, screen: .joinCode, in: app)
        let paste = app.buttons["貼上邀請連結"]
        let submit = app.buttons["送出加入申請"]
        let code = app.otherElements["邀請碼輸入，共 6 位英數字"]
        assertTopToBottom([
            app.buttons["返回"], app.staticTexts["輸入邀請碼"], code, app.staticTexts["英文字母不分大小寫"],
            app.staticTexts["送出後家人會收到通知，他核准你就進得來。"], paste, submit
        ])
        assertPinnedBottom(paste, above: app.staticTexts["送出後家人會收到通知，他核准你就進得來。"], in: app)
        let reply = app.staticTexts["還要再填 6 個字"]
        XCTAssertFalse(reply.exists, "還沒輸入也沒按送出時不催字數（稿面預設態）")
        submit.tap()
        XCTAssertTrue(reply.waitForExistence(timeout: UITestTimeouts.standard), "碼沒填滿就按送出要回話（按鈕不變灰）")
        assertDarkReadable(.joinCode, joinCodeTexts)
    }

    // MARK: - helpers

    private func launch(
        _ screen: TapTargetGateScreenName, size: String = "UICTContentSizeCategoryL", scheme: String = "light"
    ) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(
            screen, contentSizeCategory: size, extraLaunchArguments: ["-LSEntryScheme", scheme]
        )
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
    }

    private func assertDarkReadable(
        _ screen: TapTargetGateScreenName, _ texts: (XCUIApplication) -> [XCUIElement],
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let app = launch(screen, scheme: "dark")
        assertReadable(texts(app), dark: true, screen: screen, in: app, file: file, line: line)
    }

    /// iPhone 橫向：照片框維持臉部範圍的寬高比（約 1.68），不能拉成滿版扁條把臉裁掉。
    private func assertLandscapePhotoKeepsFaceRatio(
        _ photo: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        let fitted = XCTNSPredicateExpectation(
            predicate: NSPredicate { _, _ in
                photo.frame.height > 0 && abs(photo.frame.width / photo.frame.height - 1.68) < 0.05
            },
            object: nil
        )
        XCTAssertEqual(
            XCTWaiter.wait(for: [fitted], timeout: UITestTimeouts.standard), .completed,
            "橫向照片框 \(photo.frame) 沒有維持臉部範圍比例", file: file, line: line
        )
    }

    private func assertTopToBottom(
        _ elements: [XCUIElement], file: StaticString = #filePath, line: UInt = #line
    ) {
        for element in elements {
            XCTAssertTrue(
                element.waitForExistence(timeout: UITestTimeouts.standard), "找不到 \(element)",
                file: file, line: line
            )
        }
        for (above, below) in zip(elements, elements.dropFirst()) {
            XCTAssertLessThanOrEqual(
                above.frame.maxY, below.frame.minY + 1,
                "順序不符：「\(above.label)」\(above.frame) 應在「\(below.label)」\(below.frame) 之上",
                file: file, line: line
            )
        }
    }

    /// 釘底帶：主鈕落在畫面下段，且跟上方內容拉開（不是接在內容後面流下來）。
    private func assertPinnedBottom(
        _ button: XCUIElement, above content: XCUIElement, in app: XCUIApplication,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertGreaterThan(
            button.frame.maxY, app.windows.firstMatch.frame.height * 0.85, "「\(button.label)」沒有釘在底部",
            file: file, line: line
        )
        XCTAssertGreaterThan(
            button.frame.minY - content.frame.maxY, 60, "「\(button.label)」接在內容後面、不是釘底",
            file: file, line: line
        )
    }
}

// MARK: - 各畫面要量對比的文字與圖（淺／深共用一份）

private extension EntryFlowUITests {
    func welcomeTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.images["萌芽日記"], app.staticTexts["給家人的私密相簿"], app.staticTexts["只有你邀請的家人看得到"].firstMatch,
            app.appleSignInButton, app.buttons["透過 Google 帳戶繼續操作"], app.buttons["使用 Email 登入"],
            app.buttons["以帳號密碼登入"], app.staticTexts["登入即表示你同意"], app.links["《使用條款》"]
        ]
    }

    func emailSignInTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.buttons["返回"], app.staticTexts["用 Email 登入"], app.staticTexts["Email 地址"],
            app.staticTexts["沒有 Apple 帳號，或不方便用 Apple 登入時，用 Email 一樣可以登入。"], app.buttons["寄送驗證碼"],
            app.textFields.firstMatch
        ]
    }

    func otpVerificationTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.buttons["返回"], app.staticTexts["輸入驗證碼"], app.staticTexts["6 位數字已寄到"],
            app.staticTexts["grandma@example.com"], app.buttons["重新寄一次驗證碼"], app.buttons["確認登入"]
        ]
    }

    func eulaConsentTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.staticTexts["使用條款更新"], app.staticTexts["對冒犯性內容零容忍"],
            app.staticTexts["你可以封鎖任何成員；對方不會收到通知，也不會受到任何影響。"], app.staticTexts["查看完整"],
            app.links["《隱私權政策》"], app.buttons["我已閱讀並同意"], app.buttons["不同意，登出"]
        ]
    }

    func forkViewNoFamilyTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.staticTexts["我有邀請碼"], app.buttons["輸入邀請碼"], app.buttons["我要自己建立家庭"],
            app.staticTexts["之後也可以再建立或加入其他家庭。"], app.buttons["登出"]
        ]
    }

    func createFamilyTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.buttons["返回"], app.staticTexts["家庭名稱"],
            app.staticTexts["建立後你會是這個家庭的管理者，可以邀請家人、管理內容。"], app.buttons["建立家庭"],
            app.textFields.firstMatch
        ]
    }

    func joinCodeTexts(_ app: XCUIApplication) -> [XCUIElement] {
        [
            app.buttons["返回"], app.staticTexts["輸入邀請碼"],
            app.otherElements["邀請碼輸入，共 6 位英數字"], app.staticTexts["英文字母不分大小寫"],
            app.buttons["貼上邀請連結"], app.buttons["送出加入申請"]
        ]
    }
}
