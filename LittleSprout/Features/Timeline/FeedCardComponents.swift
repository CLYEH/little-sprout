import SwiftUI

/// LS-712：動態卡片與回憶詳情共用的零件（作者列、滿版照片、多張照片拼圖）。

enum FeedLayout {
    /// iPad 上動態、回憶、加入照片的內容欄最寬 640，置中。
    static let columnWidth: CGFloat = 640
}

/// 卡片上「誰分享的」。
struct FeedAuthor: Equatable {
    let name: String
    let avatarURL: URL?
}

extension FamilyStore {
    /// 查不到人（成員還沒載入、已離開家庭、帳號已刪）時退回「家人」，不空著也不猜名字。
    func feedAuthor(id: UUID?) -> FeedAuthor {
        guard let id else { return FeedAuthor(name: "家人", avatarURL: nil) }
        if id == ownerUserID, let myProfile {
            return FeedAuthor(name: myProfile.displayName, avatarURL: avatarDisplayURL(rawValue: myProfile.avatarURL))
        }
        guard let member = members.first(where: { $0.userID == id }) else {
            return FeedAuthor(name: "家人", avatarURL: nil)
        }
        return FeedAuthor(name: member.displayName, avatarURL: avatarDisplayURL(rawValue: member.avatarURL))
    }
}

/// 頭像＋名字＋「今天・小禾・2 歲 3 個月」。輔助使用字級改成上下排，文字用整張卡的寬度。
struct FeedAuthorRow<Trailing: View>: View {
    let author: FeedAuthor
    let meta: String
    @ViewBuilder let trailing: Trailing

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    static func avatarSize(_ size: DynamicTypeSize) -> CGFloat { size.isAccessibilitySize ? 64 : 44 }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: AppSpacing.label) {
                    HStack(spacing: AppSpacing.group) {
                        avatar
                        Spacer(minLength: 0)
                        trailing
                    }
                    texts
                }
            } else {
                HStack(spacing: 10) {
                    avatar
                    texts
                    trailing
                }
            }
        }
        .padding(AppSpacing.cardPadding)
    }

    private var avatar: some View {
        ProfilePrintChip(size: Self.avatarSize(dynamicTypeSize), avatarURL: author.avatarURL)
    }

    private var texts: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(author.name)
                .appFont(.body, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
            Text(meta)
                .appFont(.note)
                .foregroundStyle(Color.lsTextSecondary)
                .accessibilityIdentifier(QAAccessibilityID.feedCardMeta)
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

extension FeedAuthorRow where Trailing == EmptyView {
    init(author: FeedAuthor, meta: String) {
        self.init(author: author, meta: meta) { EmptyView() }
    }
}

/// 填滿容器、置中裁切的一張照片；影片加左下角時長徽章。
struct FeedPhoto: View {
    let media: MediaContent
    let timelineStore: TimelineStore

    var body: some View {
        Color.lsSurface2
            .overlay {
                if let url = media.signedURL {
                    CachedAsyncImage(url: url) { phase in
                        if case .success(let image) = phase {
                            image.resizable().scaledToFill()
                        }
                    }
                }
            }
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if media.type == .video {
                    VideoDurationBadge(duration: timelineStore.displayDuration(for: media))
                        .padding(AppSpacing.label)
                }
            }
            .contentShape(Rectangle())
            .task(id: media.id) {
                guard media.needsVideoDurationLookup, let url = media.signedURL else { return }
                await timelineStore.loadVideoDuration(mediaID: media.id, url: url)
            }
    }
}

/// 卡片上滿版的照片區：一張 5:3；兩張左右各半；三張以上左大右二，最後一格蓋「還有 N 張」。
struct FeedPhotoMosaic: View {
    let photos: [MediaContent]
    let remainingCount: Int
    let timelineStore: TimelineStore

    private static let gap: CGFloat = 3
    private static let singleAspectRatio: CGFloat = 5.0 / 3.0
    private static let multipleAspectRatio: CGFloat = 3.0 / 2.0

    var body: some View {
        Color.clear
            .aspectRatio(photos.count > 1 ? Self.multipleAspectRatio : Self.singleAspectRatio, contentMode: .fit)
            .overlay { GeometryReader { proxy in tiles(in: proxy.size) } }
            .clipped()
    }

    @ViewBuilder
    private func tiles(in size: CGSize) -> some View {
        let halfHeight = max(0, (size.height - Self.gap) / 2)
        let narrowWidth = max(0, (size.width - Self.gap) / 3)
        if photos.count >= 3 {
            HStack(spacing: Self.gap) {
                tile(0)
                VStack(spacing: Self.gap) {
                    tile(1).frame(height: halfHeight)
                    tile(2).frame(height: halfHeight)
                }
                .frame(width: narrowWidth)
            }
        } else {
            HStack(spacing: Self.gap) {
                ForEach(photos.indices, id: \.self) { tile($0) }
            }
        }
    }

    private func tile(_ index: Int) -> some View {
        FeedPhoto(media: photos[index], timelineStore: timelineStore)
            .overlay {
                if index == photos.count - 1, remainingCount > 0 {
                    ZStack {
                        Color.black.opacity(0.75)
                        ThumbnailCountLabel(count: remainingCount, foreground: Color.lsOnPhoto)
                    }
                }
            }
            #if DEBUG
            .overlay(Color.clear.accessibilityElement().accessibilityIdentifier("previewTile\(index)"))
            #endif
    }
}
