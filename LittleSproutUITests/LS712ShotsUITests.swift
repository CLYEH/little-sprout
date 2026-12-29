import XCTest

/// 暫時：LS-712 對稿截圖（資料全是合成的），開 PR 前移除。
@MainActor
final class LS712ShotsUITests: XCTestCase {
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
    private static let sizes = [
        "L": "UICTContentSizeCategoryL", "AX3": "UICTContentSizeCategoryAccessibilityXL",
        "AX5": "UICTContentSizeCategoryAccessibilityXXXL"
    ]

    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    func testFeedAndDetail() {
        for (size, scheme) in [("L", "light"), ("L", "dark"), ("AX3", "light"), ("AX5", "light")] {
            for landscape in isPad && size == "L" ? [false, true] : [false] {
                let app = launch("FoodFirstCardView", size, landscape, [
                    "LS_FOOD_FIRST_FIXTURE": "paper", "LS_FOOD_FIRST_SCHEME": scheme
                ])
                let name = "\(size)-\(scheme)\(landscape ? "-land" : "")"
                _ = app.staticTexts["家庭動態"].waitForExistence(timeout: 20)
                sleep(3)
                for index in 0..<(size == "L" ? 5 : 7) {
                    shot("feed-\(name)-\(index)")
                    app.swipeUp(velocity: .slow)
                }
                for _ in 0..<12 { app.swipeDown(velocity: .fast) }
                let card = app.buttons.matching(identifier: "qa.timeline.diaryCard").firstMatch
                var tries = 0
                while !(card.exists && card.isHittable), tries < 12 { app.swipeUp(velocity: .slow); tries += 1 }
                if card.exists {
                    card.tap()
                    sleep(3)
                    for index in 0..<(size == "L" ? 2 : 4) {
                        shot("detail-\(name)-\(index)")
                        app.swipeUp(velocity: .slow)
                    }
                }
                app.terminate()
            }
        }
    }

    func testEditorAndPlainDetail() {
        for (size, scheme) in [("L", "light"), ("L", "dark"), ("AX3", "light"), ("AX5", "light")] {
            for landscape in size == "L" ? [false, true] : [false] {
                let name = "\(size)-\(scheme)\(landscape ? "-land" : "")"
                for fixture in ["write", "one", "many"] {
                    let app = launch("DiaryEditorView", size, landscape, [
                        "LS_DIARY_EDITOR_FIXTURE": fixture, "LS_DIARY_EDITOR_SCHEME": scheme
                    ])
                    sleep(3)
                    if app.buttons["Cancel"].exists { app.buttons["Cancel"].firstMatch.tap(); sleep(1) }
                    for index in 0..<(size == "L" && !landscape ? 1 : 3) {
                        shot("editor-\(fixture)-\(name)-\(index)")
                        app.swipeUp(velocity: .slow)
                    }
                    app.terminate()
                }
                guard scheme == "light" else { continue }
                for screen in ["DiaryDetailView", "DiaryDetailViewWithVideo"] {
                    let app = launch(screen, size, landscape, [:])
                    sleep(2)
                    for index in 0..<3 {
                        shot("\(screen)-\(name)-\(index)")
                        app.swipeUp(velocity: .slow)
                    }
                    app.terminate()
                }
            }
        }
    }

    private func launch(
        _ screen: String, _ size: String, _ landscape: Bool, _ env: [String: String]
    ) -> XCUIApplication {
        XCUIDevice.shared.orientation = landscape ? .landscapeLeft : .portrait
        let app = XCUIApplication()
        app.launchEnvironment = env.merging(["LS_TAP_TARGET_GATE_SCREEN": screen]) { $1 }
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", Self.sizes[size] ?? ""]
        app.launchWithRetry()
        return app
    }

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "SHOT-" + name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
