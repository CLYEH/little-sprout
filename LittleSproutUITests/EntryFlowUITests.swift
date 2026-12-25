import XCTest

@MainActor
extension XCUIApplication {
    /// 官方 `.continue` 鈕的標籤由系統給（zh-Hant：「透過 Apple 繼續」，空白寫法不固定）。
    var appleSignInButton: XCUIElement {
        buttons.matching(NSPredicate(format: "label MATCHES %@", "透過\\s?Apple\\s?繼續")).firstMatch
    }
}

/// LS-685：進入流程照柔粉提案重做版面後的結構測試（對比測試在 `EntryFlowContrastUITests`）。畫面經 `TapTargetGateHarness` 直接啟動
/// （`.preview()` store，不打網路）。
@MainActor
final class EntryFlowUITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"
    private static let ax5 = "UICTContentSizeCategoryAccessibilityXXXL"

    override func setUpWithError() throws {
        continueAfterFailure = true
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "iPhone（compact）版面")
    }

    // MARK: - 版面結構（稿面由上而下的順序與釘底帶）

    func testWelcome_layout() {
        let app = launch(.welcome)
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
    }

    func testEmailSignIn_layout() {
        let app = launch(.emailSignIn)
        let submit = app.buttons["寄送驗證碼"]
        let note = app.staticTexts["沒有 Apple 帳號，或不方便用 Apple 登入時，用 Email 一樣可以登入。"]
        assertTopToBottom([
            app.buttons["返回"], app.staticTexts["用 Email 登入"], app.staticTexts["Email 地址"],
            app.textFields.firstMatch, note, submit
        ])
        assertPinnedBottom(submit, above: note, in: app)
    }

    func testOTP_layout() {
        let app = launch(.otpVerification)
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
    }

    func testEULA_layout() {
        let app = launch(.eulaConsent)
        let terms = app.links["《使用條款》"]
        let agree = app.buttons["我已閱讀並同意"]
        assertTopToBottom([
            app.staticTexts["使用條款更新"], app.staticTexts["對冒犯性內容零容忍"], terms, agree,
            app.buttons["不同意，登出"]
        ])
        XCTAssertLessThanOrEqual(agree.frame.minY - terms.frame.maxY, 24, "法務列要緊貼在同意鈕上方（釘底帶）")
        XCTAssertGreaterThanOrEqual(terms.frame.height, 44, "法務連結命中區 <44pt")
    }

    /// LS-511 D2a：卡片本身不可點，只有卡內的「輸入邀請碼」鈕會導頁。
    func testFork_layoutAndCardButton() {
        let app = launch(.forkViewNoFamily)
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

    func testCreateFamily_layout() {
        let app = launch(.createFamily)
        let hint = app.staticTexts["家人加入後會看到這個名稱，之後可以再改。"]
        let footnote = app.staticTexts["建立後你會是這個家庭的管理者，可以邀請家人、管理內容。"]
        let submit = app.buttons["建立家庭"]
        assertTopToBottom([app.buttons["返回"], app.textFields.firstMatch, hint, footnote, submit])
        assertPinnedBottom(submit, above: hint, in: app)
        XCTAssertLessThanOrEqual(submit.frame.minY - footnote.frame.maxY, 48, "結果說明要貼在送出鈕上方")
    }

    func testJoinCode_layout() {
        let app = launch(.joinCode)
        let paste = app.buttons["改用貼上邀請連結"]
        let submit = app.buttons["送出加入申請"]
        let code = app.otherElements["邀請碼輸入，共 6 位英數字"]
        assertTopToBottom([
            app.buttons["返回"], app.staticTexts["輸入邀請碼"], code, app.staticTexts["英文字母不分大小寫"],
            app.staticTexts["送出後家人會收到通知，他核准你就進得來。"], paste, submit
        ])
        assertPinnedBottom(submit, above: paste, in: app)
        let reply = app.staticTexts["還要再填 6 個字"]
        XCTAssertFalse(reply.exists, "還沒輸入也沒按送出時不催字數（稿面預設態）")
        submit.tap()
        XCTAssertTrue(reply.waitForExistence(timeout: UITestTimeouts.standard), "碼沒填滿就按送出要回話（按鈕不變灰）")
    }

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
        edge.press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)))
        XCTAssertTrue(title.waitForNonExistence(timeout: UITestTimeouts.standard), "邊緣右滑返回要保留")
    }

    // MARK: - 最大字級不重疊、不超出畫面

    func testLargestTextSize_contentDoesNotOverlap() {
        let screens: [(TapTargetGateScreenName, (XCUIApplication) -> [XCUIElement])] = [
            (.welcome, { [$0.images["萌芽日記"], $0.staticTexts["給家人的私密相簿"], $0.appleSignInButton,
                          $0.buttons["透過 Google 帳戶繼續操作"], $0.buttons["使用 Email 登入"],
                          $0.links["《使用條款》"], $0.links["《隱私權政策》"]] }),
            (.emailSignIn, { [$0.staticTexts["用 Email 登入"], $0.staticTexts["Email 地址"], $0.textFields.firstMatch] }),
            (.otpVerification, { [$0.staticTexts["輸入驗證碼"], $0.staticTexts["6 位數字已寄到"],
                                  $0.staticTexts["grandma@example.com"], $0.buttons["重新寄一次驗證碼"]] }),
            (.eulaConsent, { [$0.staticTexts["使用條款更新"], $0.staticTexts["對冒犯性內容零容忍"],
                              $0.links["《使用條款》"], $0.links["《隱私權政策》"]] }),
            (.forkViewNoFamily, { [$0.staticTexts["我有邀請碼"], $0.buttons["輸入邀請碼"],
                                   $0.buttons["我要自己建立家庭"], $0.buttons["登出"]] }),
            (.createFamily, { [$0.staticTexts["家庭名稱"], $0.textFields.firstMatch] }),
            (.joinCode, { [$0.staticTexts["邀請碼輸入，共 6 位英數字"].exists
                ? $0.staticTexts["邀請碼輸入，共 6 位英數字"] : $0.otherElements["邀請碼輸入，共 6 位英數字"],
                           $0.staticTexts["英文字母不分大小寫"], $0.buttons["改用貼上邀請連結"]] })
        ]
        for (screen, elements) in screens {
            let app = launch(screen, size: Self.ax5)
            let width = app.windows.firstMatch.frame.width
            let list = elements(app)
            for element in list {
                XCTAssertTrue(
                    element.waitForExistence(timeout: UITestTimeouts.standard),
                    "\(screen.rawValue) AX5：找不到 \(element)"
                )
                XCTAssertGreaterThanOrEqual(element.frame.minX, 0, "\(screen.rawValue)「\(element.label)」超出左緣")
                XCTAssertLessThanOrEqual(element.frame.maxX, width, "\(screen.rawValue)「\(element.label)」超出右緣")
            }
            for (index, first) in list.enumerated() {
                for second in list.dropFirst(index + 1) {
                    XCTAssertFalse(
                        first.frame.insetBy(dx: 1, dy: 1).intersects(second.frame.insetBy(dx: 1, dy: 1)),
                        "\(screen.rawValue) AX5：「\(first.label)」與「\(second.label)」重疊"
                    )
                }
            }
            app.terminate()
        }
    }

    /// 沒有導覽列的三頁捲動後，狀態列那一條只能是畫布色（不能看到捲上去的內容）。
    func testLargestTextSize_scrolledContentStaysBelowStatusBar() {
        for screen in [TapTargetGateScreenName.welcome, .forkViewNoFamily, .eulaConsent] {
            let app = launch(screen, size: Self.ax5)
            for step in 1...3 {
                app.swipeUp(velocity: .slow)
                let shot = app.screenshot().image
                // 中段那一塊避開左邊的時間與右邊的電量。
                let strip = CGRect(x: shot.size.width * 0.3, y: 0, width: shot.size.width * 0.35, height: 44)
                let contrast = ElementPixels(shot, in: strip)?.bestContrast ?? 0
                XCTAssertEqual(
                    contrast, 1, accuracy: 0.05,
                    "\(screen.rawValue) AX5 第 \(step) 次捲動後，內容疊進狀態列（對比 \(contrast)）"
                )
            }
            app.terminate()
        }
    }

    // MARK: - helpers

    private func launch(
        _ screen: TapTargetGateScreenName, size: String = "UICTContentSizeCategoryL"
    ) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(screen, contentSizeCategory: size)
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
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

/// 元素截圖的像素：占最多的亮度當底色，離它最遠的像素當字墨。四邊內縮 4pt，不把外框當字。
struct ElementPixels {
    struct RGB: CustomStringConvertible {
        let red: UInt8
        let green: UInt8
        let blue: UInt8

        var luminance: Double {
            func linear(_ value: UInt8) -> Double {
                let channel = Double(value) / 255
                return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }

        var description: String { String(format: "#%02X%02X%02X", red, green, blue) }
    }

    private var pixels: [RGB] = []
    private(set) var background = 0.0

    /// 元素截圖，四邊內縮 4pt。
    @MainActor
    init?(_ element: XCUIElement) {
        guard element.exists else { return nil }
        let shot = element.screenshot().image
        self.init(shot, in: CGRect(origin: .zero, size: shot.size).insetBy(dx: 4, dy: 4))
    }

    /// `rect` 以 point 為單位。
    init?(_ shot: UIImage, in rect: CGRect) {
        let pixelRect = rect.applying(CGAffineTransform(scaleX: shot.scale, y: shot.scale)).integral
        guard pixelRect.width > 0, pixelRect.height > 0,
              let cropped = shot.cgImage?.cropping(to: pixelRect),
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        var bytes = [UInt8](repeating: 0, count: cropped.width * cropped.height * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: cropped.width, height: cropped.height, bitsPerComponent: 8,
                bytesPerRow: cropped.width * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
            return true
        }
        guard drawn else { return nil }
        pixels = stride(from: 0, to: bytes.count, by: 4).map {
            RGB(red: bytes[$0], green: bytes[$0 + 1], blue: bytes[$0 + 2])
        }
        var histogram = [Int: Int]()
        for pixel in pixels {
            histogram[Int(pixel.luminance * 100), default: 0] += 1
        }
        guard let mode = histogram.max(by: { $0.value < $1.value })?.key else { return nil }
        let inMode = pixels.map(\.luminance).filter { Int($0 * 100) == mode }
        background = inMode.reduce(0, +) / Double(inMode.count)
    }

    private func contrast(_ luminance: Double) -> Double {
        (max(luminance, background) + 0.05) / (min(luminance, background) + 0.05)
    }

    var farthestFromBackground: RGB? {
        pixels.max { contrast($0.luminance) < contrast($1.luminance) }
    }

    var bestContrast: Double {
        farthestFromBackground.map { contrast($0.luminance) } ?? 1
    }
}
