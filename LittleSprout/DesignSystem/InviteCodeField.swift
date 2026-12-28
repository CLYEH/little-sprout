import SwiftUI

/// `cmp/Text Field / Invitation Code`（`kIyDi`，LS-685）：單一欄位顯示「ABC DEF」式前三後三。
/// 用一個隱形的原生 `UITextField` 承接鍵盤輸入，可視層只負責顯示。
///
/// 大寫／去空白由這裡統一處理（票文「大寫去空白」）：輸入在欄位裡就正規化成大寫英數字元，
/// 呼叫端（`JoinCodeView`）不需要自己再處理格式。
struct InviteCodeField: View {
    @Binding var code: String
    var isError: Bool
    var cellCount: Int = 6
    /// 白框的高度。呼叫端要判斷可視區放不放得下白框時用（LS-697）。
    var onInputHeightChange: (CGFloat) -> Void = { _ in }

    /// 白框本身（不含上面的「邀請碼」標題），給 `ScrollViewReader` 捲動用。
    static let inputID = "inviteCodeField.input"

    @State private var isFocused = false

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            Text("邀請碼")
                .appFont(.body, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
                .accessibilityHidden(true)
            input
                .id(Self.inputID)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { onInputHeightChange($0) }
        }
    }

    private var input: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 2) {
                Text(code.isEmpty ? "ABC DEF" : Self.grouped(code))
                    .appFont(.figure, weight: .semibold)
                    .monospacedDigit()
                    .foregroundStyle(code.isEmpty ? Color.lsTextSecondary : Color.lsTextPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                if isFocused, !code.isEmpty, code.count < cellCount {
                    Rectangle().fill(Color.lsAccent).frame(width: 2, height: 26)
                }
                Spacer(minLength: 0)
            }
            InviteCodeInput(code: $code, isFocused: $isFocused, cellCount: cellCount)
                // `UITextField` 沒限高會吃掉整個提案高度，把白框撐高。
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, AppSpacing.item)
        .padding(.vertical, AppSpacing.group)
        .frame(minHeight: 52)
        .background(Color.lsSurface, in: RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.radiusMedium)
                .strokeBorder(borderColor, lineWidth: isError || isFocused ? 2 : 1)
        )
        .contentShape(Rectangle())
        .onTapGesture { isFocused = true }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("邀請碼輸入，共 \(cellCount) 位英數字")
        .accessibilityValue(code.isEmpty ? "尚未輸入" : code.map(String.init).joined(separator: " "))
    }

    private var borderColor: Color {
        if isError { return .lsDanger }
        return isFocused ? .lsAccent : .lsControlLine
    }

    /// 前三碼、後三碼中間留一個空白（只影響顯示，不寫回 `code`）。
    static func grouped(_ code: String) -> String {
        guard code.count > 3 else { return code }
        return "\(code.prefix(3)) \(code.dropFirst(3))"
    }

    /// 只收半形英數（中文、全形字濾掉，LS-694）、轉大寫、截到 `cellCount` 位——`request_join` RPC 本來就會做同一套
    /// 正規化（見 docs/API.md §7「碼比對已內建正規化」），這裡提前做只是為了畫面顯示乾淨，
    /// 不是安全邊界。
    static func normalize(_ raw: String, cellCount: Int = 6) -> String {
        String(raw.filter(isCodeCharacter).uppercased().prefix(cellCount))
    }

    /// `isLetter` 對中文也回 true，所以要先限定 ASCII。
    nonisolated static func isCodeCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber)
    }
}

/// 邀請碼的原生輸入框：在 UIKit 這層濾字，欄位內容永遠等於 `code`。
/// 不用 SwiftUI `TextField`＋`onChange` 回寫（LS-694）：連打幾個要濾掉的字時 SwiftUI 會丟掉回呼
/// （log：`onChange(of: String) action tried to update multiple times per frame`），欄位停在中文字上，
/// 之後打字、貼上都不再更新。
struct InviteCodeInput: UIViewRepresentable {
    @Binding var code: String
    @Binding var isFocused: Bool
    let cellCount: Int

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextField {
        let field = UITextField()
        field.keyboardType = .asciiCapable
        field.autocapitalizationType = .allCharacters
        field.autocorrectionType = .no
        field.textContentType = .oneTimeCode
        field.textColor = .clear
        field.tintColor = .clear
        field.delegate = context.coordinator
        field.addTarget(context.coordinator, action: #selector(Coordinator.textChanged), for: .editingChanged)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateUIView(_ field: UITextField, context: Context) {
        context.coordinator.input = self
        if field.text != code { field.text = code }
        if isFocused, !field.isFirstResponder {
            DispatchQueue.main.async { field.becomeFirstResponder() }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UITextFieldDelegate {
        var input: InviteCodeInput

        init(_ input: InviteCodeInput) { self.input = input }

        @objc func textChanged(_ field: UITextField) {
            let normalized = InviteCodeField.normalize(field.text ?? "", cellCount: input.cellCount)
            if field.text != normalized {
                field.text = normalized
                // 打字／貼上當下改寫，還原紀錄仍記著舊範圍，之後按還原（搖一搖、三指手勢、Cmd+Z）會越界閃退。
                // 不在 `shouldChangeCharactersIn` 事前擋：組字與聽寫不經過那裡，仍得保留這條事後改寫。
                field.undoManager?.removeAllActions()
            }
            input.code = normalized
        }

        /// 原生游標看不到、畫面的游標永遠畫在尾端，插入點就固定在尾端。貼上途中改寫內容會讓它停在最前面
        /// （刪除沒反應、再打的字插在開頭）。反白選取不動，全選後貼上覆蓋照常。
        func textFieldDidChangeSelection(_ textField: UITextField) {
            let end = textField.endOfDocument
            guard let selection = textField.selectedTextRange, selection.isEmpty, selection.start != end else { return }
            textField.selectedTextRange = textField.textRange(from: end, to: end)
        }

        func textFieldDidBeginEditing(_ textField: UITextField) { input.isFocused = true }

        func textFieldDidEndEditing(_ textField: UITextField) { input.isFocused = false }

        func textFieldShouldReturn(_ textField: UITextField) -> Bool {
            textField.resignFirstResponder()
        }
    }
}

#Preview {
    VStack(spacing: AppSpacing.block) {
        InviteCodeField(code: .constant("K7M2F"), isError: false)
        InviteCodeField(code: .constant("K7M2F8"), isError: true)
    }
    .padding()
}
