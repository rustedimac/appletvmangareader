import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import MangaCore

// Hardware keys in the readers on iPhone and iPad: external keyboards,
// Bluetooth page turners and foot pedals (they pair as a keyboard and send
// arrows, Page Up / Page Down, Space or Enter), and a game controller's
// d-pad, A and B. Which key does what is MangaCore's `ReaderKeyMapping`
// (docs/CONTROLS.md, "Keyboards and page turners"); this file catches the
// keys, repeats them while held and carries the actions out.

extension View {
    /// The image readers' keys. `isActive` is false while something else
    /// (the tutorial or its question) owns the reader.
    func readerKeyboardShortcuts(session: ReaderSession?, isActive: Bool = true,
                                 chromeVisible: Binding<Bool>, onClose: @escaping () -> Void) -> some View {
        background {
            if let session {
                ReaderKeyCatcher { key, shift, covered in
                    guard isActive else { return nil }
                    // Covered by its own options: Escape closes them. By
                    // anything else: the keys aren't the reader's.
                    if covered, !(key == .escape && session.isMenuPresented) { return nil }
                    return ReaderKeyboard.perform(key, shift: shift, session: session,
                                                  chromeVisible: chromeVisible, onClose: onClose)
                }
                .accessibilityHidden(true)
            }
        }
    }

    /// The book reader's keys: the page reader's, left to right.
    func bookReaderKeyboardShortcuts(session: BookReaderSession?, chromeVisible: Binding<Bool>,
                                     onClose: @escaping () -> Void) -> some View {
        background {
            if let session {
                ReaderKeyCatcher { key, shift, covered in
                    if covered, !(key == .escape && session.isMenuPresented) { return nil }
                    return ReaderKeyboard.perform(key, shift: shift, book: session,
                                                  chromeVisible: chromeVisible, onClose: onClose)
                }
                .accessibilityHidden(true)
            }
        }
    }
}

@MainActor
enum ReaderKeyboard {
    /// Carries out a key in the image readers. Returns the action when
    /// holding the key may repeat it, nil when it did nothing or reached a
    /// stop (the chapter's end card: a held key never runs on into the next
    /// chapter, a fresh press does).
    static func perform(_ key: ReaderKey, shift: Bool, session: ReaderSession,
                        chromeVisible: Binding<Bool>, onClose: () -> Void) -> ReaderKeyAction? {
        guard let action = ReaderKeyMapping.action(for: key, shift: shift, mode: session.settings.mode,
                                                   direction: session.settings.direction,
                                                   menuOpen: session.isMenuPresented) else { return nil }
        switch action {
        case .turn(let direction):
            chromeVisible.wrappedValue = false
            guard case .moved = session.turn(direction) else { return nil }
        case .scroll(let forward):
            chromeVisible.wrappedValue = false
            session.scrollStep(forward: forward)
        case .jumpPage(let forward):
            chromeVisible.wrappedValue = false
            session.jumpWebtoonPage(forward: forward)
        case .back:
            if session.isMenuPresented { session.isMenuPresented = false } else { onClose() }
        }
        return action
    }

    /// Carries out a key in the book reader.
    static func perform(_ key: ReaderKey, shift: Bool, book session: BookReaderSession,
                        chromeVisible: Binding<Bool>, onClose: () -> Void) -> ReaderKeyAction? {
        guard let action = ReaderKeyMapping.action(for: key, shift: shift, mode: .paged,
                                                   direction: .leftToRight,
                                                   menuOpen: session.isMenuPresented) else { return nil }
        switch action {
        case .turn(let direction):
            chromeVisible.wrappedValue = false
            Task { await session.turn(forward: direction == .right) }
        case .back:
            if session.isMenuPresented { session.isMenuPresented = false } else { onClose() }
        case .scroll, .jumpPage:
            return nil
        }
        return action
    }

    /// The reader key for a keyboard key, if it is one. Keys held with
    /// Command, Control or Option belong to the system.
    static func key(for key: UIKey) -> (key: ReaderKey, shift: Bool)? {
        let modifiers = key.modifierFlags
        guard modifiers.isDisjoint(with: [.command, .control, .alternate]) else { return nil }
        let readerKey: ReaderKey
        switch key.keyCode {
        case .keyboardLeftArrow: readerKey = .left
        case .keyboardRightArrow: readerKey = .right
        case .keyboardUpArrow: readerKey = .up
        case .keyboardDownArrow: readerKey = .down
        case .keyboardSpacebar: readerKey = .space
        case .keyboardPageUp: readerKey = .pageUp
        case .keyboardPageDown: readerKey = .pageDown
        case .keyboardReturnOrEnter, .keypadEnter: readerKey = .enter
        case .keyboardEscape: readerKey = .escape
        default: return nil
        }
        return (readerKey, modifiers.contains(.shift))
    }
}

/// Catches the reader's keys in its window, wherever keyboard focus is,
/// and repeats them while they are held. Put it in the reader's
/// background. It takes no touches. `covered` tells the handler that a
/// sheet, popover or another screen is over the reader.
struct ReaderKeyCatcher: UIViewRepresentable {
    /// Carries a key out. Returns the action if holding the key may repeat it.
    var handle: (ReaderKey, _ shift: Bool, _ covered: Bool) -> ReaderKeyAction?

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.coordinator = context.coordinator
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        context.coordinator.handle = handle
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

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
        var handle: (ReaderKey, Bool, Bool) -> ReaderKeyAction?
        weak var view: UIView?
        private var recognizer: KeyRecognizer?
        private var held: (key: ReaderKey, shift: Bool)?
        private var repeatTimer: Timer?
        private var resignObserver: NSObjectProtocol?

        init(handle: @escaping (ReaderKey, Bool, Bool) -> ReaderKeyAction?) {
            self.handle = handle
        }

        func attach(to window: UIWindow) {
            guard recognizer?.view !== window else { return }
            detach()
            let keys = KeyRecognizer(down: { [weak self] key, shift in self?.keyDown(key, shift: shift) },
                                     up: { [weak self] key in self?.keyUp(key) })
            keys.cancelsTouchesInView = false
            keys.delaysTouchesBegan = false
            keys.delaysTouchesEnded = false
            keys.allowedTouchTypes = []
            keys.delegate = self
            window.addGestureRecognizer(keys)
            recognizer = keys
            // A game controller's d-pad, A and B arrive as keys too.
            GameControllerHub.shared.pushKeys(owner: self) { [weak self] key, pressed in
                if pressed { self?.keyDown(key, shift: false) } else { self?.keyUp(key) }
            }
            // A key still down when the app goes to the background never
            // reports its release.
            resignObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.stopRepeating() }
            }
        }

        func detach() {
            stopRepeating()
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
            GameControllerHub.shared.removeKeys(owner: self)
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            resignObserver = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            false
        }

        /// Something is presented over the reader (its options, a sheet, an
        /// alert, the tutorial).
        private var isCovered: Bool {
            var responder: UIResponder? = view
            while let current = responder {
                if let controller = current as? UIViewController {
                    return controller.presentedViewController != nil
                }
                responder = current.next
            }
            return false
        }

        private func keyDown(_ key: ReaderKey, shift: Bool) {
            // The newest key wins; the one held before stops repeating.
            stopRepeating()
            guard let action = handle(key, shift, isCovered),
                  let interval = ReaderKeyMapping.repeatInterval(for: action) else { return }
            held = (key, shift)
            let timer = Timer(fire: Date().addingTimeInterval(ReaderKeyMapping.repeatDelay),
                              interval: interval, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.repeatHeldKey() }
            }
            RunLoop.main.add(timer, forMode: .common)
            repeatTimer = timer
        }

        private func keyUp(_ key: ReaderKey) {
            if held?.key == key { stopRepeating() }
        }

        private func repeatHeldKey() {
            guard let held else { return stopRepeating() }
            if isCovered || handle(held.key, held.shift, false) == nil { stopRepeating() }
        }

        private func stopRepeating() {
            repeatTimer?.invalidate()
            repeatTimer = nil
            held = nil
        }
    }

    /// Reports the reader's keys going down and up. It never recognizes
    /// (and never fails early: a failed recognizer would miss the release
    /// of a second key), so it holds nothing back from anything else.
    final class KeyRecognizer: UIGestureRecognizer {
        private let down: (ReaderKey, Bool) -> Void
        private let up: (ReaderKey) -> Void

        init(down: @escaping (ReaderKey, Bool) -> Void, up: @escaping (ReaderKey) -> Void) {
            self.down = down
            self.up = up
            super.init(target: nil, action: nil)
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            for press in presses {
                guard let key = press.key, let mapped = ReaderKeyboard.key(for: key) else { continue }
                down(mapped.key, mapped.shift)
            }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            released(presses)
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            released(presses)
        }

        private func released(_ presses: Set<UIPress>) {
            for press in presses {
                guard let key = press.key, let mapped = ReaderKeyboard.key(for: key) else { continue }
                up(mapped.key)
            }
        }
    }
}
