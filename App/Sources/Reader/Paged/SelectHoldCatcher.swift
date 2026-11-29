import SwiftUI
import UIKit

// Siri Remote input; tvOS only (docs/IOS.md §1).
#if os(tvOS)
/// Holding Select (a click held down, or A on a game controller) for
/// `holdDuration` runs `onHold` **while the button is still down**; a
/// shorter press is a click (`onClick`).
///
/// SwiftUI's `onLongPressGesture` on tvOS only runs its action when the
/// press ends, so holding Select did nothing until you let go. A UIKit
/// long-press recognizer on the window reports `.began` as soon as the hold
/// time passes, whichever view has focus.
///
/// When either recognizes, the press is cancelled for the views
/// (`cancelsTouchesInView`, on by default, covers presses), so a press is
/// never handled twice, and letting go of a hold is not also a click. `isEnabled` is checked when the
/// press starts: false lets Select through untouched (the reader options,
/// the chapter transition card).
///
/// `ReaderRemoteCatcher` only watches Select (it never takes it), so the
/// two never fight over a press.
struct SelectHoldCatcher: UIViewRepresentable {
    /// Checked when Select goes down.
    var isEnabled: () -> Bool
    /// Select held for `holdDuration`; runs while still held.
    var onHold: () -> Void
    /// A click: Select let go before the hold time. Runs as the button
    /// comes up (SwiftUI's tap waited on its long press first, so a click
    /// often felt like it did nothing).
    var onClick: () -> Void = {}

    static let holdDuration: TimeInterval = 0.5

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
        var handlers: SelectHoldCatcher
        private weak var recognizer: UILongPressGestureRecognizer?
        private weak var clickRecognizer: UITapGestureRecognizer?

        init(handlers: SelectHoldCatcher) {
            self.handlers = handlers
        }

        func attach(to window: UIWindow) {
            guard recognizer?.view !== window else { return }
            detach()
            let hold = UILongPressGestureRecognizer(target: self, action: #selector(held(_:)))
            hold.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
            hold.allowedTouchTypes = []
            hold.minimumPressDuration = SelectHoldCatcher.holdDuration
            hold.delegate = self
            let click = UITapGestureRecognizer(target: self, action: #selector(clicked(_:)))
            click.allowedPressTypes = hold.allowedPressTypes
            click.allowedTouchTypes = []
            click.require(toFail: hold)
            click.delegate = self

            window.addGestureRecognizer(hold)
            window.addGestureRecognizer(click)
            recognizer = hold
            clickRecognizer = click
        }

        func detach() {
            for r in [recognizer, clickRecognizer] as [UIGestureRecognizer?] {
                if let r { r.view?.removeGestureRecognizer(r) }
            }
            recognizer = nil
            clickRecognizer = nil
        }

        @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began else { return }
            handlers.onHold()
        }

        @objc private func clicked(_ recognizer: UITapGestureRecognizer) {
            guard recognizer.state == .ended else { return }
            handlers.onClick()
        }

        // MARK: UIGestureRecognizerDelegate

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            press.type == .select && handlers.isEnabled()
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            // Never block the reader's other recognizers (the touch-surface
            // pan, ReaderRemoteCatcher's Select watcher) or the focus engine.
            true
        }
    }
}
#endif
