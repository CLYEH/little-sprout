@testable import LittleSprout
import SwiftUI
import XCTest

/// LS-389／LS-507：相簿 tab 卡（`AlbumSummaryCardView`）、時間軸照片卡（`PhotoCardView`）與相簿卡
/// （`AlbumCardView`）照片下方的說明列。柔粉卡殼（`lsCardShell`）是平面白卡、照片貼齊邊緣，說明列字起點＝
/// 卡左緣 `cardPadding`（12），與日記卡同軸；卡面沒有染料池，左下角也要是乾淨的卡色。
///
/// `ImageRenderer` 把整張卡畫在綠底上：紙色以外的像素＝字形，量字起點、行數與字對卡面的 WCAG 對比。
@MainActor
final class CardImprintInsetContrastTests: XCTestCase {
    private static let elderMinimumContrast = 4.5
    private static let scale: CGFloat = 3
    /// iPhone 17 Pro 402pt 扣兩側 `screenPad`。
    private static let cardWidth: CGFloat = 402 - 2 * AppSpacing.screenPad
    /// 卡外留白：扇影（相簿卡 y −18）畫得進來，卡左上角落在 (margin, margin)。
    private static let margin: CGFloat = 30

    // MARK: - 渲染實量

    func test_albumSummaryCard_signatureStartsOnCardPaddingAxis_andMeetsElderContrast() throws {
        for scheme in [ColorScheme.dark, .light] {
            let card = AlbumSummaryCardView(
                album: AlbumSummary(
                    id: UUID(), title: "上禮拜的動物園一日遊", photoCount: 12, cover: nil, childIds: [],
                    createdAt: Date()
                ),
                taggedChildren: Self.children(asOf: Date()),
                cardWidth: Self.cardWidth
            )
            let measurement = try measure(card, photoHeight: 184, scheme: scheme)
            assertInsetAndContrast(measurement, card: "相簿卡", scheme: scheme)
            // 串接放不下一行 → 一行一人（Caption＋3 人＝4 行）。
            XCTAssertEqual(
                measurement.lineCount, 4, "相簿卡三位寶貝放不下一行，應 Caption＋一行一人共 4 行，量到 \(measurement.lineCount)"
            )
        }
    }

    func test_photoCard_signatureStartsOnCardPaddingAxis_andMeetsElderContrast() throws {
        let occurredAt = Date()
        for scheme in [ColorScheme.dark, .light] {
            let card = PhotoCardView(
                content: MediaContent(
                    id: UUID(), type: .photo, width: 4, height: 3, thumbWidth: nil, thumbHeight: nil,
                    storagePath: "preview/photo.jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
                ),
                taggedChildren: Self.children(asOf: occurredAt), occurredAt: occurredAt,
                timelineStore: .preview(), familyStore: .preview()
            )
            let measurement = try measure(card, photoHeight: 184, scheme: scheme)
            assertInsetAndContrast(measurement, card: "照片卡", scheme: scheme)
            XCTAssertEqual(
                measurement.lineCount, 3, "照片卡三位寶貝放不下一行，應一行一人共 3 行，量到 \(measurement.lineCount)"
            )
        }
    }

    /// LS-390：時間軸相簿卡標題在卡面上，單行、同一條軸。
    func test_timelineAlbumCard_captionStartsOnCardPaddingAxis_andMeetsElderContrast() throws {
        for scheme in [ColorScheme.dark, .light] {
            let card = AlbumCardView(
                content: AlbumContent(title: "弟弟出生的第一週", photoCount: 8, cover: nil),
                timelineStore: .preview(), familyStore: .preview(), refId: UUID()
            )
            let measurement = try measure(card, photoHeight: 190, scheme: scheme)
            assertInsetAndContrast(measurement, card: "時間軸相簿卡", scheme: scheme)
            XCTAssertEqual(
                measurement.lineCount, 1, "[時間軸相簿卡/\(scheme)] Caption「相簿名 · N 張相片」預設字級應單行，量到 \(measurement.lineCount) 行"
            )
        }
    }

    // MARK: - helpers

    /// 最後一行是「Gary · 8 個月大」——有下伸部的拉丁名（SLL6R 指定測資），且在多寶貝的最後一行、最靠近
    /// 左下角池。長名字確保三人串接放不下一行、走一行一人。
    private static func children(asOf date: Date) -> [Child] {
        func child(_ name: String, years: Int, months: Int) -> Child {
            let birthday = Calendar.current.date(byAdding: DateComponents(year: -years, month: -months), to: date)!
            return Child(id: UUID(), name: name, birthday: birthday, avatarURL: nil, deletedAt: nil, createdAt: date)
        }
        return [
            child("歐陽彥廷", years: 2, months: 3), child("小饅頭", years: 1, months: 8), child("Gary", years: 0, months: 8)
        ]
    }

    private func assertInsetAndContrast(
        _ measurement: Measurement, card: String, scheme: ColorScheme,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let axis = AppSpacing.cardPadding
        let context = "[\(card)/\(scheme)]"
        // 字形左側 bearing 約 0.5–2pt：起點必須在 [12, 15)，拿掉內縮會落在 ~4。
        XCTAssertGreaterThanOrEqual(
            measurement.textStartX, axis, "\(context) 文字最左墨點離卡左緣 \(measurement.textStartX)pt，應 ≥ \(axis)",
            file: file, line: line
        )
        XCTAssertLessThan(
            measurement.textStartX, axis + 3, "\(context) 文字最左墨點離卡左緣 \(measurement.textStartX)pt，偏離 \(axis) 太多",
            file: file, line: line
        )
        XCTAssertGreaterThanOrEqual(
            measurement.strongestContrast, Self.elderMinimumContrast,
            "\(context) 說明列字心對卡面只有 \(String(format: "%.2f", measurement.strongestContrast)):1",
            file: file, line: line
        )
        XCTAssertEqual(
            measurement.bottomLeadingFace, 0, accuracy: 2,
            "\(context) 卡左下角應是乾淨的卡色（無染料池／角托），色差 \(measurement.bottomLeadingFace)",
            file: file, line: line
        )
    }

    private struct Measurement {
        /// 文字最左墨點離卡左緣（pt）。
        let textStartX: CGFloat
        let lineCount: Int
        /// 說明列裡對卡面對比最高的像素（字心）。
        let strongestContrast: Double
        /// 卡左緣內 2pt、卡底往上 8pt 那一點與 `surface` 的色差（8-bit 歐氏距離）。
        let bottomLeadingFace: Double
    }

    private func surfaceRGB(_ scheme: ColorScheme) -> SIMD3<Double> {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let resolved = Color.lsSurface.resolve(in: environment)
        return SIMD3(Double(resolved.red), Double(resolved.green), Double(resolved.blue)) * 255
    }

    private func measure(_ view: some View, photoHeight: CGFloat, scheme: ColorScheme) throws -> Measurement {
        let content = view
            .frame(width: Self.cardWidth)
            .padding(Self.margin)
            .background(Color(red: 0, green: 1, blue: 0))
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        renderer.scale = Self.scale
        let pixels = try SRGBPixels(try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像"))
        func toPixel(_ points: CGFloat) -> Int { Int((points * Self.scale).rounded()) }
        let face = surfaceRGB(scheme)
        func distance(_ column: Int, _ row: Int) -> Double {
            let delta = pixels.rgb(column: column, row: row) - face
            return (delta * delta).sum().squareRoot()
        }

        let cardLeft = toPixel(Self.margin)
        // 卡底：從照片下緣沿卡片中線往下找第一個哨兵色（相簿卡卡外無物；照片卡卡下是空隙＋互動列）。
        let midColumn = cardLeft + toPixel(Self.cardWidth / 2)
        var cardBottom = toPixel(Self.margin + photoHeight)
        while cardBottom < pixels.height, pixels.rgb(column: midColumn, row: cardBottom) != SIMD3(0, 255, 0) {
            cardBottom += 1
        }
        let rows = toPixel(Self.margin + photoHeight + 1)..<(cardBottom - toPixel(AppSpacing.printEdgeBottom))
        // 左右避開卡緣 4pt：卡底圓角 16 在文字區最低一列（離卡底 8pt）內縮約 2pt，露出的底色不是字。
        let columns = (cardLeft + toPixel(4))..<(cardLeft + toPixel(Self.cardWidth - 4))
        let faceLuminance = pixels.luminance(column: midColumn, row: cardBottom - toPixel(2))

        var textStart = Int.max
        var strongest = 1.0
        var lineCount = 0
        var lineTop: Int?
        func closeLine(at row: Int) {
            if let top = lineTop, CGFloat(row - top) / Self.scale >= 3 { lineCount += 1 }
            lineTop = nil
        }
        for row in rows {
            var hasGlyph = false
            for column in columns where distance(column, row) > 8 {
                hasGlyph = true
                textStart = min(textStart, column)
                let lum = pixels.luminance(column: column, row: row)
                strongest = max(strongest, (max(lum, faceLuminance) + 0.05) / (min(lum, faceLuminance) + 0.05))
            }
            if hasGlyph { lineTop = lineTop ?? row } else { closeLine(at: row) }
        }
        closeLine(at: rows.upperBound)
        XCTAssertLessThan(textStart, Int.max, "文字區沒有任何字形像素")
        return Measurement(
            textStartX: CGFloat(textStart - cardLeft) / Self.scale,
            lineCount: lineCount,
            strongestContrast: strongest,
            bottomLeadingFace: distance(cardLeft + toPixel(2), cardBottom - toPixel(AppSpacing.radiusLarge))
        )
    }
}
