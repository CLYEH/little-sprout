import SwiftUI

/// 檢舉收件匣（LS-189，依 LS-152 稿 `J5sQHy`／AX3 `yResD`／空狀態 `IpLKZ`，Owner 限定）——
/// 待處理檢舉列表，每張卡「查看內容」／「這則沒問題」／「移除內容」三個動作。取代 LS-188 的
/// 最小佔位（見該檔沿革）。
///
/// 「查看內容」（`docs/API.md` 沒有提供跨四種內容型別的統一導覽方式）本票以「顯示完整內容
/// 文字」的輕量 sheet 實作，不深入導覽到日記詳情／相簿詳情等各自畫面——`AlbumDetailView`
/// （LS-166）仍是佔位、留言 UI 本體（LS-22）也還沒落地，深度導覽留給那兩張票接手時再擴充，
/// 這裡先讓 Owner 能讀到完整內容以判斷是否要移除。
struct ReportInboxView: View {
    let familyStore: FamilyStore
    let safetyAPIClient: SafetyAPIClient

    @Environment(\.pageCache) private var pageCache
    @State private var loadState: TimelineOperationState = .idle
    @State private var items: [ReportCardItem] = []
    /// 重抓期間處理掉的檢舉——較早查到的回應不能把它們帶回來（LS-725）。
    @State private var handledIDs: Set<UUID> = []
    /// 重抓期間移除的內容——同一則內容的其他檢舉也不必再顯示。
    @State private var removedTargetIDs: Set<UUID> = []
    @State private var viewedItem: ReportCardItem?
    @State private var removeTarget: ContentActionTarget?
    @State private var resolvingReportID: UUID?
    /// LS-189 R2（merge-review R1 B1）：鍵是 `item.id`，不是單一值——原本 `actionError: AppError?`
    /// 跟 `resolvingReportID` 綁在一起判斷要不要顯示（`:107` 舊寫法 `resolvingReportID == item.id`），
    /// 但 `markNoIssue` 的 `defer { resolvingReportID = nil }` 在 catch 之後、同一個 MainActor
    /// 同步區塊裡執行，兩者之間沒有 await 懸置點——SwiftUI 只會渲染一次，渲染當下
    /// `resolvingReportID` 已經是 nil，錯誤列的條件永遠是 false，使用者完全看不到任何失敗訊息
    /// （見 `markNoIssue` 文件註解）。改成以 `item.id` 為鍵獨立保存，跟「是否正在處理中」解耦。
    @State private var actionErrors: [UUID: AppError] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: AppSpacing.section) {
                header
                content
            }
            .padding(.horizontal, AppSpacing.screenPad)
            .padding(.top, AppSpacing.item)
            .padding(.bottom, AppSpacing.block)
        }
        .appBackground()
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if loadState == .idle { items = pageCache?.reports ?? [] } }
        .task(id: familyStore.myFamily?.id) {
            await load()
        }
        .sheet(item: $viewedItem) { item in
            ReportContentPreviewSheet(item: item)
        }
        .sheet(item: $removeTarget) { target in
            OwnerRemoveContentConfirmSheet(
                familyName: familyStore.myFamily?.name ?? "", targetType: target.type, targetID: target.id,
                safetyAPIClient: safetyAPIClient,
                onRemoved: {
                    removedTargetIDs.insert(target.id)
                    drop { $0.report.targetID == target.id }
                }
            )
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            Text("檢舉")
                .appFont(.display, weight: .bold)
                .foregroundStyle(Color.lsTextPrimary)
            Text(subtitle)
                .appFont(.body)
                .foregroundStyle(Color.lsTextSecondary)
        }
    }

    private var subtitle: String {
        let familyName = familyStore.myFamily?.name ?? ""
        guard !items.isEmpty else { return "「\(familyName)」目前沒有待處理的檢舉。" }
        return "「\(familyName)」目前有 \(items.count) 則待處理的檢舉。"
    }

    @ViewBuilder
    private var content: some View {
        switch loadState {
        case .idle, .submitting:
            if items.isEmpty, pageCache?.reports == nil {
                ProgressView().frame(maxWidth: .infinity)
            } else if items.isEmpty {
                emptyState
            } else {
                reportList
            }
        case .failure(let error):
            errorRow(error)
        case .success:
            if items.isEmpty {
                emptyState
            } else {
                reportList
            }
        }
    }

    private var reportList: some View {
        VStack(spacing: AppSpacing.item) {
            ForEach(items) { item in reportCard(item) }
        }
    }

    private func reportCard(_ item: ReportCardItem) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            HStack(spacing: AppSpacing.tight) {
                Image(systemName: item.report.targetType.icon).appIconFrame(.small)
                Text(item.report.targetType.displayLabel).appFont(.note, weight: .semibold)
            }
            .foregroundStyle(Color.lsTextSecondary)
            Text(item.snippet)
                .appFont(.body)
                .foregroundStyle(Color.lsTextPrimary)
                .lineLimit(2)
            Pill(icon: "flag.fill", text: item.reasonDisplayLabel)
            Text("由 \(reporterName(for: item.report)) 檢舉・\(JoinRequestTimeFormatter.format(item.report.createdAt))")
                .appFont(.meta)
                .foregroundStyle(Color.lsTextSecondary)
            if let actionError = actionErrors[item.id] {
                Text(actionError.userFacingMessage).appFont(.note).foregroundStyle(Color.lsDanger)
            }
            viewButton(item)
            HStack(spacing: AppSpacing.block) {
                noIssueButton(item)
                removeButton(item)
            }
        }
        .padding(AppSpacing.insetCard)
        .background(Color.lsSurface, in: RoundedRectangle(cornerRadius: AppSpacing.radiusMedium))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.radiusMedium).strokeBorder(Color.lsBorder, lineWidth: 1)
        )
    }

    private func viewButton(_ item: ReportCardItem) -> some View {
        Button {
            viewedItem = item
        } label: {
            Text("查看內容")
                .appFont(.body, weight: .semibold)
                .frame(maxWidth: .infinity, minHeight: 48)
                .primaryButtonSurface()
        }
    }

    private func noIssueButton(_ item: ReportCardItem) -> some View {
        Button {
            markNoIssue(item)
        } label: {
            Text("這則沒問題")
                .appFont(.note, weight: .semibold)
                .foregroundStyle(Color.lsTextSecondary)
                .underline()
                .frame(minHeight: 44)
        }
        .disabled(resolvingReportID == item.id)
    }

    private func removeButton(_ item: ReportCardItem) -> some View {
        Button {
            removeTarget = ContentActionTarget(
                type: item.report.targetType, id: item.report.targetID,
                familyID: familyStore.myFamily?.id ?? UUID(), headline: item.snippet
            )
        } label: {
            Text("移除內容")
                .appFont(.note, weight: .semibold)
                .foregroundStyle(Color.lsDanger)
                .frame(minHeight: 44)
        }
    }

    private var emptyState: some View {
        VStack(spacing: AppSpacing.label) {
            Image(systemName: "checkmark.shield.fill").appIconFrame(.large).foregroundStyle(Color.lsTextSecondary)
            Text("目前沒有需要處理的檢舉。有人送出檢舉時，會出現在這裡。")
                .appFont(.body)
                .foregroundStyle(Color.lsTextSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, AppSpacing.section)
    }

    private func errorRow(_ error: AppError) -> some View {
        VStack(alignment: .leading, spacing: AppSpacing.label) {
            Text(error.userFacingMessage)
                .appFont(.note)
                .foregroundStyle(Color.lsDanger)
            Button("重試") { Task { await load() } }
                .appFont(.body, weight: .semibold)
        }
    }

    /// 「這則沒問題」——直接把檢舉標成已處理（`docs/API.md` §3：owner-only、只能改成
    /// `resolved`），不移除內容本身。失敗時把錯誤記在 `actionErrors[item.id]`（跟
    /// `resolvingReportID` 解耦，見該屬性文件註解），不是塞進會被 `defer` 同步清掉的單值。
    private func markNoIssue(_ item: ReportCardItem) {
        resolvingReportID = item.id
        actionErrors[item.id] = nil
        Task {
            defer { resolvingReportID = nil }
            do {
                try await safetyAPIClient.markReportResolved(reportID: item.report.id)
                drop { $0.id == item.id }
                actionErrors[item.id] = nil
            } catch {
                actionErrors[item.id] = AppError.map(error)
            }
        }
    }

    /// 檢舉人顯示名稱——render 當下查 `familyStore.members`（同 `BlockListView.displayName(for:)`
    /// 既有寫法，LS-189 R2 m4）：不在 `assembleItems` 組 item 的當下就把名字凍成字串，避免
    /// `familyStore.members` 還沒到齊時卡成「一位家人」、之後到齊也不會補正。
    private func reporterName(for report: ContentReportRecord) -> String {
        report.reporterID.flatMap { id in familyStore.members.first { $0.userID == id }?.displayName } ?? "一位家人"
    }

    /// 處理完的檢舉也從上次的清單拿掉，下次進來不會先閃出來。
    private func drop(where isHandled: (ReportCardItem) -> Bool) {
        handledIDs.formUnion(items.filter(isHandled).map(\.id))
        items.removeAll(where: isHandled)
        pageCache?.reports?.removeAll(where: isHandled)
    }

    private func load() async {
        guard let familyID = familyStore.myFamily?.id else { return }
        loadState = .submitting
        handledIDs = []
        removedTargetIDs = []
        let generation = pageCache?.generation
        do {
            let reports = try await safetyAPIClient.listPendingReports(familyID: familyID)
            let assembled = await ReportInboxAssembler.assembleItems(reports, safetyAPIClient: safetyAPIClient)
            // 中途離開時預覽文字沒查完（會變成「已經被移除」），不能記下來。
            guard !Task.isCancelled else { return }
            items = assembled.filter {
                !handledIDs.contains($0.id) && !removedTargetIDs.contains($0.report.targetID)
            }
            pageCache?.write(ifCurrent: generation) { $0.reports = items }
            loadState = .success
        } catch {
            loadState = .failure(AppError.map(error))
        }
    }
}

/// 07 檢舉卡片組好的顯示資料——把 `ContentReportRecord` 加上解析出來的內容預覽（`ReportInboxAssembler`
/// 批次查出來的）。檢舉人顯示名稱**不**放在這裡（LS-189 R2 m4，見 `ReportInboxView.reporterName(for:)`
/// 文件註解）——那個要在 render 當下查 `familyStore.members`，不能組 item 時就凍結。
struct ReportCardItem: Identifiable, Equatable {
    let report: ContentReportRecord
    let snippet: String

    var id: UUID { report.id }

    /// `report.reason` 是 `ReportReason` 的 ASCII key（`report_content` 契約，見
    /// `SafetyModels.swift`）；解析失敗（舊資料或非本 app 送出的自由文字）顯示原始字串兜底。
    var reasonDisplayLabel: String {
        ReportReason(rawValue: report.reason)?.displayLabel ?? report.reason
    }
}

/// 「查看內容」——見 `ReportInboxView` 文件註解，純顯示完整內容文字，不深入導覽。
private struct ReportContentPreviewSheet: View {
    let item: ReportCardItem

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                Text(item.snippet)
                    .appFont(.body)
                    .foregroundStyle(Color.lsTextPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(AppSpacing.screenPad)
            }
            .navigationTitle(item.report.targetType.displayLabel)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("關閉") { dismiss() }
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        ReportInboxView(familyStore: .preview(), safetyAPIClient: PreviewSafetyAPIClient())
    }
}
#endif
