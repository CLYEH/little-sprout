import Foundation

/// 間距與尺寸 token。圓角、按鈕內距、卡片內距取自柔粉提案元件（LS-507：`KQFqi`／`dSNcO`）；其餘沿用
/// 設計語言 v3.3（提案只給「常用間距 10–16」，`group`／`item` 落在範圍內；頁邊距等版面值待批 1 起）。
///
/// 這些是版面間距／內距值，不隨 Dynamic Type 縮放——控制項的高度改由「內容高度 + 這些
/// padding」自然推導（見 Handoff Notes「點擊目標」段），字級變大時控制項跟著長高，不需要
/// 另外把間距本身也做成 `@ScaledMetric`（那是給 icon／字級用的，見 `Typography.swift`）。
enum AppSpacing {
    static let tight: CGFloat = 6
    static let label: CGFloat = 8
    static let group: CGFloat = 12
    static let item: CGFloat = 16
    static let block: CGFloat = 24
    static let section: CGFloat = 44

    static let controlPaddingNav: CGFloat = 9
    static let controlPaddingTap: CGFloat = 9.5
    static let controlPaddingMedium: CGFloat = 15.5
    /// `cmp/Button Primary`／`Secondary`（`KQFqi`／`o9DR9i` padding [10, 12]）。
    static let controlPaddingCTA: CGFloat = 10
    /// 同上的 AX 變體（`YWBav`／`lAKcR` padding [16, 20]）。
    static let controlPaddingCTAAccessibility: CGFloat = 16

    static let insetCard: CGFloat = 20
    /// `cmp/Card Post`（`dSNcO`）卡內文字的內距。
    static let cardPadding: CGFloat = 12
    static let screenPad: CGFloat = 24
    static let screenPadLarge: CGFloat = 40
    /// 進入流程各板的頁邊距（LS-685；稿面內容欄 x=16、寬 358）。
    static let entryPad: CGFloat = 16
    static let cornerOut: CGFloat = 5

    /// 按鈕與控制項（`cmp/Button *` cornerRadius 12）。
    static let radiusMedium: CGFloat = 12
    /// 卡片（`cmp/Card Post` cornerRadius 16）。
    static let radiusLarge: CGFloat = 16

    static let printEdge: CGFloat = 8
    static let printEdgeBottom: CGFloat = 8

    /// LS-98：01-iPad 稿面（`design/littlesprout.pen` frame `BDrtd`／`App Name (Wordmark)`
    /// 節點 `A6DnYR`）量到的字標整張圖寬，`WelcomeView.regularLayout` 用（`BrandWordmark.imageWidth`）。
    static let wordmarkWidthIPad: CGFloat = 247
}
