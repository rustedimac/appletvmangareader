import SwiftUI
import UIKit
import MangaCore

// Hardware keys in the readers on iPhone and iPad: external keyboards,
// Bluetooth page turners and foot pedals (they pair as a keyboard and send
// arrows, Page Up / Page Down, Space or Enter), and a game controller's
// d-pad and B. Which key does what is MangaCore's `ReaderKeyMapping`
// (docs/CONTROLS.md, "Keyboards and page turners"); this file catches the
// keys, repeats them while held and carries the actions out.

extension View {
    /// The image readers' keys. `isActive` is false while something else
    /// (the tutorial or its question) owns the reader.
    /// `yieldsKeys`: something else in the reader holds the keys for now
    /// (the ink canvas while annotating, whose tool picker shows only while
    /// it is first responder).
    func readerKeyboardShortcuts(session: ReaderSession?, isActive: Bool = true, yieldsKeys: Bool = false,
                                 chromeVisible: Binding<Bool>, onClose: @escaping () -> Void) -> some View {
        background {
            if let session {
                ReaderKeyCatcher(takesKeys: !yieldsKeys) { key, shift, covered in
                    guard isActive else { return nil }
                    // Covered by its own options or Look Up: Escape closes
                    // them. By anything else: the keys aren't the reader's.
                    let ownLayer = session.isMenuPresented || session.lookup.isPanelPresented
                    if covered, !(key == .escape && ownLayer) { return nil }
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
                    // A picture out of the page: Escape puts it back, and
                    // nothing else turns or closes under it.
                    if session.isPictureZoomed {
                        if key == .escape { session.closePicture?() }
                        return nil
                    }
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
        // A key turn leaves the bars as they are, like a tap turn
        // (docs/CONTROLS.md).
        switch action {
        case .turn(let direction):
            guard case .moved = session.turn(direction) else { return nil }
        case .scroll(let forward):
            session.scrollStep(forward: forward)
        case .jumpPage(let forward):
            session.jumpWebtoonPage(forward: forward)
        case .back:
            // One layer at a time, like Menu on Apple TV: Look Up, the
            // options or Pages, the zoom, auto-scroll or the page timer,
            // then the reader.
            if session.lookup.isPanelPresented {
                session.lookup.dismiss()
            } else if session.isMenuPresented {
                session.isMenuPresented = false
            } else if session.isZoomed, let zoomPage = session.zoomPage {
                zoomPage(false)
            } else if !session.back() {
                onClose()
            }
        }
        return action
    }

    /// Carries out a key in the book reader.
    static func perform(_ key: ReaderKey, shift: Bool, book session: BookReaderSession,
                        chromeVisible: Binding<Bool>, onClose: () -> Void) -> ReaderKeyAction? {
        guard let action = ReaderKeyMapping.action(for: key, shift: shift, mode: .paged,
                                                   direction: session.readingDirection,
                                                   menuOpen: session.isMenuPresented || session.panel != nil) else { return nil }
        switch action {
        case .turn(let side):
            Task { await session.turn(toward: side) }
        case .back:
            // One layer at a time: the Chapters or Images panel, then the
            // options, then the book.
            if !session.back() { onClose() }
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

/// Catches the reader's keys and repeats them while they are held. Put it
/// in the reader's background. It takes no touches: it is the reader's
/// first responder, which is where UIKit sends hardware keys (a gesture
/// recognizer on the window is never given them). `covered` tells the
/// handler that a sheet, popover or another screen is over the reader.
struct ReaderKeyCatcher: UIViewRepresentable {
    /// False while another view in the reader should stay first responder.
    var takesKeys = true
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
        view.takesKeys = takesKeys
        view.takeKeys()
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    final class CatcherView: UIView {
        weak var coordinator: Coordinator?
        var takesKeys = true

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var canBecomeFirstResponder: Bool { true }

        /// Nothing to type here, so no software keyboard: on iOS 27 one came
        /// up over a pop-up menu opened while this view held the keys.
        private let noKeyboard = UIView()
        override var inputView: UIView? {
            ProcessInfo.processInfo.arguments.contains("-noInputView") ? nil : noKeyboard
        }

        /// A key's release goes to the first responder: once another view
        /// takes the keys (the ink canvas when Annotate turns on, a field),
        /// a key held here would never report its release and would repeat
        /// on, turning page after page.
        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { coordinator?.releaseHeldKey() }
            KeyboardProbe.record("resign \(resigned)")
            return resigned
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { coordinator?.attach() } else { coordinator?.detach() }
            if window != nil { KeyboardProbe.start() }
            takeKeys()
        }

        /// Keys go to the first responder: be it whenever the reader is in
        /// front. Something presented over the reader keeps its own.
        func takeKeys() {
            if ProcessInfo.processInfo.arguments.contains("-noKeyCatcher") { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, takesKeys, window != nil, !isFirstResponder,
                      coordinator?.isCovered == false else { return }
                let took = becomeFirstResponder()
                KeyboardProbe.record("take \(took)")
            }
        }

        // The reader's keys stop here; any other key goes on up the chain.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let others = presses.filter { press in
                guard let key = press.key, let mapped = ReaderKeyboard.key(for: key) else { return true }
                coordinator?.keyDown(mapped.key, shift: mapped.shift)
                return false
            }
            if !others.isEmpty { super.pressesBegan(others, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let others = released(presses)
            if !others.isEmpty { super.pressesEnded(others, with: event) }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let others = released(presses)
            if !others.isEmpty { super.pressesCancelled(others, with: event) }
        }

        private func released(_ presses: Set<UIPress>) -> Set<UIPress> {
            presses.filter { press in
                guard let key = press.key, let mapped = ReaderKeyboard.key(for: key) else { return true }
                coordinator?.keyUp(mapped.key)
                return false
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject {
        var handle: (ReaderKey, Bool, Bool) -> ReaderKeyAction?
        weak var view: UIView?
        private var isAttached = false
        private var held: (key: ReaderKey, shift: Bool)?
        private var repeatTimer: Timer?
        private var resignObserver: NSObjectProtocol?

        init(handle: @escaping (ReaderKey, Bool, Bool) -> ReaderKeyAction?) {
            self.handle = handle
        }

        func attach() {
            guard !isAttached else { return }
            isAttached = true
            // A game controller's d-pad and B arrive as keys too.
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
            isAttached = false
            GameControllerHub.shared.removeKeys(owner: self)
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            resignObserver = nil
        }

        /// Something is presented over the reader (its options, a sheet, an
        /// alert, the tutorial).
        var isCovered: Bool {
            var responder: UIResponder? = view
            while let current = responder {
                if let controller = current as? UIViewController {
                    return controller.presentedViewController != nil
                }
                responder = current.next
            }
            return false
        }

        func keyDown(_ key: ReaderKey, shift: Bool) {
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

        func keyUp(_ key: ReaderKey) {
            if held?.key == key { stopRepeating() }
        }

        /// The catcher lost the keyboard: whatever it held stops repeating.
        func releaseHeldKey() { stopRepeating() }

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
}


@MainActor
enum KeyboardProbe {
    static var started = false
    static var lines: [String] = []
    static func start() {
        guard !started, ProcessInfo.processInfo.arguments.contains("-kbProbe") else { return }
        started = true
        for name in [UIResponder.keyboardWillShowNotification, UIResponder.keyboardDidHideNotification] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { note in
                let what = note.name.rawValue
                let frame = "\(note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] ?? "-")"
                MainActor.assumeIsolated { record("\(what) \(frame)") }
            }
        }
    }
    static func record(_ what: String) {
        guard ProcessInfo.processInfo.arguments.contains("-kbProbe") else { return }
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        var chain: [String] = []
        for window in windows {
            if let first = find(window) {
                var responder: UIResponder? = first
                while let current = responder, chain.count < 14 {
                    chain.append(String(describing: type(of: current)))
                    responder = current.next
                }
                chain.append("keyInput=\(first is UIKeyInput) textInput=\(first is UITextInput) super=\(String(describing: first.superclass))")
            }
        }
        let stack = Thread.callStackSymbols.prefix(45).map { $0.split(separator: " ").dropFirst().joined(separator: " ").prefix(110) }
        lines.append("EVENT \(what)\nFIRST \(chain.joined(separator: " > "))\nSTACK \(stack.joined(separator: "\n"))")
        try? lines.joined(separator: "\n\n").write(toFile: "/tmp/kbprobe.txt", atomically: true, encoding: .utf8)
    }
    static func find(_ view: UIView) -> UIView? {
        if view.isFirstResponder { return view }
        for sub in view.subviews { if let hit = find(sub) { return hit } }
        return nil
    }
}
