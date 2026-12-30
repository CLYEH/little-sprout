import SwiftUI

/// LS-188：01 設定頁通用列——icon＋label（＋可選副標）＋可選 chevron，`design/littlesprout.pen`
/// `cmp/Settings Row`（`bZhuV`）的 SwiftUI 對應（icon 22×22＝`AppIconToken.medium`、chevron
/// 18×18＝`AppIconToken.small`、水平 padding `$inset-card`＝20、垂直 padding `$ctl-pad-tap`＝9.5，
/// 與稿面逐值對齊）。純顯示元件（同 `AlbumSummaryCardView`／`DiaryCardView` 的既有慣例）：
/// 導覽由外層 `SettingsView` 的 `NavigationLink`／`Button` 負責，這裡不建立任何 tappable 容器
/// 本身的語意（`.contentShape` 只是把 hit-test 形狀鎖定成矩形，供外層包裝使用）。
///
/// **垂直置中**（使用者 2026-09-05 核可 LS-152 稿的唯一意見：「01 設定頁家庭區塊的列文字要在
/// 列高內垂直置中」，本票直接以此為實作要求，`.pen` 另由設計 chore 補正）：`HStack` 預設
/// `alignment: .center` 已經把 icon／文字群組（label＋副標整組）／chevron 三者對齊列高正中線
/// ——不需要額外處理，這正是稿面 `cmp/Settings Row` `alignItems: center` 在 SwiftUI 端的天然
/// 對應。含副標的列（例如「個人」列的姓名＋「編輯顯示名稱與頭像」）一樣適用：文字群組是
/// 單一 `VStack`，被 `HStack` 當一個整體置中，不是逐行各自置中。
struct SettingsRowView: View {
    /// LS-404：`leading` 非 nil 時由縮圖取代 icon，此時 `icon` 可省略（`nil`）。
    let icon: String?
    let label: String
    var value: String?
    var isDestructive: Bool = false
    var showsChevron: Bool = true
    /// LS-217：「推播通知」列用——非 nil 時最右側改畫純視覺 Toggle pill（稿面 `y7KAW`
    /// `DVEow` 的 `qsxOM`／`szlHS`：51×31 track＋27×27 knob），取代 chevron；不吃互動——
    /// `SettingsView` 外層 `Button` 才是整列熱區（Notes `UU5Rm`：「點擊區＝整列，Toggle 只是
    /// 視覺」），這裡只負責畫出跟 `value` 一致的開／關視覺。
    var toggleIsOn: Bool?
    /// LS-404（Notes `kI2bt` ⑤，稿面以實例覆寫呈現、不改 `cmp/Settings Row` 定義）：leading 視圖，取代
    /// icon 槽——「上傳進度」入口列放 44×44 佇列縮圖（`UploadQueueEntryThumbnail`）。其餘設定列不傳、
    /// 版面不變。
    var leading: AnyView?
    /// LS-404（同上）：第三行失敗文字（`$danger` 600、`$fs-note`），接在副標之後；nil 不畫。
    var failureLine: String?
    /// LS-727：等待處理的件數，畫在 chevron 之前；0 不畫。說明文字由 `value` 給，所以最大的幾級
    /// 字級不畫圓標，寬度留給文字。
    var badgeCount: Int = 0

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var textStack: some View {
        VStack(alignment: .leading, spacing: AppSpacing.tight) {
            Text(label)
                .appFont(.body, weight: .semibold)
                .foregroundStyle(isDestructive ? Color.lsDanger : Color.lsTextPrimary)
            if let value {
                Text(value)
                    .appFont(.note)
                    .foregroundStyle(Color.lsTextSecondary)
            }
            if let failureLine {
                Text(failureLine)
                    .appFont(.note, weight: .semibold)
                    .foregroundStyle(Color.lsDanger)
            }
        }
    }

    var body: some View {
        HStack(spacing: AppSpacing.group) {
            if let leading {
                leading
            } else if let icon {
                Image(systemName: icon)
                    .appIconFrame(.medium)
                    .foregroundStyle(isDestructive ? Color.lsDanger : Color.lsTextSecondary)
            }
            if leading != nil {
                // 稿面 `cmp/Settings Row` 是「Left(fill：縮圖＋文字)｜Right(chevron)」兩段、之間只有一個 `$sp-group`；
                // 文字欄直接撐滿，不再夾一個 Spacer（否則多出一格間距＋最小間距，iPad 側欄 130pt 文字欄被吃到 98pt）。
                textStack.frame(maxWidth: .infinity, alignment: .leading)
            } else {
                textStack
                Spacer(minLength: AppSpacing.group)
            }
            if !dynamicTypeSize.isAccessibilitySize {
                CountBadge(count: badgeCount, size: .large)
            }
            if let toggleIsOn {
                PushToggleVisual(isOn: toggleIsOn)
            } else if showsChevron {
                // 稿面「刪除帳號」列：icon／label 是 `$danger`，chevron 仍是 `$text-secondary`
                // （`bZhuV` descendant `mW0Ox` 的覆寫值）——chevron 顏色刻意不跟 `isDestructive`
                // 連動。
                Image(systemName: "chevron.right")
                    .appIconFrame(.small)
                    .foregroundStyle(Color.lsTextSecondary)
            }
        }
        .padding(.vertical, AppSpacing.controlPaddingTap)
        .padding(.horizontal, AppSpacing.insetCard)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// LS-188：稿面「Card」容器（`$surface` 底、`$radius-lg` 圓角、`$border` 1pt 邊框，內含多列
/// 以 `$border` 1pt 分隔線相隔）——五區卡片（家庭／內容與安全／法律／帳號）共用同一個殼，
/// 「個人」卡只有一列所以直接沿用同一個殼、不需要分隔線（`SettingsCard` 的 `rows` builder
/// 天然處理：只有一個子視圖時不會插入 divider）。
struct SettingsCard<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 0) {
            content
        }
        .background(Color.lsSurface)
        .clipShape(RoundedRectangle(cornerRadius: AppSpacing.radiusLarge))
        .overlay(
            RoundedRectangle(cornerRadius: AppSpacing.radiusLarge)
                .strokeBorder(Color.lsBorder, lineWidth: 1)
        )
    }
}

/// `SettingsCard` 列間分隔線——稿面 `Divider`（`$border`、1pt）。
struct SettingsRowDivider: View {
    var body: some View {
        Rectangle()
            .fill(Color.lsBorder)
            .frame(height: 1)
    }
}

/// LS-217：純視覺 Toggle pill（稿面 `y7KAW` `DVEow` 的 `qsxOM`／`szlHS`：51×31 track、
/// 27×27 knob、2pt inset，`on` 態 `$accent`）——`SettingsRowView` 用，不接手勢（見該檔
/// `toggleIsOn` 文件註解）。`off` 態稿面未畫（該板只示範已開啟的樣子），沿用既有
/// `SecondaryButton`／`cmp/Button Secondary` 已在用的 `$control-line` 當中性關閉色。knob
/// 白色為系統 `UISwitch`／SwiftUI `Toggle` 的標準慣例，同稿面 `szlHS` 的字面 `#FFFFFF`
/// （不掛 theme，兩個模式的實體開關按鈕本來就都是白色）。
private struct PushToggleVisual: View {
    let isOn: Bool

    var body: some View {
        RoundedRectangle(cornerRadius: 15.5)
            .fill(isOn ? Color.lsAccent : Color.lsControlLine)
            .frame(width: 51, height: 31)
            .overlay(alignment: isOn ? .trailing : .leading) {
                Circle()
                    // 深色的 `accent` 是淺粉，白圓鈕會看不出位置；`on-accent` 淺色仍是白、深色是深底。
                    .fill(Color.lsOnAccent)
                    .padding(2)
                    .shadow(color: .black.opacity(0.25), radius: 3, x: 0, y: 1)
            }
            .accessibilityHidden(true)
    }
}

#if DEBUG
#Preview {
    ScrollView {
        VStack(spacing: AppSpacing.block) {
            SettingsCard {
                SettingsRowView(icon: "person.2.fill", label: "家庭成員")
                SettingsRowDivider()
                SettingsRowView(icon: "person.badge.plus", label: "邀請家人")
                SettingsRowDivider()
                SettingsRowView(icon: "door.left.hand.open", label: "退出家庭")
            }
            SettingsCard {
                SettingsRowView(icon: "rectangle.portrait.and.arrow.right", label: "登出", showsChevron: false)
                SettingsRowDivider()
                SettingsRowView(icon: "trash", label: "刪除帳號", isDestructive: true)
            }
        }
        .padding(AppSpacing.screenPad)
    }
}
#endif
