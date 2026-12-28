import XCTest

/// LS-268：`assertNoOverlap` 原本在
/// `ContentActionsAX3UITests.swift:116` 與 `InteractionRowUITests.swift:231` 各自持有一份
/// byte-identical 複本，抽成單一共用函式（同 `XCUIElement+Waits.swift` 既有的 LS-263 抽檔
/// 模式），兩檔呼叫點改成呼叫這支共用函式，語法不變。
///
/// 寫成全域函式而非 `extension XCTestCase`：`XCTAssertFalse` 本身是全域函式，不需要
/// `XCTestCase` 的 instance context 才能回報失敗（`file`／`line` 已經帶著呼叫端位置）；用
/// extension 會讓這個方法名對所有 `XCTestCase` 子類別可見，跟 `AlbumDetailAX3UITests.swift`
/// 本體不同的同名 `private func assertNoOverlap` 撞名時，Swift 會把它當成「覆寫」要求存取層級
/// 至少跟 extension 一樣（編譯錯誤：`Overriding instance method must be as accessible as
/// the declaration it overrides`）。全域函式沒有這個問題——`AlbumDetailAX3UITests` 那支
/// `private func` 在自己檔案內的呼叫點單純覆蓋（shadow）掉同名全域函式，兩者互不相干。
///
/// `AlbumDetailAX3UITests.swift` 的同名 `assertNoOverlap` 本體不同（不篩 `isHittable`），
/// 不是重複，這裡不動它。
///
/// 用 frame 交集判斷任兩個元素是否重疊——同 `DeleteConfirmationAX3UITests
/// .assertButtonsReachableAndDoNotOverlap` 的既有手法，比單純比較 y 座標更不受版面假設影響。
/// 只比對真的 hittable（在畫面上）的元素，捲動裁掉、不在畫面上的元素本來就不該納入重疊判斷。
@MainActor
func assertNoOverlap(_ elements: [XCUIElement], file: StaticString = #filePath, line: UInt = #line) {
    let visible = elements.filter(\.isHittable)
    for firstIndex in 0..<visible.count {
        for secondIndex in (firstIndex + 1)..<visible.count {
            let first = visible[firstIndex]
            let second = visible[secondIndex]
            XCTAssertFalse(
                first.frame.intersects(second.frame),
                "AX3 下「\(first.label)」與「\(second.label)」不應該重疊：\(first.frame) vs \(second.frame)",
                file: file, line: line
            )
        }
    }
}

/// LS-699 邀請碼頁：貼上鈕與主鈕整顆在畫面內、在鍵盤上方，彼此與欄位、返回鈕都不重疊。
@MainActor
func assertJoinCodeActionsVisible(
    in app: XCUIApplication, _ name: String,
    file: StaticString = #filePath, line: UInt = #line
) {
    keepScreenshot(of: app, name)
    let window = app.windows.firstMatch.frame
    let keyboard = app.keyboards.firstMatch
    let bottom = keyboard.exists ? keyboard.frame.minY : window.maxY
    let paste = app.buttons["貼上邀請連結"].frame
    let submit = app.buttons["送出加入申請"].frame
    for (label, frame) in [("貼上鈕", paste), ("主鈕", submit)] {
        XCTAssertGreaterThanOrEqual(frame.height, 44, "\(name)：\(label) 太矮 \(frame)", file: file, line: line)
        XCTAssertTrue(
            frame.minY >= -1 && frame.maxY <= bottom + 1 && frame.minX >= 0 && frame.maxX <= window.maxX,
            "\(name)：\(label) 沒有整顆露出 \(frame)，下界 \(bottom)", file: file, line: line
        )
    }
    let parts = [paste, submit, app.otherElements["邀請碼輸入，共 6 位英數字"].frame, app.buttons["返回"].frame]
        .map { $0.insetBy(dx: 1, dy: 1) }
    for (index, first) in parts.enumerated() {
        for second in parts.dropFirst(index + 1) {
            XCTAssertFalse(first.intersects(second), "\(name)：重疊 \(first) 與 \(second)", file: file, line: line)
        }
    }
}

/// LS-699：鍵盤開著時，欄位下方那行字要嘛整行露出、要嘛收起來，不能只剩半截。
@MainActor
func assertNoteNotCutOff(
    in app: XCUIApplication, barTop: CGFloat, _ name: String,
    file: StaticString = #filePath, line: UInt = #line
) {
    guard app.keyboards.firstMatch.exists else { return }
    let notes = app.staticTexts.matching(
        NSPredicate(format: "label BEGINSWITH '還要再填' OR label BEGINSWITH '6 位英數字，不分'")
    )
    let settled = XCTNSPredicateExpectation(
        predicate: NSPredicate { _, _ in notes.allElementsBoundByIndex.allSatisfy { $0.frame.maxY <= barTop + 1 } },
        object: nil
    )
    XCTAssertEqual(
        XCTWaiter.wait(for: [settled], timeout: UITestTimeouts.standard), .completed,
        "\(name)：欄位下方的字被切掉，下界 \(barTop)", file: file, line: line
    )
}

/// 把目前畫面留在 xcresult，QA 用 `xcrun xcresulttool export attachments` 取出來看。
@MainActor
func keepScreenshot(of app: XCUIApplication, _ name: String) {
    let attachment = XCTAttachment(screenshot: app.screenshot())
    attachment.name = name
    attachment.lifetime = .keepAlways
    XCTContext.runActivity(named: "截圖 \(name)") { $0.add(attachment) }
}
