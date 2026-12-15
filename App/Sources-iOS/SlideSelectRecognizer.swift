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

/// A one-finger pan that reports window positions to a `SelectionSession`.
/// Only on while the page is selecting.
struct SlideSelectRecognizer: UIGestureRecognizerRepresentable {
    var isEnabled: Bool
    /// Whether a slide from this window point, going sideways or not, may
    /// pick.
    var canBegin: (_ start: CGPoint, _ sideways: Bool) -> Bool
    var began: (_ start: CGPoint) -> Void
    var moved: (_ point: CGPoint) -> Void
    var ended: () -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let recognizer = UIPanGestureRecognizer()
        recognizer.maximumNumberOfTouches = 1
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPanGestureRecognizer, context: Context) {
        context.coordinator.parent = self
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPanGestureRecognizer, context: Context) {
        let point = recognizer.location(in: nil)
        switch recognizer.state {
        case .began:
            began(Self.start(of: recognizer))
            moved(point)
        case .changed:
            moved(point)
        case .ended, .cancelled, .failed:
            ended()
        default:
            break
        }
    }

    /// Where the finger touched down: the pan reports only once it has
    /// moved a little.
    static func start(of recognizer: UIPanGestureRecognizer) -> CGPoint {
        let point = recognizer.location(in: nil)
        let moved = recognizer.translation(in: nil)
        return CGPoint(x: point.x - moved.x, y: point.y - moved.y)
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: SlideSelectRecognizer?

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let parent, let pan = gestureRecognizer as? UIPanGestureRecognizer else { return false }
            let moved = pan.translation(in: nil)
            return parent.canBegin(SlideSelectRecognizer.start(of: pan), abs(moved.x) > abs(moved.y))
        }

        /// Alongside the items' own taps (the pick layer, `selectable`),
        /// so a slide never waits for them; `SelectionSession.tap` ignores
        /// the lift that ends a slide. Never alongside a scroll view's
        /// pans, which wait for this one (below), or anything outside the
        /// page (the back swipe).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            guard let view = gestureRecognizer.view, let otherView = other.view else { return false }
            if other is UIPanGestureRecognizer && otherView is UIScrollView { return false }
            return otherView.isDescendant(of: view)
        }

        /// The page's scroll view waits for this pan to give up before it
        /// scrolls, so a sideways slide picks instead of scrolling a bit.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // Only while selecting: otherwise the page scrolls as always.
            gestureRecognizer.isEnabled && (parent?.isEnabled ?? false)
                && otherGestureRecognizer is UIPanGestureRecognizer && otherGestureRecognizer.view is UIScrollView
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
