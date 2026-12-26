import SwiftUI

// LS-191：獨立檔案（不是塞進 WelcomeView.swift 本體）——那個檔案加上法務 sheet 的改動就會
// 超過 SwiftLint file_length 上限，同 `WelcomeView+PasswordSignIn.swift`（LS-164）的既有
// 拆檔理由。`presentedLegalDocument` 因此改成非 private（見 WelcomeView.swift 該處註解）。
extension WelcomeView {
    /// 法務段落／登入中狀態句共用一個插槽（進場條件⑥）：用 `minHeight` 保住高度，01→01b 切換不把
    /// 上方按鈕整體推移；大字級下兩者都能長高。版面照 `cmp/Legal Links / Welcome`（`WV5ws`）。
    var legalOrStatusSlot: some View {
        Group {
            // R1 review F1：任一登入方式在跑都要有回饋（原本只有 Apple 有）——Google 面板
            // 關閉、PKCE code exchange 仍在跑的那幾秒，原本會三顆鈕全灰卻零提示，長輩會
            // 誤以為沒反應而改按別顆，造成兩條登入流程並行。
            if let statusMessage = authButtonsState.statusMessage {
                Text(statusMessage)
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextPrimary)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    Text("登入即表示你同意")
                        .appFont(.body)
                        .foregroundStyle(Color.lsTextSecondary)
                    LegalLinksRow(plainColor: .lsTextSecondary)
                }
            }
        }
        .frame(minHeight: 68, alignment: .topLeading)
    }

    /// LS-191：`LegalLinksRow` 的兩個連結點擊後開 in-app `LegalDocumentSheet`，不是真的打開
    /// 網址：認得出 `legalsheet://` scheme 就設定 `presentedLegalDocument`（`WelcomeView.body`
    /// 的 `.sheet(item:)` 接住）並回傳 `.handled`；認不出的 URL（理論上不會出現在這個畫面，
    /// 但保留 systemAction 兜底，不吃掉其他潛在連結的預設行為）交回系統。
    var legalLinkOpenURLAction: OpenURLAction {
        OpenURLAction { url in
            guard let kind = LegalDocumentKind(linkURL: url) else { return .systemAction }
            presentedLegalDocument = kind
            return .handled
        }
    }
}
