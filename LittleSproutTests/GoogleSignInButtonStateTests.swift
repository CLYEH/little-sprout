@testable import LittleSprout
import SwiftUI
import XCTest

/// LS-685（#681 R2 N1）：停用的 Google 鈕要跟可按時看得出差別。原本只換底色（淺 1.09:1、深 1.01:1），
/// 字、G 標、外框都不變。這裡用 `ImageRenderer` 量**畫出來**的字墨與外框。
@MainActor
final class GoogleSignInButtonStateTests: XCTestCase {
    private static let scale: CGFloat = 3

    func test_disabled_isVisiblyDifferentAndStillReadable_inBothSchemes() throws {
        for scheme in [ColorScheme.light, .dark] {
            let enabled = try measure(isDimmed: false, scheme: scheme)
            let disabled = try measure(isDimmed: true, scheme: scheme)

            XCTAssertGreaterThanOrEqual(
                disabled.ink, 4.5, "停用字仍要讀得到（\(scheme)：\(disabled.ink):1）"
            )
            XCTAssertGreaterThanOrEqual(
                enabled.ink / disabled.ink, 1.3,
                "停用字色要退一階（\(scheme)：可按 \(enabled.ink):1、停用 \(disabled.ink):1）"
            )
            XCTAssertGreaterThanOrEqual(
                enabled.border / disabled.border, 2,
                "停用外框要換成淡框（\(scheme)：可按 \(enabled.border):1、停用 \(disabled.border):1）"
            )
        }
    }

    /// `ink`＝標題區最強的字墨對鈕底；`border`＝上緣中點外框對鈕底。
    private func measure(isDimmed: Bool, scheme: ColorScheme) throws -> (ink: Double, border: Double) {
        let content = GoogleSignInButton(isDimmed: isDimmed, action: {})
            .frame(width: 358)
            .background(Color.lsBackground)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        renderer.scale = Self.scale
        let pixels = try SRGBPixels(XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像"))
        let fill = pixels.luminance(column: Int(8 * Self.scale), row: pixels.height / 2)
        func contrast(_ luminance: Double) -> Double {
            (max(luminance, fill) + 0.05) / (min(luminance, fill) + 0.05)
        }
        var ink = 1.0
        // 標題區：跳過左右的 G 標／墊位（各 48pt）與上下外框。
        for row in Int(6 * Self.scale)..<(pixels.height - Int(6 * Self.scale)) {
            for column in Int(56 * Self.scale)..<(pixels.width - Int(56 * Self.scale)) {
                ink = max(ink, contrast(pixels.luminance(column: column, row: row)))
            }
        }
        var border = 1.0
        for row in 0..<Int(2 * Self.scale) {
            border = max(border, contrast(pixels.luminance(column: pixels.width / 2, row: row)))
        }
        return (ink, border)
    }
}
