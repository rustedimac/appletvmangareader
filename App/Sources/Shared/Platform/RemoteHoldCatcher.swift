import SwiftUI
import UIKit

#if os(tvOS)
/// Holding an arrow on the Siri Remote (or a controller's d-pad) for a
/// list's fast navigation: the page picker's skips, the chapter list's
/// accelerating rows and jumps (MangaCore `ScrubberHold`, `ChapterHold`).
///
/// SwiftUI's move command only says an arrow was pressed. Long-press
/// recognizers on the window, one per arrow in `arrows`, report the hold
/// whichever view has focus. Once a hold is recognized the press is
/// cancelled for the views, so the focus engine's own repeat stops and
/// only `onStep` moves focus from then on. A press shorter than
/// `holdDelay(arrow)` is untouched.
///
/// From the hold until the arrow comes up, `onStep` runs on a timer: it
/// gets the arrow and the seconds since it went down, moves, and returns
/// the seconds to its next call, or nil to stop stepping (the arrow is
/// still down; `onEnd` waits for it to come up). `isEnabled` is checked
/// when a press starts.
struct RemoteHoldCatcher: UIViewRepresentable {
    var arrows: Set<MoveCommandDirection>
    var holdDelay: (MoveCommandDirection) -> Double
    var isEnabled: () -> Bool = { true }
    var onStep: (MoveCommandDirection, _ held: Double) -> Double?
    var onEnd: () -> Void = {}
    /// The focus engine gets no part of a press this catcher may take: it
    /// sees a press only once the catcher has failed (the arrow came up
    /// before `holdDelay`), and never one the catcher took. A list whose
    /// steps move focus themselves (the chapter list) needs it, or the
    /// engine's own accelerating repeat runs alongside them. A short
    /// press then moves on release rather than on press.
    var blocksFocusEngine = false
    /// Whether a press of this arrow is the catcher's at all (checked when
    /// it starts). One it turns down goes on to the focus engine as usual.
    var accepts: (MoveCommandDirection) -> Bool = { _ in true }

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
        var handlers: RemoteHoldCatcher
        private var recognizers: [(UILongPressGestureRecognizer, MoveCommandDirection)] = []
        private weak var window: UIWindow?
        private var pending: DispatchWorkItem?
        private var holding: MoveCommandDirection?
        private var pressedAt: CFTimeInterval = 0

        init(handlers: RemoteHoldCatcher) {
            self.handlers = handlers
        }

        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            detach()
            self.window = window
            for arrow in [MoveCommandDirection.up, .down, .left, .right] where handlers.arrows.contains(arrow) {
                let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
                hold.allowedPressTypes = [NSNumber(value: Self.pressType(arrow).rawValue)]
                hold.allowedTouchTypes = []
                hold.minimumPressDuration = handlers.holdDelay(arrow)
                // Recognized, the press is cancelled for the views: the
                // focus engine stops repeating it.
                hold.cancelsTouchesInView = true
                hold.delaysTouchesBegan = handlers.blocksFocusEngine
                hold.delegate = self
                window.addGestureRecognizer(hold)
                recognizers.append((hold, arrow))
            }
        }

        func detach() {
            stop()
            for (r, _) in recognizers { r.view?.removeGestureRecognizer(r) }
            recognizers = []
            window = nil
        }

        private static func pressType(_ arrow: MoveCommandDirection) -> UIPress.PressType {
            switch arrow {
            case .up: return .upArrow
            case .down: return .downArrow
            case .left: return .leftArrow
            case .right: return .rightArrow
            @unknown default: return .downArrow
            }
        }

        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            guard let arrow = recognizers.first(where: { $0.0 === recognizer })?.1 else { return }
            switch recognizer.state {
            case .began:
                stop()
                holding = arrow
                pressedAt = CACurrentMediaTime() - recognizer.minimumPressDuration
                step()
            case .ended, .cancelled, .failed:
                stop()
            default:
                break
            }
        }

        private func step() {
            guard let arrow = holding else { return }
            guard let wait = handlers.onStep(arrow, CACurrentMediaTime() - pressedAt) else {
                pending?.cancel()
                pending = nil
                return
            }
            let next = DispatchWorkItem { [weak self] in self?.step() }
            pending = next
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.03, wait), execute: next)
        }

        private func stop() {
            pending?.cancel()
            pending = nil
            guard holding != nil else { return }
            holding = nil
            handlers.onEnd()
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            guard handlers.isEnabled() else { return false }
            guard let arrow = recognizers.first(where: { $0.0 === gestureRecognizer })?.1 else { return true }
            return handlers.accepts(arrow)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            !handlers.blocksFocusEngine
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            // The engine's and the views' press recognizers wait for this
            // one; other catchers don't.
            handlers.blocksFocusEngine && !(other.delegate is Coordinator)
        }
    }
}
#endif
