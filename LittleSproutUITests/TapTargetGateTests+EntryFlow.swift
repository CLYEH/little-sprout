import XCTest

/// LS-685：進入流程改版後的三個畫面（初始態免 seed）與三岔路（含卡內「輸入邀請碼」鈕）。
extension TapTargetGateTests {
    func testEmailSignInView() {
        assertAllTappablesMeetMinimum(.emailSignIn)
    }

    func testCreateFamilyView() {
        assertAllTappablesMeetMinimum(.createFamily)
    }

    func testJoinCodeView() {
        assertAllTappablesMeetMinimum(.joinCode)
    }

    func testForkView() {
        assertAllTappablesMeetMinimum(.forkViewNoFamily)
    }
}
