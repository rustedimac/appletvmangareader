import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

#if os(tvOS)
/// Holding an arrow on the Siri Remote (or a controller's d-pad) for a
/// list's fast navigation: the page picker's skips, the chapter list's
/// 10-chapter jumps (MangaCore `ScrubberHold`, `ChapterHold`).
///
/// SwiftUI's move command only says an arrow was pressed. Recognizers on
/// the window, one per arrow in `arrows`, follow each press whichever view
/// has focus. A press belongs to the focus engine (its move, its repeat and
/// its click, which tvOS plays only for its own moves) until `takesOver`
/// says otherwise; then it is cancelled for everyone else, so the engine's
/// repeat stops and only `onStep` moves focus from then on.
///
/// From there until the arrow comes up, `onStep` runs on a timer: it gets
/// the arrow and the seconds since it went down, moves, and returns the
/// seconds to its next call, or nil to stop stepping. `onEnd` comes with
/// the release of every press. `isEnabled` is checked when a press starts.
struct RemoteHoldCatcher: UIViewRepresentable {
    var arrows: Set<MoveCommandDirection>
    var isEnabled: () -> Bool = { true }
    /// An arrow went down.
    var onPress: (MoveCommandDirection) -> Void = { _ in }
    /// Asked every few hundredths of a second while an arrow is down, with
    /// the seconds since.
    var takesOver: (MoveCommandDirection, _ held: Double) -> Bool
    var onStep: (MoveCommandDirection, _ held: Double) -> Double?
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
        var handlers: RemoteHoldCatcher
        private var recognizers: [(ArrowPressRecognizer, MoveCommandDirection)] = []
        private weak var window: UIWindow?
        private var pending: DispatchWorkItem?
        /// Everyone else following the presses: the focus engine's own.
        private let others = NSHashTable<UIGestureRecognizer>.weakObjects()

        init(handlers: RemoteHoldCatcher) {
            self.handlers = handlers
        }

        func attach(to window: UIWindow) {
            guard self.window !== window else { return }
            detach()
            self.window = window
            for arrow in [MoveCommandDirection.up, .down, .left, .right] where handlers.arrows.contains(arrow) {
                let hold = ArrowPressRecognizer(target: self, action: #selector(held(_:)))
                hold.onPress = { [weak self] in self?.handlers.onPress(arrow) }
                hold.takesOver = { [weak self] in self?.handlers.takesOver(arrow, $0) ?? false }
                hold.onRelease = { [weak self] in
                    self?.stop()
                    self?.handlers.onEnd()
                }
                hold.allowedPressTypes = [NSNumber(value: Self.pressType(arrow).rawValue)]
                hold.allowedTouchTypes = []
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

        @objc private func held(_ recognizer: ArrowPressRecognizer) {
            guard recognizer.state == .began,
                  let arrow = recognizers.first(where: { $0.0 === recognizer })?.1 else { return }
            stop()
            // The engine's recognizers keep repeating a press cancelled for
            // the views; switched off and on, they drop it.
            for other in others.allObjects where other.isEnabled && !(other.delegate is Coordinator) {
                NSLog("HOLDSTOP %@ state %d", String(describing: type(of: other)), other.state.rawValue)
                other.isEnabled = false
                other.isEnabled = true
            }
            step(arrow, pressedAt: recognizer.pressedAt)
        }

        private func step(_ arrow: MoveCommandDirection, pressedAt: CFTimeInterval) {
            guard let wait = handlers.onStep(arrow, CACurrentMediaTime() - pressedAt) else {
                pending = nil
                return
            }
            let next = DispatchWorkItem { [weak self] in self?.step(arrow, pressedAt: pressedAt) }
            pending = next
            DispatchQueue.main.asyncAfter(deadline: .now() + max(0.03, wait), execute: next)
        }

        private func stop() {
            pending?.cancel()
            pending = nil
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            handlers.isEnabled()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            others.add(other)
            return true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            others.add(other)
            return false
        }
    }
}

/// One arrow of the remote from press to release. It leaves the press to
/// the focus engine until `takesOver` says so; then it begins, which
/// cancels the press for everyone else.
private final class ArrowPressRecognizer: UIGestureRecognizer {
    var onPress: () -> Void = {}
    var takesOver: (Double) -> Bool = { _ in false }
    var onRelease: () -> Void = {}
    private(set) var pressedAt: CFTimeInterval = 0
    private var timer: Timer?

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        guard timer == nil else { return }
        pressedAt = CACurrentMediaTime()
        onPress()
        let timer = Timer(timeInterval: 0.03, repeats: true) { [weak self] timer in
            guard let self else { return timer.invalidate() }
            MainActor.assumeIsolated {
                guard self.state == .possible, self.takesOver(CACurrentMediaTime() - self.pressedAt) else { return }
                self.state = .began
            }
        }
        // Also while the list scrolls (the default mode stops then).
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(.ended) }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { finish(.cancelled) }

    private func finish(_ end: UIGestureRecognizer.State) {
        guard timer != nil else { return }
        timer?.invalidate()
        timer = nil
        state = state == .possible ? .failed : end
        onRelease()
    }
}
#endif
