import UIKit
import XCTest

/// LS-390／LS-406／LS-712：動態相簿卡的標題與張數，以及相簿分頁卡的「圖像」特徵。
@MainActor
final class AlbumCardImprintCaptionUITests: XCTestCase {
    private static let xSmall = "UICTContentSizeCategoryXS"
    private static let large = "UICTContentSizeCategoryL"
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"
    private static let shortLabel = "弟弟出生的第一週，8 張相片"
    private static let longLabel = "阿公阿嬤全家福二〇二六跨年夜溫馨團聚倒數紀念相片珍藏加長版本紀念冊，1 張相片"

    /// 動態相簿卡：相簿名與張數念成「弟弟出生的第一週，8 張相片」，三種字級 × 淺深都附截圖。
    func testTimelineAlbumCard_spokenTitleAndCount_matrix() {
        for scheme in ["light", "dark"] {
            for size in [Self.xSmall, Self.large, Self.ax3] {
                let app = launch(fixture: "timelineAlbum", size: size, scheme: scheme)
                assertCard(Self.shortLabel, in: app)
                attachScreenshot(app, name: "timelineAlbum-\(scheme)-\(size)")
                app.terminate()
            }
        }
    }

    func testTimelineAlbumCard_longTitle_ax3_screenshot() {
        let app = launch(fixture: "timelineAlbumLong", size: Self.ax3, scheme: "light")
        assertCard(Self.longLabel, in: app)
        attachScreenshot(app, name: "timelineAlbumLong-AX3")
    }

    func testTimelineAlbumCard_withCover_screenshot() {
        let app = launch(fixture: "timelineAlbumCover", size: Self.large, scheme: "light")
        assertCard(Self.shortLabel, in: app)
        attachScreenshot(app, name: "timelineAlbumCover-L")
    }

    /// LS-407 範圍 1（池 82a6799d）＋R2 M1：相簿 tab 首頁（真 `AlbumsView`，`AlbumsViewPopulatedState` fixture）每張卡是一顆
    /// `NavigationLink` button，VoiceOver 焦點落在 button——`.isImage` 要在 button 上才念得到（內層 `.combine` 的 trait 被吞）。
    /// 首本相簿有封面、其餘占位圖：有封面的 button 帶 image bit、占位圖的不帶。XCUI 的 `elementType` 讀不出 trait，
    /// 直接讀 accessibility traits 位元（`UIAccessibilityTraits.image`＝0x4）。
    func testAlbumsTabCards_isImageTrait_onlyWhenCoverPresent() throws {
        let app = XCUIApplication()
        app.launchEnvironment["LS_TAP_TARGET_GATE_SCREEN"] = TapTargetGateScreenName.albumsPopulatedState.rawValue
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", Self.large]
        app.launchWithRetry()
        let coverTraits = try cardButtonTraits(in: app, title: "上禮拜的動物園一日遊")
        XCTAssertTrue(
            coverTraits.contains(.image),
            "有封面的相簿卡 button 應帶 .isImage trait（VoiceOver 念「圖像」），實際 traits＝\(coverTraits.rawValue)"
        )
        let placeholderTraits = try cardButtonTraits(in: app, title: "跨年連假出遊")
        XCTAssertFalse(
            placeholderTraits.contains(.image),
            "占位圖（沒有封面）的相簿卡 button 不該帶 .isImage trait（念「圖像」會誤導），實際 traits＝\(placeholderTraits.rawValue)"
        )
    }

    // MARK: - helpers

    private func launch(fixture: String, size: String, scheme: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["LS_TAP_TARGET_GATE_SCREEN"] = TapTargetGateScreenName.photoCardBabyCaption.rawValue
        app.launchEnvironment["LS_PHOTO_CARD_CAPTION_FIXTURE"] = fixture
        app.launchEnvironment["LS_PHOTO_CARD_CAPTION_SCHEME"] = scheme
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        app.launchWithRetry()
        return app
    }

    /// 相簿卡 `NavigationLink` button（label 含相簿名）的 accessibility traits。XCUI 沒有公開 API 讀 trait，
    /// 走 element snapshot 的 `traits`（KVC）；讀不到就 fail loud，不悄悄回 0 讓「占位圖不帶 image」假綠。
    private func cardButtonTraits(in app: XCUIApplication, title: String) throws -> UIAccessibilityTraits {
        let card = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "[\(title)] 相簿卡 button 沒渲染")
        let snapshot = try XCTUnwrap(try card.snapshot() as? NSObject, "[\(title)] 讀不到 element snapshot")
        let raw = try XCTUnwrap(snapshot.value(forKey: "traits") as? UInt64, "[\(title)] snapshot 沒有 traits")
        return UIAccessibilityTraits(rawValue: raw)
    }

    private func assertCard(
        _ label: String, in app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line
    ) {
        let card = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", label)).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "動態相簿卡沒念出「\(label)」", file: file, line: line)
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "LS-390-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
