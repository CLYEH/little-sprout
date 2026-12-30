import UIKit
import XCTest

/// LS-365：時間軸照片卡寶貝署名（`PhotoCardSignature`，LS-367 Notes `L0xP2`）——四態（一位／
/// 兩位／三位長名／未標記）× 三字級（xSmall／預設 L／AX3），外加相簿卡署名列折行回歸
/// （`AlbumSignatureFormatter.segment` 改「·」後 NBSP 會連帶改相簿卡，LS-367 範圍補記二 (b)）。
///
/// **為什麼量像素、不量 `frame`**：「小安」／「· 2 歲 3 個月」與「小安 ·」／「2 歲 3 個月」
/// 兩種折法行數、高度完全相同，a11y label 也是同一串字——只有畫出來的像素看得出「·」落在哪
/// 一行。做法：截圖裁出署名範圍，列掃描找出墨色（`$print-ink-secondary` #553040，紙
/// `$print-paper` 淺深皆遠亮於它）行帶＝文字行；每一行的最後／第一個「字形群」（相鄰墨色欄）
/// 若垂直高度不到行高的 35%，就是「·」這個小圓點（CJK 字、數字、拉丁字母都遠高於它）。
///
/// 斷言對應稿面規則：
///   - 任何一行都**不以「·」結尾**（NBSP 讓「·」黏住後面的年齡）；
///   - AX3 單人放不下時必有一行**以「·」開頭**（姓名後折行、「·」領銜下一行）；
///   - 行數：串接放得下就一行，放不下一行一人（`ViewThatFits(in: .horizontal)`）。
@MainActor
final class PhotoCardBabyCaptionUITests: XCTestCase {
    private static let xSmall = "UICTContentSizeCategoryXS"
    private static let large = "UICTContentSizeCategoryL"
    private static let ax3 = "UICTContentSizeCategoryAccessibilityXL"

    // MARK: - 照片卡作者列第二行

    /// 作者列念得出標記的寶貝與年齡；沒標記的只有日期。大字級換行也不截字。
    func testPhotoCardMeta_namesAndAges_acrossSizes() {
        let expected = [
            "one": "小安・2 歲 3 個月",
            "two": "小安・2 歲 3 個月、小明・8 個月大",
            "three": "歐陽彥廷・2 歲 3 個月、小饅頭・1 歲 8 個月、Emma Chen・8 個月大"
        ]
        for size in [Self.xSmall, Self.large, Self.ax3] {
            for (fixture, caption) in expected {
                let app = launch(fixture: fixture, size: size)
                let card = self.card(containing: caption, in: app)
                XCTAssertTrue(card.waitForExistence(timeout: 10), "[\(fixture)/\(size)] 照片卡沒念出「\(caption)」")
                attachScreenshot(app, name: "\(fixture)-\(size)")
                app.terminate()
            }
        }
    }

    // MARK: - feed 接線（TimelineView → PhotoCardView）

    func testFeed_onlyTaggedPhotoShowsChild() {
        let app = launch(fixture: "feed", size: Self.large)
        // 年齡以拍攝日（2026-09-15）計算，不是今天。
        XCTAssertTrue(
            card(containing: "小安・2 歲 3 個月", in: app).waitForExistence(timeout: 10), "有標記的照片卡沒有寶貝與年齡"
        )
        attachScreenshot(app, name: "feed-L")
        app.swipeUp()
        XCTAssertTrue(
            app.buttons.matching(identifier: "qa.interactionRow.media.likeToggle").firstMatch
                .waitForExistence(timeout: 5)
        )
        attachScreenshot(app, name: "feed-L-2")
    }

    // MARK: - 相簿卡折行回歸（GF3Nx）

    func testAlbumCardSignature_ax3_noDanglingDot_dotLeadsWrappedLine() throws {
        let app = launch(fixture: "album", size: Self.ax3)
        let card = app.descendants(matching: .any)["harness.albumCard"]
        XCTAssertTrue(card.waitForExistence(timeout: 10), "相簿卡沒渲染")
        // 只量照片（184）與 VStack 間距 7 以下的文字區，扣掉底部 printEdgeBottom 8；左右避開卡底圓角。
        let frame = card.frame
        let textArea = CGRect(
            x: frame.minX + 8, y: frame.minY + 191, width: frame.width - 16, height: frame.height - 199
        )
        let lines = try inkLines(of: textArea, in: app)
        attachScreenshot(app, name: "album-AX3")
        assertNoLineEndsWithDot(lines, context: "album/AX3")
        XCTAssertTrue(
            lines.contains(where: \.startsWithDot),
            "相簿卡 AX3「Charlotte Chen · 2 歲 3 個月」應在姓名後折行、由「·」領銜下一行（LS-201 核可稿 GF3Nx）"
        )
    }

    // MARK: - helpers

    private func launch(fixture: String, size: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["LS_TAP_TARGET_GATE_SCREEN"] = TapTargetGateScreenName.photoCardBabyCaption.rawValue
        app.launchEnvironment["LS_PHOTO_CARD_CAPTION_FIXTURE"] = fixture
        app.launchArguments += ["-UIPreferredContentSizeCategoryName", size]
        app.launchWithRetry()
        return app
    }

    /// 卡片的顯示內容合成一個元素；念出來的字插了看不見的防斷行字元，比對時逐字允許它們。
    private func card(containing text: String, in app: XCUIApplication) -> XCUIElement {
        let characters = text.map { character in
            character == " " ? "[ \u{00A0}]" : NSRegularExpression.escapedPattern(for: String(character))
        }
        let pattern = ".*" + characters.joined(separator: "\u{2060}?") + ".*"
        return app.descendants(matching: .any)
            .matching(NSPredicate(format: "label MATCHES %@", "(?s)" + pattern)).firstMatch
    }

    private func assertNoLineEndsWithDot(
        _ lines: InkLines, context: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        for (index, inkLine) in lines.lines.enumerated() where inkLine.endsWithDot {
            XCTFail(
                "[\(context)] 第 \(index + 1) 行以「·」結尾——「·」後應是 NBSP、黏住年齡，"
                    + "不該折成「姓名 ·」／「年齡」（LS-367 Notes L0xP2 ①）",
                file: file, line: line
            )
        }
    }

    private func attachScreenshot(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = "LS-365-\(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func inkLines(of rect: CGRect, in app: XCUIApplication) throws -> InkLines {
        let screenshot = app.screenshot().image
        let cgImage = try XCTUnwrap(screenshot.cgImage, "截圖沒有 cgImage")
        let raster = try XCTUnwrap(InkRaster(cgImage: cgImage, scale: screenshot.scale, rect: rect), "裁切署名範圍失敗")
        return raster.lines()
    }
}

/// 一行文字的墨色量測結果（單位：點）。
/// LS-390：`AlbumCardImprintCaptionUITests` 共用，故不再 `private`。
struct InkLine {
    let height: CGFloat
    let firstGlyphHeight: CGFloat
    let lastGlyphHeight: CGFloat

    /// 「·」高度約字級 12%（AX3 40pt 下約 5pt），CJK／數字／拉丁小寫都 ≥ 行高 50%。
    private static let dotRatio: CGFloat = 0.35
    var startsWithDot: Bool { firstGlyphHeight < height * Self.dotRatio }
    var endsWithDot: Bool { lastGlyphHeight < height * Self.dotRatio }
}

struct InkLines {
    let lines: [InkLine]
    var count: Int { lines.count }
    subscript(index: Int) -> InkLine { lines[index] }
    func contains(where predicate: (InkLine) -> Bool) -> Bool { lines.contains(where: predicate) }
    /// 最高一行的墨色高度，當「一行大概多高」的下界估計用。
    var lineHeight: CGFloat { lines.map(\.height).max() ?? 0 }
}

/// 把截圖裁成署名範圍的灰階墨色點陣（`true`＝墨）。
struct InkRaster {
    private let ink: [[Bool]]
    private let scale: CGFloat
    /// 墨＝與卡面（裁切範圍裡最多的亮度）的亮度差超過此值：淺色白卡上 `print-ink-secondary` #715C65 差約
    /// 0.6；深色卡 #261D21 上 #CDB8C0 差約 0.6。
    private static let inkContrast: Double = 0.25

    init?(cgImage: CGImage, scale: CGFloat, rect: CGRect) {
        let pixelRect = CGRect(
            x: rect.minX * scale, y: rect.minY * scale, width: rect.width * scale, height: rect.height * scale
        ).integral.intersection(CGRect(x: 0, y: 0, width: cgImage.width, height: cgImage.height))
        guard !pixelRect.isEmpty, let cropped = cgImage.cropping(to: pixelRect) else { return nil }
        let width = cropped.width
        let height = cropped.height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let drew = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drew else { return nil }
        self.ink = Self.inkMask(buffer, width: width, height: height)
        self.scale = scale
    }

    private static func inkMask(_ buffer: [UInt8], width: Int, height: Int) -> [[Bool]] {
        let luminances: [Double] = (0..<width * height).map { index -> Double in
            let red = Double(buffer[index * 4])
            let green = Double(buffer[index * 4 + 1])
            let blue = Double(buffer[index * 4 + 2])
            let weighted: Double = 0.2126 * red + 0.7152 * green + 0.0722 * blue
            return weighted / 255
        }
        var histogram: [Int: Int] = [:]
        for value in luminances { histogram[Int(value * 50), default: 0] += 1 }
        let face = (Double(histogram.max { $0.value < $1.value }?.key ?? 0) + 0.5) / 50
        return (0..<height).map { row in
            (0..<width).map { col in abs(luminances[row * width + col] - face) > inkContrast }
        }
    }

    /// 最左墨點離裁切範圍左緣（點）。
    var leftmostInkX: CGFloat? {
        guard let width = ink.first?.count else { return nil }
        guard let column = (0..<width).first(where: { col in ink.contains { $0[col] } }) else { return nil }
        return CGFloat(column) / scale
    }

    /// 連續有墨的列＝一行（行距空白把行與行分開）；每行再找第一／最後一個字形群的墨色高度。
    func lines() -> InkLines {
        var result: [InkLine] = []
        var row = 0
        while row < ink.count {
            guard ink[row].contains(true) else { row += 1; continue }
            let top = row
            while row < ink.count, ink[row].contains(true) { row += 1 }
            let band = top..<row
            // 過濾抗鋸齒雜點：一行墨色至少 3pt 高。
            guard CGFloat(band.count) / scale >= 3 else { continue }
            let columns = inkColumns(in: band)
            guard let first = columns.first, let last = columns.last else { continue }
            // 字形群的分界：空白欄寬 ≥ 行高 20%（約 0.18em）。CJK 字內筆畫間、字與字之間的縫都
            // 小於這個值；「·」兩側有空白（U+0020／U+00A0 約 0.25em）一定會被切成獨立一群。
            let maxGap = max(1, Int(CGFloat(band.count) * 0.2))
            let firstRun = run(from: first, in: columns, forward: true, maxGap: maxGap)
            let lastRun = run(from: last, in: columns, forward: false, maxGap: maxGap)
            result.append(InkLine(
                height: CGFloat(band.count) / scale,
                firstGlyphHeight: glyphHeight(band: band, columns: firstRun),
                lastGlyphHeight: glyphHeight(band: band, columns: lastRun)
            ))
        }
        return InkLines(lines: result)
    }

    private func inkColumns(in band: Range<Int>) -> [Int] {
        guard let width = ink.first?.count else { return [] }
        return (0..<width).filter { col in band.contains { ink[$0][col] } }
    }

    /// 從最左（或最右）墨色欄開始、欄間空白小於 `maxGap` 的一段欄＝一個字形群。
    private func run(from start: Int, in columns: [Int], forward: Bool, maxGap: Int) -> [Int] {
        let ordered = forward ? columns : columns.reversed()
        var run = [start]
        for col in ordered.dropFirst() {
            guard abs(col - run[run.count - 1]) <= maxGap else { break }
            run.append(col)
        }
        return run
    }

    private func glyphHeight(band: Range<Int>, columns: [Int]) -> CGFloat {
        let rows = band.filter { row in columns.contains { ink[row][$0] } }
        guard let top = rows.first, let bottom = rows.last else { return 0 }
        return CGFloat(bottom - top + 1) / scale
    }
}
