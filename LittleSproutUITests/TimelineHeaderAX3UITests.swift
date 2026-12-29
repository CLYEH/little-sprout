import XCTest

/// LS-712：AX3 下動態頁的標題與 composer 三顆按鈕（加入照片、寫日記、匯入舊照片）都在、點得到、不重疊。
@MainActor
final class TimelineHeaderAX3UITests: XCTestCase {
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"

    func testHeaderAndComposer_ax3_hittableAndDoNotOverlap() {
        let app = TapTargetMeasurement.launch(.timelineDefaultState, contentSizeCategory: Self.ax3)
        TapTargetMeasurement.assertScreenRendered(.timelineDefaultState, in: app)

        let title = app.staticTexts["家庭動態"].firstMatch
        let buttons = [
            app.buttons[QAAccessibilityID.composerAddPhotos], app.buttons[QAAccessibilityID.composerWriteDiary],
            app.buttons[QAAccessibilityID.timelineImportPhotos]
        ]
        for element in [title] + buttons {
            XCTAssertTrue(element.waitForExistence(timeout: 10), "AX3 下標題與三顆按鈕都應該存在")
        }
        for button in buttons {
            XCTAssertTrue(button.isHittable, "AX3 下「\(button.label)」要點得到")
        }
        assertNoOverlap([title] + buttons)
    }
}
