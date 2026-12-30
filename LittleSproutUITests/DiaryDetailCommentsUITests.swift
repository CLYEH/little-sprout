import XCTest

/// LS-712：回憶詳情的留言就在頁面裡。
@MainActor
final class DiaryDetailCommentsUITests: XCTestCase {
    /// 留言區直接看得到；點互動列的「留言」把游標放進頁尾的留言欄，送出後留言出現在頁面上。
    func testCommentButton_focusesInlineInput_andSendAppends() {
        let app = TapTargetMeasurement.launch(.diaryDetail)
        TapTargetMeasurement.assertScreenRendered(.diaryDetail, in: app)
        XCTAssertTrue(app.staticTexts["還沒有人留言"].waitForExistence(timeout: 10), "留言區應該直接在詳情頁裡")

        app.buttons[QAAccessibilityID.interactionRowElement(kind: "diary", element: "commentButton")].tap()
        let input = app.descendants(matching: .any)[QAAccessibilityID.commentInputField].firstMatch
        XCTAssertTrue(input.waitForExistence(timeout: 5))
        let focused = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "hasKeyboardFocus == true"), object: input
        )
        XCTAssertEqual(XCTWaiter().wait(for: [focused], timeout: 5), .completed, "點「留言」後游標應該在留言欄")

        input.typeText("LS-712 comment")
        let send = app.buttons[QAAccessibilityID.commentSendButton]
        XCTAssertTrue(send.waitForHittable(timeout: 5), "鍵盤開著時「送出」要點得到")
        send.tap()
        XCTAssertTrue(
            app.staticTexts["還沒有人留言"].waitUntilGone(timeout: 10), "送出後不該還顯示「還沒有人留言」"
        )
    }

    func testBackButton_andMoreButton_work() {
        let app = TapTargetMeasurement.launch(.diaryDetail)
        TapTargetMeasurement.assertScreenRendered(.diaryDetail, in: app)
        XCTAssertTrue(app.buttons["返回"].isHittable, "頁首要有文字「返回」")
        app.buttons["更多操作"].tap()
        XCTAssertTrue(
            app.staticTexts["「今天在溜滑梯上玩得好開心。」"].waitForExistence(timeout: 5), "「⋯」應該開出內容操作表"
        )
    }
}
