import SwiftUI

/// 柔粉提案元件的「殼」（LS-507）：卡片與主／次按鈕的底色、外框、圓角各只定義一次，元件與手刻版面共用。
extension View {
    /// `cmp/Card Post`（`dSNcO`）：白底、圓角 16、裁切；平面——無描邊、無陰影、無角托。
    func lsCardShell() -> some View {
        background(Color.lsSurface)
            .clipShape(RoundedRectangle(cornerRadius: AppSpacing.radiusLarge))
    }

    /// `cmp/Button Primary`（`KQFqi`）：柔粉底、深玫瑰字、1pt `control-line` 外框。
    func primaryButtonSurface(
        _ shape: some InsettableShape = RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
    ) -> some View {
        foregroundStyle(Color.lsOnPrimary)
            .background(Color.lsPrimaryFill, in: shape)
            .overlay(shape.strokeBorder(Color.lsControlLine, lineWidth: 1))
    }

    /// `cmp/Button Secondary`（`o9DR9i`）：白底、深玫瑰字、1pt `control-line` 外框。
    func secondaryButtonSurface(fill: Color = .lsSurface) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
        return foregroundStyle(Color.lsAccent)
            .background(fill, in: shape)
            .overlay(shape.strokeBorder(Color.lsControlLine, lineWidth: 1))
    }
}
