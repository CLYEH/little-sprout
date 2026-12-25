@testable import LittleSprout
import SwiftUI
import XCTest

/// LS-507 R1（merge-review M1）：寶貝頭像的姓名縮寫對圓底 ≥4.5:1，含「已移除」的灰化圓底與放在染色底上的
/// 版本。`ImageRenderer` 量畫出來的字心對圓底，換字色或圓底 token 都量得到。
@MainActor
final class ChildAvatarContrastTests: XCTestCase {
    private static let elderMinimumContrast = 4.5
    private static let scale: CGFloat = 3
    private static let size: CGFloat = 48

    func test_initials_meetElderContrast_inEveryVariant_inBothSchemes() throws {
        let variants: [(String, ChildAvatarView)] = [
            ("一般", ChildAvatarView(name: "陳小安", size: Self.size)),
            ("已移除", ChildAvatarView(name: "陳小安", size: Self.size, isDimmed: true)),
            ("染色底上", ChildAvatarView(name: "陳小安", size: Self.size, sitsOnTint: true))
        ]
        for scheme in [ColorScheme.light, .dark] {
            for (name, avatar) in variants {
                let renderer = ImageRenderer(content: avatar.environment(\.colorScheme, scheme))
                renderer.scale = Self.scale
                let pixels = try SRGBPixels(try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像"))
                // 圓底取頂端內側；字在中央（字級＝尺寸×0.4）。
                let fill = pixels.luminance(column: pixels.width / 2, row: Int(6 * Self.scale))
                var best = 1.0
                for row in Int(12 * Self.scale)..<Int(36 * Self.scale) {
                    for column in Int(12 * Self.scale)..<Int(36 * Self.scale) {
                        let lum = pixels.luminance(column: column, row: row)
                        best = max(best, (max(lum, fill) + 0.05) / (min(lum, fill) + 0.05))
                    }
                }
                XCTAssertGreaterThanOrEqual(
                    best, Self.elderMinimumContrast,
                    "「\(name)」頭像縮寫（\(scheme)）對圓底只有 \(String(format: "%.2f", best)):1"
                )
            }
        }
    }
}
