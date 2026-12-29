import XCTest

/// LS-374／LS-712：動態日記卡作者列念得出「暱稱・年齡」，一到三位寶貝 × 三種字級 × 淺深都附截圖。
@MainActor
final class DiaryCardBabyCaptionUITests: XCTestCase {
    private static let sizes = [
        ("xSmall", "UICTContentSizeCategoryXS"),
        ("L", "UICTContentSizeCategoryL"),
        ("AX3", "UICTContentSizeCategoryAccessibilityXL")
    ]
    private static let schemes = ["light", "dark"]

    func testOneChild_matrix() {
        assertMatrix(fixture: "one", spokenCaption: "小安・2 歲 3 個月")
    }

    func testTwoChildren_matrix() {
        assertMatrix(fixture: "two", spokenCaption: "小安・2 歲 3 個月、小明・8 個月大")
    }

    func testThreeChildren_matrix() {
        assertMatrix(
            fixture: "three", spokenCaption: "歐陽彥廷・2 歲 3 個月、小饅頭・1 歲 8 個月、Emma Chen・8 個月大"
        )
    }

    private func assertMatrix(
        fixture: String, spokenCaption: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        for (sizeName, size) in Self.sizes {
            for scheme in Self.schemes {
                let context = "\(fixture)-\(sizeName)-\(scheme)"
                let app = XCUIApplication()
                app.launchEnvironment["LS_TAP_TARGET_GATE_SCREEN"] = "DiaryCardBabyCaption"
                app.launchEnvironment["LS_DIARY_CARD_CAPTION_FIXTURE"] = fixture
                app.launchEnvironment["LS_DIARY_CARD_CAPTION_SCHEME"] = scheme
                app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
                app.launchWithRetry()
                // 署名＋正文 `.combine` 成的那個元素（正文固定含「溜滑梯」）。
                let card = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "label CONTAINS %@", "溜滑梯")).firstMatch
                XCTAssertTrue(card.waitForExistence(timeout: 10), "[\(context)] 日記卡沒渲染", file: file, line: line)
                let spoken = card.label
                    .replacingOccurrences(of: "\u{2060}", with: "")
                    .replacingOccurrences(of: "\u{00A0}", with: " ")
                XCTAssertTrue(
                    spoken.contains(spokenCaption),
                    "[\(context)] 卡片應念出署名「\(spokenCaption)」，實際 label：\(spoken)", file: file, line: line
                )
                let attachment = XCTAttachment(screenshot: app.screenshot())
                attachment.name = "LS-374-\(context)"
                attachment.lifetime = .keepAlways
                add(attachment)
                app.terminate()
            }
        }
    }
}
