import XCTest

/// LS-246：回憶詳情的影片全螢幕與「⋯」內容操作表共用同一個呈現狀態，關掉影片後「⋯」仍要開得出來。
/// 影片用 harness 本機合成的真實檔案（`TapTargetGateHarness+DiaryDetailVideo.swift`）：假網址的內容會被
/// iOS 26.2 的播放器判成不支援、幾秒後自己關掉，測試就找不到「關閉」。
@MainActor
final class DiaryDetailVideoUITests: XCTestCase {
    func testVideoFullScreen_afterClosing_moreButtonOpensContentActionsCorrectly() {
        let app = TapTargetMeasurement.launch(.diaryDetailWithVideo)
        TapTargetMeasurement.assertScreenRendered(.diaryDetailWithVideo, in: app)

        let videoTile = app.buttons["影片 0:05，點兩下播放"]
        XCTAssertTrue(videoTile.waitForExistence(timeout: 10), "詳情頁瀑布流應該有一支可播放的影片格")
        XCTAssertTrue(videoTile.waitForHittable(timeout: 10), "影片格應該是可點擊狀態，不只是存在")
        videoTile.tap()

        // `videoTile` 點下後仍要等 harness 種的 3 秒延遲（見 `diaryDetailWithVideoHost` 文件
        // 註解）簽名回來才會真的呈現全螢幕播放器；AVKit 控制列可能一開始就浮現、也可能需要先
        // 點一下內容區才浮現——見檔頭文件註解的有界重試。
        let closeButton = app.buttons["關閉"]
        XCTAssertTrue(waitForCloseButtonAppearing(closeButton, in: app), "應該正確呈現全螢幕播放器＋系統原生的關閉鈕")
        closeButton.tap()

        let moreButton = app.buttons["更多操作"]
        XCTAssertTrue(moreButton.waitForExistence(timeout: 5), "關閉影片後應該回到詳情頁本體，看得到「更多操作」")
        moreButton.tap()

        XCTAssertTrue(
            app.staticTexts["「今天在溜滑梯上玩得好開心。」"].waitForExistence(timeout: 5),
            "影片全螢幕關閉後點「⋯」應該正確呈現內容操作表——不應該因為剛才影片用過同一個 activeSheet 而卡住"
        )
    }

    /// 影片還在準備時點留言，不會搶著開操作表：影片照樣打開，關掉後「⋯」與留言都還能用。
    func testVideoPreparing_commentTapIgnored_thenEverythingStillOpens() {
        // 簽名延遲拉到 8 秒（預設 3 秒）：慢機器上兩次點擊隔太久，影片會先打開、測不到東西（LS-268）。
        // 清單縮圖的簽名也吃同一個延遲，所以等影片格的時間跟著加長。
        let app = TapTargetMeasurement.launch(
            .diaryDetailWithVideo, contentSizeCategory: "UICTContentSizeCategoryL",
            extraLaunchArguments: ["-LSVideoSignDelaySeconds", "8"]
        )
        TapTargetMeasurement.assertScreenRendered(.diaryDetailWithVideo, in: app)
        let videoTile = app.buttons["影片 0:05，點兩下播放"]
        XCTAssertTrue(videoTile.waitForHittable(timeout: 20))
        let input = app.descendants(matching: .any)[QAAccessibilityID.commentInputField].firstMatch
        input.tap()
        input.typeText("LS-712 comment")
        app.buttons[QAAccessibilityID.commentSendButton].tap()
        let comment = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "LS-712 comment")).firstMatch
        XCTAssertTrue(comment.waitForExistence(timeout: 10), "送出的留言應該出現在頁面上")
        // 這一頁要把手指拖到鍵盤上才會收鍵盤，`swipeDown()` 拖得不夠遠。
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3))
            .press(forDuration: 0.05, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)))
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "鍵盤要先收起")
        app.swipeUp() // 捲到底，影片和留言同時露出
        XCTAssertTrue(videoTile.waitForHittable(timeout: 10))
        XCTAssertTrue(comment.waitForExistence(timeout: 5))
        XCTAssertLessThan(comment.frame.maxY, input.frame.minY, "留言要在頁尾留言欄上方，不然點到的是留言欄")
        let commentPoint = comment.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))

        videoTile.tap()
        commentPoint.tap()
        XCTAssertFalse( // uitest-wait-ok: 反向斷言，影片準備的 8 秒內不得出現
            app.staticTexts["「LS-712 comment」"].waitForExistence(timeout: 2), "影片準備中不該開出留言的操作表"
        )

        let closeButton = app.buttons["關閉"]
        XCTAssertTrue(waitForCloseButtonAppearing(closeButton, in: app), "影片應該照樣打開")
        closeButton.tap()
        XCTAssertTrue(closeButton.waitForNonExistence(timeout: 10), "影片要先關掉")
        app.swipeDown() // 剛才捲到底，「⋯」在畫面上方外面
        app.buttons["更多操作"].tapWhenHittable(timeout: 10)
        XCTAssertTrue(
            app.staticTexts["「今天在溜滑梯上玩得好開心。」"].waitForExistence(timeout: 5), "關掉影片後「⋯」應該還開得出來"
        )
    }

    /// AVKit 控制列（含系統原生「關閉」鈕）可能一開始就浮現、也可能需要先點一下內容區才浮現
    /// （且會在數秒後自動再收起）——有界重試：先直接等一下關閉鈕，等不到才點一次畫面中央
    /// 再重試，不預先假設是哪一種情況。點畫面中央用座標（不用元素參照）——控制列收起時沒有可穩定取到的
    /// 元素代表內容區。
    private func waitForCloseButtonAppearing(
        _ closeButton: XCUIElement, in app: XCUIApplication, maxAttempts: Int = 3, timeoutPerAttempt: TimeInterval = 10
    ) -> Bool {
        let center = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        for attempt in 1...maxAttempts {
            if closeButton.waitForExistence(timeout: timeoutPerAttempt) { return true }
            if attempt < maxAttempts { center.tap() }
        }
        return false
    }
}
