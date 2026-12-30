import SwiftUI

/// 待處理件數的小圓標（LS-727：有家人等待核准加入）。0 時不佔位置。
///
/// 固定字級、不隨 Dynamic Type 放大：它只是把人帶過去的記號，看得懂的說明一定另有文字——設定頁「邀請家人」列
/// 的副標、分頁列的 VoiceOver 值與長按放大檢視。旁邊沒有那段文字時給 `accessibilityText`，否則對 VoiceOver 隱藏。
struct CountBadge: View {
    enum Size {
        case regular, large

        var font: CGFloat { self == .regular ? 13 : 17 }
        var side: CGFloat { self == .regular ? 20 : 26 }
    }

    let count: Int
    var size: Size = .regular
    var accessibilityText: String?

    var body: some View {
        if count > 0 {
            Text(count > 99 ? "99+" : "\(count)")
                .font(.system(size: size.font, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(Color.lsOnAccent)
                .lineLimit(1)
                .fixedSize()
                .padding(.horizontal, 5)
                .frame(minWidth: size.side, minHeight: size.side)
                .background(Color.lsAccent, in: Capsule())
                .accessibilityLabel(accessibilityText ?? "")
                .accessibilityHidden(accessibilityText == nil)
        }
    }
}

#Preview {
    HStack(spacing: AppSpacing.item) {
        CountBadge(count: 1)
        CountBadge(count: 12)
        CountBadge(count: 120, size: .large)
    }
    .padding()
}
