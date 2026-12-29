import XCTest

/// LS-727：有家人等待核准時，「設定」分頁與「邀請家人」列要看得到，處理完就消掉。
/// harness 的假後端沒有有效的邀請碼，所以這裡同時鎖住「碼過期後待審清單仍看得到」。
@MainActor
final class PendingJoinRequestUITests: XCTestCase {
    private let ax5 = "UICTContentSizeCategoryAccessibilityXXXL"

    private func launch(pending: Int, size: String = "UICTContentSizeCategoryL") -> XCUIApplication {
        let app = TapTargetMeasurement.launch(
            .sectionTabView, contentSizeCategory: size, extraLaunchArguments: ["-LSPendingJoinRequests", "\(pending)"]
        )
        TapTargetMeasurement.assertScreenRendered(.sectionTabView, in: app)
        return app
    }

    private func waitForValue(_ value: String, of element: XCUIElement, line: UInt = #line) {
        let expectation = XCTNSPredicateExpectation(
            predicate: value.isEmpty
                ? NSPredicate(format: "value == nil OR value == ''") : NSPredicate(format: "value == %@", value),
            object: element
        )
        XCTAssertEqual(
            XCTWaiter().wait(for: [expectation], timeout: 10), .completed, "「設定」分頁的值應為「\(value)」", line: line
        )
    }

    func testIndicatorLeadsToRequestAndClearsAfterApproval() {
        let app = launch(pending: 1)
        let settingsTab = app.buttons["設定"]
        waitForValue("1 位家人等你核准", of: settingsTab)

        settingsTab.tap()
        let row = app.buttons[QAAccessibilityID.settingsInviteRow]
        XCTAssertTrue(row.waitForHittable(timeout: 10))
        XCTAssertTrue(row.label.contains("1 位家人等你核准"), "「邀請家人」列應說明有幾位在等：\(row.label)")

        row.tap()
        let approve = app.buttons["核准，讓阿公加入"]
        XCTAssertTrue(approve.waitForHittable(timeout: 10), "點進去第一屏就要能處理，不論邀請碼是否還有效")
        approve.tap()
        XCTAssertTrue(approve.waitForNonExistence(timeout: 10))

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(row.waitForHittable(timeout: 10))
        XCTAssertFalse(row.label.contains("等你核准"), "核准後提示要消掉：\(row.label)")
        waitForValue("", of: settingsTab)
    }

    func testNoIndicatorWithoutPendingRequests() {
        let app = launch(pending: 0)
        app.buttons["設定"].tap()
        let row = app.buttons[QAAccessibilityID.settingsInviteRow]
        XCTAssertTrue(row.waitForHittable(timeout: 10))
        XCTAssertEqual(row.label, "邀請家人")
    }

    func testRowStaysOnScreenAtLargestTextSize() {
        let app = launch(pending: 2, size: ax5)
        waitForValue("2 位家人等你核准", of: app.buttons["設定"])
        app.buttons["設定"].tap()
        let row = app.buttons[QAAccessibilityID.settingsInviteRow]
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        XCTAssertGreaterThanOrEqual(row.frame.minX, 0)
        XCTAssertLessThanOrEqual(row.frame.maxX, app.windows.firstMatch.frame.width)
    }
}
