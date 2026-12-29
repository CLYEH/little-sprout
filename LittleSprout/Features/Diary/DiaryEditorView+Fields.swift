import SwiftUI

/// 分享對象、文字、寶貝與日期（LS-712）。
extension DiaryEditorView {
    // MARK: - 分享對象

    var recipientRow: some View {
        let author = familyStore.feedAuthor(id: familyStore.ownerUserID)
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.label))
            : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            ProfilePrintChip(size: 44, avatarURL: author.avatarURL)
            VStack(alignment: .leading, spacing: 0) {
                Text(author.name)
                    .appFont(.body, weight: .semibold)
                    .foregroundStyle(Color.lsTextPrimary)
                Text(familyStore.myFamily.map { "分享給・\($0.name)" } ?? "分享給家人")
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 文字

    private static let wordsPrompt = "這一刻，想記下什麼？"
    private static let wordsPlaceholder = "寫幾個字給家人看"
    /// 系統輸入框自己的內距；用來把字對齊卡片的 16 內距。
    private static let editorInset = CGSize(width: 5, height: 8)

    func wordsCard(minHeight: CGFloat) -> some View {
        @Bindable var store = store
        return VStack(alignment: .leading, spacing: 0) {
            Text(Self.wordsPrompt)
                .appFont(.body, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
            // 隱形的同一段文字撐出高度，輸入框跟著長高；超過上限才在框內捲動。
            Text(store.body.isEmpty ? Self.wordsPlaceholder : store.body + " ")
                .appFont(.body)
                .padding(.vertical, Self.editorInset.height)
                .frame(
                    maxWidth: .infinity, minHeight: minHeight, maxHeight: max(320, minHeight), alignment: .topLeading
                )
                .hidden()
                .overlay(alignment: .topLeading) {
                    TextEditor(text: $store.body)
                        .appFont(.body)
                        .foregroundStyle(Color.lsTextPrimary)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, -Self.editorInset.width)
                        .focused($isBodyFocused)
                        .disabled(store.publishState.isInFlight)
                        .accessibilityLabel(Self.wordsPrompt)
                        .accessibilityHint(Self.wordsPlaceholder)
                        .accessibilityIdentifier(QAAccessibilityID.diaryBodyEditor)
                }
                .overlay(alignment: .topLeading) {
                    if store.body.isEmpty {
                        Text(Self.wordsPlaceholder)
                            .appFont(.body)
                            .foregroundStyle(Color.lsTextSecondary)
                            .padding(.vertical, Self.editorInset.height)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
            if store.showsEmptyBodyMessage {
                replyRow(text: "還沒寫內容，加幾個字再分享吧。")
            }
        }
        .padding(AppSpacing.item)
        .contentShape(Rectangle())
        .onTapGesture { isBodyFocused = true }
        .lsCardShell()
    }

    // MARK: - 寶貝與日期

    /// 放得下就並排，放不下（多個寶貝、大字級）改上下排。
    @ViewBuilder
    var detailChips: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: AppSpacing.label) { childChip; dateChip }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: AppSpacing.label) { childChip; dateChip }
                VStack(alignment: .leading, spacing: AppSpacing.label) { childChip; dateChip }
            }
        }
    }

    private var childChip: some View {
        chip(label: "寶貝：\(selectedChildrenSummaryText)", title: selectedChildrenSummaryText) {
            showsAttributionSheet = true
        } leading: {
            selectedChildrenAvatars
        }
        .accessibilityIdentifier(QAAccessibilityID.diaryChildChip)
    }

    private var dateChip: some View {
        let title = FeedCardMeta.dayText(store.entryDate)
        return chip(label: "日期：\(title)", title: title) {
            showsDatePicker = true
        } leading: {
            Image(systemName: "calendar").appIconFrame(.medium)
        }
        .accessibilityIdentifier(QAAccessibilityID.diaryDateChip)
    }

    private func chip(
        label: String, title: String, action: @escaping () -> Void, @ViewBuilder leading: () -> some View
    ) -> some View {
        let shape = RoundedRectangle(cornerRadius: 24)
        return Button(action: action) {
            HStack(spacing: AppSpacing.label) {
                leading()
                Text(title).appFont(.body, weight: .semibold).multilineTextAlignment(.leading)
                Image(systemName: "chevron.down").appIconFrame(.small)
            }
            .foregroundStyle(Color.lsAccent)
            .padding(.vertical, AppSpacing.label)
            .padding(.horizontal, AppSpacing.cardPadding)
            .frame(minHeight: 48)
            .background(Color.lsSurface, in: shape)
            .overlay(shape.strokeBorder(Color.lsControlLine, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .disabled(store.publishState.isInFlight)
        .accessibilityLabel(label)
    }

    private var selectedChildren: [Child] {
        childrenStore.activeChildren.filter { store.selectedChildIDs.contains($0.id) }
    }

    private var selectedChildrenSummaryText: String {
        store.isUnspecifiedChild ? "不指定寶貝" : selectedChildren.map(\.name).joined(separator: "、")
    }

    @ViewBuilder
    private var selectedChildrenAvatars: some View {
        let size: CGFloat = dynamicTypeSize.isAccessibilitySize ? 48 : 28
        if selectedChildren.isEmpty {
            // 最大字級時寬度留給文字，「不指定寶貝」才不會折成兩行。
            if !dynamicTypeSize.isAccessibilitySize { Image(systemName: "person.2").appIconFrame(.medium) }
        } else {
            HStack(spacing: -size / 3) {
                ForEach(selectedChildren.prefix(2)) { child in
                    ChildAvatarView(name: child.name, size: size, avatarURL: childrenStore.avatarURL(for: child))
                }
            }
        }
    }

    // MARK: - 私密說明

    var privacyNote: some View {
        HStack(alignment: .firstTextBaseline, spacing: AppSpacing.label) {
            Image(systemName: "lock").appIconFrame(.small).accessibilityHidden(true)
            Text("只有家人看得到這則回憶")
                .appFont(.note)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Color.lsTextSecondary)
        .padding(.horizontal, 4)
    }
}
