import XCTest

/// LS-712：「加入照片／寫日記」編輯頁。
@MainActor
final class DiaryEditorUITests: XCTestCase {
    private static let ax5 = "UICTContentSizeCategoryAccessibilityXXXL"

    /// 還沒寫字按「分享給家人」：就地提示、不送出；內容不會不見。
    func testShareWithoutWords_showsHint() {
        let app = launch(fixture: "write")
        app.buttons["分享給家人"].tap()
        XCTAssertTrue(app.staticTexts["還沒寫內容，加幾個字再分享吧。"].waitForExistence(timeout: 5))
    }

    /// 從「加入照片」進來會自動開相片選擇器，蓋住編輯頁。
    func testAddPhotosEntry_opensPickerAutomatically() {
        let app = launch(fixture: "photos")
        let share = app.buttons["分享給家人"]
        XCTAssertTrue(share.waitForExistence(timeout: 10))
        let covered = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isHittable == false"), object: share)
        XCTAssertEqual(XCTWaiter().wait(for: [covered], timeout: 15), .completed, "選擇器應該自動打開")
    }

    /// 選了照片：計數、移除、日期與寶貝按鈕都在；移除後數字跟著變。
    func testManyPhotos_removeSelected() {
        let app = launch(fixture: "many")
        XCTAssertTrue(app.staticTexts["已選 6 張，最多 20 張"].waitForExistence(timeout: 10))
        app.buttons["移除所選 1 張"].tap()
        XCTAssertTrue(app.staticTexts["已選 5 張，最多 20 張"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons[QAAccessibilityID.diaryDateChip].exists)
        XCTAssertTrue(app.buttons[QAAccessibilityID.diaryChildChip].exists)
    }

    /// 最大字級：每顆按鈕捲得到、點得到、夠大。
    func testLargestType_buttonsReachable() {
        let app = launch(fixture: "one", size: Self.ax5)
        for button in [
            app.buttons["取消"], app.buttons["再加入"], app.buttons[QAAccessibilityID.diaryChildChip],
            app.buttons[QAAccessibilityID.diaryDateChip], app.buttons["分享給家人"]
        ] {
            XCTAssertTrue(button.waitForExistence(timeout: 10), "找不到 \(button)")
            var attempts = 0
            while !button.isHittable, attempts < 8 {
                app.swipeUp(velocity: .slow)
                attempts += 1
            }
            XCTAssertTrue(button.isHittable, "最大字級下捲不到「\(button.label)」")
            XCTAssertGreaterThanOrEqual(button.frame.height, 44, "「\(button.label)」不到 44pt")
        }
    }

    /// 手指從照片上開始滑，整頁照樣要能捲動。
    func testSwipeStartingOnPhotos_scrollsPage() {
        let app = launch(fixture: "many", size: Self.ax5)
        let photo = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "照片，第 1 張")).firstMatch
        XCTAssertTrue(photo.waitForExistence(timeout: 10))
        let before = photo.frame.minY
        let start = photo.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.05, thenDragTo: start.withOffset(CGVector(dx: 0, dy: -220)), withVelocity: .slow,
            thenHoldForDuration: 0.1
        )
        XCTAssertLessThan(photo.frame.minY, before - 60, "從照片往上滑，整頁應該跟著捲動")
    }

    func testHoldAndDrag_reordersPhotos() {
        let app = launch(fixture: "many")
        let selected = app.buttons.matching(NSPredicate(format: "label ENDSWITH %@", "已選取")).firstMatch
        XCTAssertTrue(selected.waitForExistence(timeout: 10))
        XCTAssertTrue(selected.label.contains("第 2 張"), "種子選了第 2 張，實際：\(selected.label)")
        let start = selected.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.press(
            forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: -120, dy: 0)), withVelocity: .slow,
            thenHoldForDuration: 0.2
        )
        XCTAssertTrue(selected.label.contains("第 1 張"), "按住往左拖一格應變成第 1 張，實際：\(selected.label)")
    }

    private func launch(fixture: String, size: String = "UICTContentSizeCategoryL") -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["LS_TAP_TARGET_GATE_SCREEN"] = TapTargetGateScreenName.diaryEditor.rawValue
        app.launchEnvironment["LS_DIARY_EDITOR_FIXTURE"] = fixture
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        app.launchWithRetry()
        return app
    }
}
