import SwiftUI

/// 回憶詳情的整頁版面（LS-712）：回憶內容、留言、頁尾留言欄。載入、送出、檢舉、封鎖、刪除全部沿用 sheet 那一套，
/// 這裡只排版。
extension CommentsSheetView {
    private static var endAnchor: String { "comments.end" }

    func pageBody(header: @escaping PageHeader) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    header { isInputFocused = true }
                    pageComments
                        .padding(.horizontal, AppSpacing.cardPadding)
                        .padding(.top, AppSpacing.group)
                        .padding(.bottom, AppSpacing.item)
                    Color.clear.frame(height: 1).id(Self.endAnchor).accessibilityHidden(true)
                }
                .allowsHitTesting(!isContentPaused)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if targetGoneError == nil { dock }
            }
            .onChange(of: draftSendSucceededTick) { scrollToEnd(proxy) }
            .onChange(of: isInputFocused) { _, focused in
                guard focused else { return }
                Task {
                    // 等鍵盤升起、可視範圍縮小後再捲，不然會停在鍵盤後面。
                    try? await Task.sleep(for: .milliseconds(350))
                    scrollToEnd(proxy)
                }
            }
        }
    }

    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        withAnimation { proxy.scrollTo(Self.endAnchor, anchor: .bottom) }
    }

    // MARK: - 留言

    @ViewBuilder
    private var pageComments: some View {
        if targetGoneError != nil {
            retryableErrorState(.targetGone)
        } else if store.hasContent, !store.comments.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.group) {
                if case .failure(let error) = store.initialLoadState { refreshFailureRow(error) }
                if store.hasEarlier, store.initialLoadState == .success { loadEarlierButton }
                ForEach(store.comments) { commentRow($0) }
            }
        } else if case .failure(let error) = store.initialLoadState {
            retryableErrorState(CommentsErrorPresentation.make(from: error))
        } else if store.hasContent {
            VStack(alignment: .leading, spacing: 2) {
                Text("還沒有人留言").appFont(.body, weight: .semibold).foregroundStyle(Color.lsTextPrimary)
                Text("第一個跟家人說說話吧").appFont(.note).foregroundStyle(Color.lsTextSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        } else {
            skeletonList
        }
    }

    // MARK: - 頁尾留言欄

    private var dock: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: AppSpacing.label)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            TextField("寫下留言…", text: $draft, axis: .vertical)
                .appFont(.body)
                .foregroundStyle(Color.lsTextPrimary)
                .lineLimit(1...4)
                .focused($isInputFocused)
                .padding(.vertical, AppSpacing.label)
                .padding(.horizontal, AppSpacing.item)
                .frame(minHeight: 48)
                .background(Color.lsBackground, in: RoundedRectangle(cornerRadius: 24))
                .overlay(RoundedRectangle(cornerRadius: 24).strokeBorder(Color.lsControlLine, lineWidth: 1))
                .accessibilityIdentifier(QAAccessibilityID.commentInputField)
            // 大字級整列寬都給輸入欄，打了字才出現送出鈕。
            if !dynamicTypeSize.isAccessibilitySize || !isDraftBlank { pageSendButton }
        }
        .padding(.vertical, 9)
        .padding(.horizontal, AppSpacing.group)
        .frame(maxWidth: FeedLayout.columnWidth)
        .frame(maxWidth: .infinity)
        .background(Color.lsSurface.ignoresSafeArea(edges: [.bottom, .horizontal]))
        .overlay(alignment: .top) {
            Rectangle().fill(Color.lsBorder).frame(height: 1).ignoresSafeArea(edges: .horizontal)
        }
    }

    /// 還沒打字時按「送出」把游標放進留言欄，不做成按不動的灰鈕。
    private var pageSendButton: some View {
        Button {
            if isDraftBlank { isInputFocused = true } else { sendTapped() }
        } label: {
            Group {
                if store.sendState.isSubmitting {
                    ProgressView().tint(Color.lsOnPrimary)
                } else {
                    Text("送出").appFont(.body, weight: .semibold)
                }
            }
            .padding(.vertical, 10)
            .padding(.horizontal, AppSpacing.item)
            .frame(maxWidth: dynamicTypeSize.isAccessibilitySize ? .infinity : nil, minHeight: 48)
            .contentShape(Rectangle())
        }
        .primaryButtonSurface()
        .disabled(store.sendState.isSubmitting || !isSendReady)
        .accessibilityIdentifier(QAAccessibilityID.commentSendButton)
        .accessibilityLabel("送出留言")
    }
}
