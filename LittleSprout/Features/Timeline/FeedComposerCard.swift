import SwiftUI

/// 動態頁最上面的卡片：加入照片、寫日記（LS-712）。輔助使用字級改成三顆上下排的按鈕，
/// 把標題列放不下的「匯入舊照片」也收進來。
struct FeedComposerCard: View {
    let avatarURL: URL?
    let onAddPhotos: () -> Void
    let onWriteDiary: () -> Void
    let onImport: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                VStack(spacing: 10) {
                    addPhotosButton
                    writeButton.secondaryButtonSurface()
                    FeedImportButton(action: onImport)
                }
                .padding(AppSpacing.cardPadding)
            } else {
                VStack(alignment: .leading, spacing: AppSpacing.tight) {
                    prompt
                    // 較大字級（還沒到輔助使用）在窄機放不下並排時改上下排，不折行、不截字。
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: AppSpacing.label) { addPhotosButton; writeButton }
                        VStack(spacing: AppSpacing.label) { addPhotosButton; writeButton }
                    }
                }
                .padding(.vertical, AppSpacing.label)
                .padding(.horizontal, AppSpacing.cardPadding)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .lsCardShell()
    }

    private var prompt: some View {
        Button(action: onWriteDiary) {
            HStack(spacing: 10) {
                ProfilePrintChip(size: 44, avatarURL: avatarURL)
                Text("今天想和家人分享什麼？")
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextSecondary)
                    .multilineTextAlignment(.leading)
            }
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(QAAccessibilityID.composerPrompt)
        .accessibilityHint("寫日記")
    }

    private var addPhotosButton: some View {
        Button(action: onAddPhotos) {
            FeedActionLabel(icon: "photo.badge.plus", title: "加入照片")
        }
        .primaryButtonSurface()
        .accessibilityIdentifier(QAAccessibilityID.composerAddPhotos)
    }

    private var writeButton: some View {
        Button(action: onWriteDiary) {
            FeedActionLabel(icon: "square.and.pencil", title: "寫日記")
        }
        .foregroundStyle(Color.lsAccent)
        .accessibilityIdentifier(QAAccessibilityID.composerWriteDiary)
    }
}

/// 圖示＋一行文字、撐滿寬度的按鈕內容。
struct FeedActionLabel: View {
    let icon: String
    let title: String

    var body: some View {
        HStack(spacing: AppSpacing.label) {
            FeedActionIcon(name: icon)
            Text(title).appFont(.body, weight: .semibold)
        }
        .padding(.vertical, 10)
        .padding(.horizontal, AppSpacing.cardPadding)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// 按鈕的圖示。大字級時縮小一級：「照片加號」比圖示框寬，字級越大越貼到旁邊的文字。
struct FeedActionIcon: View {
    let name: String
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        Image(systemName: name)
            .imageScale(dynamicTypeSize.isAccessibilitySize ? .small : .medium)
            .appIconFrame(.medium)
            .accessibilityHidden(true)
    }
}

/// 「匯入舊照片」文字按鈕：一般字級在標題列右邊，輔助使用字級在 composer 卡最下面。
struct FeedImportButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.label) {
                Image(systemName: "square.and.arrow.down").appIconFrame(.medium).accessibilityHidden(true)
                Text("匯入舊照片").appFont(.body, weight: .semibold)
            }
            .foregroundStyle(Color.lsAccent)
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(QAAccessibilityID.timelineImportPhotos)
    }
}

#if DEBUG
#Preview {
    FeedComposerCard(avatarURL: nil, onAddPhotos: {}, onWriteDiary: {}, onImport: {})
        .padding()
        .appBackground()
}
#endif
