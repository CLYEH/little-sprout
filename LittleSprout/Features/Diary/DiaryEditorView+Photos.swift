import PhotosUI
import SwiftUI

/// 照片區（LS-712）：一張時整寬大圖，兩張以上是可以拖動排序的縮圖列；單擊勾選、長按拖曳（放開後才重排，
/// 見 `DiaryPhotoReorderMath`）。20 張上限、影片長度、格式不支援都是常駐的回話列，不跳彈窗。
extension DiaryEditorView {
    @ViewBuilder
    var photosSection: some View {
        if store.photos.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.label) {
                Button(action: openPhotosPicker) { FeedActionLabel(icon: "photo.badge.plus", title: "加入照片") }
                    .secondaryButtonSurface()
                    .disabled(isAddingDisabled)
                photoReplies
            }
        } else {
            photosCard(singlePhotoHeight: horizontalSizeClass == .regular ? 440 : 248)
        }
    }

    func photosCard(singlePhotoHeight: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if store.photos.count == 1, let photo = store.photos.first {
                singlePhoto(photo, height: singlePhotoHeight)
            } else {
                photoStrip
                Text("按住照片可以拖動，調整順序")
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, AppSpacing.cardPadding)
            }
            photosFooter
            photoReplies
                .padding(.horizontal, AppSpacing.cardPadding)
            if !store.selectedPhotoIDs.isEmpty {
                removeSelectedButton
                    .padding([.horizontal, .bottom], AppSpacing.cardPadding)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lsCardShell()
    }

    // 上一批還在載入時不能再開選擇器，兩批交錯會讓順序不可預期。
    private var isAddingDisabled: Bool { store.publishState.isInFlight || store.isLoadingPickedItems }

    private func openPhotosPicker() {
        guard store.remainingSlots > 0 else { return }
        showsPhotosPicker = true
    }

    private var photosFooter: some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: AppSpacing.group))
        return layout {
            Text(photosCountText)
                .appFont(.note)
                .foregroundStyle(Color.lsTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !store.isAtCapacity {
                Button(action: openPhotosPicker) {
                    HStack(spacing: AppSpacing.label) {
                        FeedActionIcon(name: "photo.badge.plus")
                        Text("再加入").appFont(.body, weight: .semibold)
                    }
                    .foregroundStyle(Color.lsAccent)
                    .frame(minHeight: 48)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(isAddingDisabled)
            }
        }
        .frame(minHeight: 48)
        .padding(.vertical, 4)
        .padding(.horizontal, AppSpacing.cardPadding)
    }

    private var photosCountText: String {
        let photos = store.photos
        if photos.count == 1 { return photos[0].isVideo ? "已選 1 支影片" : "已選 1 張照片" }
        return "已選 \(photos.count) 張，最多 \(DiaryComposerStore.photoCapacity) 張"
    }

    @ViewBuilder
    private var photoReplies: some View {
        if store.isAtCapacity || store.unsupportedFormatSkippedCount > 0 || !store.overLongVideoDrafts.isEmpty {
            VStack(alignment: .leading, spacing: AppSpacing.label) {
                if store.isAtCapacity { capReplyRow }
                if store.unsupportedFormatSkippedCount > 0 { unsupportedFormatReplyRow }
                ForEach(store.overLongVideoDrafts) { draft in
                    videoLengthReplyRow(draft)
                }
            }
            .padding(.bottom, AppSpacing.cardPadding)
        }
    }

    private func singlePhoto(_ photo: DiaryPhotoDraft, height: CGFloat) -> some View {
        let isSelected = store.isSelected(photo.id)
        return DiaryLargePhotoPreview(draft: photo)
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .clipped()
            .overlay(alignment: .bottomLeading) {
                if let duration = photo.videoDuration {
                    DiaryVideoBadge(duration: duration).padding(AppSpacing.label)
                }
            }
            .overlay { if isSelected { Rectangle().strokeBorder(Color.lsAccent, lineWidth: 3) } }
            .overlay(alignment: .topTrailing) { if isSelected { selectedBadge } }
            .contentShape(Rectangle())
            .onTapGesture { store.toggleSelection(photo.id) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(accessibilityLabel(for: photo, index: 0, isSelected: isSelected))
            .accessibilityHint("點一下選取，選取後可以移除")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { store.toggleSelection(photo.id) }
    }

    private var photoStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            // 20 張上限下用 Lazy，只建構看得到的格子。
            LazyHStack(alignment: .top, spacing: AppSpacing.label) {
                ForEach(Array(store.photos.enumerated()), id: \.element.id) { index, photo in
                    photoCell(photo, index: index)
                }
            }
            .padding(AppSpacing.cardPadding)
        }
    }

    private func photoCell(_ photo: DiaryPhotoDraft, index: Int) -> some View {
        let isSelected = store.isSelected(photo.id)
        let isDragging = draggingPhotoID == photo.id
        return VStack(alignment: .leading, spacing: AppSpacing.tight) {
            thumbnail(photo, isSelected: isSelected)
                .offset(x: isDragging ? dragTranslationX : 0)
                .scaleEffect(isDragging ? 1.15 : 1)
                .rotationEffect(.degrees(isDragging ? -6 : 0))
                .shadow(color: isDragging ? Color.black.opacity(0.3) : .clear, radius: 8, x: 2, y: 8)
                .zIndex(isDragging ? 1 : 0)
            if dynamicTypeSize.isAccessibilitySize, let duration = photo.videoDuration {
                Text("影片 \(DiaryDurationFormat.string(from: duration))")
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
            }
        }
        .overlay {
            TapAndHoldDragLayer(
                onTap: { store.toggleSelection(photo.id) },
                onDrag: { translation in
                    draggingPhotoID = photo.id
                    dragTranslationX = translation
                },
                onDragEnd: { finishReorder(of: photo, translation: $0) }
            )
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel(for: photo, index: index, isSelected: isSelected))
        // merge-review R1 m13（PLAUSIBLE）：`.onTapGesture`（不是 Button）疊
        // `accessibilityAction(named:)` 自訂動作，VoiceOver 通常會把 `onTapGesture` 橋接成
        // 預設 activate 動作，但沒有實機驗證過這個組合；明講 `.isButton` trait ＋一個「無名」
        // `accessibilityAction`（雙擊觸發的預設動作，跟上面兩個具名自訂動作不衝突）保底，讓
        // 選取這條路徑不用完全依賴橋接是否生效。
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.toggleSelection(photo.id) }
        .accessibilityAction(named: "往前移") { store.moveEarlier(photo.id) }
        .accessibilityAction(named: "往後移") { store.moveLater(photo.id) }
    }

    private func thumbnail(_ photo: DiaryPhotoDraft, isSelected: Bool) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                if let previewImage = photo.previewImage {
                    Image(uiImage: previewImage).resizable().scaledToFill()
                } else {
                    Color.lsSurface2
                }
            }
            .frame(width: DiaryPhotoQueueLayout.thumbnailSize, height: DiaryPhotoQueueLayout.thumbnailSize)
            .clipShape(RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
            .overlay(
                RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
                    .strokeBorder(isSelected ? Color.lsAccent : Color.clear, lineWidth: 3)
            )
            if photo.isVideo, let duration = photo.videoDuration {
                DiaryVideoBadge(duration: duration)
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            }
            if isSelected { selectedBadge }
        }
        .frame(width: DiaryPhotoQueueLayout.thumbnailSize, height: DiaryPhotoQueueLayout.thumbnailSize)
    }

    private var selectedBadge: some View {
        Circle()
            .fill(Color.lsAccent)
            .frame(width: 28, height: 28)
            .overlay(
                Image(systemName: "checkmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(Color.lsSurface)
            )
            .padding(6)
    }

    private func accessibilityLabel(for photo: DiaryPhotoDraft, index: Int, isSelected: Bool) -> String {
        var parts = [photo.isVideo ? "影片" : "照片", "第 \(index + 1) 張，共 \(store.photos.count) 張"]
        if let duration = photo.videoDuration {
            parts.append("長度 \(DiaryDurationFormat.string(from: duration))")
        }
        if isSelected { parts.append("已選取") }
        return parts.joined(separator: "，")
    }

    private func finishReorder(of photo: DiaryPhotoDraft, translation: CGFloat?) {
        draggingPhotoID = nil
        dragTranslationX = 0
        guard let translation,
              let sourceIndex = store.photos.firstIndex(where: { $0.id == photo.id }) else { return }
        let targetIndex = DiaryPhotoReorderMath.targetIndex(
            sourceIndex: sourceIndex, translationWidth: translation, count: store.photos.count
        )
        store.move(id: photo.id, toIndex: targetIndex)
    }

    private var capReplyRow: some View {
        replyRow(text: "最多 20 張，想放更多可以建相簿")
    }

    private func videoLengthReplyRow(_ draft: DiaryPhotoDraft) -> some View {
        replyRow(text: "這支影片 \(DiaryDurationFormat.string(from: draft.videoDuration ?? 0))，分享時會保留前 60 秒")
    }

    /// merge-review R1 m4：不支援的格式（bucket 只收 jpg/jpeg/png/heic/heif/mp4/mov）在挑選
    /// 階段就被 `PickedItemLoader` 擋掉，這裡告知使用者「挑了但沒加進來」，不要讓使用者以為
    /// 自己漏點了。
    private var unsupportedFormatReplyRow: some View {
        replyRow(text: "有 \(store.unsupportedFormatSkippedCount) 個檔案格式不支援，沒有加入（僅支援 JPEG／PNG／HEIC／MP4／MOV）")
    }

    /// 不是 private：`DiaryEditorView.swift` 的 `wordsCard` 空內文提示重用同一套視覺
    /// （`$text-primary`＋circle-alert，十條之八「還沒做完」語彙）。
    func replyRow(text: String) -> some View {
        HStack(alignment: .top, spacing: AppSpacing.label) {
            Image(systemName: "exclamationmark.circle")
                .appIconFrame(.small)
                .foregroundStyle(Color.lsTextPrimary)
            Text(text)
                .appFont(.note, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
        }
    }

    private var removeSelectedButton: some View {
        Button {
            // LS-212：`removeSelected()` 改成 `async`（要 best-effort 軟刪已上傳孤兒
            // media／清本機暫存檔），Button action 不能是 async，包一層 `Task`——同
            // `DiaryEditorView+ActionBar.swift.submit()` 的既有慣例。
            Task { await store.removeSelected() }
        } label: {
            HStack(spacing: AppSpacing.label) {
                Image(systemName: "trash").appIconFrame(.small)
                // 「1 張」不拆開：窄機最大字級折行時整組換到下一行。
                Text("移除所選 \(store.selectedPhotoIDs.count)\u{00A0}張")
                    .accessibilityLabel("移除所選 \(store.selectedPhotoIDs.count) 張")
            }
            .appFont(.body, weight: .semibold)
            .foregroundStyle(Color.lsDanger)
            .frame(maxWidth: .infinity)
            .padding(.vertical, AppSpacing.controlPaddingMedium)
            .contentShape(Rectangle())
        }
        .background(Color.lsSurface, in: RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
                .strokeBorder(Color.lsDanger, lineWidth: 1)
        )
        .disabled(store.publishState.isInFlight)
    }

    /// merge-review R1 M3／m6：`isLoadingPickedItems` 包住整個迴圈——發佈鈕與「新增照片」cell
    /// 都讀這顆旗標停用，擋下「照片還在解碼時按發佈會漏掉尚未 append 的照片」與「開第二批
    /// picker 讓兩批迴圈交錯 append」兩個問題。
    @MainActor
    func loadPicked(_ items: [PhotosPickerItem]) async {
        store.beginLoadingPickedItems()
        defer { store.endLoadingPickedItems() }
        var unsupportedCount = 0
        for item in items {
            guard !store.isAtCapacity else { break }
            guard let loaded = await PickedItemLoader.load(item) else { continue }
            switch loaded {
            case .unsupportedFormat:
                unsupportedCount += 1
            case .photo(let data, let fileExtension, let pixelSize, let previewImage):
                store.addPhoto(
                    data: data, fileExtension: fileExtension, pixelSize: pixelSize, previewImage: previewImage
                )
            case .video(let fileURL, let fileExtension, let duration, let pixelSize, let previewImage):
                store.addVideo(
                    fileURL: fileURL, fileExtension: fileExtension, duration: duration,
                    pixelSize: pixelSize, previewImage: previewImage
                )
            }
        }
        store.reportUnsupportedFormatSkipped(count: unsupportedCount)
    }
}

/// 只有一張時的整寬大圖：先放縮圖，背景再換成清楚的版本（縮圖只有 3 倍的 112pt，放大會糊）。
private struct DiaryLargePhotoPreview: View {
    let draft: DiaryPhotoDraft
    @State private var largeImage: UIImage?

    var body: some View {
        Color.lsSurface2
            .overlay {
                if let image = largeImage ?? draft.previewImage {
                    Image(uiImage: image).resizable().scaledToFill()
                }
            }
            .task(id: draft.id) {
                largeImage = nil
                largeImage = await PickedItemLoader.largePreview(for: draft)
            }
    }
}

/// 點一下選取、按住再拖動排序。用 UIKit 手勢：SwiftUI 的「長按接拖曳」會吃掉從照片開始的滑動，
/// 大字級時照片佔住畫面中間，整頁就捲不動。這裡手指一滑，長按就失敗，捲動照常交給捲動容器。
private struct TapAndHoldDragLayer: UIViewRepresentable {
    let onTap: () -> Void
    let onDrag: (CGFloat) -> Void
    /// 被系統中斷（來電等）時傳 nil，不重排。
    let onDragEnd: (CGFloat?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(layer: self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.addGestureRecognizer(
            UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        )
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.35
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.layer = self }

    @MainActor
    final class Coordinator: NSObject {
        var layer: TapAndHoldDragLayer
        private var startX: CGFloat = 0

        init(layer: TapAndHoldDragLayer) { self.layer = layer }

        @objc func tapped() { layer.onTap() }

        @objc func held(_ gesture: UILongPressGestureRecognizer) {
            // 量視窗座標：縮圖自己會跟著手指移動。
            let currentX = gesture.location(in: nil).x
            switch gesture.state {
            case .began:
                startX = currentX
                layer.onDrag(0)
            case .changed: layer.onDrag(currentX - startX)
            case .ended: layer.onDragEnd(currentX - startX)
            case .cancelled, .failed: layer.onDragEnd(nil)
            default: break
            }
        }
    }
}

/// 日記編輯器縮圖上的影片時長徽章。抽成獨立 View 讓 `PhotoBadgeContrastTests` 能直接渲染它。
struct DiaryVideoBadge: View {
    let duration: TimeInterval

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "play.fill")
            Text("影片 \(DiaryDurationFormat.string(from: duration))")
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(Color.lsOnPhoto)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.lsPhotoScrim, in: Capsule())
    }
}
