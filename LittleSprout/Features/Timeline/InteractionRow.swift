import SwiftUI

/// 喜歡與留言（LS-216；LS-712 改成柔粉版）——日記、相簿、照片卡與回憶詳情共用一份。
///
/// 結構：摘要列（「2 位家人喜歡」「2 則留言」，數字 0 就不出現）＋分隔線＋兩顆等寬按鈕。
/// 輔助使用字級的摘要與按鈕都改成上下排、靠左。元件自己帶左右內距，呼叫端讓它貼齊卡片邊緣。
///
/// **不能放進 `.accessibilityElement(children: .combine)`**：卡片整張包在 `NavigationLink` 裡，
/// 合併後 VoiceOver 只剩一個元素、這幾顆按鈕會按不到。呼叫端只把「純顯示」那段合併，這個元件當手足節點。
/// 巢狀按鈕的觸控由最深的按鈕接走，不會同時觸發整張卡片（LS-216 在模擬器驗過）。
struct InteractionRow: View {
    let kind: FeedKind
    let refId: UUID
    let timelineStore: TimelineStore
    let familyStore: FamilyStore
    /// 留言按鈕與「N 則留言」：動態卡片開留言 sheet，回憶詳情把游標放進頁尾的留言欄。
    var onOpenComments: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var isToggling = false
    @State private var toggleError: AppError?
    @State private var likersSheetPresented = false

    private var isAccessibilityLayout: Bool { dynamicTypeSize.isAccessibilitySize }
    private var targetKey: String { TimelineEntry.id(kind: kind, refId: refId) }
    private var reaction: ReactionState { timelineStore.reactionState(forKey: targetKey) }
    private var commentCount: Int { timelineStore.commentCount(forKey: targetKey) }

    /// 摘要字色與按鈕字色；`InteractionRowContrastTests` 驗對比。
    static let summaryForeground = Color.lsTextSecondary
    static let buttonForeground = Color.lsAccent

    private static let buttonMinHeight: CGFloat = 52

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if reaction.count > 0 || commentCount > 0 { summary }
            Rectangle().fill(Color.lsBorder).frame(height: 1).accessibilityHidden(true)
            let layout = isAccessibilityLayout
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
            layout {
                likeToggle
                commentButton
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .sheet(isPresented: $likersSheetPresented) {
            LikersListSheet(
                kind: kind, refId: refId, timelineStore: timelineStore, familyStore: familyStore,
                likeCount: reaction.count
            )
        }
        .alert(
            "按喜歡失敗",
            isPresented: Binding(get: { toggleError != nil }, set: { if !$0 { toggleError = nil } }),
            presenting: toggleError
        ) { _ in
            Button("好", role: .cancel) {}
        } message: { error in
            Text(error.userFacingMessage)
        }
    }

    // MARK: - 摘要列

    private var summary: some View {
        let layout = isAccessibilityLayout
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: AppSpacing.item))
        return layout {
            if reaction.count > 0 {
                summaryButton("\(reaction.count) 位家人喜歡", element: "countZone", hint: "顯示喜歡的家人") {
                    likersSheetPresented = true
                }
            }
            if commentCount > 0 {
                summaryButton("\(commentCount) 則留言", element: "commentCount", hint: "看留言", action: onOpenComments)
            }
        }
        .padding(.horizontal, AppSpacing.cardPadding)
        .padding(.top, isAccessibilityLayout ? AppSpacing.group : 0)
    }

    private func summaryButton(
        _ title: String, element: String, hint: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .appFont(.note)
                .foregroundStyle(Self.summaryForeground)
                .multilineTextAlignment(.leading)
                .frame(minWidth: 48, minHeight: isAccessibilityLayout ? 56 : 48, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(QAAccessibilityID.interactionRowElement(kind: kind.rawValue, element: element))
        .accessibilityHint(hint)
    }

    // MARK: - 按鈕

    private var likeToggle: some View {
        Button(action: toggleLike) {
            buttonLabel(
                icon: reaction.reactedByMe ? "heart.fill" : "heart", title: reaction.reactedByMe ? "已喜歡" : "喜歡"
            )
        }
        .buttonStyle(.plain)
        .disabled(isToggling)
        .accessibilityIdentifier(QAAccessibilityID.interactionRowElement(kind: kind.rawValue, element: "likeToggle"))
        .accessibilityLabel(reaction.reactedByMe ? "已喜歡" : "喜歡")
        .accessibilityAddTraits(reaction.reactedByMe ? .isSelected : [])
    }

    private var commentButton: some View {
        Button(action: onOpenComments) { buttonLabel(icon: "message", title: "留言") }
            .buttonStyle(.plain)
            .accessibilityIdentifier(
                QAAccessibilityID.interactionRowElement(kind: kind.rawValue, element: "commentButton")
            )
            .accessibilityLabel("留言，\(commentCount) 則")
    }

    private func buttonLabel(icon: String, title: String) -> some View {
        HStack(spacing: AppSpacing.label) {
            Image(systemName: icon).appIconFrame(.medium).accessibilityHidden(true)
            Text(title).appFont(.body, weight: .semibold)
        }
        .foregroundStyle(Self.buttonForeground)
        .padding(.vertical, 10)
        .padding(.horizontal, AppSpacing.cardPadding)
        .frame(
            maxWidth: .infinity, minHeight: Self.buttonMinHeight, alignment: isAccessibilityLayout ? .leading : .center
        )
        .contentShape(Rectangle())
    }

    private func toggleLike() {
        guard let familyID = timelineStore.familyID, !isToggling else { return }
        isToggling = true
        Task {
            defer { isToggling = false }
            do {
                try await timelineStore.toggleReaction(kind: kind, refId: refId, familyID: familyID)
            } catch {
                toggleError = AppError.map(error)
            }
        }
    }
}

#if DEBUG
#Preview {
    let store = TimelineStore.preview()
    let refId = UUID()
    store.seedReactionState(
        ReactionState(count: 3, reactedByMe: false), forKey: TimelineEntry.id(kind: .diary, refId: refId)
    )
    return InteractionRow(kind: .diary, refId: refId, timelineStore: store, familyStore: .preview())
        .lsCardShell()
        .padding()
        .appBackground()
}
#endif
