import SwiftUI

/// LS-218：留言清單本體——「載入更早的留言」（票文範圍 2）＋逐則留言列＋送出後捲到底（票文
/// 範圍 3）。拆到獨立檔案的理由見 `CommentsSheetView.swift` 檔頭註解。
extension CommentsSheetView {
    var commentsList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: AppSpacing.section) {
                    if store.hasEarlier {
                        loadEarlierButton
                    }
                    ForEach(store.comments) { comment in
                        commentRow(comment).id(comment.id)
                    }
                }
            }
            // 首次出現與最後一則換人時（LS-725：重抓沒有新留言就不動使用者的捲動位置）。
            .task(id: store.comments.last?.id) {
                scrollToBottom(proxy)
            }
            .onChange(of: draftSendSucceededTick) {
                scrollToBottom(proxy)
            }
        }
    }

    /// LS-725：畫面上是上次的留言，重抓失敗要說。放在清單外——清單打開時會捲到最底，放裡面看不到。
    func refreshFailureRow(_ error: AppError) -> some View {
        HStack(spacing: AppSpacing.group) {
            Text(error.userFacingMessage).appFont(.note).foregroundStyle(Color.lsTextSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                Task { await store.loadInitial() }
            } label: {
                Text("重試")
                    .appFont(.note, weight: .semibold)
                    .foregroundStyle(Color.lsAccent)
                    .frame(minWidth: 48, minHeight: 48)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier(QAAccessibilityID.commentRetryButton)
        }
    }

    private func scrollToBottom(_ proxy: ScrollViewProxy) {
        guard let last = store.comments.last else { return }
        withAnimation { proxy.scrollTo(last.id, anchor: .bottom) }
    }

    var loadEarlierButton: some View {
        HStack {
            Spacer(minLength: 0)
            Group {
                if store.loadEarlierState.isSubmitting {
                    ProgressView()
                } else {
                    Button {
                        Task { await store.loadEarlier() }
                    } label: {
                        Text("載入更早的留言")
                            .appFont(.note, weight: .semibold)
                            .foregroundStyle(Color.lsAccent)
                            .padding(.vertical, AppSpacing.item)
                            .padding(.horizontal, AppSpacing.item)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier(QAAccessibilityID.commentLoadEarlierButton)
                    // LS-725：重抓完成前按了也不會載入，畫成停用。
                    .disabled(store.initialLoadState.isSubmitting)
                    .opacity(store.initialLoadState.isSubmitting ? 0.5 : 1)
                }
            }
            Spacer(minLength: 0)
        }
    }

    func commentRow(_ comment: CommentRecord) -> some View {
        Button {
            rowTapped(comment)
        } label: {
            Group {
                if pageHeader == nil { sheetRowLabel(comment) } else { pageRowLabel(comment) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isRowActionsReady)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(QAAccessibilityID.commentRow(id: comment.id.uuidString))
        .accessibilityHint("開啟這則留言的操作選項")
    }

    private func commentAvatar(_ comment: CommentRecord, size: CGFloat) -> some View {
        ProfilePrintChip(size: size, avatarURL: familyStore.avatarDisplayURL(rawValue: comment.authorAvatarURL))
    }

    private func sheetRowLabel(_ comment: CommentRecord) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.group) {
            commentAvatar(comment, size: avatarSize)
            VStack(alignment: .leading, spacing: AppSpacing.tight) {
                HStack(spacing: AppSpacing.tight) {
                    Text(comment.authorDisplayName).appFont(.note, weight: .semibold)
                        .foregroundStyle(Color.lsTextPrimary)
                    Text("·").appFont(.note).foregroundStyle(Color.lsTextSecondary)
                    Text(JoinRequestTimeFormatter.format(comment.createdAt))
                        .appFont(.note).foregroundStyle(Color.lsTextSecondary)
                }
                commentBody(comment)
            }
        }
    }

    /// 頁內留言（LS-712）：頭像＋泡泡；輔助使用字級頭像在上、泡泡用滿整欄。
    private func pageRowLabel(_ comment: CommentRecord) -> some View {
        let isStacked = dynamicTypeSize.isAccessibilitySize
        let layout = isStacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.label))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return layout {
            commentAvatar(comment, size: isStacked ? 64 : 44)
            VStack(alignment: .leading, spacing: 2) {
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: AppSpacing.label) { nameAndTime(comment) }
                    VStack(alignment: .leading, spacing: 0) { nameAndTime(comment) }
                }
                commentBody(comment)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, AppSpacing.group)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.lsBackground, in: RoundedRectangle(cornerRadius: AppSpacing.radiusLarge))
        }
    }

    @ViewBuilder
    private func nameAndTime(_ comment: CommentRecord) -> some View {
        Text(comment.authorDisplayName).appFont(.body, weight: .semibold).foregroundStyle(Color.lsTextPrimary)
            .multilineTextAlignment(.leading)
        Text(JoinRequestTimeFormatter.format(comment.createdAt)).appFont(.note)
            .foregroundStyle(Color.lsTextSecondary)
    }

    private func commentBody(_ comment: CommentRecord) -> some View {
        Text(comment.body)
            .appFont(.body)
            .foregroundStyle(Color.lsTextPrimary)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
    }
}
