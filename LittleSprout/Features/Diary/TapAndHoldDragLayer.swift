import SwiftUI
import UIKit

/// 點一下選取、按住再拖動排序。用 UIKit 手勢：SwiftUI 的「長按接拖曳」會吃掉從照片開始的滑動，
/// 大字級時照片佔住畫面中間，整頁就捲不動。這裡手指一滑，長按就失敗，捲動照常交給捲動容器。
struct TapAndHoldDragLayer: UIViewRepresentable {
    let onTap: () -> Void
    let onDrag: (CGFloat) -> Void
    /// 被系統中斷（來電等）時傳 nil，不重排。
    let onDragEnd: (CGFloat?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(layer: self) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.addGestureRecognizer(
            UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        )
        let hold = UILongPressGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.held(_:)))
        hold.minimumPressDuration = 0.35
        view.addGestureRecognizer(hold)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) { context.coordinator.layer = self }

    @MainActor
    final class Coordinator: NSObject {
        var layer: TapAndHoldDragLayer
        private var startX: CGFloat = 0

        init(layer: TapAndHoldDragLayer) { self.layer = layer }

        @objc func tapped() { layer.onTap() }

        @objc func held(_ gesture: UILongPressGestureRecognizer) {
            // 量視窗座標：縮圖自己會跟著手指移動。
            let currentX = gesture.location(in: nil).x
            switch gesture.state {
            case .began:
                startX = currentX
                layer.onDrag(0)
            case .changed: layer.onDrag(currentX - startX)
            case .ended: layer.onDragEnd(currentX - startX)
            case .cancelled, .failed: layer.onDragEnd(nil)
            default: break
            }
        }
    }
}
