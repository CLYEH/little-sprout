import SwiftUI

/// LS-218：留言列點選後的操作表整條流程——抽到獨立檔案（同 `DiaryDetailView+ContentActions.swift`
/// 既有先例：`CommentsSheetView.swift` 本體已經有版面／分頁／輸入列三段邏輯，疊上這條流程會
/// 超過 SwiftLint `file_length`）。
///
/// 流程：點選留言列 →（同步，`comment.authorID`／`comment.authorDisplayName` 已經在
/// `list_comments` 回傳裡，不像 `DiaryDetailView` 需要額外非同步查作者）`commentRowActions(...)`
/// 算好動作列 → `ContentActionsSheet`（沿用 LS-189 元件本體，動作組成依 `DUyg3` 稿面另外裁決，
/// 見 `commentRowActions` 文件註解）→ 依選的動作分流：
///   - 檢舉 → `ReportReasonSheet`（LS-189 05b）→ `ReportSentSheet`（05c）
///   - 封鎖 → `BlockConfirmSheet`（05d）→ 成功後重新整理留言清單（票文範圍 6：被封鎖者留言
///     伺服器端已濾，重查一次讓清單跟上）
///   - Owner 移除（`.removeCommentAsOwner`）／作者刪除（`.deleteOwn`）→ **同一張**既有
///     `CommentDeleteConfirmationSheet`（LS-190，LS-152 `Qs7iE`）→ 成功後本地移除＋同步計數。
///     不是 `OwnerRemoveContentConfirmSheet`（05e）——LS-177 Notes `QFvDu`「重要發現」：
///     `DUyg3`（操作表）點「移除這則留言」導向的是 `Qs7iE`（既有二次確認），不是另開一張
///     05e，因為 `set_comment_deleted` 本來就同時服務作者自刪與 owner 移除兩種呼叫者
///     （`docs/API.md` §4），不像 `remove_content_as_owner` 是 owner 專用的另一支 RPC。
///
/// 每一步都遵守 `DeleteConfirmationSheet` 定下的既有規約（LS-190 R2 m3）：sheet 自己先
/// `dismiss()`，才呼叫成功回呼。
extension CommentsSheetView {
    var commentActionsSheetHost: some View {
        EmptyView()
            .sheet(item: $actionsContext) { context in
                ContentActionsSheet(
                    headline: quotedHeadline(for: context.comment), actions: context.actions,
                    onSelect: { action in handleCommentAction(action, context: context) }
                )
            }
            .sheet(item: $reportFlowTarget) { target in
                ReportReasonSheet(
                    familyName: familyName, familyID: target.familyID, targetType: target.type, targetID: target.id,
                    safetyAPIClient: safetyAPIClient, onSent: { showsReportSent = true }
                )
            }
            .sheet(isPresented: $showsReportSent) {
                ReportSentSheet(familyName: familyName)
            }
            .sheet(item: $blockConfirmContext) { context in
                BlockConfirmSheet(
                    familyID: familyID, familyName: familyName, blockedID: context.memberID,
                    memberName: context.memberName, safetyAPIClient: safetyAPIClient, onBlocked: memberBlocked
                )
            }
            .sheet(item: $deleteConfirmTarget) { target in
                CommentDeleteConfirmationSheet(
                    commentID: target.commentID, commentAPIClient: commentAPIClient,
                    onDeleted: { commentRemoved(target.commentID) }
                )
            }
    }

    private func handleCommentAction(_ action: ContentAction, context: CommentActionsContext) {
        let comment = context.comment
        switch action {
        case .report:
            reportFlowTarget = ContentActionTarget(
                type: .comment, id: comment.id, familyID: familyID, headline: quotedHeadline(for: comment)
            )
        case .block(let memberID, let memberName):
            blockConfirmContext = CommentBlockConfirmContext(memberID: memberID, memberName: memberName)
        case .removeCommentAsOwner, .deleteOwn:
            deleteConfirmTarget = CommentDeleteTarget(commentID: comment.id)
        case .removeAsOwner:
            // 留言的 owner 移除一律走 `.removeCommentAsOwner`（見該 case 文件註解），
            // `commentRowActions` 不會產生這個 case——這個分支理論上不可達，只是滿足
            // `ContentAction` 窮舉 switch 的編譯要求。merge-review R1 i2：改用
            // `assertionFailure` 而不是靜默 `break`——同專案 fail-loud 原則，未來若
            // `commentRowActions` 真的不小心產出這個 case，DEBUG 建置會立刻炸開讓人看到，
            // 不是默默無反應（Release 不受影響，`assertionFailure` 只在 DEBUG 生效）。
            assertionFailure("CommentsSheetView：不應該收到 .removeAsOwner，留言一律走 .removeCommentAsOwner")
        }
    }

    /// 點選留言列——同步組動作列（`comment.authorID`／`comment.authorDisplayName` 已經在
    /// `list_comments` 回傳裡，不需要像 `DiaryDetailView.openContentActions()` 那樣先非同步查
    /// 一次作者）。
    func rowTapped(_ comment: CommentRecord) {
        // VoiceOver 的點擊不受 `allowsHitTesting` 限制，這裡再擋一次。
        guard !isContentPaused else { return }
        guard let viewerUserID = familyStore.ownerUserID, let viewerRole = childrenStore.myRole else { return }
        let actions = commentRowActions(
            authorID: comment.authorID, authorDisplayName: comment.authorDisplayName,
            viewerRole: viewerRole, viewerUserID: viewerUserID
        )
        actionsContext = CommentActionsContext(comment: comment, actions: actions)
    }

    /// 留言列是否可以按——`rowTapped(_:)` guard 條件的鏡像（merge-review R1 m4，同
    /// `DiaryDetailView+ContentActions.isContentActionsReady` 既有先例）：冷啟動直接進時間軸
    /// 開留言 sheet、`ChildrenStore.refresh()` 還沒回來（`myRole` 仍是 nil）時，原本點留言列
    /// 完全沒反應（沒有操作表、沒有訊息）——`+List.swift` 的 `commentRow(_:)` 用這個屬性把
    /// 「還不能用」在視覺上表達成 `.disabled`，不是靜默 no-op。
    var isRowActionsReady: Bool {
        familyStore.ownerUserID != nil && childrenStore.myRole != nil
    }

    /// `ContentActionsSheet`／`OwnerRemoveContentConfirmSheet` 的 Head Title——同
    /// `DiaryDetailView.openContentActions()` 用 `DiaryDeleteConfirmationCopy.excerpt(from:)`
    /// 組引言的既有手法，這裡重用同一支通用截斷函式（留言與日記內文都是「一段文字」，截斷規則
    /// 沒有理由分兩套）。
    func quotedHeadline(for comment: CommentRecord) -> String {
        "「\(DiaryDeleteConfirmationCopy.excerpt(from: comment.body))」"
    }

    /// Owner 移除／作者刪除成功後——本地立即移除（`CommentsStore.removeLocally`），`.onChange(
    /// of: store.knownExactCount)` 會在總數已確定（`hasEarlier == false`）時自動把新筆數同步
    /// 回互動列，這裡不需要額外呼叫（見 `CommentsStore.knownExactCount` 文件註解，
    /// merge-review R1 m1）。
    func commentRemoved(_ commentID: UUID) {
        store.removeLocally(commentID: commentID)
        // LS-725：重抓完成前就關閉時不會寫新的快照，這裡直接從上次的清單拿掉。
        pageCache?.comments[targetKey]?.comments.removeAll { $0.id == commentID }
    }

    /// 封鎖成功後收尾（票文範圍 6）：被封鎖者的留言伺服器端已經濾掉，重新整理一次讓這個 sheet
    /// 的清單跟上——不像 `DiaryDetailView.memberBlocked()` 那樣 `dismiss()`，封鎖的是留言的
    /// 作者，不是這個 sheet 掛的內容本身，留在原地繼續看其他留言才合理。
    func memberBlocked() {
        pageCache?.forgetSharedContent()
        cacheGeneration = pageCache?.generation
        Task { await store.reloadFromScratch() }
    }

    // MARK: - LS-725：再次開啟先顯示上次的留言

    func restoreFromCache() {
        cacheGeneration = pageCache?.generation
        if let snapshot = pageCache?.comments[targetKey] { store.restore(snapshot) }
    }

    func rememberComments() {
        guard let snapshot = store.snapshot else { return }
        pageCache?.write(ifCurrent: cacheGeneration) { $0.comments[targetKey] = snapshot }
    }
}

/// `ContentActionsSheet`（LS-189 05）呈現用的 item——把算好的動作列跟留言綁在一起。
struct CommentActionsContext: Identifiable {
    let comment: CommentRecord
    let actions: [ContentAction]
    var id: UUID { comment.id }
}

/// `BlockConfirmSheet`（05d）呈現用的 item。
struct CommentBlockConfirmContext: Identifiable {
    let memberID: UUID
    let memberName: String
    var id: UUID { memberID }
}

/// `CommentDeleteConfirmationSheet`（LS-190）呈現用的 item——`UUID` 本身不是 `Identifiable`，
/// `.sheet(item:)` 需要包一層。
struct CommentDeleteTarget: Identifiable {
    let commentID: UUID
    var id: UUID { commentID }
}
