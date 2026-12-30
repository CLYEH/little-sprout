@testable import LittleSprout
import SwiftUI
import XCTest

/// 互動列字色在卡面（`lsSurface`）上的 WCAG 對比；4.5:1 是長輩硬約束。曾誤用紙面專用的單值 token，
/// 深色只剩 1.44:1（LS-366），所以淺深都量。
///
/// `@MainActor`（LS-371，池 `10c04878`）：`InteractionRow` 是 View、其 static 屬性跟著屬於
/// MainActor，非隔離 test method 讀取會出 main-actor isolation warning。
@MainActor
final class InteractionRowContrastTests: XCTestCase {
    private static let elderMinimumContrast = 4.5

    private func resolve(_ color: Color, _ scheme: ColorScheme) -> Color.Resolved {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        return color.resolve(in: environment)
    }

    /// WCAG 2.1 相對亮度——`Color.Resolved.linearRed`／`linearGreen`／`linearBlue` 已是線性 sRGB，不必再做 gamma 展開。
    private func luminance(_ color: Color.Resolved) -> Double {
        0.2126 * Double(color.linearRed) + 0.7152 * Double(color.linearGreen) + 0.0722 * Double(color.linearBlue)
    }

    private func contrast(_ lhs: Color.Resolved, _ rhs: Color.Resolved) -> Double {
        let (lighter, darker) = (max(luminance(lhs), luminance(rhs)), min(luminance(lhs), luminance(rhs)))
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// 摘要（「2 位家人喜歡」）與按鈕字色在卡面上都 ≥4.5:1。
    func test_foregrounds_meetElderContrastOnCardSurface_inBothSchemes() {
        let foregrounds = [("摘要", InteractionRow.summaryForeground), ("按鈕", InteractionRow.buttonForeground)]
        for scheme in [ColorScheme.light, .dark] {
            for (name, foreground) in foregrounds {
                let ratio = contrast(resolve(foreground, scheme), resolve(.lsSurface, scheme))
                XCTAssertGreaterThanOrEqual(
                    ratio, Self.elderMinimumContrast,
                    "互動列\(name)字色對卡面（\(scheme)）只有 \(String(format: "%.2f", ratio)):1，低於長輩硬約束 4.5:1"
                )
            }
        }
    }

    // MARK: - LS-371：摘要實際渲染後的對比

    /// 按鈕若被 `.disabled` 淡化，色值測試量不到（LS-371 踩過），所以把整條互動列畫出來量字心像素。
    func test_summary_renderedMeetsElderContrast_likedOrNot() throws {
        for scheme in [ColorScheme.light, .dark] {
            for liked in [false, true] {
                let ratio = try renderedSummaryContrast(
                    state: ReactionState(count: 3, reactedByMe: liked), scheme: scheme
                )
                XCTAssertGreaterThanOrEqual(
                    ratio, Self.elderMinimumContrast,
                    "喜歡人數（自己\(liked ? "已" : "未")喜歡）渲染後對卡面（\(scheme)）只有 "
                        + "\(String(format: "%.2f", ratio)):1，低於長輩硬約束 4.5:1"
                )
            }
        }
    }

    private static let renderScale: CGFloat = 3
    private static let rowWidth: CGFloat = 390

    /// 摘要列在最上面、高 48，字從 `cardPadding` 開始；取左邊 120pt 就涵蓋「3 位家人喜歡」。
    private static let summaryArea = CGSize(width: 120, height: 46)

    private func renderedSummaryContrast(state: ReactionState, scheme: ColorScheme) throws -> Double {
        let store = TimelineStore.preview()
        let refId = UUID()
        store.seedReactionState(state, forKey: TimelineEntry.id(kind: .diary, refId: refId))
        let content = InteractionRow(kind: .diary, refId: refId, timelineStore: store, familyStore: .preview())
            .frame(width: Self.rowWidth, alignment: .leading)
            .background(Color.lsSurface)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        renderer.scale = Self.renderScale
        let image = try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像")
        let pixels = try SRGBPixels(image)

        // 背景取左上角，此處一定是卡面。
        let backgroundPixel = pixels.luminance(column: 1, row: 1)
        let minX = Int(AppSpacing.cardPadding * Self.renderScale)
        let maxX = Int(Self.summaryArea.width * Self.renderScale)
        var best = 1.0
        for row in 0..<Int(Self.summaryArea.height * Self.renderScale) {
            for column in minX..<min(maxX, pixels.width) {
                let lum = pixels.luminance(column: column, row: row)
                let ratio = (max(lum, backgroundPixel) + 0.05) / (min(lum, backgroundPixel) + 0.05)
                best = max(best, ratio)
            }
        }
        return best
    }
}

/// 把任意 `CGImage` 重畫進 8-bit sRGB RGBA 點陣，統一色彩空間後才能用 WCAG sRGB 公式算亮度。
/// LS-373：改 internal，`Import05FillBabiesButtonContrastTests` 共用。
struct SRGBPixels {
    let width: Int
    let height: Int
    private let bytes: [UInt8]

    init(_ image: CGImage) throws {
        let width = image.width
        let height = image.height
        self.width = width
        self.height = height
        var buffer = [UInt8](repeating: 0, count: width * height * 4)
        let colorSpace = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let drawn = buffer.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(
                data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: width * 4, space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        XCTAssertTrue(drawn, "無法建立 sRGB 點陣 context")
        bytes = buffer
    }

    /// LS-389：8-bit sRGB 三通道原值（`CardImprintInsetContrastTests` 判斷像素是否落在紙色→池色直線上）。
    func rgb(column: Int, row: Int) -> SIMD3<Double> {
        let offset = (row * width + column) * 4
        return SIMD3(Double(bytes[offset]), Double(bytes[offset + 1]), Double(bytes[offset + 2]))
    }

    /// WCAG 2.1 相對亮度（8-bit sRGB → 線性）。底色不透明，premultiplied 不影響結果。
    func luminance(column: Int, row: Int) -> Double {
        let offset = (row * width + column) * 4
        func linear(_ value: UInt8) -> Double {
            let channel = Double(value) / 255
            return channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(bytes[offset]) + 0.7152 * linear(bytes[offset + 1]) + 0.0722 * linear(bytes[offset + 2])
    }
}
