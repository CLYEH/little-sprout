import SwiftUI

/// 動態的「第一次吃到〇〇」卡片（LS-383；LS-712 柔粉版）：誰記錄的、食物貼紙與反應、一句話、照片，
/// 最下面一列打開寶貝的飲食圖鑑。食物記錄沒有喜歡與留言（`food_first` 不是 `content_target_type`）。
///
/// 整張卡點了開記錄詳情，由外層 `TimelineView.cardView(for:)` 的 `NavigationLink` 負責；圖鑑列是卡內另一個
/// `NavigationLink`，巢狀可點元件的觸控交給最深的那一層（同 `InteractionRow`）。
struct FoodFirstCardView: View {
    let content: FoodFirstContent
    let child: Child
    let timelineStore: TimelineStore
    let familyStore: FamilyStore

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static let stickerSize: CGFloat = 72

    private var isAccessibilityLayout: Bool { dynamicTypeSize.isAccessibilitySize }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                FeedAuthorRow(author: familyStore.feedAuthor(id: content.record.authorID), meta: meta)
                VStack(alignment: .leading, spacing: AppSpacing.group) {
                    headRow
                    if let note = FoodFirstCardCopy.note(content.record) {
                        Text(note)
                            .appFont(.body)
                            .foregroundStyle(Color.lsTextPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("foodFirstCard.note")
                    }
                }
                .padding(.horizontal, AppSpacing.cardPadding)
                .padding(.bottom, AppSpacing.cardPadding)
                if let photo = content.photo {
                    FeedPhotoMosaic(photos: [photo], remainingCount: 0, timelineStore: timelineStore)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("照片")
                        .accessibilityAddTraits(.isImage)
                        .accessibilityIdentifier("foodFirstCard.photo")
                }
            }
            .accessibilityElement(children: .combine)
            Rectangle().fill(Color.lsBorder).frame(height: 1).accessibilityHidden(true)
            bookRow
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lsCardShell()
    }

    private var meta: String {
        // `first_tried_on` 是 UTC 午夜：日期換成裝置本地的同一天，年齡用 UTC 算才不會差一天。
        FeedCardMeta.text(
            date: BirthdayFormat.localMidnight(from: content.record.firstTriedOn), children: [child],
            ageAsOf: content.record.firstTriedOn, ageTimeZone: .gmt
        )
    }

    private var headRow: some View {
        let layout = isAccessibilityLayout
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: AppSpacing.group))
            : AnyLayout(HStackLayout(spacing: AppSpacing.group))
        return layout {
            FoodStickerImage(foodID: content.item.id, size: Self.stickerSize, isGrayscale: false)
            VStack(alignment: .leading, spacing: AppSpacing.tight) {
                Text(FoodFirstCardCopy.headline(foodName: content.item.nameZh))
                    .appFont(.body, weight: .bold)
                    .foregroundStyle(Color.lsTextPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("foodFirstCard.headline")
                if let reaction = FoodFirstCardCopy.reaction(content.record) {
                    HStack(spacing: AppSpacing.tight) {
                        FoodReactionIcon(reaction: reaction).appIconFrame(.small)
                        Text(reaction.label).appFont(.note, weight: .semibold)
                    }
                    .foregroundStyle(Color.lsTextSecondary)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("foodFirstCard.reaction")
                }
            }
        }
    }

    private var bookRow: some View {
        NavigationLink(value: TimelineRoute.foodBook(for: content)) {
            HStack(spacing: AppSpacing.label) {
                Image(systemName: "book").appIconFrame(.medium).accessibilityHidden(true)
                Text(FoodFirstCardCopy.bookRowLabel(childName: child.name, category: content.item.category))
                    .appFont(.body, weight: .semibold)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right").appIconFrame(.small).accessibilityHidden(true)
            }
            .foregroundStyle(Color.lsAccent)
            .padding(.vertical, 10)
            .padding(.horizontal, AppSpacing.cardPadding)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(QAAccessibilityID.timelineFoodFirstBookRow)
    }
}
