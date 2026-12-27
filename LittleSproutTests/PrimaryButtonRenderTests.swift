@testable import LittleSprout
import SwiftUI
import XCTest

/// `PrimaryButton` 對稿——柔粉提案 `cmp/Button Primary`（`KQFqi`，LS-507）高 52、字重 600。這裡用 `ImageRenderer` 實際渲染，量**畫出來**的
/// 高度與字重，而不是只斷言常數——常數（`PrimaryButton.minHeight`／`labelWeight`）被 body 漏接
/// 時，常數斷言量不到，渲染量得到。
@MainActor
final class PrimaryButtonRenderTests: XCTestCase {
    private static let renderScale: CGFloat = 3
    private static let width: CGFloat = 390

    // MARK: - 高度

    /// 預設字級：內容 22＋padding 10×2＝42，`minHeight` 52 下限補到 52。
    func test_defaultSize_rendersAtDesignHeight52() throws {
        let height = try renderedHeight(.large)
        XCTAssertEqual(height, 52, accuracy: 0.5, "主鈕預設字級應渲染成稿面 h=52（KQFqi）；實測 \(height)pt")
    }

    /// AX3：下限不得變成固定高——40pt 字＋AX 內距 16×2（`YWBav`）自己長高。
    func test_accessibility3_stillGrowsPastFloor() throws {
        let height = try renderedHeight(.accessibility3)
        XCTAssertGreaterThanOrEqual(
            height, 79, "AX3 主鈕應由 padding／內容撐到 ≥79（下限不是固定高）；實測 \(height)pt"
        )
    }

    // MARK: - 字重

    /// 主鈕文字要渲染成 semibold（稿 600）：墨量與同字級 semibold 參考文字一致，且與 bold／regular 分得開。
    /// 墨量＝每像素與底色亮度差的總和；字重越重筆畫越粗、總量越大，與字形位置的次像素偏移無關。
    func test_label_rendersSemibold() throws {
        let primary = try inkOfPrimaryButton()
        let bold = try inkOfReferenceLabel(weight: .bold)
        let semibold = try inkOfReferenceLabel(weight: .semibold)
        let regular = try inkOfReferenceLabel(weight: .regular)

        XCTAssertEqual(
            primary / semibold, 1, accuracy: 0.03,
            "主鈕文字墨量應等同 semibold 參考（比值 \(primary / semibold)；bold／semibold＝\(bold / semibold)，"
                + "regular／semibold＝\(regular / semibold)）——字重沒套上 semibold"
        )
        XCTAssertLessThan(primary / bold, 0.97, "主鈕文字不該是 bold（比值 \(primary / bold)）：稿 600")
        XCTAssertGreaterThan(primary / regular, 1.03, "主鈕文字應比 regular 重（比值 \(primary / regular)）")
    }

    /// 常數與渲染同源（iPad 行內鈕 `InlinePrimaryButtonLabel` 共用同一組常數）。
    func test_constants_matchDesign() {
        XCTAssertEqual(PrimaryButton.minHeight, 52)
        XCTAssertEqual(PrimaryButton.labelWeight, .semibold)
    }

    // MARK: - iPad 行內鈕（`RbEqx`，merge-review R1 M1／m1）

    /// 行內鈕與滿版主鈕同高：預設 52、AX3 由 padding 撐高（不是停在 52）。
    func test_inlineButton_defaultSizeRendersAt52() throws {
        let height = try renderedHeight(of: InlinePrimaryButtonLabel(icon: "photo.badge.plus", title: "加入照片"), .large)
        XCTAssertEqual(height, 52, accuracy: 0.5, "iPad 行內加照片鈕預設字級應為 h=52；實測 \(height)pt")
    }

    func test_inlineButton_accessibility3GrowsPastFloor() throws {
        let height = try renderedHeight(
            of: InlinePrimaryButtonLabel(icon: "photo.badge.plus", title: "加入照片"), .accessibility3
        )
        XCTAssertGreaterThanOrEqual(height, 79, "iPad 行內鈕 AX3 應由 padding 撐到 ≥79；實測 \(height)pt")
    }

    /// 行內鈕文字與滿版主鈕同字重。兩邊套同一個殼（底色、外框），墨量只差字重。
    func test_inlineButton_labelMatchesPrimaryWeight() throws {
        let inline = try ink(of: InlinePrimaryButtonLabel(icon: "photo.badge.plus", title: "加入照片")
            .frame(maxWidth: .infinity)
            .primaryButtonSurface())
        let primary = try ink(of: PrimaryButton(icon: "photo.badge.plus", title: "加入照片", action: {}))
        XCTAssertEqual(
            inline / primary, 1, accuracy: 0.05,
            "行內鈕墨量應與滿版主鈕（semibold）一致；比值 \(inline / primary)——字重不同"
        )
    }

    // MARK: - 放不下一行要換行（LS-697）

    /// 窄欄、AX5、外面只給 52pt 的高度提案（iPad 三岔路同欄其他文字都 `fixedSize` 時的情況）：共用鈕要長成
    /// 兩行，不可截成一行。兩行＝字高約 57×2＋上下內距 16×2≈146pt。
    func test_primaryButton_narrowAndSqueezed_wrapsToTwoLines() throws {
        let height = try squeezedHeight(PrimaryButton(title: "輸入邀請碼", action: {}), width: 262)
        XCTAssertGreaterThanOrEqual(height, 140, "主鈕放不下一行時要換行長高；實測 \(height)pt＝字被截成一行")
    }

    func test_secondaryButton_narrowAndSqueezed_wrapsToTwoLines() throws {
        let height = try squeezedHeight(SecondaryButton(title: "我要自己建立家庭", action: {}), width: 294)
        XCTAssertGreaterThanOrEqual(height, 140, "次鈕放不下一行時要換行長高；實測 \(height)pt＝字被截成一行")
    }

    // MARK: - 渲染

    private func squeezedHeight(_ view: some View, width: CGFloat) throws -> CGFloat {
        let renderer = ImageRenderer(content: view.environment(\.dynamicTypeSize, .accessibility5))
        renderer.proposedSize = ProposedViewSize(width: width, height: PrimaryButton.minHeight)
        renderer.scale = Self.renderScale
        let image = try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像")
        return CGFloat(image.height) / Self.renderScale
    }

    private func renderedHeight(_ size: DynamicTypeSize) throws -> CGFloat {
        try renderedHeight(of: PrimaryButton(icon: "paperplane", title: "寄送驗證碼", action: {}), size)
    }

    private func renderedHeight(of view: some View, _ size: DynamicTypeSize) throws -> CGFloat {
        let content = view
            .frame(width: Self.width)
            .environment(\.dynamicTypeSize, size)
        let renderer = ImageRenderer(content: content)
        renderer.scale = Self.renderScale
        let image = try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像")
        return CGFloat(image.height) / Self.renderScale
    }

    private func inkOfPrimaryButton() throws -> Double {
        // 無 icon：墨量只來自文字。固定 60 高讓兩邊影像尺寸一致。
        try ink(of: PrimaryButton(icon: nil, title: "加入照片", action: {}))
    }

    private func inkOfReferenceLabel(weight: Font.Weight) throws -> Double {
        try ink(of: Text("加入照片")
            .appFont(.body, weight: weight)
            .frame(maxWidth: .infinity)
            .frame(minHeight: PrimaryButton.minHeight)
            .primaryButtonSurface())
    }

    private func ink(of view: some View) throws -> Double {
        let content = view
            .frame(width: Self.width, height: PrimaryButton.minHeight)
            // 圓角外的透明像素也墊按鈕底色，兩邊底色一致（取樣點 (1,1) 落在按鈕圓角外）。
            .background(Color.lsPrimaryFill)
            .environment(\.dynamicTypeSize, .large)
        let renderer = ImageRenderer(content: content)
        renderer.scale = Self.renderScale
        let image = try XCTUnwrap(renderer.cgImage, "ImageRenderer 沒有產出影像")
        let pixels = try SRGBPixels(image)
        let background = pixels.luminance(column: 1, row: 1)
        var total = 0.0
        for row in 0..<pixels.height {
            for column in 0..<pixels.width {
                total += abs(pixels.luminance(column: column, row: row) - background)
            }
        }
        return total
    }
}
