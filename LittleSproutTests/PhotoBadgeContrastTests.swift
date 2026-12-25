@testable import LittleSprout
import SwiftUI
import XCTest

/// LS-507 R1（merge-review B1）：照片上的影片時長徽章——白字（`lsOnPhoto`）墊 `lsPhotoScrim`。墊底一旦改用
/// 隨深色反轉的 token（`print-ink`／`text-primary`），深色模式就變成白字疊白底（實測 1.11–2.10:1）。
/// `ImageRenderer` 實際渲染整顆徽章、墊在白／灰／黑三種「照片」上，量字心對墊底的 WCAG 對比。
@MainActor
final class PhotoBadgeContrastTests: XCTestCase {
    private static let elderMinimumContrast = 4.5
    private static let scale: CGFloat = 3
    private static let photos: [(String, Color)] = [("白", .white), ("中灰", .gray), ("黑", .black)]

    func test_timelineVideoBadge_meetsElderContrast_onAnyPhoto_inBothSchemes() throws {
        try assertContrast("時間軸影片徽章") { VideoDurationBadge(duration: 68) }
    }

    func test_diaryEditorVideoBadge_meetsElderContrast_onAnyPhoto_inBothSchemes() throws {
        try assertContrast("日記編輯器影片徽章") { DiaryVideoBadge(duration: 68) }
    }

    private func assertContrast(
        _ name: String, file: StaticString = #filePath, line: UInt = #line, badge: () -> some View
    ) throws {
        for scheme in [ColorScheme.light, .dark] {
            for (photoName, photo) in Self.photos {
                let content = badge()
                    .background(photo)
                    .environment(\.colorScheme, scheme)
                    .environment(\.dynamicTypeSize, .large)
                let renderer = ImageRenderer(content: content)
                renderer.scale = Self.scale
                let pixels = try SRGBPixels(try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像"))
                // 墊底取左端內距（膠囊內、字之前）；字只在兩端圓角之間找，避免把膠囊外的照片當字。
                let fill = pixels.luminance(column: Int(3 * Self.scale), row: pixels.height / 2)
                let inset = pixels.height / 2
                var best = 1.0
                for row in Int(3 * Self.scale)..<(pixels.height - Int(3 * Self.scale)) {
                    for column in inset..<(pixels.width - inset) {
                        let lum = pixels.luminance(column: column, row: row)
                        best = max(best, (max(lum, fill) + 0.05) / (min(lum, fill) + 0.05))
                    }
                }
                XCTAssertGreaterThanOrEqual(
                    best, Self.elderMinimumContrast,
                    "\(name)（\(scheme)，\(photoName)照片）字對墊底只有 \(String(format: "%.2f", best)):1",
                    file: file, line: line
                )
            }
        }
    }
}
