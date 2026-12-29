import XCTest

/// LS-729：登入方式畫面的解除、衝突與加上 Email 三條流程，以及大字級不破版。
@MainActor
final class SignInMethodsUITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"

    override func setUp() async throws {
        continueAfterFailure = false
    }

    func testUnlinkGoogle_confirmsThenLeavesAppleAsTheOnlyMethod() {
        let app = launch(.signInMethods)
        app.buttons["解除 Google 綁定"].tap()
        XCTAssertTrue(app.buttons["保留"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "也不能用 chen@example.com 收驗證碼登入")
        ).firstMatch.exists)

        app.buttons["解除綁定"].tap()

        XCTAssertTrue(app.buttons["綁定 Google"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["解除 Apple 綁定"].exists, "只剩一種時不能再解除")
        XCTAssertTrue(app.staticTexts["Apple 是目前唯一綁定的方式，要先再綁一種才能解除。"].exists)
    }

    func testKeep_doesNotUnlink() {
        let app = launch(.signInMethods)
        app.buttons["解除 Apple 綁定"].tap()
        XCTAssertTrue(app.buttons["保留"].waitForExistence(timeout: 5))
        app.buttons["保留"].tap()

        XCTAssertTrue(app.buttons["保留"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["解除 Apple 綁定"].exists)
    }

    func testLinkGoogleOwnedByAnotherAccount_explainsAndLinksNothing() {
        let app = launch(.signInMethodsHiddenEmail)
        app.buttons["綁定 Google"].tap()

        let title = app.staticTexts["這個 Google 帳號已經用在另一個 Sprout Day 帳號"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        app.buttons["知道了"].tap()

        XCTAssertTrue(title.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["綁定 Google"].exists)
    }

    func testAddEmail_showsItAsUsable() {
        let app = launch(.signInMethodsHiddenEmail)
        app.buttons["加上 Email"].tap()
        let field = app.textFields[QAAccessibilityID.emailField]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        field.typeText("mei@example.com")
        app.buttons["寄送驗證碼"].tap()

        let code = app.descendants(matching: .any)[QAAccessibilityID.otpCodeField]
        XCTAssertTrue(code.waitForExistence(timeout: 5))
        code.tap()
        app.typeText("123456")
        app.buttons["確認"].tap()

        XCTAssertTrue(app.buttons["加上 Email"].waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts.containing(
            NSPredicate(format: "label CONTAINS %@", "mei@example.com")
        ).firstMatch.waitForExistence(timeout: 5))
    }

    func testAX3_buttonsStayInsideScreenAndTappable() {
        for screen in [TapTargetGateScreenName.signInMethods, .signInMethodsHiddenEmail] {
            let app = launch(screen, category: Self.ax3)
            let width = app.windows.firstMatch.frame.width
            for button in app.buttons.allElementsBoundByIndex {
                XCTAssertGreaterThanOrEqual(button.frame.minX, 0, button.label)
                XCTAssertLessThanOrEqual(button.frame.maxX, width, button.label)
            }
            XCTAssertEqual(TapTargetMeasurement.violations(in: app), [])
            app.terminate()
        }
    }

    /// 大字級時確認畫面要直接看得到「解除後會失去什麼」，不必先捲動。
    func testAX3_unlinkSheetShowsConsequenceAboveButtons() {
        let app = launch(.signInMethods, category: Self.ax3)
        app.buttons["解除 Apple 綁定"].tap()
        let confirm = app.buttons["解除綁定"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        let body = app.staticTexts.containing(NSPredicate(format: "label BEGINSWITH %@", "解除後，就不能再用")).firstMatch
        XCTAssertTrue(body.waitForExistence(timeout: 5))
        XCTAssertGreaterThan(confirm.frame.minY - body.frame.minY, 150)
    }

    private func launch(
        _ screen: TapTargetGateScreenName, category: String = "UICTContentSizeCategoryL"
    ) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(screen, contentSizeCategory: category)
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
    }
}
