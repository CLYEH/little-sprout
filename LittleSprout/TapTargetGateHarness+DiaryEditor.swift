#if DEBUG
import SwiftUI
import UIKit

/// 「加入照片／寫日記」編輯頁的 harness（LS-125；LS-712 起多了有照片的狀態）。
///
/// `LS_DIARY_EDITOR_FIXTURE`：`write`（預設，寫日記、沒照片）／`photos`（加入照片、還沒選）／`one`（一張）／
/// `many`（六張、選了一張、有字）。`LS_DIARY_EDITOR_SCHEME=dark` 釘深色。照片是程式畫的漸層，不含真實照片。
extension TapTargetGateHarness {
    @MainActor
    static var diaryEditorHost: some View {
        let environment = ProcessInfo.processInfo.environment
        return DiaryEditorHost(fixture: environment["LS_DIARY_EDITOR_FIXTURE"] ?? "write")
            .preferredColorScheme(environment["LS_DIARY_EDITOR_SCHEME"] == "dark" ? .dark : nil)
    }
}

/// store 放 `@State`，重繪不重新種子化（同 `PhotoCardBabyCaptionHost`）。
private struct DiaryEditorHost: View {
    let fixture: String

    @State private var store: DiaryComposerStore
    @State private var childrenStore = ChildrenStore.preview()
    @State private var familyStore = DiaryEditorHost.seededFamilyStore()

    init(fixture: String) {
        self.fixture = fixture
        _store = State(initialValue: Self.seededStore(fixture))
    }

    var body: some View {
        NavigationStack {
            DiaryEditorView(
                store: store, childrenStore: childrenStore, familyStore: familyStore,
                entry: fixture == "write" ? .write : .photos
            )
        }
    }

    @MainActor
    private static func seededStore(_ fixture: String) -> DiaryComposerStore {
        let store = DiaryComposerStore(
            familyID: UUID(), diaryAPIClient: PreviewDiaryAPIClient(), mediaUploadService: PreviewMediaUploadService()
        )
        let count = switch fixture {
        case "one": 1
        case "many": 6
        default: 0
        }
        for index in 0..<count {
            let image = sampleImage(index)
            store.addPhoto(
                data: image.jpegData(compressionQuality: 0.8) ?? Data(), fileExtension: "jpg",
                pixelSize: PixelSize(width: 1200, height: 900), previewImage: image
            )
        }
        if count > 0 { store.body = "公園的一片葉子，也能開心好久。" }
        if count > 1 { store.selectedPhotoIDs = [store.photos[1].id] }
        return store
    }

    @MainActor
    private static func seededFamilyStore() -> FamilyStore {
        .preview(withFamily: Family(
            id: UUID(), name: "林家的小日子", createdBy: UUID(), createdAt: Date(), requireApproval: true
        ))
    }

    private static func sampleImage(_ index: Int) -> UIImage {
        let size = CGSize(width: 1200, height: 900)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(hue: 0.08 + 0.13 * CGFloat(index), saturation: 0.35, brightness: 0.85, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            UIColor(white: 1, alpha: 0.6).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 420, y: 270, width: 360, height: 360))
        }
    }
}
#endif
