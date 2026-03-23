import SwiftUI
import UIKit

// MARK: - Edge swipe gesture overlay (UIKit-based for clean MapKit coexistence)

/// Transparent overlay that detects screen-edge swipes without conflicting
/// with MapKit pan, ScrollView scroll, or NavigationStack back gestures.
/// Only intercepts touches within 30pt of active screen edges.
struct EdgeSwipeView: UIViewRepresentable {
    let leftEdgeEnabled: Bool
    let rightEdgeEnabled: Bool
    let onDragChanged: (CGFloat) -> Void
    let onSwipeCompleted: (Edge, CGFloat) -> Void   // (edge, velocity)
    let onDragCancelled: () -> Void

    enum Edge { case left, right }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            onDragChanged: onDragChanged,
            onSwipeCompleted: onSwipeCompleted,
            onDragCancelled: onDragCancelled
        )
    }

    func makeUIView(context: Context) -> EdgePassthroughView {
        let view = EdgePassthroughView()
        view.backgroundColor = .clear
        view.isUserInteractionEnabled = true

        let left = UIScreenEdgePanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleLeftEdge(_:)))
        left.edges = .left
        left.delegate = context.coordinator
        view.addGestureRecognizer(left)
        context.coordinator.leftRecognizer = left

        let right = UIScreenEdgePanGestureRecognizer(
            target: context.coordinator,
            action: #selector(Coordinator.handleRightEdge(_:)))
        right.edges = .right
        right.delegate = context.coordinator
        view.addGestureRecognizer(right)
        context.coordinator.rightRecognizer = right

        return view
    }

    func updateUIView(_ uiView: EdgePassthroughView, context: Context) {
        uiView.leftEdgeEnabled = leftEdgeEnabled
        uiView.rightEdgeEnabled = rightEdgeEnabled
        context.coordinator.leftRecognizer?.isEnabled = leftEdgeEnabled
        context.coordinator.rightRecognizer?.isEnabled = rightEdgeEnabled
        context.coordinator.onDragChanged = onDragChanged
        context.coordinator.onSwipeCompleted = onSwipeCompleted
        context.coordinator.onDragCancelled = onDragCancelled
    }

    // MARK: - Coordinator

    class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onDragChanged: (CGFloat) -> Void
        var onSwipeCompleted: (Edge, CGFloat) -> Void
        var onDragCancelled: () -> Void
        var leftRecognizer: UIScreenEdgePanGestureRecognizer?
        var rightRecognizer: UIScreenEdgePanGestureRecognizer?

        init(
            onDragChanged: @escaping (CGFloat) -> Void,
            onSwipeCompleted: @escaping (Edge, CGFloat) -> Void,
            onDragCancelled: @escaping () -> Void
        ) {
            self.onDragChanged = onDragChanged
            self.onSwipeCompleted = onSwipeCompleted
            self.onDragCancelled = onDragCancelled
        }

        @objc func handleLeftEdge(_ gesture: UIScreenEdgePanGestureRecognizer) {
            handlePan(gesture, edge: .left)
        }

        @objc func handleRightEdge(_ gesture: UIScreenEdgePanGestureRecognizer) {
            handlePan(gesture, edge: .right)
        }

        private func handlePan(_ gesture: UIScreenEdgePanGestureRecognizer, edge: Edge) {
            guard let view = gesture.view else { return }
            let tx = gesture.translation(in: view).x
            let vx = gesture.velocity(in: view).x
            let width = view.bounds.width

            switch gesture.state {
            case .changed:
                // Clamp to one screen width
                let clamped = max(-width, min(width, tx))
                onDragChanged(clamped)

            case .ended:
                let threshold = width * 0.25
                let fastSwipe = abs(vx) > 600

                if edge == .left && (tx > threshold || (fastSwipe && vx > 0)) {
                    nommHaptic(.light)
                    onSwipeCompleted(.left, vx)
                } else if edge == .right && (tx < -threshold || (fastSwipe && vx < 0)) {
                    nommHaptic(.light)
                    onSwipeCompleted(.right, vx)
                } else {
                    nommHaptic(.soft)
                    onDragCancelled()
                }

            case .cancelled, .failed:
                onDragCancelled()

            default:
                break
            }
        }

        // MARK: - Gesture delegate

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
        ) -> Bool {
            false
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy other: UIGestureRecognizer
        ) -> Bool {
            // Make other pan gestures (map pan, scroll) wait for edge swipe to resolve.
            // UIScreenEdgePanGestureRecognizer resolves very quickly (~50ms).
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }
    }
}

// MARK: - Passthrough UIView (only intercepts edge touches)

class EdgePassthroughView: UIView {
    var leftEdgeEnabled = true
    var rightEdgeEnabled = true
    private let edgeWidth: CGFloat = 30

    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if leftEdgeEnabled && point.x < edgeWidth { return true }
        if rightEdgeEnabled && point.x > bounds.width - edgeWidth { return true }
        return false
    }
}
