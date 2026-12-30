import SwiftUI

/// 回憶詳情與加入照片的頁首（LS-712）：左邊一顆文字按鈕、中間標題，固定在上方。
/// 輔助使用字級改成按鈕在上、標題在下；手機橫向高度不夠，維持一列。
struct FeedPageHeader: View {
    let title: String
    let actionTitle: String
    var actionIcon: String?
    var isActionDisabled = false
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isStacked: Bool { dynamicTypeSize.isAccessibilitySize && verticalSizeClass != .compact }

    var body: some View {
        Group {
            if isStacked {
                VStack(alignment: .leading, spacing: 0) {
                    actionButton
                    titleText
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.bottom, AppSpacing.label)
            } else {
                ViewThatFits(in: .horizontal) {
                    // 右邊留一份同寬的隱形按鈕，標題才會真的置中、也不會疊到按鈕。
                    HStack(spacing: AppSpacing.label) {
                        actionButton
                        Spacer(minLength: 0)
                        titleText
                        Spacer(minLength: 0)
                        actionButton.hidden().accessibilityHidden(true)
                    }
                    HStack(spacing: AppSpacing.item) {
                        actionButton
                        titleText
                        Spacer(minLength: 0)
                    }
                }
            }
        }
        .padding(.horizontal, AppSpacing.entryPad)
        .frame(minHeight: 52)
        // 上下排時靠左，iPad 要對齊下面置中的內容欄，不是螢幕邊緣。
        .frame(maxWidth: isStacked ? FeedLayout.columnWidth : .infinity)
        .frame(maxWidth: .infinity)
        .background(Color.lsBackground)
    }

    private var titleText: some View {
        Text(title)
            .appFont(.display, weight: .bold)
            .foregroundStyle(Color.lsTextPrimary)
            .accessibilityAddTraits(.isHeader)
    }

    private var actionButton: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.tight) {
                if let actionIcon {
                    Image(systemName: actionIcon).appIconFrame(.small).accessibilityHidden(true)
                }
                Text(actionTitle).appFont(.body, weight: .semibold)
            }
            .frame(minWidth: 48, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .foregroundStyle(Color.lsAccent)
        .disabled(isActionDisabled)
    }
}

#Preview {
    VStack {
        FeedPageHeader(title: "回憶", actionTitle: "返回", actionIcon: "chevron.left", action: {})
        FeedPageHeader(title: "加入照片", actionTitle: "取消", action: {})
    }
}
