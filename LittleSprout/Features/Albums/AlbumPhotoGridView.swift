import SwiftUI

/// LS-166（`design/littlesprout.pen` `LS-142 / 15 相簿詳情`）：相簿詳情瀑布流照片牆——每格是
/// 帶白邊的卡（`lsCardShell`），真實比例混排，不裁切。深色與亮色同幾何。
///
/// 用 `HStack{ForEach 欄}{LazyVStack{ForEach 格}}` 而不是 `MasonryPhotoWallView`（LS-126
/// 日記詳情）那種 `ZStack`＋絕對定位——`AlbumPhotoGridLayout.place` 只回傳「每欄依序放哪些
/// 索引」，不算絕對座標（見該型別文件註解），欄內堆疊順序交給 SwiftUI 的 `VStack` 自然處理，
/// 比自己疊一層 `.position()` 更簡單、也更不容易在旋轉／字級變化時算錯。
///
/// **票文範圍 3「34 張壓測不掉幀（縮圖＋LazyVGrid）」**：這裡改用 `LazyVStack`（逐欄），不是
/// 字面上的 SwiftUI `LazyVGrid`——瀑布流本質是「各欄高度不同」的錯落版面，原生 `LazyVGrid`
/// 是等高列（同一列的格子共用最高者的高度），無法產生真正的 masonry 版面，`MasonryPhotoWallView`
/// （LS-126）踩過同一個限制、也是用 `ZStack` 絕對定位而不是 `LazyVGrid`。這裡要的效能目標
/// （縮圖延遲載入、捲動不掉幀）改用 `LazyVStack` 達成——只建構捲動可見範圍內的格子，34 張
/// 全滿也不會一次把每一張的 `AsyncImage` 都掛進 render tree。
struct AlbumPhotoGridView: View {
    let photos: [MediaContent]
    let containerWidth: CGFloat

    var body: some View {
        let result = AlbumPhotoGridLayout.place(aspectRatios: photos.map(\.aspectRatio), containerWidth: containerWidth)
        HStack(alignment: .top, spacing: AlbumPhotoGridLayout.columnGap) {
            ForEach(Array(result.columns.enumerated()), id: \.offset) { _, indices in
                LazyVStack(spacing: AlbumPhotoGridLayout.columnGap) {
                    ForEach(indices, id: \.self) { index in
                        AlbumPhotoPrintCell(photo: photos[index], columnWidth: result.columnWidth)
                    }
                }
                .frame(width: result.columnWidth, alignment: .top)
            }
        }
        .frame(width: containerWidth, alignment: .leading)
    }
}

/// 一格帶白邊的照片卡，**沒有 Caption／Imprint Row**（Notes `kHDk4` `vfPjM`：「空白 caption 型
/// 印品」），下緣白邊刻意留 32（`AlbumPhotoGridLayout.photoPaddingBottom`）。
private struct AlbumPhotoPrintCell: View {
    let photo: MediaContent
    let columnWidth: CGFloat

    var body: some View {
        let photoHeight = AlbumPhotoGridLayout.photoHeight(forRatio: photo.aspectRatio, columnWidth: columnWidth)
        let photoWidth = AlbumPhotoGridLayout.photoWidth(columnWidth: columnWidth)
        photoImage
            .frame(width: photoWidth, height: photoHeight)
            .clipped()
            .padding(.top, AlbumPhotoGridLayout.photoPaddingTop)
            .padding(.horizontal, AlbumPhotoGridLayout.photoPaddingHorizontal)
            .padding(.bottom, AlbumPhotoGridLayout.photoPaddingBottom)
            .frame(width: columnWidth, alignment: .leading)
            .lsCardShell()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(photo.type == .video ? "影片" : "照片")
            .accessibilityAddTraits(.isImage)
    }

    private var photoImage: some View {
        Group {
            if let url = photo.signedURL {
                CachedAsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.resizable().scaledToFill()
                    } else {
                        Color.lsSurface2
                    }
                }
            } else {
                Color.lsSurface2
            }
        }
    }
}

#if DEBUG
#Preview {
    ScrollView {
        AlbumPhotoGridView(
            photos: [
                MediaContent(
                    id: UUID(), type: .photo, width: 4, height: 3, thumbWidth: nil, thumbHeight: nil,
                    storagePath: "a.jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
                ),
                MediaContent(
                    id: UUID(), type: .photo, width: 1, height: 1, thumbWidth: nil, thumbHeight: nil,
                    storagePath: "b.jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
                ),
                MediaContent(
                    id: UUID(), type: .photo, width: 3, height: 4, thumbWidth: nil, thumbHeight: nil,
                    storagePath: "c.jpg", isThumbnail: false, signedURL: nil, durationSeconds: nil
                )
            ],
            containerWidth: 345
        )
        .padding()
    }
}
#endif
