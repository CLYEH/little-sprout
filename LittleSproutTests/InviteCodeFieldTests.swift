@testable import LittleSprout
import SwiftUI
import XCTest

/// `InviteCodeField.normalize`：06 系列輸入框的大寫／去空白/截斷規則（票文 Scope 第 1 點）。
final class InviteCodeFieldTests: XCTestCase {
    func test_normalize_lowercase_becomesUppercase() {
        XCTAssertEqual(InviteCodeField.normalize("k7m2fd"), "K7M2FD")
    }

    func test_normalize_stripsNonAlphanumeric() {
        XCTAssertEqual(InviteCodeField.normalize("k7m-2fd"), "K7M2FD")
    }

    func test_normalize_dropsChineseAndFullWidth() {
        XCTAssertEqual(InviteCodeField.normalize("邀請碼：K7M2FD"), "K7M2FD")
        XCTAssertEqual(InviteCodeField.normalize("中文字"), "")
        XCTAssertEqual(InviteCodeField.normalize("Ｋ７k7"), "K7")
    }

    /// 濾掉的字不能留在原生欄位裡（LS-694）：留著的話畫面與欄位內容分岔，刪除鍵看起來沒反應。
    @MainActor
    func test_nativeField_neverHoldsFilteredCharacters() {
        var code = ""
        let input = InviteCodeInput(
            code: Binding(get: { code }, set: { code = $0 }), isFocused: .constant(false), cellCount: 6
        )
        let coordinator = input.makeCoordinator()
        let field = UITextField()
        for (typed, expected) in [("中文邀請", ""), ("ab中2", "AB2"), ("AB2CDEFGH", "AB2CDE")] {
            field.text = typed
            coordinator.textChanged(field)
            XCTAssertEqual(field.text, expected, "欄位內容（打了 \(typed)）")
            XCTAssertEqual(code, expected, "code（打了 \(typed)）")
        }
    }

    func test_normalize_truncatesToCellCount() {
        XCTAssertEqual(InviteCodeField.normalize("K7M2FD8888"), "K7M2FD")
    }

    func test_normalize_empty_returnsEmpty() {
        XCTAssertEqual(InviteCodeField.normalize(""), "")
    }
}
