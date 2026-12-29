import Foundation

/// 動態「第一次吃到〇〇」卡片上的文字，抽成純函式方便單元測試。
enum FoodFirstCardCopy {
    /// 「第一次吃到〇〇」（稿 `FGNkY`）。
    static func headline(foodName: String) -> String { "第一次吃到\(foodName)" }

    /// Book Row「收進〇〇的飲食圖鑑・〈類別〉」（稿 `KkzBk`；〇〇＝`children.name`、類別＝
    /// `food_catalog.category` 中文，Notes `jQp2m`）。
    static func bookRowLabel(childName: String, category: FoodCategory) -> String {
        "收進\(childName)的飲食圖鑑・\(category.displayName)"
    }

    /// 一句話：`nil`／純空白＝沒寫（Note 整段隱藏）。
    static func note(_ record: ChildFoodRecord) -> String? {
        guard let note = record.note?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty else {
            return nil
        }
        return note
    }

    /// 反應列（稿 `OZHA9`，沒選整列隱藏）：沿用 LS-380 的 `FoodReaction`（臉＋文字的單一來源）；CHECK 之外的值
    /// 同樣隱藏，不讓英文代碼露出。
    static func reaction(_ record: ChildFoodRecord) -> FoodReaction? {
        record.reaction.flatMap(FoodReaction.init(rawValue:))
    }
}
