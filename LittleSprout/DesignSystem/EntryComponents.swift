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

/// `cmp/Entry Photo`（`L54Az`／`FOvaN`）：固定高、滿版裁切。`focusY`（0＝貼頂、1＝貼底）決定直式素材
/// 裁成橫框時保留哪一段，讓臉留在框內。
struct EntryPhoto: View {
    let imageName: String
    let height: CGFloat
    let focusY: CGFloat
    var cornerRadius: CGFloat = AppSpacing.radiusLarge
    let accessibilityLabel: String

    var body: some View {
        Color.lsSurface2
            .frame(height: height)
            .overlay(alignment: .top) {
                Image(imageName)
                    .resizable()
                    .scaledToFill()
                    .alignmentGuide(.top) { ($0.height - height) * focusY }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .overlay(Color.lsPhotoDim)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            .accessibilityImage(accessibilityLabel)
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
    /// 箭頭，所以整列自畫並藏掉系統列；右滑返回另外接回來（`SwipeBackEnabler`）。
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
            .background(SwipeBackEnabler { dismiss() })
    }
}

/// 藏掉系統導覽列（或只藏系統返回鍵）會連帶停用系統的右滑返回，兩種都接回來，畫面離開時還原、不影響
/// 其他畫面：
/// - 邊緣右滑：暫時接手 `interactivePopGestureRecognizer` 的 delegate（堆疊深度 >1 才放行），保有跟手動畫。
/// - iOS 26 起的內容區右滑：SDK 明講 `interactiveContentPopGestureRecognizer` 只能拿來設 failure
///   requirement、不能接手，所以自掛一支 pan；放手時右移夠遠才返回（沒有跟手動畫）。pan 一成立就取消
///   按鈕的觸控，不會邊滑邊觸發按鈕。
private struct SwipeBackEnabler: UIViewControllerRepresentable {
    let onContentSwipe: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onContentSwipe = onContentSwipe
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        /// 起點離左緣這麼近的拖曳讓給系統的邊緣手勢。
        private static let edgeWidth: CGFloat = 24
        private static let minimumTravel: CGFloat = 80

        var onContentSwipe: () -> Void = {}
        private weak var originalDelegate: UIGestureRecognizerDelegate?
        private lazy var contentPan: UIPanGestureRecognizer = {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleContentPan))
            pan.delegate = self
            return pan
        }()

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            if #available(iOS 26.0, *) {
                navigationController?.view.addGestureRecognizer(contentPan)
            }
            guard let gesture = navigationController?.interactivePopGestureRecognizer,
                  gesture.delegate !== self
            else { return }
            originalDelegate = gesture.delegate
            gesture.delegate = self
        }

        override func viewWillDisappear(_ animated: Bool) {
            super.viewWillDisappear(animated)
            contentPan.view?.removeGestureRecognizer(contentPan)
            guard let gesture = navigationController?.interactivePopGestureRecognizer,
                  gesture.delegate === self
            else { return }
            gesture.delegate = originalDelegate
        }

        @objc private func handleContentPan(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended, pan.translation(in: pan.view).x >= Self.minimumTravel else { return }
            onContentSwipe()
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard (navigationController?.viewControllers.count ?? 0) > 1 else { return false }
            guard gestureRecognizer === contentPan else { return true }
            let velocity = contentPan.velocity(in: contentPan.view)
            let startX = contentPan.location(in: contentPan.view).x - contentPan.translation(in: contentPan.view).x
            // 只認明顯水平向右的拖曳；直向的留給捲動。
            return velocity.x > abs(velocity.y) * 2 && startX > Self.edgeWidth
        }

        /// 捲動的 pan 要等這支 pan 放棄（直向拖曳一開始就放棄），水平拖曳才不會被捲動搶走。
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer === contentPan && otherGestureRecognizer.view is UIScrollView
        }
    }
}
