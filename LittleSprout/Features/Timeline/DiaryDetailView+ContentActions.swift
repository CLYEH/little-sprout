import SwiftUI

/// LS-189：`DiaryDetailView` 導覽列「⋯」內容操作表整條流程——抽到獨立檔案（同
/// `SettingsView+Sheets.swift`／`FamilyMembersView+Sheets.swift` 既有先例，`DiaryDetailView.swift`
/// 本體已經有瀑布流照片牆／影片播放兩段邏輯，疊上這條流程會超過 SwiftLint `file_length`）。
///
/// 流程：「⋯」→ 非同步查作者（`SafetyAPIClient.fetchContentAuthor`）→ `ContentActionsSheet`
/// （05）→ 依選的動作分流：
///   - 檢舉 → `ReportReasonSheet`（05b）→ `ReportSentSheet`（05c）
///   - 封鎖 → `BlockConfirmSheet`（05d）
///   - Owner 移除 → `OwnerRemoveContentConfirmSheet`（05e）→ 成功後本地移除＋回上一頁
///   - 刪除（自己的內容）→ 既有 `DiaryDeleteConfirmationSheet`（LS-190）→ 成功後本地移除＋回上
///     一頁
///
/// 每一步都遵守 `DeleteConfirmationSheet` 定下的既有規約（LS-190 R2 m3）：sheet 自己先
/// `dismiss()`，才呼叫成功回呼——這裡各 `on...` 閉包因此都能安全地把下一個 `@State` 設成非
/// nil，不會撞到「舊 sheet 還沒關就疊一張新的」的時序問題。
extension DiaryDetailView {
    var contentActionsButton: some View {
        Button(action: openContentActions) {
            Group {
                if isResolvingContentActions {
                    ProgressView()
                } else {
                    HStack(spacing: AppSpacing.label) {
                        Image(systemName: "ellipsis").appIconFrame(.medium)
                        if dynamicTypeSize.isAccessibilitySize { Text("更多").appFont(.body, weight: .semibold) }
                    }
                }
            }
            .foregroundStyle(Color.lsAccent)
            // 用 `.frame` 而不是 padding 撐熱區：放在一般內容裡實測穩定 ≥44×44pt。
            .frame(minWidth: 48, minHeight: 48)
            .contentShape(Rectangle())
        }
        .disabled(!isContentActionsReady || isResolvingContentActions || !preparingVideoIDs.isEmpty)
        .accessibilityLabel("更多操作")
    }

    /// 「更多操作」是否可以按——`openContentActions()` guard 條件的鏡像（LS-189 R2，
    /// merge-review R1 m2）：原本 `.disabled` 只看 `diaryContent == nil`，
    /// `familyStore.myFamily?.id`／`familyStore.ownerUserID`／`childrenStore.myRole` 任一還沒
    /// 填好時按鈕是可點但按下去完全沒反應（沒有轉圈、沒有訊息）——例如冷啟動直接進時間軸點開
    /// 日記、`ChildrenStore.refresh` 還沒回來（`myRole` 仍是 nil）。改成跟 guard 條件對齊，讓
    /// 「還不能用」在視覺上表達出來，不是靜默 no-op。
    private var isContentActionsReady: Bool {
        diaryContent != nil && familyStore.myFamily?.id != nil
            && familyStore.ownerUserID != nil && childrenStore.myRole != nil
    }

    /// 不可見的 `EmptyView`，掛內容操作表 05 之後的確認鏈（檢舉／封鎖／Owner 移除／刪除）——
    /// `.sheet` 掛在樹上哪個節點不影響呈現（見 `DiaryDetailView.body` 的 `.overlay` 呼叫端
    /// 註解）。05 本身（`ContentActionsSheet`）已併進 `DiaryDetailView.activeSheetHost`
    /// （LS-245，見該檔檔頭文件註解）——這條確認鏈本來就沒有非同步窗口重疊的問題（LS-190 R2
    /// 既有規約：每一步 sheet 自己先 `dismiss()` 才呼叫成功回呼，彼此依序接力），不在收斂範圍。
    var contentActionsSheetHost: some View {
        EmptyView()
            .sheet(item: $reportFlowTarget) { target in
                ReportReasonSheet(
                    familyName: familyStore.myFamily?.name ?? "", familyID: target.familyID,
                    targetType: target.type, targetID: target.id, safetyAPIClient: safetyAPIClient,
                    onSent: { showsReportSent = true }
                )
            }
            .sheet(isPresented: $showsReportSent) {
                ReportSentSheet(familyName: familyStore.myFamily?.name ?? "")
            }
            .sheet(item: $blockConfirmContext) { context in
                BlockConfirmSheet(
                    familyID: context.familyID, familyName: familyStore.myFamily?.name ?? "",
                    blockedID: context.memberID, memberName: context.memberName, safetyAPIClient: safetyAPIClient,
                    onBlocked: memberBlocked
                )
            }
            .sheet(item: $removeConfirmTarget) { target in
                OwnerRemoveContentConfirmSheet(
                    familyName: familyStore.myFamily?.name ?? "", targetType: target.type, targetID: target.id,
                    safetyAPIClient: safetyAPIClient, onRemoved: contentRemoved
                )
            }
            .sheet(isPresented: $showsDeleteConfirmation) {
                DiaryDeleteConfirmationSheet(
                    diaryID: diaryID, diaryBody: diaryContent?.body ?? "", diaryAPIClient: diaryAPIClient,
                    onDeleted: contentRemoved
                )
            }
    }

    /// 「⋯」按下——非同步查作者身分後才組出動作列並開 05。查詢期間按鈕顯示轉圈、再次點擊
    /// 被 `disabled` 擋住（同 `DeleteConfirmationSheet.confirmTapped` 的 `guard !isSubmitting`
    /// 既有慣例，這裡用 `disabled` modifier 表達同一件事）。
    func openContentActions() {
        guard !isResolvingContentActions, preparingVideoIDs.isEmpty, let diaryContent,
              let familyID = familyStore.myFamily?.id,
              let viewerUserID = familyStore.ownerUserID, let viewerRole = childrenStore.myRole else { return }
        isResolvingContentActions = true
        Task {
            defer { isResolvingContentActions = false }
            let authorID = try? await safetyAPIClient.fetchContentAuthor(targetType: .diary, targetID: diaryID)
            let authorDisplayName = authorID
                .flatMap { id in familyStore.members.first { $0.userID == id }?.displayName } ?? "這位成員"
            let target = ContentActionTarget(
                type: .diary, id: diaryID, familyID: familyID,
                headline: "「\(DiaryDeleteConfirmationCopy.excerpt(from: diaryContent.body))」"
            )
            let actions = contentActions(
                for: target, viewerRole: viewerRole, viewerUserID: viewerUserID,
                authorID: authorID, authorDisplayName: authorDisplayName
            )
            // LS-245：改寫共用的 `activeSheet`（不再是獨立的 `contentActionsContext`）——見
            // `DiaryDetailView` 檔頭文件註解、`DiaryDetailSheet`。
            activeSheet = .contentActions(DiaryContentActionsContext(target: target, actions: actions))
        }
    }

    // LS-245：不標 `private`——`DiaryDetailView.activeSheetHost`（`DiaryDetailView.swift`，跨
    // 檔案 extension）現在也需要呼叫這支（05 的 `.sheet` 本體併過去了，見該檔檔頭文件註解），
    // 同檔其餘幾個內容操作表狀態的既有理由。
    func handleContentAction(_ action: ContentAction, context: DiaryContentActionsContext) {
        switch action {
        case .report:
            reportFlowTarget = context.target
        case .block(let memberID, let memberName):
            // LS-266（池 `8b817461`，QA `689f5ae`）：`memberName` 可能是 `openContentActions()`
            // 當下 `familyStore.members` 還沒載入完成時退回的泛稱快照，見
            // `resolvedMemberDisplayName` 文件註解——這裡用當下最新的 `members` 重新查一次。
            let liveMemberName = resolvedMemberDisplayName(
                members: familyStore.members, userID: memberID, fallback: memberName
            )
            blockConfirmContext = DiaryBlockConfirmContext(
                familyID: context.target.familyID, memberID: memberID, memberName: liveMemberName
            )
        case .removeAsOwner:
            removeConfirmTarget = context.target
        case .deleteOwn:
            showsDeleteConfirmation = true
        case .removeCommentAsOwner:
            // LS-218：留言專屬 case，`contentActions(for:...)` 不會對日記產生它——這個分支
            // 理論上不可達，只是滿足 `ContentAction` 窮舉 switch 的編譯要求（見該 case
            // 文件註解，`Services/Safety/ContentActions.swift`）。merge-review R1 i2：改用
            // `assertionFailure` 而不是靜默 `break`（同 `CommentsSheetView+Actions.swift`
            // `.removeAsOwner` 分支的對稱處理）——同專案 fail-loud 原則，Release 不受影響。
            assertionFailure("DiaryDetailView：不應該收到 .removeCommentAsOwner，日記一律走 .removeAsOwner")
        }
    }

    /// Owner 移除／自己刪除成功後共用的收尾：這篇日記已經不在了，本地立即移除（不等下一次
    /// `refresh()`）＋回上一頁（同 `DiaryDeleteConfirmationSheet` 文件註解的既有分工——這裡就是
    /// 那個「呼叫端負責本地移除與導覽收尾」）。
    private func contentRemoved() {
        timelineStore.removeDiaryEntryLocally(diaryID: diaryID)
        dismiss()
    }

    /// 封鎖成功後收尾（LS-189 R2，merge-review R1 B2）：`BlockConfirmSheet.onBlocked` 原本沒接
    /// 任何東西，畫面會停在被封鎖成員的這篇日記全文，時間軸要使用者自己手動下拉才會把對方內容
    /// 濾掉——票文範圍 2「封鎖後對方內容即時消失」沒有真的落地。時間軸重抓
    /// （`TimelineStore.refreshWithCurrentFilter`，有世代號守門，見該檔文件註解，重疊呼叫安全）
    /// ＋回上一頁：這篇日記是被封鎖成員寫的，留在畫面上不合理，同 `contentRemoved()` 的收尾
    /// 語意（雖然這裡內容本身沒有被移除，只是被封鎖濾掉）。
    private func memberBlocked() {
        pageCache?.forgetSharedContent()
        Task { await timelineStore.refreshWithCurrentFilter() }
        dismiss()
    }
}

/// `ContentActionsSheet`（05）呈現用的 item——把算好的動作列跟目標綁在一起，`.sheet(item:)`
/// 需要 `Identifiable`。
///
/// 每次開啟都是新的 id：上一次的呈現若被系統丟掉，再按「⋯」才會重新開。
struct DiaryContentActionsContext: Identifiable {
    let id = UUID()
    let target: ContentActionTarget
    let actions: [ContentAction]
}

/// `BlockConfirmSheet`（05d）呈現用的 item。
struct DiaryBlockConfirmContext: Identifiable {
    let familyID: UUID
    let memberID: UUID
    let memberName: String
    var id: UUID { memberID }
}
