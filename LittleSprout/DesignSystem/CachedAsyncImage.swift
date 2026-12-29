import SwiftUI

/// 用法同 `AsyncImage(url:content:)`，差別在圖片來自 `MediaImageLoader`（LS-725）：看過的照片第一幀就有，
/// 簽名網址換了（同一張照片重簽）不會退回占位圖。App 內顯示遠端圖片一律用這支，不直接用 `AsyncImage`。
struct CachedAsyncImage<Content: View>: View {
    let url: URL?
    @ViewBuilder let content: (AsyncImagePhase) -> Content

    @Environment(\.mediaImageLoader) private var loader
    @State private var loaded: Loaded?
    @State private var failure: Failure?

    private struct Loaded {
        let identity: String
        let image: UIImage
    }

    private struct Failure {
        let url: URL
        let error: any Error
    }

    var body: some View {
        // `ZStack` 是必要的：呼叫端在載入中可能什麼都不畫，掛在空內容上的 `.task` 不會跑。
        ZStack { content(phase) }
            .task(id: url) { await load() }
    }

    private var phase: AsyncImagePhase {
        guard let url else { return .empty }
        if let image = currentImage(for: url) { return .success(Image(uiImage: image)) }
        if let failure, failure.url == url { return .failure(failure.error) }
        return .empty
    }

    private func currentImage(for url: URL) -> UIImage? {
        if let loaded, loaded.identity == MediaImageKey(url).identity { return loaded.image }
        return loader.cachedImage(for: url)
    }

    private func load() async {
        guard let url else { return }
        let identity = MediaImageKey(url).identity
        if currentImage(for: url) == nil, let stored = await loader.storedAvatar(for: url), !Task.isCancelled {
            loaded = Loaded(identity: identity, image: stored)
        }
        do {
            let image = try await loader.image(for: url)
            guard !Task.isCancelled else { return }
            loaded = Loaded(identity: identity, image: image)
            failure = nil
        } catch {
            guard !Task.isCancelled else { return }
            failure = Failure(url: url, error: error)
        }
    }
}
