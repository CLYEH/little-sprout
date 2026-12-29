import SwiftUI

/// 動態的日記卡：誰寫的、哪一天、內文、最多三張照片、喜歡與留言。整張卡由 `TimelineView` 包成
/// 開啟回憶詳情的連結，所以這裡只排版；喜歡與留言按鈕留在合併元素之外（見 `InteractionRow`）。
struct DiaryCardView: View {
    let content: DiaryContent
    /// 這篇標記的寶貝，由 `TimelineView.taggedChildren(for:)` 解析好傳入。
    let taggedChildren: [Child]
    let timelineStore: TimelineStore
    let familyStore: FamilyStore
    let refId: UUID
    var onOpenComments: () -> Void = {}

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                FeedAuthorRow(
                    author: familyStore.feedAuthor(id: content.authorID),
                    meta: FeedCardMeta.text(
                        date: BirthdayFormat.localMidnight(from: content.entryDate), children: taggedChildren,
                        ageAsOf: content.entryDate, ageTimeZone: .gmt
                    )
                )
                Text(content.body)
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextPrimary)
                    .multilineTextAlignment(.leading)
                    // 大字級一行只有幾個字，多留幾行；全文在回憶詳情。
                    .lineLimit(dynamicTypeSize.isAccessibilitySize ? 8 : 4)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, AppSpacing.cardPadding)
                    .padding(.bottom, AppSpacing.cardPadding)
                if !content.previewPhotos.isEmpty {
                    FeedPhotoMosaic(
                        photos: Array(content.previewPhotos.prefix(3)),
                        remainingCount: max(0, content.totalPhotoCount - content.previewPhotos.count),
                        timelineStore: timelineStore
                    )
                }
            }
            .accessibilityElement(children: .combine)
            InteractionRow(
                kind: .diary, refId: refId, timelineStore: timelineStore, familyStore: familyStore,
                onOpenComments: onOpenComments
            )
        }
        .lsCardShell()
    }
}

#if DEBUG
#Preview {
    DiaryCardView(
        content: DiaryContent(
            body: "今天第一次自己翻身，笑得好開心，全家都在旁邊歡呼。", entryDate: Date(),
            previewPhotos: (0..<3).map { index in
                MediaContent(
                    id: UUID(), type: .photo, width: 4, height: 3, thumbWidth: nil, thumbHeight: nil,
                    storagePath: "preview/\(index).jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
                )
            },
            totalPhotoCount: 6
        ),
        taggedChildren: [
            Child(id: UUID(), name: "陳小安", birthday: Date(), avatarURL: nil, deletedAt: nil, createdAt: Date())
        ],
        timelineStore: .preview(), familyStore: .preview(), refId: UUID()
    )
    .padding()
    .appBackground()
}
#endif
