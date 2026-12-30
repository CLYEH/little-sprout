import SwiftUI

/// 動態的照片卡：誰分享的、哪一天、滿版照片、喜歡與留言。影片只顯示縮圖與「影片 M:SS」徽章，
/// 不自動播放也不內嵌播放器；卡片本身點了不會開新畫面（單張照片沒有詳情頁）。
struct PhotoCardView: View {
    let content: MediaContent
    /// 這張照片標記的寶貝，由 `TimelineView.taggedChildren(for:)` 解析好傳入。
    let taggedChildren: [Child]
    /// 拍攝日（沒有時是上傳日）；年齡以這天計算，不是今天。
    let occurredAt: Date
    let timelineStore: TimelineStore
    let familyStore: FamilyStore
    var onOpenComments: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                FeedAuthorRow(
                    author: familyStore.feedAuthor(id: content.authorID),
                    meta: FeedCardMeta.text(date: occurredAt, children: taggedChildren, ageAsOf: occurredAt)
                )
                FeedPhotoMosaic(photos: [content], remainingCount: 0, timelineStore: timelineStore)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(photoLabel)
                    .accessibilityAddTraits(.isImage)
            }
            .accessibilityElement(children: .combine)
            InteractionRow(
                kind: .media, refId: content.id, timelineStore: timelineStore, familyStore: familyStore,
                onOpenComments: onOpenComments
            )
        }
        .lsCardShell()
    }

    private var photoLabel: String {
        content.type == .video
            ? VideoDurationFormat.badgeText(duration: timelineStore.displayDuration(for: content)) : "照片"
    }
}

#if DEBUG
#Preview {
    PhotoCardView(
        content: MediaContent(
            id: UUID(), type: .photo, width: 4, height: 3, thumbWidth: nil, thumbHeight: nil,
            storagePath: "preview/photo.jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
        ),
        taggedChildren: [], occurredAt: Date(), timelineStore: .preview(), familyStore: .preview()
    )
    .padding()
    .appBackground()
}
#endif
