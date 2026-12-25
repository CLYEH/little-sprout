import AuthenticationServices
import SwiftUI

/// `cmp/Button Apple`：官方樣式（`.black`／深色 `.white`）是品牌硬規定，實作務必用官方
/// `SignInWithAppleButton`（Handoff Notes「三方登入鍵的色彩豁免」）——不得自畫黑底白字鈕。
///
/// 官方元件的文案（`.continue` 類型：「透過 Apple 繼續」，LS-511 C3a）與圖示由系統依 app 宣告的 localization 決定（本專案
/// 宣告 zh-Hant 為唯一語系，見 `project.yml` `options.developmentLanguage`，LS-112），無法換成
/// 設計稿上的自訂中文「使用 Apple 登入」／「登入中…」（Apple API 沒有開放客製文字）。01b 的「登入中」
/// 態改用同尺寸、同底色的疊層蓋住官方按鈕顯示 spinner＋文字，維持官方元件在非 in-flight
/// 狀態下始終是唯一可互動的層——不是繞過官方元件重畫一顆假的。
///
/// **已知限制**：Sign in with Apple entitlement 依賴 LS-8（Apple Developer Program，尚未
/// 完成），本機／模擬器沒有 capability 時點下去會拿到系統層的授權錯誤，是預期中的阻塞，
/// 不是這裡的邏輯錯誤（`AppleSignInNonce.swift` 已有相同前提說明）。
///
/// **已知限制（R3 review A2 定案；R4 review B2 補上可行解）**：`SignInWithAppleButton` 包的
/// `ASAuthorizationAppleIDButton` 標題字級由系統依按鈕高度等比推導，本身**不吃 Dynamic
/// Type**（AX3 實測，iPhone 17 Pro 模擬器 iOS 26：`.frame(minHeight: 56)` 時鈕高固定在
/// 56pt，與一般字級完全相同）——但可以用 `@ScaledMetric` 把基準高度（LS-685 起 44pt，稿 `nrKCW`）綁到 `.body`
/// 文字樣式再灌進 `.frame(height:)`，讓官方鈕的高度（連帶字級，因為字級是依高度等比推導）
/// 跟著 Dynamic Type 撐高，不必換皮／自繪、仍是官方元件，符合 Apple 規範。
///
/// **已知限制（LS-101 R1 review F1 定案）**：官方鈕標題字級對高度不是線性關係、會提早封頂，AX 字級下
/// 與 Google／Email 鈕（會照 Dynamic Type 放大）的字級發散是接受的限制，不是缺陷。
struct AppleSignInButton: View {
    let isSigningIn: Bool
    /// R1 review F1（PR #163）：跟 `isSigningIn` 分開的第二個輸入——`isSigningIn` 只反映
    /// Apple 自己有沒有在跑（決定要不要顯示官方鈕的「登入中…」疊層），`isDisabled` 額外
    /// 反映「別的登入方式在跑，這顆鈕先不可按」。兩者都要讓按鈕不可互動，但不能合併成一個
    /// 布林——那會讓 Google 在跑時誤顯示 Apple 自己的「登入中…」疊層。
    let isDisabled: Bool
    let onRequest: (ASAuthorizationAppleIDRequest) -> Void
    let onCompletion: (Result<ASAuthorization, Error>) -> Void

    @Environment(\.colorScheme) private var colorScheme
    @ScaledMetric(relativeTo: .body) private var scaledHeight: CGFloat = 44
    /// 字級調小時 `@ScaledMetric` 會縮到 44 以下（XS 38pt），這裡守住點擊目標下限。
    private var buttonHeight: CGFloat { max(44, scaledHeight) }

    var body: some View {
        ZStack {
            SignInWithAppleButton(.continue, onRequest: onRequest, onCompletion: onCompletion)
                .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                .frame(height: buttonHeight)
                // 圓角對齊 Primary／Secondary／Google 鈕同一個 token（LS-101 point 2）：
                // 官方按鈕預設 cornerRadius 是 6pt，不套 token 會與其他鈕不齊。
                .cornerRadius(AppSpacing.radiusMedium)
                .disabled(isSigningIn || isDisabled)
                .opacity(isSigningIn ? 0 : 1)
                .accessibilityHidden(isSigningIn)

            if isSigningIn {
                HStack(spacing: AppSpacing.label) {
                    ProgressView().tint(Color.lsAppleForeground)
                    Text("登入中…").appFont(.body).foregroundStyle(Color.lsAppleForeground)
                }
                .frame(maxWidth: .infinity)
                // 疊層要跟官方鈕「同尺寸」蓋住它（見上方檔案註解）：minHeight 改用同一個
                // buttonHeight，而不是硬寫數值，否則官方鈕撐高之後疊層會對不上。
                .frame(minHeight: buttonHeight)
                .background(Color.lsAppleBackground, in: RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
                .accessibilityElement(children: .combine)
                .accessibilityLabel("正在使用 Apple 登入")
            }
        }
        // R2 review F1-A (c)：`.disabled()` 對官方 `SignInWithAppleButton` 可能是 no-op（見
        // `AuthButtonsState.shouldAcceptAppleCompletion` 檔頭說明），這裡在外層再加一道
        // SwiftUI 層的攔點擊——`allowsHitTesting` 對 UIViewRepresentable 有效，是第二道防線；
        // model 層的 guard 才是主要防線，這裡不會出現「有反應但沒吃到」的空窗。
        .allowsHitTesting(!isDisabled)
    }
}
