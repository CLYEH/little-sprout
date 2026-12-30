import SwiftUI

/// 動態的相簿卡：誰新增的、封面滿版、「相簿名・N 張相片」、喜歡與留言。
/// 相簿軟刪、改名、換封面後動態維持讀取當下的結果（見 `TimelineContentAssembler`）。
struct AlbumCardView: View {
    let content: AlbumContent
    let occurredAt: Date
    let timelineStore: TimelineStore
    let familyStore: FamilyStore
    let refId: UUID
    var onOpenComments: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                FeedAuthorRow(
                    author: familyStore.feedAuthor(id: content.authorID),
                    meta: FeedCardMeta.text(date: occurredAt, children: [], ageAsOf: occurredAt, note: "新增相簿")
                )
                if let cover = content.cover {
                    FeedPhotoMosaic(photos: [cover], remainingCount: 0, timelineStore: timelineStore)
                        .accessibilityHidden(true)
                }
                Text("\(content.title)・\(AlbumSignatureFormatter.countText(photoCount: content.photoCount))")
                    .appNumericFont(.body, weight: .semibold)
                    .foregroundStyle(Color.lsTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AppSpacing.cardPadding)
                    .padding(.top, content.cover == nil ? 0 : AppSpacing.cardPadding)
                    .padding(.bottom, AppSpacing.cardPadding)
                    .accessibilityLabel("\(content.title)，\(content.photoCount) 張相片")
            }
            .accessibilityElement(children: .combine)
            InteractionRow(
                kind: .album, refId: refId, timelineStore: timelineStore, familyStore: familyStore,
                onOpenComments: onOpenComments
            )
        }
        .lsCardShell()
    }
}

#if DEBUG
#Preview {
    AlbumCardView(
        content: AlbumContent(title: "2026 夏天的海邊", photoCount: 8, cover: nil), occurredAt: Date(),
        timelineStore: .preview(), familyStore: .preview(), refId: UUID()
    )
    .padding()
    .appBackground()
}
#endif
