import XCTest

/// LS-712：AX3 下動態頁的標題與 composer 兩顆按鈕（加入照片、寫日記）都在、點得到、不重疊。
@MainActor
final class TimelineHeaderAX3UITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"

    func testHeaderAndComposer_ax3_hittableAndDoNotOverlap() {
        let app = TapTargetMeasurement.launch(.timelineDefaultState, contentSizeCategory: Self.ax3)
        TapTargetMeasurement.assertScreenRendered(.timelineDefaultState, in: app)

        let title = app.staticTexts["家庭動態"].firstMatch
        let buttons = [
            app.buttons[QAAccessibilityID.composerAddPhotos], app.buttons[QAAccessibilityID.composerWriteDiary]
        ]
        for element in [title] + buttons {
            XCTAssertTrue(element.waitForExistence(timeout: 10), "AX3 下標題與兩顆按鈕都應該存在")
        }
        for button in buttons {
            XCTAssertTrue(button.isHittable, "AX3 下「\(button.label)」要點得到")
        }
        assertNoOverlap([title] + buttons)
        assertNoImportEntry(in: app)
    }

    /// LS-737：首頁只有「加入照片」一個入口，空狀態說明從哪裡開始，不提匯入。
    func testEmptyState_defaultSize_guidesToComposerWithoutImport() {
        let app = TapTargetMeasurement.launch(.timelineDefaultState)
        TapTargetMeasurement.assertScreenRendered(.timelineDefaultState, in: app)

        let guidance = app.staticTexts["從一張照片、幾句話開始，\n家人都看得到。"]
        XCTAssertTrue(guidance.waitForExistence(timeout: 10), "空狀態應該說明從哪裡開始（入口就是上方的卡片）")
        assertNoImportEntry(in: app)
    }

    private func assertNoImportEntry(in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        let mentions = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", "匯入"))
        XCTAssertEqual(mentions.count, 0, "首頁不該有匯入入口或提到匯入的文字", file: file, line: line)
    }
}
