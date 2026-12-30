import Foundation

/// LS-712：動態卡片與回憶詳情作者列的第二行——「今天・小禾・2 歲 3 個月」。
/// 每一段（日期、名字、年齡）內部不斷行，只在「・」「、」之後換行，大字級才不會拆成「2 歲 3 個／月」。
enum FeedCardMeta {
    private static let nbsp = "\u{00A0}"
    private static let joiner = "\u{2060}"

    /// `children` 空陣列時只有日期（加上 `note`，例如相簿卡的「新增相簿」）。
    static func text(
        date: Date, children: [Child], ageAsOf: Date, ageTimeZone: TimeZone = .current, note: String? = nil,
        now: Date = Date(), calendar: Calendar = .current
    ) -> String {
        var parts = [dayText(date, now: now, calendar: calendar)]
        if let note { parts.append(note) }
        if !children.isEmpty {
            parts.append(children.map { childText($0, asOf: ageAsOf, timeZone: ageTimeZone) }.joined(separator: "、"))
        }
        return parts.joined(separator: "・")
    }

    /// 「今天」「昨天」「10 月 6 日」；不是今年的才帶年份。
    static func dayText(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> String {
        if calendar.isDate(date, inSameDayAs: now) { return "今\(joiner)天" }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "昨\(joiner)天"
        }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = gregorian.dateComponents([.year, .month, .day], from: date)
        let currentYear = gregorian.component(.year, from: now)
        let monthAndDay = "\(day.month ?? 0)\(nbsp)月\(nbsp)\(day.day ?? 0)\(nbsp)日"
        guard let year = day.year, year != currentYear else { return monthAndDay }
        return "\(year)\(nbsp)年 \(monthAndDay)"
    }

    private static func childText(_ child: Child, asOf date: Date, timeZone: TimeZone) -> String {
        let age = BirthdayFormat.ageDescription(birthday: child.birthday, now: date, timeZone: timeZone)
        // 中文名字逐字都能斷行，大字級會拆成「小／安」；太長的名字照常折行，不然會溢出。
        let name = child.name.count <= 6 ? child.name.map(String.init).joined(separator: joiner) : child.name
        return "\(name)・\(AlbumSignatureFormatter.hardenedAge(age))"
    }
}
