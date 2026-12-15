import SwiftUI
import UIKit

// Slide to select (John, 2026-12-14: "be able to slide to select multiple
// would also be nice"). While a page is selecting, a finger that starts on
// an item and moves sideways picks every item from there to the one under
// it, in the page's order, like Photos; on a row's checkbox it may move up
// or down from the start. A slide that starts by going up or down
// anywhere else scrolls, as always: the page's scroll view waits for this
// recognizer to give up, which it does at once for such a slide.
// `SelectionSession` keeps the run and what it picks.
//
// The pan sits on the window, outside SwiftUI's gestures (as the Apple TV
// touch-surface pan does, `TouchSurfacePan`). Given to SwiftUI with
// `.gesture`, it waited for the items' own gestures under the finger and
// never started on iPhone (2026-12-15).

/// A one-finger pan on the window that reports window positions to a
/// `SelectionSession`. On the window only while the page is selecting.
/// Place it anywhere on the page (`.background`).
struct SlideSelectRecognizer: UIViewRepresentable {
    var isEnabled: Bool
    /// Whether a slide from this window point, going sideways or not, may
    /// pick.
    var canBegin: (_ start: CGPoint, _ sideways: Bool) -> Bool
    var began: (_ start: CGPoint) -> Void
    var moved: (_ point: CGPoint) -> Void
    var ended: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: HostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.attach(to: isEnabled ? view.window : nil)
    }

    static func dismantleUIView(_ view: HostView, coordinator: Coordinator) {
        coordinator.attach(to: nil)
    }

    final class HostView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let coordinator else { return }
            coordinator.attach(to: coordinator.parent.isEnabled ? window : nil)
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: SlideSelectRecognizer
        let recognizer = UIPanGestureRecognizer()
        private weak var host: UIView?

        init(_ parent: SlideSelectRecognizer) {
            self.parent = parent
            super.init()
            recognizer.maximumNumberOfTouches = 1
            recognizer.addTarget(self, action: #selector(handle(_:)))
            recognizer.delegate = self
        }

        /// On `window` while selecting; off any window otherwise.
        func attach(to window: UIWindow?) {
            guard host !== window else { return }
            host?.removeGestureRecognizer(recognizer)
            window?.addGestureRecognizer(recognizer)
            host = window
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            let point = pan.location(in: nil)
            switch pan.state {
            case .began:
                parent.began(Self.start(of: pan))
                parent.moved(point)
            case .changed:
                parent.moved(point)
            case .ended, .cancelled, .failed:
                parent.ended()
            default:
                break
            }
        }

        /// Where the finger touched down: the pan reports only once it has
        /// moved a little.
        static func start(of pan: UIPanGestureRecognizer) -> CGPoint {
            let point = pan.location(in: nil)
            let moved = pan.translation(in: nil)
            return CGPoint(x: point.x - moved.x, y: point.y - moved.y)
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard parent.isEnabled, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let moved = pan.translation(in: nil)
            return parent.canBegin(Self.start(of: pan), abs(moved.x) > abs(moved.y))
        }

        /// The page's scroll views wait for this pan to give up before they
        /// scroll, so a sideways slide picks instead of scrolling a bit.
        /// Once it starts, the items' taps under the finger give way
        /// (`SelectionSession.tap` also ignores the lift that ends a slide).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            otherGestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer.view is UIScrollView
        }
    }
}

extension SelectionSession {
    /// Slide to select for this session's items. `checkboxColumn`: rows
    /// may also start a slide up or down this far from a row's leading
    /// edge, on its checkbox.
    func slideRecognizer(checkboxColumn: CGFloat = 0) -> SlideSelectRecognizer {
        SlideSelectRecognizer(
            isEnabled: isActive,
            canBegin: { [weak self] start, sideways in
                self?.slideCanBegin(at: start, sideways: sideways, column: checkboxColumn) ?? false
            },
            began: { [weak self] in self?.slideBegan(at: $0) },
            moved: { [weak self] in self?.slideMoved(to: $0) },
            ended: { [weak self] in self?.slideEnded() })
    }
}
