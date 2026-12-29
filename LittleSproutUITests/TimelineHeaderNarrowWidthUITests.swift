import XCTest

/// LS-343／LS-712：窄機（390／375pt）的動態頁，「匯入舊照片」「加入照片」「寫日記」都要維持單行橫排，
/// 不能被壓成一字一行的直排橢圓（iPhone 12 Pro 實機回報過）。
@MainActor
final class TimelineHeaderNarrowWidthUITests: XCTestCase {
    /// `ImportEntryButton`／`createMemoryButton` 的最小點擊區都是 `.frame(minHeight: 48)`
    /// （見兩者文件註解），單行文字視覺高度落在 30–40pt 之間。上限抓 60pt：遠高於任何單行 pill
    /// 的實際高度，又遠低於文字被壓成多行字（重現的直排壓縮，S／XS 下量到 89–92pt）會撐到的
    /// 高度，中間留足夠餘裕不誤判。
    private static let maxSingleLineHeight: CGFloat = 60
    private static let small = "UICTContentSizeCategoryS"
    private static let extraSmall = "UICTContentSizeCategoryXS"

    func testHeader390pt_buttonsStayHorizontalSingleLine() {
        assertButtonsNotStacked(.timelineHeaderNarrow390)
    }

    func testHeader375pt_buttonsStayHorizontalSingleLine() {
        assertButtonsNotStacked(.timelineHeaderNarrow375)
    }

    /// 決定性 mutation 覆蓋（merge-review R1 M1）：390pt＋`S`——命中重現條件。把兩顆鈕的
    /// `lineLimit(1)`／`fixedSize(horizontal:)` 拿掉重跑，本機實測轉紅（原文）：
    /// ```
    /// XCTAssertGreaterThanOrEqual failed: ("69.66666666666669") is less than
    /// ("92.33333333333331") - TimelineViewHeaderNarrow390：「新增回憶」鈕寬應 ≥ 高（不是被壓成
    /// 一字一行的直排橢圓）：frame=(302.3333333333333, 70.0, 69.66666666666669, 92.33333333333331)
    /// ```
    /// 補回修飾字後轉綠。
    func testHeader390pt_smallSize_buttonsStayHorizontalSingleLine() {
        assertButtonsNotStacked(.timelineHeaderNarrow390, contentSizeCategory: Self.small)
    }

    /// 同上，390pt＋`XS`（比 `S` 再小一級，重現條件的另一端）。
    func testHeader390pt_extraSmallSize_buttonsStayHorizontalSingleLine() {
        assertButtonsNotStacked(.timelineHeaderNarrow390, contentSizeCategory: Self.extraSmall)
    }

    /// 同上，375pt＋`XS`（票文另一個實機寬度，同一重現條件）。
    func testHeader375pt_extraSmallSize_buttonsStayHorizontalSingleLine() {
        assertButtonsNotStacked(.timelineHeaderNarrow375, contentSizeCategory: Self.extraSmall)
    }

    private func assertButtonsNotStacked(
        _ screen: TapTargetGateScreenName, contentSizeCategory: String = "UICTContentSizeCategoryL",
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let app = TapTargetMeasurement.launch(screen, contentSizeCategory: contentSizeCategory)
        TapTargetMeasurement.assertScreenRendered(screen, in: app)

        let title = app.staticTexts["家庭動態"].firstMatch
        let importButton = app.buttons[QAAccessibilityID.timelineImportPhotos]
        let addButton = app.buttons[QAAccessibilityID.composerAddPhotos]
        let writeButton = app.buttons[QAAccessibilityID.composerWriteDiary]
        for element in [title, importButton, addButton, writeButton] {
            XCTAssertTrue(
                element.waitForExistence(timeout: 10),
                "\(screen.rawValue)：標題與三顆按鈕都應該存在（標題不得被排法變化裁掉）",
                file: file, line: line
            )
        }

        for (label, element) in [("匯入舊照片", importButton), ("加入照片", addButton), ("寫日記", writeButton)] {
            let frame = element.frame
            XCTAssertGreaterThanOrEqual(
                frame.width, frame.height,
                "\(screen.rawValue)：「\(label)」鈕寬應 ≥ 高（不是被壓成一字一行的直排橢圓）：" +
                "frame=\(frame)",
                file: file, line: line
            )
            XCTAssertLessThanOrEqual(
                frame.height, Self.maxSingleLineHeight,
                "\(screen.rawValue)：「\(label)」鈕高 \(frame.height)pt 超過單行高度上限 " +
                "\(Self.maxSingleLineHeight)pt，文字可能被換行壓縮成多行",
                file: file, line: line
            )
        }

        assertNoOverlap([title, importButton, addButton, writeButton], file: file, line: line)
    }
}
