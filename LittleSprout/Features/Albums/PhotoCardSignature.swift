import SwiftUI

/// 相簿分頁卡片（`AlbumSummaryCardView`）的寶貝署名（LS-365；LS-367 Notes `L0xP2` 實作契約；定案 1 `AGF13`／2 `LMMks`／
/// 3 `AoZvb`）。字串一律走 `AlbumSignatureFormatter`（「暱稱 ·(NBSP)年齡」，年齡內 NBSP／
/// WORD JOINER）——**不用** `MultiChildCaptionFormatter`（日記卡那套：多寶貝不帶「·」、年齡
/// 13pt、顏色隨深色反轉）。
///
/// 排列：`ViewThatFits(in: .horizontal)` 兩個候選，所有字級同一條規則——
///   1. 全部人用「、」串成單一 `Text`、`.lineLimit(1)`：一行放得下就用它。
///   2. 放不下 → `VStack` 每人一個 `Text`（不設 lineLimit，單人仍放不下時靠字元控制斷點：
///      姓名後折行、「·」領銜下一行），人與人之間 `personGap`（預設 8，隨字級放大，AX3 約 19）。
///   外層 `.accessibilityElement(children: .combine)`：不論落在哪個候選，VoiceOver 都把署名
///   念成一句。
///
/// 未標記：單一半形空白、保留一行高（卡高不變、角托不動），`.accessibilityHidden(true)`
/// 不念「未標記」（定案 2 `LMMks`）。
///
/// 樣式：`$print-ink-secondary`／`$fs-body`／regular——紙與墨不隨深色反轉（print-paper 家族）。
///
/// LS-389：相簿 tab 卡（`AlbumSummaryCardView`）署名列共用本型別的排列規則（LS-372 Notes `SLL6R`
/// 「多寶貝署名串接超出欄寬時改一行一人」），字級沿用該卡既有的 `$fs-meta`＋等寬數字——以
/// `fontToken`／`monospacedDigit` 帶入，照片卡維持預設。相簿卡稿面一行一人是純換行、人與人之間
/// 不另加間距（LS-142 `pNPuF`／`WiBHO`），以 `personSpacing: 0` 帶入；`nil`＝照片卡的 `personGap`。
struct PhotoCardSignature: View {
    let children: [Child]
    let asOf: Date
    var fontToken: AppFontToken = .body
    var monospacedDigit = false
    var personSpacing: CGFloat?

    @ScaledMetric(relativeTo: .body) private var personGap: CGFloat = 8

    var body: some View {
        Group {
            if children.isEmpty {
                Text(AlbumSignatureFormatter.signatureText(children: [], asOf: asOf, isOneLinePerPerson: false))
                    .accessibilityHidden(true)
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(AlbumSignatureFormatter.signatureText(
                        children: children, asOf: asOf, isOneLinePerPerson: false
                    ))
                    .lineLimit(1)
                    VStack(alignment: .leading, spacing: personSpacing ?? personGap) {
                        ForEach(children) { child in
                            Text(AlbumSignatureFormatter.segment(for: child, asOf: asOf))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier(QAAccessibilityID.photoCardSignature)
            }
        }
        .modifier(SignatureFont(token: fontToken, monospacedDigit: monospacedDigit))
        .foregroundStyle(Color.lsPrintInkSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SignatureFont: ViewModifier {
    let token: AppFontToken
    let monospacedDigit: Bool

    func body(content: Content) -> some View {
        if monospacedDigit {
            content.appNumericFont(token)
        } else {
            content.appFont(token)
        }
    }
}
