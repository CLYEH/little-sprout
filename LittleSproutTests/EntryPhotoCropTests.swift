@testable import LittleSprout
import XCTest

/// LS-694：歡迎頁照片的取景——任何常見寬度下，嬰兒下巴那一端不能被框底切掉；iPad 的框要裝得下整段臉。
@MainActor
final class EntryPhotoCropTests: XCTestCase {
    private let faces = WelcomeView.heroFaces
    /// 原圖 682×1024；臉的上下緣（眉毛到嬰兒下巴）像素。
    private let browY: CGFloat = 190
    private let chinY: CGFloat = 465

    func test_fixedHeight_keepsBothFacesAtIPhoneWidths() {
        for width in [343.0, 361.0, 370.0, 398.0, 408.0] as [CGFloat] {
            let scale = width / 682
            let top = EntryPhoto.topCrop(imageHeight: 1024 * scale, height: 200, focusY: 0, faces: faces)
            XCTAssertLessThanOrEqual(top, browY * scale, "寬 \(width)：阿嬤眉毛被框頂切掉")
            XCTAssertGreaterThanOrEqual(top + 200, chinY * scale, "寬 \(width)：嬰兒下巴被框底切掉")
        }
    }

    func test_flexibleHeight_boxHoldsWholeFaceBand() {
        let width: CGFloat = 900
        let height = width / EntryPhoto.aspectRatio(imageSize: CGSize(width: 682, height: 1024), faces: faces)
        let scale = width / 682
        let top = EntryPhoto.topCrop(imageHeight: 1024 * scale, height: nil, focusY: 0, faces: faces)
        XCTAssertLessThanOrEqual(top, 70 * scale, "阿嬤頭頂要在框內")
        XCTAssertGreaterThanOrEqual(top + height, chinY * scale, "嬰兒下巴要在框內")
    }

    func test_heroPhotoAssetMatchesAssumedSize() throws {
        let size = try XCTUnwrap(UIImage(named: "HeroGrandma")).size
        XCTAssertEqual(size.width / size.height, 682.0 / 1024, accuracy: 0.001, "換了素材要重量 `heroFaces`")
    }
}
