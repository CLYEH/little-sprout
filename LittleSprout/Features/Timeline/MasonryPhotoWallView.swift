import SwiftUI

/// 日記詳情瀑布流照片牆（LS-126 票文 Scope 2）——依 `MasonryLayout.place` 算出的座標把每張
/// 照片放上去，每張等比縮到欄寬、不裁切；子視圖依原始陣列順序加入 `ZStack`，VoiceOver 順序
/// 因此＝原始順序（見 `MasonryLayout` 文件註解），不需要另外排序。
struct MasonryPhotoWallView: View {
    let photos: [MediaContent]
    let containerWidth: CGFloat
    let timelineStore: TimelineStore
    let onTapVideo: (MediaContent) -> Void

    /// 只有一張照片時的圓角：手機滿版為 0，iPad 橫向放在左欄時是卡片圓角。
    var singlePhotoCornerRadius: CGFloat = 0

    /// 單張照片照原比例滿寬顯示，太長或太扁的才裁：最高 3:4、最扁 2:1。
    private static let singleAspectRange: ClosedRange<CGFloat> = 0.75...2

    var body: some View {
        if photos.count == 1, let photo = photos.first {
            let range = Self.singleAspectRange
            let ratio = min(max(photo.aspectRatio, range.lowerBound), range.upperBound)
            photoTile(photo, cornerRadius: singlePhotoCornerRadius)
                .frame(width: containerWidth, height: containerWidth / ratio)
        } else {
            wall
        }
    }

    @ViewBuilder
    private var wall: some View {
        let result = MasonryLayout.place(aspectRatios: photos.map(\.aspectRatio), containerWidth: containerWidth)
        let items = Array(zip(photos, result.placements).enumerated())
        ZStack(alignment: .topLeading) {
            ForEach(items, id: \.element.0.id) { item in
                let photo = item.element.0
                let placement = item.element.1
                photoTile(photo, cornerRadius: AppSpacing.radiusMedium)
                    .frame(width: placement.width, height: placement.height)
                    .position(x: placement.originX + placement.width / 2, y: placement.originY + placement.height / 2)
                    // merge-review R1「我沒審的範圍」：`.position` 絕對定位版面下，子視圖依
                    // 原始順序加入 `ZStack` 是否保證 VoiceOver 順序＝原始順序是 PLAUSIBLE、
                    // 未實跑 VoiceOver 驗證的推論——顯式釘住排序，不完全依賴這個推論成立。
                    .accessibilitySortPriority(Double(items.count - item.offset))
            }
        }
        .frame(width: containerWidth, height: result.contentHeight)
    }

    @ViewBuilder
    private func photoTile(_ photo: MediaContent, cornerRadius: CGFloat) -> some View {
        ZStack {
            // 圖片放在 overlay：`scaledToFill` 才不會把格子撐大。
            Color.lsSurface2.overlay { thumbnailImage(photo) }
            if photo.type == .video {
                Image(systemName: "play.circle.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(Color.lsOnPhoto)
                    .shadow(color: .black.opacity(0.4), radius: 4)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
        .contentShape(Rectangle())
        .onTapGesture {
            guard isPlayableVideo(photo) else { return }
            onTapVideo(photo)
        }
        .task(id: photo.id) {
            // R2-M1（merge-review `b7ecfbf4`）：`isThumbnail` 時 `photo.signedURL` 是縮圖
            // JPEG，不是可解出時長的影片檔——讀取必定失敗，從源頭跳過，見 `PhotoCardView`
            // 同款註解。
            guard photo.needsVideoDurationLookup, let url = photo.signedURL else { return }
            await timelineStore.loadVideoDuration(mediaID: photo.id, url: url)
        }
        .accessibilityLabel(accessibilityLabel(for: photo))
        .accessibilityAddTraits(isPlayableVideo(photo) ? [.isButton] : [.isImage])
    }

    /// merge-review R1 m4：簽名失敗（`signedURL == nil`）的影片格不是真的可以點開播放
    /// ——tap 手勢與 accessibility trait 都要用同一個判斷，不能只擋其中一邊。
    private func isPlayableVideo(_ photo: MediaContent) -> Bool {
        photo.type == .video && photo.signedURL != nil
    }

    private func accessibilityLabel(for photo: MediaContent) -> String {
        guard photo.type == .video else { return "照片" }
        guard photo.signedURL != nil else { return "影片（暫時無法播放）" }
        return "\(VideoDurationFormat.badgeText(duration: timelineStore.displayDuration(for: photo)))，點兩下播放"
    }

    private func thumbnailImage(_ photo: MediaContent) -> some View {
        Group {
            if let url = photo.signedURL {
                CachedAsyncImage(url: url) { phase in
                    switch phase {
                    case .success(let image):
                        image.resizable().scaledToFill()
                    default:
                        Color.lsSurface2
                    }
                }
            } else {
                Color.lsSurface2
            }
        }
    }
}
