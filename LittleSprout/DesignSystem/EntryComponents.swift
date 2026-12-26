import SwiftUI
import UIKit

/// 進入流程（歡迎／Email／OTP／EULA／三岔路／建立家庭／邀請碼）共用的柔粉提案元件（LS-685；
/// `docs/design-proposals/soft-social-20261009/littlesprout-soft-social.pen` 的元件節點）。

/// 頁標題＋說明（`cmp/Section Title / 22 pt` `geONL`＋`cmp/Body Text` `p2NUZN`）。
struct EntryHeader: View {
    let title: String
    var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.item) {
            Text(title)
                .appFont(.display, weight: .bold)
                .foregroundStyle(Color.lsTextPrimary)
                .accessibilityAddTraits(.isHeader)
            if let message {
                Text(message)
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// `cmp/Entry Photo`（`L54Az`／`FOvaN`）：滿版裁切。`focusY`（0＝貼頂、1＝貼底）決定直式素材裁成橫框時
/// 保留哪一段；要保證臉完整的照片改給 `faces`（人臉在原圖上的上下範圍，單位座標），此時不看 `focusY`。
struct EntryPhoto: View {
    let imageName: String
    /// nil＝不固定高度：框的比例取 `faces` 那一段，高度跟著可用寬度走（LS-694，iPad）。
    let height: CGFloat?
    var focusY: CGFloat = 0
    var faces: ClosedRange<CGFloat>?
    var cornerRadius: CGFloat = AppSpacing.radiusLarge
    let accessibilityLabel: String

    var body: some View {
        frame
            .overlay(alignment: .top) {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
                    .alignmentGuide(.top) {
                        Self.topCrop(imageHeight: $0.height, height: height, focusY: focusY, faces: faces)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay(Color.lsPhotoDim)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .accessibilityImage(accessibilityLabel)
    }

    @ViewBuilder
    private var frame: some View {
        if let height {
            Color.lsSurface2.frame(height: height)
        } else {
            Color.lsSurface2.aspectRatio(facesAspectRatio, contentMode: .fit)
        }
    }

    private var facesAspectRatio: CGFloat {
        guard let faces, let size = UIImage(named: imageName)?.size, size.height > 0 else { return 1 }
        return Self.aspectRatio(imageSize: size, faces: faces)
    }

    /// 框的寬高比＝原圖寬對上 `faces` 那一段的高。
    static func aspectRatio(imageSize: CGSize, faces: ClosedRange<CGFloat>) -> CGFloat {
        imageSize.width / (imageSize.height * (faces.upperBound - faces.lowerBound))
    }

    /// 原圖放大到框寬之後，從頂端裁掉多少。固定高且給了 `faces`：框底對齊臉部下緣（框不夠高時寧可
    /// 裁到頭頂的頭髮，也不切下巴）。
    static func topCrop(
        imageHeight: CGFloat, height: CGFloat?, focusY: CGFloat, faces: ClosedRange<CGFloat>?
    ) -> CGFloat {
        guard let height else { return imageHeight * (faces?.lowerBound ?? 0) }
        guard let faces else { return (imageHeight - height) * focusY }
        return min(max(imageHeight * faces.upperBound - height, 0), max(imageHeight - height, 0))
    }
}

/// `cmp/Brand Wordmark`（`vOzQZ`）：稿面用 image transform 裁掉素材四周的透明留白（素材不動），
/// 這裡照同一組比例裁，字的左緣才能跟內文齊。`imageWidth`＝未裁切的整張圖寬。
struct BrandWordmark: View {
    var imageWidth: CGFloat = 209.8

    var body: some View {
        Image("Wordmark")
            .resizable()
            .frame(width: imageWidth, height: imageWidth * 0.4771)
            .offset(x: -imageWidth * 0.0684, y: -imageWidth * 0.1242)
            .frame(width: imageWidth * 0.877, height: imageWidth * 0.2288, alignment: .topLeading)
            .clipped()
            .accessibilityHidden(true)
            .accessibilityImage("萌芽日記")
    }
}

/// `cmp/Legal Links`（`WV5ws`／`jXZxc`）：兩個連結各自有 44pt 以上命中區、半粗＋底線；一行放不下
/// （大字級）就直排。連結走 `legalsheet://` 自訂 scheme，由呼叫端的 `openURL` 環境攔截開 sheet。
struct LegalLinksRow: View {
    var leading: String?
    let plainColor: Color

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: AppSpacing.tight) { content }
            VStack(alignment: .leading, spacing: 0) { content }
        }
    }

    @ViewBuilder
    private var content: some View {
        if let leading {
            plain(leading)
        }
        link("《使用條款》", .termsOfService)
        plain("與")
        link("《隱私權政策》", .privacyPolicy)
    }

    private func plain(_ text: String) -> some View {
        Text(text)
            .appFont(.body)
            .foregroundStyle(plainColor)
    }

    private func link(_ title: String, _ kind: LegalDocumentKind) -> some View {
        Link(destination: kind.linkURL) {
            Text(title)
                .appFont(.body, weight: .semibold)
                .underline()
                .foregroundStyle(Color.lsTextPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(minHeight: 46)
                .contentShape(Rectangle())
        }
        .accessibilityRemoveTraits(.isButton)
        .accessibilityAddTraits(.isLink)
    }
}

private extension View {
    /// 裁切過的影像用這個：VoiceOver 框＝看得到的範圍，不是含裁掉部分的整張圖。
    func accessibilityImage(_ label: String) -> some View {
        overlay {
            Color.clear
                .accessibilityElement()
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isImage)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    /// 釘底動作帶：左右 16、實底（內容捲到它後面時不重疊）。
    func entryBottomBar() -> some View {
        padding(.horizontal, AppSpacing.entryPad)
            .padding(.top, AppSpacing.label)
            .padding(.bottom, AppSpacing.group)
            .frame(maxWidth: .infinity)
            .background(Color.lsBackground)
    }

    /// 沒有導覽列的畫面（歡迎／三岔路／EULA）：內容捲到狀態列底下時用畫布色墊住，大字級才不會疊在
    /// 時間與電量上。
    func entryStatusBarBackdrop() -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(Color.lsBackground)
        }
    }

    /// `cmp/Nav Header / Back Labeled`（`BGXCa`）：52 高、‹＋常駐「返回」。系統導覽列只畫得出無字的
    /// 箭頭，所以整列自畫並藏掉系統列；邊緣右滑返回另外接回來（`SwipeBackEnabler`）。
    func entryBackHeader() -> some View {
        modifier(EntryBackHeader())
    }
}

private struct EntryBackHeader: ViewModifier {
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .safeAreaInset(edge: .top, spacing: 0) {
                HStack {
                    Button {
                        dismiss()
                    } label: {
                        HStack(spacing: AppSpacing.label) {
                            Image(systemName: "chevron.left")
                                .appIconFrame(.small)
                                .accessibilityHidden(true)
                            Text("返回").appFont(.body, weight: .semibold)
                        }
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(Color.lsAccent)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, AppSpacing.entryPad)
                .frame(minHeight: 52)
                .background(Color.lsBackground)
            }
            .toolbar(.hidden, for: .navigationBar)
            .background(SwipeBackEnabler())
    }
}

/// 藏掉系統導覽列會連帶停用邊緣右滑返回。畫面在最上層時暫時接手手勢的 delegate（只在堆疊深度 >1 時
/// 放行），離開時還原，不影響其他畫面。
///
/// 已知取捨（LS-685）：iOS 26 的「內容區任意處右滑」不接回。SDK 不讓接手它的 delegate，自掛 pan 會搶走
/// 輸入框裡的右拖（移游標、捲長字串、拖選取區），整頁跳回上一頁、打好的字不見。
private struct SwipeBackEnabler: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {}

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        private weak var originalDelegate: UIGestureRecognizerDelegate?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard let gesture = navigationController?.interactivePopGestureRecognizer,
                  gesture.delegate !== self
            else { return }
            originalDelegate = gesture.delegate
            gesture.delegate = self
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            guard let gesture = navigationController?.interactivePopGestureRecognizer,
                  gesture.delegate === self
            else { return }
            gesture.delegate = originalDelegate
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            (navigationController?.viewControllers.count ?? 0) > 1
        }
    }
}
