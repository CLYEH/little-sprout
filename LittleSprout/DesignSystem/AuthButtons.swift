import SwiftUI

extension EnvironmentValues {
    /// 主鈕／次要鈕的上下內距；nil＝照字級取值。只給高度不夠的版面收小用（邀請碼頁橫向，LS-699）。
    @Entry var buttonVerticalPadding: CGFloat?
}

/// `cmp/Button Primary`（`KQFqi`；AX 變體 `YWBav`）：柔粉底深玫瑰字，全 app「一畫面一」的唯一主要動作。
struct PrimaryButton: View {
    /// LS-313：改為可選——02 新增／編輯量測 sheet 的「儲存」鈕（Notes `mmyXk` i-7）拿掉裝飾性
    /// 的 check 圖示，改純文字。`nil`＝不畫 `Image`（既有呼叫端一律傳非 nil 字串，行為不變）。
    var icon: String?
    let title: String
    var isLoading = false
    // LS-107：07c「產生中」用「正在產生邀請碼…」取代這裡原本寫死的「正在處理…」（cmp/Button
    // Working 節點 `R2lJ0U` 的實際內容，見 design/littlesprout.pen frame `CHLio`）。預設值
    // 維持舊文案，既有呼叫端（WelcomeView 以外目前沒有其他呼叫點在跑）不用跟著改。
    var loadingTitle = "正在處理…"
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.buttonVerticalPadding) private var paddingOverride

    /// `KQFqi` h=52。用 `minHeight` **下限**、不是固定高：AX 字級下內容與 padding 自己長高。
    static let minHeight: CGFloat = 52
    /// `KQFqi` 按鈕字 600。
    static let labelWeight: Font.Weight = .semibold

    /// 一般字級 `KQFqi` 10、AX 字級 `YWBav` 16。
    static func verticalPadding(_ size: DynamicTypeSize) -> CGFloat {
        size.isAccessibilitySize ? AppSpacing.controlPaddingCTAAccessibility : AppSpacing.controlPaddingCTA
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.label) {
                if isLoading {
                    ProgressView().tint(Color.lsOnPrimary)
                } else if let icon {
                    Image(systemName: icon).appIconFrame(.medium)
                }
                Text(isLoading ? loadingTitle : title).appFont(.body, weight: Self.labelWeight)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, paddingOverride ?? Self.verticalPadding(dynamicTypeSize))
            .padding(.horizontal, 20)
            .frame(minHeight: Self.minHeight)
            // LS-697：同欄其他文字都 `fixedSize` 時（iPad 三岔路 AX5），只剩這行可壓，會被截成「輸入邀…」
            // 而不換行。高度一律取內容需要的值。
            .fixedSize(horizontal: false, vertical: true)
        }
        .primaryButtonSurface()
        .disabled(isLoading)
    }
}

/// iPad 相簿詳情「行內」加照片鈕的 label（稿 `RbEqx` 是 `OKSJI` 的 ref、`width:fit_content`）。
/// LS-445 R2（merge-review M1／m1）：與 `PrimaryButton` 同一套——字重、垂直 padding（AX 字級由
/// padding 撐高）、`minHeight` 下限；抽成獨立 View 讓渲染測試不用建整個 `AlbumDetailView`。`PrimaryButton` 固定 `maxWidth: .infinity`，這裡不滿版。
struct InlinePrimaryButtonLabel: View {
    let icon: String
    let title: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(spacing: AppSpacing.label) {
            Image(systemName: icon).appIconFrame(.medium)
            Text(title).appFont(.body, weight: PrimaryButton.labelWeight)
        }
        .padding(.vertical, PrimaryButton.verticalPadding(dynamicTypeSize))
        .padding(.horizontal, AppSpacing.item)
        .frame(minHeight: PrimaryButton.minHeight)
        .contentShape(Rectangle())
    }
}

/// 滿寬主鈕的 label（LS-462，LS-454 C1a；稿 `OKSJI`）：給 `NavigationLink`／`ShareLink`／自帶 label 的
/// `Button` 用——這些呼叫端不能直接用 `PrimaryButton`（它包的是帶 `action` 的 `Button`），過去各自手刻
/// 樣式而沒有 `minHeight` 下限，所以比 `PrimaryButton` 矮。這裡與 `PrimaryButton` 共用同一組常數
/// （字重、垂直 padding、水平 20、`minHeight` 下限、`primaryButtonSurface`），AX 字級下限不介入、
/// 由 padding 撐高。`icon` 為 `nil`＝純文字。
struct PrimaryButtonLabel: View {
    var icon: String?
    let title: String

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.buttonVerticalPadding) private var paddingOverride

    var body: some View {
        HStack(spacing: AppSpacing.label) {
            if let icon {
                Image(systemName: icon).appIconFrame(.medium)
            }
            Text(title).appFont(.body, weight: PrimaryButton.labelWeight)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, paddingOverride ?? PrimaryButton.verticalPadding(dynamicTypeSize))
        .padding(.horizontal, 20)
        .frame(minHeight: PrimaryButton.minHeight)
        .primaryButtonSurface()
        .contentShape(RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
    }
}

/// 歡迎頁 Google／Email 鈕標題。Google 用官方繁中字串（LS-511 C3a）。詞中間插 U+2060（WORD JOINER），
/// 大字級換行時不拆「帳戶」「繼續」「操作」「登入」（LS-449 C3b）；VoiceOver／UITest 用 `cleaned` 拿掉。
/// Apple 鈕是系統標籤，不插。
enum WelcomeButtonTitle {
    static let joiner = "\u{2060}"
    static let google = "透過 Google 帳\(joiner)戶繼\(joiner)續操\(joiner)作"
    static let email = "使用 Email 登\(joiner)入"

    static func cleaned(_ title: String) -> String {
        title.replacingOccurrences(of: joiner, with: "")
    }
}

/// `cmp/Button Secondary`（`o9DR9i`）：白底、深玫瑰字、`control-line` 外框——次要動作樣式，不是停用
/// 樣式（Handoff Notes 通用節「全稿『看起來不能用』掃描」）。`isDimmed` 對應 01b 登入中時
/// Google／Email 鍵轉灰的暫時態，不是永久的 disabled 視覺語彙。字級／字重照稿 `XggYA`（`.body` 半粗）。
struct SecondaryButton: View {
    var icon: String?
    let title: String
    var isDimmed = false
    let action: () -> Void

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.buttonVerticalPadding) private var paddingOverride

    /// `o9DR9i` h=48。
    static let minHeight: CGFloat = 48

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.label) {
                if let icon {
                    Image(systemName: icon).appIconFrame(.medium)
                }
                Text(title)
                    .appFont(.body, weight: .semibold)
                    .multilineTextAlignment(.center)
                    .accessibilityLabel(WelcomeButtonTitle.cleaned(title))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, paddingOverride ?? PrimaryButton.verticalPadding(dynamicTypeSize))
            .padding(.horizontal, 20)
            .frame(minHeight: Self.minHeight)
            // LS-697：同 `PrimaryButton`——停權狀態的三岔路欄更高時，被壓的會換成這顆（「我要自己…」）。
            .fixedSize(horizontal: false, vertical: true)
        }
        .secondaryButtonSurface(isDimmed: isDimmed)
        .disabled(isDimmed)
    }
}

/// `cmp/Button Google`（`B4dIuV`）：品牌硬規定的官方配色（底色／外框／字色三個 token 不得改）、
/// G 標靠左、官方標題置中。
///
/// Google 的四色「G」標是受商標保護的圖形（LS-101 point 3）：`GoogleG` 資產直接取自 Google
/// 官方 CDN（`fonts.gstatic.com/s/i/productlogos/googleg/v6/24px.svg`，Google Sign-In branding
/// guidelines 指定資產），非手繪重製，`template-rendering-intent: original` 防止被當 template
/// 圖示套色。LS-39 定案：Google 登入走 Supabase OAuth＋`ASWebAuthenticationSession`（不裝
/// GoogleSignIn SDK、不建 iOS 類型 OAuth client），這顆自畫鈕即為正式實作，不再是 stub
/// （Handoff Notes「三方登入鍵的色彩豁免」允許自畫、不強制用 SDK 官方按鈕）。
///
/// 停用態（#681 R2 N1）：只換底色時跟可按態只差 1.01–1.09:1，看不出來——連同字色、G 標與外框一起退。
struct GoogleSignInButton: View {
    var isDimmed = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: AppSpacing.group) {
                Image("GoogleG").resizable().scaledToFit().appIconFrame(.google)
                    .opacity(isDimmed ? 0.35 : 1)
                    .accessibilityHidden(true)
                Text(WelcomeButtonTitle.google)
                    .appFont(.body, weight: .medium)
                    .multilineTextAlignment(.center)
                    .accessibilityLabel(WelcomeButtonTitle.cleaned(WelcomeButtonTitle.google))
                    .frame(maxWidth: .infinity)
                // 右側墊一個與 G 標等寬的空位，標題才會置中在整顆鈕上。
                Color.clear.appIconFrame(.google).accessibilityHidden(true)
            }
            .padding(.vertical, AppSpacing.controlPaddingCTA)
            .padding(.horizontal, AppSpacing.group)
            .frame(minHeight: 44)
        }
        .foregroundStyle(isDimmed ? Color.lsTextSecondary : Color.lsGoogleForeground)
        .background(
            isDimmed ? Color.lsBackground : Color.lsGoogleBackground,
            in: RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
        )
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
                .strokeBorder(isDimmed ? Color.lsBorder : Color.lsGoogleLine, lineWidth: 1)
        )
        .disabled(isDimmed)
    }
}

#Preview("Primary／Secondary") {
    VStack(spacing: AppSpacing.label) {
        PrimaryButton(title: "寄送驗證碼", action: {})
        PrimaryButton(icon: "paperplane", title: "寄送驗證碼", isLoading: true, action: {})
        SecondaryButton(icon: "xmark", title: "關閉", action: {})
    }
    .padding()
}

#Preview("Google／Email（WelcomeView）") {
    VStack(spacing: AppSpacing.group) {
        GoogleSignInButton(action: {})
        GoogleSignInButton(isDimmed: true, action: {})
        SecondaryButton(icon: "envelope", title: WelcomeButtonTitle.email, action: {})
        SecondaryButton(icon: "envelope", title: WelcomeButtonTitle.email, isDimmed: true, action: {})
    }
    .padding()
}
