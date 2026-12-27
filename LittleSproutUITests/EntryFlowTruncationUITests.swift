import XCTest

/// LS-697：進入流程各頁的按鈕與連結，在最大無障礙字級（AX5）下文字不可被截斷。
///
/// 截字不會改變 accessibility label，frame 只看得到尺寸：用同一套系統字型算出這行字在該控制項的可用寬度下
/// 要排幾行，要兩行以上而控制項裝不下就是字被截掉了。一行就排得完的不比高度：高度被壓不會讓單行字少字
/// （法務連結框 46pt、字高 57pt 時字照樣完整）。各控制項的字重與內距照產品程式抄一份——
/// 內距抄小了只會漏抓，抄大了會誤報，改版面時兩邊一起改。
/// Apple 登入鈕是系統元件，不量。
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
        EntryPage(screen: .joinCode, controls: [.back, .filled("改用貼上邀請連結"), .filled("送出加入申請")]),
        EntryPage(screen: .joinWaiting, controls: [
            .filled("知道了，等通知", hasIcon: true),
            EntryControl(label: "撤回這次申請", fixedInset: 6, iconWidth: 18, verticalInset: 19)
        ])
    ]
}
