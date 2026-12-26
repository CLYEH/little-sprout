import SwiftUI

/// `cmp/Text Field / Invitation Code`（`kIyDi`，LS-685）：單一欄位顯示「ABC DEF」式前三後三。
/// 用一個隱形的原生 `TextField` 承接鍵盤輸入，可視層只負責顯示（同 `OTPCodeField` 的機制）。
///
/// 大寫／去空白由這裡統一處理（票文「大寫去空白」）：`onChange` 把輸入正規化成大寫英數字元，
/// 呼叫端（`JoinCodeView`）不需要自己再處理格式。
struct InviteCodeField: View {
    @Binding var code: String
    var isError: Bool
    var cellCount: Int = 6

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            Text("邀請碼")
                .appFont(.body, weight: .semibold)
                .foregroundStyle(Color.lsTextPrimary)
                .accessibilityHidden(true)
            input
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
            TextField("", text: $code)
                .keyboardType(.asciiCapable)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)
                .focused($isFocused)
                .foregroundStyle(.clear)
                .tint(.clear)
                .accessibilityHidden(true)
                .onChange(of: code) { _, newValue in
                    code = Self.normalize(newValue, cellCount: cellCount)
                }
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

    /// 去除非英數字元、轉大寫、截到 `cellCount` 位——`request_join` RPC 本來就會做同一套
    /// 正規化（見 docs/API.md §7「碼比對已內建正規化」），這裡提前做只是為了畫面顯示乾淨，
    /// 不是安全邊界。
    static func normalize(_ raw: String, cellCount: Int = 6) -> String {
        String(raw.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(cellCount))
    }
}

#Preview {
    VStack(spacing: AppSpacing.block) {
        InviteCodeField(code: .constant("K7M2F"), isError: false)
        InviteCodeField(code: .constant("K7M2F8"), isError: true)
    }
    .padding()
}
