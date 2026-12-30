import SwiftUI

/// `cmp/Tab Bar`（`Umbo7`；AX3 `x9L7US`，LS-507）——四顆分頁的滿版白底列：icon＋文字標籤＋選中指示條，
/// 上緣 1pt `border` 分隔線，白底延伸到 home indicator 之下。取代 `SectionTabView` 原本 `.tabItem`
/// 畫出的系統分頁列（系統列已用 `.toolbar(.hidden, for: .tabBar)` 隱藏，見 `RootView.swift`）。
///
/// 選中＝`accent` icon＋粗體標籤＋指示條；未選中＝`text-secondary`、指示條透明（保留高度，切換不跳動）。
///
/// 標籤字級跟著 Dynamic Type 到 AX2 為止：稿面 AX3 是兩字標籤 40pt，本 app 的「時間軸」三字放進四分之一
/// 螢幕寬，AX2（33pt）在 375pt 以上四顆能維持同一字級（320pt 寬時只有「時間軸」會再縮）；更大字級由
/// 長按的 large content viewer 補足。
struct SectionTabBar: View {
    @Binding var selection: AppSection
    /// LS-727：等待核准加入的家人數，顯示在「設定」圖示右上角。
    var pendingJoinCount: Int = 0
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var isAX3: Bool { dynamicTypeSize >= .accessibility3 }
    private var spacing: CGFloat { isAX3 ? 8 : 3 }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(AppSection.allCases) { section in
                tabCell(section)
            }
        }
        .padding(.vertical, 8)
        .padding(.horizontal, isAX3 ? 0 : AppSpacing.group)
        .background(Color.lsSurface.ignoresSafeArea(edges: .bottom))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.lsBorder).frame(height: 1)
        }
    }

    private func tabCell(_ section: AppSection) -> some View {
        let isSelected = section == selection
        let color = isSelected ? Color.lsAccent : Color.lsTextSecondary
        let pendingCount = section == .settings ? pendingJoinCount : 0
        let pendingText = FamilyStore.pendingJoinRequestsSummary(count: pendingCount)
        return Button {
            selection = section
        } label: {
            VStack(spacing: spacing) {
                Image(systemName: section.systemImage)
                    .font(.system(size: iconSize(selected: isSelected)))
                    .frame(height: isAX3 ? 32 : 26)
                    // 圓標左緣壓在圖示右上角、往外長，不擠動圖示也不影響列高。
                    .overlay(alignment: .topTrailing) {
                        CountBadge(count: pendingCount, size: isAX3 ? .large : .regular)
                            .alignmentGuide(.trailing) { $0[.leading] + 8 }
                            .alignmentGuide(.top) { $0[.top] + 4 }
                    }
                Text(section.title)
                    .appFont(.body, weight: isSelected ? .bold : .regular)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .dynamicTypeSize(...DynamicTypeSize.accessibility2)
                Capsule()
                    .fill(isSelected ? Color.lsAccent : Color.clear)
                    .frame(width: isAX3 ? 32 : 28, height: isAX3 ? 4 : 3)
            }
            .foregroundStyle(color)
            // `Umbo7` 每格 68 高；AX3 改由內容撐高。
            .frame(maxWidth: .infinity, minHeight: 68)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // 整顆 cell 是一個元素：`.combine` 會把可見標籤另外露成同名 static text，跟各頁自己的標題撞名。
        .accessibilityRepresentation {
            Button(section.title) { selection = section }
                // `SectionTabBarPushRegressionTests` 用 SF Symbol 名辨認本列的 cell（不與系統返回鈕撞名）。
                .accessibilityIdentifier(section.systemImage)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .accessibilityValue(pendingText ?? "")
        }
        .accessibilityShowsLargeContentViewer {
            Label(pendingText.map { "\(section.title)，\($0)" } ?? section.title, systemImage: section.systemImage)
        }
    }

    private func iconSize(selected: Bool) -> CGFloat {
        if isAX3 { return 30 }
        return selected ? 23 : 21
    }
}

#Preview("Default") {
    VStack {
        Spacer()
        SectionTabBar(selection: .constant(.timeline))
    }
    .background(Color.lsBackground)
}

#Preview("AX3") {
    VStack {
        Spacer()
        SectionTabBar(selection: .constant(.children), pendingJoinCount: 2)
    }
    .background(Color.lsBackground)
    .dynamicTypeSize(.accessibility3)
}
