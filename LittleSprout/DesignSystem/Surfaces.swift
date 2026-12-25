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
    /// `isDimmed`（暫時不可按）：畫面底色、`text-secondary` 字、`border` 細框——不能用柔粉系，否則
    /// 看起來像主鈕。
    func secondaryButtonSurface(isDimmed: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
        return foregroundStyle(isDimmed ? Color.lsTextSecondary : Color.lsAccent)
            .background(isDimmed ? Color.lsBackground : Color.lsSurface, in: shape)
            .overlay(shape.strokeBorder(isDimmed ? Color.lsBorder : Color.lsControlLine, lineWidth: 1))
    }
}
