import SwiftUI

/// 柔粉社群視覺 token（LS-507；`docs/design-proposals/soft-social-20261009/` 的 `skill/references/visual-system.md`
/// 與板 `ev2Pc`），對應 Asset Catalog 的同名 Color Set（`Assets.xcassets`）。色值本身只在 Asset Catalog
/// 登記一次；淺／深兩組值由 `DesignTokenSnapshotTests` 逐一斷言。深色值是依提案 skill 推導的（提案未給）。
///
/// `primary-fill`／`on-primary`（柔粉底、深玫瑰字）兩個模式同值；`on-photo`（照片上的字）亦同。
/// `print-*`／`accent-on-paper` 沿用舊名但值與 `surface`／`text-*`／`accent` 相同（柔粉視覺沒有「紙」，深色跟著反轉）。
///
/// 待設計（提案沒有對應值，沿用 v3.3 舊值）：`danger`、`success`、`paper-shadow`、`photo-dim`、`home-indicator`、
/// `photo-corner`、`corner-fold`、`mount-pool`、`mount-pool-0`（後四個只剩尚未改版的畫面裝飾在用）。
extension Color {
    static let lsAccent = Color("accent")
    static let lsAccentOnPaper = Color("accent-on-paper")
    static let lsAccentSoft = Color("accent-soft")
    static let lsAppleBackground = Color("apple-bg")
    static let lsAppleForeground = Color("apple-fg")
    static let lsBackground = Color("bg")
    static let lsBackgroundLit = Color("bg-lit")
    static let lsBorder = Color("border")
    static let lsControlLine = Color("control-line")
    static let lsCornerFold = Color("corner-fold")
    static let lsDanger = Color("danger")
    static let lsGoogleBackground = Color("google-bg")
    static let lsGoogleForeground = Color("google-fg")
    static let lsGoogleLine = Color("google-line")
    static let lsHomeIndicator = Color("home-indicator")
    static let lsMountPool = Color("mount-pool")
    static let lsMountPoolFade = Color("mount-pool-0")
    static let lsOnAccent = Color("on-accent")
    static let lsOnPrimary = Color("on-primary")
    static let lsOnPhoto = Color("on-photo")
    static let lsPaperEdge = Color("paper-edge")
    static let lsPaperRule = Color("paper-rule")
    static let lsPaperShadow = Color("paper-shadow")
    static let lsPhotoCorner = Color("photo-corner")
    static let lsPhotoDim = Color("photo-dim")
    /// 照片上的徽章墊底（配 `lsOnPhoto` 白字）：畫在照片上的東西不隨外觀反轉，所以是固定的黑、不掛 Color Set。
    static let lsPhotoScrim = Color.black.opacity(0.75)
    static let lsPrimaryFill = Color("primary-fill")
    static let lsPrintInk = Color("print-ink")
    static let lsPrintInkSecondary = Color("print-ink-secondary")
    static let lsPrintPaper = Color("print-paper")
    static let lsSuccess = Color("success")
    static let lsSurface = Color("surface")
    static let lsSurface2 = Color("surface-2")
    static let lsTextPrimary = Color("text-primary")
    static let lsTextSecondary = Color("text-secondary")
}
