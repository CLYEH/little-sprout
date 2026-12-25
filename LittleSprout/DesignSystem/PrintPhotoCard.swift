import SwiftUI

/// 照片卡（`cmp/Card Post` `dSNcO` 的卡殼，LS-507）：照片貼齊白卡邊緣，下方可接壓印行或呼叫端給的
/// 說明列。全 app 的照片卡共用這一個殼（`lsCardShell`）。
///
/// 封面照片用 `HeroGrandma` 資產（深色模式沿用同一張、靠 `lsPhotoDim` 疊層變暗，不是換圖）。
/// `imageName` 給 nil 時退回 SF Symbol 縮圖占位，讓既有 Preview／未來未帶真實照片的呼叫端
/// 不必跟著改。
struct PrintPhotoCard: View {
    var photoHeight: CGFloat = 190
    var showsImprint = true
    var imageName: String?
    /// 已解碼影像，優先於 `imageName`／`remoteURL`；給單元測試注入「載入完成」的照片用（`AsyncImage` 在
    /// 單元測試宿主載不起來、`imageName` 只認 App bundle 資產），走與另兩條路徑同一個照片窗容器。
    var coverImage: Image?
    /// LS-126：時間軸／日記詳情第一次需要把**使用者上傳的真實照片**（Storage 簽名 URL）
    /// 套進沖印品母題，不是稿面內建的本地資產——`imageName` 優先；兩者都缺時退回 SF Symbol
    /// 占位圖（沿用既有行為，見下）。
    var remoteURL: URL?
    var accessibilityLabel: String = "家庭照片"
    /// LS-365：壓印行改放呼叫端給的內容（時間軸照片卡的寶貝署名，LS-367 Notes `L0xP2`），取代
    /// `showsImprint` 的「SPROUT DAY」廠牌字。給了這個就不看 `showsImprint`。無障礙結構隨之
    /// 改變：照片本身仍是一個 `.isImage` 元素，壓印內容留給呼叫端自己決定怎麼念（署名要念成
    /// 獨立一句、留白要隱藏）——原本整張卡 `.ignore` 會把壓印內容一起吞掉。
    /// `AnyView`：改成泛型型別會讓所有呼叫端要補型別參數，單一呼叫端不值得。
    var imprintCaption: AnyView?

    @ViewBuilder
    var body: some View {
        if imprintCaption != nil {
            printBody.accessibilityElement(children: .contain)
        } else {
            printBody
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(imprintAccessibilityLabel)
                .accessibilityAddTraits(.isImage)
        }
    }

    private var printBody: some View {
        VStack(spacing: 7) {
            if let imprintCaption {
                photo
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(accessibilityLabel)
                    .accessibilityAddTraits(.isImage)
                // 說明列字起點＝卡左緣 `cardPadding`（12），與日記卡同軸；照片不內縮。
                imprintCaption
                    .padding(.horizontal, AppSpacing.cardPadding)
            } else {
                photo
                if showsImprint {
                    imprintRow
                }
            }
        }
        .padding(.bottom, AppSpacing.printEdgeBottom)
        .lsCardShell()
    }

    /// LS-390 R2（QA R1 FAIL）：照片窗以**固定高度的底色為本體**、影像放 `overlay` 再裁切。
    /// 蓋滿（`scaledToFill`）的影像理想尺寸比提案框大——寬幅照片在 190pt 高蓋滿後寬度＝190×長寬比，
    /// 若把它直接放進 `ZStack` 當子視圖，`ZStack` 取最大子視圖尺寸，整張卡就被封面撐寬（QA 實測寬
    /// 7pt）；`VStack` 預設置中對齊，署名／Caption 列因此被帶偏 3.5pt，離日記卡軸 4pt。`clipped()`
    /// 只裁繪製結果、不改 layout 回報，所以裁切不能取代這層結構。底色 `Color` 無固有尺寸、寬度吃父層
    /// 提案；overlay 不參與 layout 尺寸——沿 `FoodRecordDetailParts` 照片窗既有寫法。
    private var photo: some View {
        Color.lsSurface2
            .frame(height: photoHeight)
            .overlay { photoContent }
            .overlay(Color.lsPhotoDim)
            .clipped()
    }

    @ViewBuilder
    private var photoContent: some View {
        if let coverImage {
            coverImage.resizable().scaledToFill()
        } else if let imageName {
            Image(imageName)
                .resizable()
                .scaledToFill()
        } else if let remoteURL {
            AsyncImage(url: remoteURL) { phase in
                if case .success(let image) = phase {
                    image.resizable().scaledToFill()
                }
            }
        } else {
            Image(systemName: "person.2.fill")
                .font(.system(size: photoHeight * 0.4))
                .foregroundStyle(Color.lsTextSecondary.opacity(0.5))
        }
    }

    private var imprintRow: some View {
        Text("SPROUT DAY")
            .font(.system(size: 12))
            .tracking(3.5)
            .foregroundStyle(Color.lsPrintInkSecondary)
            .frame(maxWidth: .infinity)
            .accessibilityHidden(true)
    }

    /// Lab Imprint 不吃 Dynamic Type、只印品牌名，併入相片 alt 尾段而不是留一個獨立、
    /// 系統字級縮不了的 VoiceOver 節點（Handoff Notes 通用節「字級」段的二選一規則）。
    private var imprintAccessibilityLabel: String {
        showsImprint ? "\(accessibilityLabel)（相紙邊緣印著 SPROUT DAY）" : accessibilityLabel
    }
}

#Preview {
    PrintPhotoCard()
        .padding()
}
