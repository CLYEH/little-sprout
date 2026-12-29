import XCTest

@MainActor
final class LS729ShotTests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ name: String) {
        sleep(1)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func open(
        _ screen: TapTargetGateScreenName, _ size: String = "L", _ args: [String] = []
    ) -> XCUIApplication {
        let app = TapTargetMeasurement.launch(
            screen, contentSizeCategory: "UICTContentSizeCategory\(size)", extraLaunchArguments: args
        )
        TapTargetMeasurement.assertScreenRendered(screen, in: app)
        return app
    }

    func testShots() {
        for (name, size, args) in [
            ("light", "L", []), ("dark", "L", ["-LSSignInMethodsDark", "1"]), ("ax3", "AccessibilityXL", []),
            ("ax5", "AccessibilityXXXL", [])
        ] as [(String, String, [String])] {
            let app = open(.signInMethods, size, args)
            shot(app, "linked-\(name)")
            app.buttons["解除 Apple 綁定"].tap()
            _ = app.buttons["保留"].waitForExistence(timeout: 5)
            app.buttons["保留"].tap()
            _ = app.buttons["保留"].waitForNonExistence(timeout: 5)
            let google = app.buttons["解除 Google 綁定"]
            if !google.isHittable { app.swipeUp(); shot(app, "linked-bottom-\(name)") }
            google.tap()
            _ = app.buttons["保留"].waitForExistence(timeout: 5)
            shot(app, "unlink-\(name)")
            app.terminate()
        }
        for (name, size) in [("light", "L"), ("ax3", "AccessibilityXL")] {
            let app = open(.signInMethodsHiddenEmail, size)
            shot(app, "hidden-\(name)")
            if !app.buttons["綁定 Google"].isHittable { app.swipeUp() }
            app.buttons["綁定 Google"].tap()
            _ = app.buttons["知道了"].waitForExistence(timeout: 5)
            shot(app, "conflict-\(name)")
            app.buttons["知道了"].tap()
            _ = app.buttons["知道了"].waitForNonExistence(timeout: 5)
            if !app.buttons["加上 Email"].isHittable { app.swipeUp() }
            app.buttons["加上 Email"].tap()
            _ = app.textFields[QAAccessibilityID.emailField].waitForExistence(timeout: 5)
            shot(app, "email-\(name)")
            app.terminate()
        }
        let app = open(.settings)
        app.swipeUp()
        app.swipeUp()
        shot(app, "settings")
    }
}
