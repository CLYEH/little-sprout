import SwiftUI

/// 讓「有家人等待核准」的提示保持最新（LS-727）——後端沒有對這件事發推播，只能自己查。
///
/// 進入主畫面、回到前景、切換分頁時各查一次，停在前景時每分鐘再查一次；進背景就停。非管理者查到的一律是空清單
/// （`list_join_requests` 只回自己是 owner 的家庭），所以不必先等角色查回來才決定要不要查。
/// 清單刻意不放進 `PageCache`：提示寧可晚一拍出現，也不能拿舊資料說還有人在等。
struct PendingJoinRequestRefresh: ViewModifier {
    let familyStore: FamilyStore
    let selection: AppSection

    @Environment(\.scenePhase) private var scenePhase

    private struct Trigger: Equatable {
        let familyID: UUID?
        let isActive: Bool
        let selection: AppSection
    }

    func body(content: Content) -> some View {
        let trigger = Trigger(
            familyID: familyStore.myFamily?.id, isActive: scenePhase == .active, selection: selection
        )
        content.task(id: trigger) {
            guard trigger.familyID != nil, trigger.isActive else { return }
            while !Task.isCancelled {
                // 另開 Task：切分頁會取消這支 `.task`，但已送出的查詢要讓它跑完——接手的那次會因為
                // 「查詢中」直接略過，連帶取消就等於這一分鐘都沒查到。
                _ = await Task { await familyStore.refreshPendingJoinRequests() }.value
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }
}
