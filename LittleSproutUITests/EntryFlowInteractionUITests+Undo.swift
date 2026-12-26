import XCTest

/// LS-694：邀請碼欄在打字／貼上當下會改寫欄位內容（濾字、截長度）；之後做「還原」不能閃退。
/// 用模擬器的搖一搖觸發還原：三指手勢 XCUITest 在 iPhone 模擬器上算不出座標；`typeKey`（Cmd+Z）會改掉模擬器的
/// 鍵盤狀態、影響之後的測試。三者走同一個 undo manager。
extension EntryFlowInteractionUITests {
    func testJoinCode_undoAfterRewrite_doesNotCrash() {
        continueAfterFailure = true
        assertUndoIsSafe("打超過 6 碼", enter: { app, _ in app.typeText("AB2CD9E") }, shows: "A B 2 C D 9")
        assertUndoIsSafe("打中文後再打英數", enter: { app, _ in
            app.typeText("中文")
            app.typeText("A")
        }, shows: "A")
        assertUndoIsSafe("在欄位裡貼上帶連字號的碼", enter: pasteFromEditMenu, shows: "K 7 M 2 F D")
    }

    private func pasteFromEditMenu(_ app: XCUIApplication, _ field: XCUIElement) {
        field.press(forDuration: 1)
        let paste = app.descendants(matching: .any).matching(NSPredicate(format: "label IN %@", ["貼上", "Paste"]))
        XCTAssertTrue(paste.firstMatch.waitForExistence(timeout: UITestTimeouts.standard), "欄位沒有跳出「貼上」選單")
        paste.firstMatch.tap()
    }

    /// 每種情境各自啟動一次：閃退只讓自己那一項紅，還原紀錄也不互相污染。
    private func assertUndoIsSafe(
        _ step: String, enter: (XCUIApplication, XCUIElement) -> Void, shows entered: String,
        file: StaticString = #filePath, line: UInt = #line
    ) {
        let app = launch(.joinCode, extraArguments: ["-LSEntryPasteboard", "k7m-2fd"])
        defer { app.terminate() }
        let field = app.otherElements["邀請碼輸入，共 6 位英數字"]
        XCTAssertTrue(field.waitForHittable(timeout: UITestTimeouts.standard), file: file, line: line)
        field.tap()
        enter(app, field)
        assertValue(entered, of: field, "\(step)：前提是先輸入得進去", file: file, line: line)
        // 有些情境第二下才越界，所以一下一下驗。
        for press in 1...2 {
            shakeAndConfirmUndo(app)
            // 閃退要一點時間才反映到 `app.state`。
            guard !app.wait(for: .notRunning, timeout: 1) else {
                XCTFail("\(step)還原第 \(press) 下，app 閃退", file: file, line: line)
                return
            }
        }
        app.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8) + "XY")
        assertValue("X Y", of: field, "\(step)還原之後欄位要能續打", file: file, line: line)
    }

    private func assertValue(
        _ expected: String, of field: XCUIElement, _ step: String, file: StaticString, line: UInt
    ) {
        let matches = NSPredicate(format: "value == %@", expected)
        let shown = XCTNSPredicateExpectation(predicate: matches, object: field)
        XCTAssertEqual(
            XCTWaiter.wait(for: [shown], timeout: UITestTimeouts.standard), .completed,
            "\(step)：欄位是 \(field.value ?? "")，應為 \(expected)", file: file, line: line
        )
    }

    /// 模擬器的搖一搖：發 Darwin 通知，跳出的確認框按「還原」。沒有東西可還原時不跳框，或只跳「重做」框（按取消關掉）。
    private func shakeAndConfirmUndo(_ app: XCUIApplication) {
        CFNotificationCenterPostNotification(
            CFNotificationCenterGetDarwinNotifyCenter(),
            CFNotificationName("com.apple.UIKit.SimulatorShake" as CFString), nil, nil, true
        )
        let alert = app.alerts.firstMatch
        guard alert.waitForExistence(timeout: 2) else { return }
        let undo = alert.buttons.matching(NSPredicate(format: "label IN %@", ["還原", "Undo"])).firstMatch
        let cancel = alert.buttons.matching(NSPredicate(format: "label IN %@", ["取消", "Cancel"])).firstMatch
        let didUndo = undo.exists
        (didUndo ? undo : cancel).tap()
        XCTAssertTrue(alert.waitForNonExistence(timeout: UITestTimeouts.standard), "搖一搖的確認框沒關掉")
        if didUndo { dismissUndoTutorial(app) }
    }

    /// 模擬器第一次按「還原」後，iOS 會跳一張教學卡（三指點兩下）整張蓋住 app，之後打的字進不了欄位。每台模擬器只跳
    /// 一次（CI 每次都是新的、本機多半早跳過）。沒跳就往下走。
    private func dismissUndoTutorial(_ app: XCUIApplication) {
        let confirm = app.buttons.matching(NSPredicate(format: "label IN %@", ["OK", "好"])).firstMatch
        guard confirm.waitForExistence(timeout: 5) else { return }
        confirm.tap()
        XCTAssertTrue(confirm.waitForNonExistence(timeout: UITestTimeouts.standard), "還原的教學卡沒關掉")
    }
}
