import SwiftUI
import UIKit
import MangaCore

// Siri Remote input; tvOS only (docs/IOS.md §1).
#if os(tvOS)
/// Holding left or right (a click held on the edge of the touch surface,
/// the click pad's ring, a game controller's d-pad) flips through pages
/// (rules and speeds: MangaCore `HoldFlip`).
///
/// SwiftUI's move command only says an arrow was pressed, not that it is
/// still down. Two UIKit long-press recognizers on the window, one per
/// arrow, report the hold whichever view has focus. They only watch: the
/// press still reaches SwiftUI, so the first page turns as it always did.
/// `isEnabled` is checked when the press starts.
///
/// From the hold time until the arrow comes up, `onFlip` runs on a timer
/// that speeds up. Returning false from it stops the flipping (the end of
/// the chapter, the options opening); move commands for the arrow stay
/// ignored until it comes up.
struct ArrowHoldCatcher: UIViewRepresentable {
    /// Checked when an arrow goes down.
    var isEnabled: () -> Bool
    /// The hold time passed with the arrow still down.
    var onBegin: () -> Void = {}
    /// Flip one page that way. False stops the flipping; the hold itself
    /// lasts until the arrow comes up.
    var onFlip: (ScreenDirection) -> Bool
    /// The arrow came up.
    var onEnd: () -> Void = {}

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        context.coordinator.handlers = self
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(handlers: self) }

    final class CatcherView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { coordinator?.attach(to: window) } else { coordinator?.detach() }
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var handlers: ArrowHoldCatcher
        private weak var leftRecognizer: UILongPressGestureRecognizer?
        private weak var rightRecognizer: UILongPressGestureRecognizer?
        private var isFlipping = false
        private var flips = 0
        private var pending: DispatchWorkItem?

        init(handlers: ArrowHoldCatcher) {
            self.handlers = handlers
        }

        func attach(to window: UIWindow) {
            guard leftRecognizer?.view !== window else { return }
            detach()
            leftRecognizer = add(.leftArrow, to: window)
            rightRecognizer = add(.rightArrow, to: window)
        }

        private func add(_ type: UIPress.PressType, to window: UIWindow) -> UILongPressGestureRecognizer {
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.allowedPressTypes = [NSNumber(value: type.rawValue)]
            hold.allowedTouchTypes = []
            hold.minimumPressDuration = HoldFlip.holdDelay
            // Watch only: the press still turns the first page through
            // SwiftUI, and focus elsewhere keeps working.
            hold.cancelsTouchesInView = false
            hold.delaysTouchesBegan = false
            hold.delaysTouchesEnded = false
            hold.delegate = self
            window.addGestureRecognizer(hold)
            return hold
        }

        func detach() {
            stop()
            for r in [leftRecognizer, rightRecognizer] as [UIGestureRecognizer?] {
                if let r { r.view?.removeGestureRecognizer(r) }
            }
            leftRecognizer = nil
            rightRecognizer = nil
        }

        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            switch recognizer.state {
            case .began:
                start(recognizer === leftRecognizer ? .left : .right)
            case .ended, .cancelled, .failed:
                stop()
            default:
                break
            }
        }

        private func start(_ direction: ScreenDirection) {
            stop()
            isFlipping = true
            flips = 0
            handlers.onBegin()
            flip(direction)
        }

        private func flip(_ direction: ScreenDirection) {
            guard isFlipping else { return }
            guard handlers.onFlip(direction) else {
                // Nothing more to flip (the end of the chapter). The arrow
                // is still down, so the hold is not over: `onEnd` waits for
                // it to come up. Ending here would let the system's repeats
                // of the arrow turn one page more, onto the chapter card.
                pending?.cancel()
                pending = nil
                return
            }
            flips += 1
            let next = DispatchWorkItem { [weak self] in self?.flip(direction) }
            pending = next
            DispatchQueue.main.asyncAfter(deadline: .now() + HoldFlip.interval(afterFlips: flips), execute: next)
        }

        private func stop() {
            pending?.cancel()
            pending = nil
            guard isFlipping else { return }
            isFlipping = false
            handlers.onEnd()
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            (press.type == .leftArrow || press.type == .rightArrow) && handlers.isEnabled()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Never block the reader's other recognizers or the focus engine.
            true
        }
    }
}
#endif
