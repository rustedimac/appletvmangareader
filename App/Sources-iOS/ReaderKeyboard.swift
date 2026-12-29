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
                ReaderKeyCatcher(takesKeys: !yieldsKeys || Platform.isMac,
                                 pickedText: { session.lookup.pdfText?.picked?.text }) { key, shift, covered in
                    guard isActive else { return nil }
                    // The Mac has no tool picker, so the keys stay here: Escape
                    // stops annotating, before it would zoom out.
                    if Platform.isMac, yieldsKeys, !covered, key == .escape {
                        onClose()
                        return .back
                    }
                    // Covered by its own options or Look Up: Escape closes
                    // them. By anything else: the keys aren't the reader's.
                    let ownLayer = session.isMenuPresented || session.lookup.isPanelPresented
                        || session.lookup.pdfText?.openHighlight != nil || Platform.isMac && session.lookup.pdfText?.lookUp != nil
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
                ReaderKeyCatcher(pickedText: { session.textSelection?.text }) { key, shift, covered in
                    // A picture out of the page: Escape puts it back, and
                    // nothing else turns or closes under it.
                    if session.isPictureZoomed {
                        if key == .escape { session.closePicture?() }
                        return nil
                    }
                    let ownLayer = session.isMenuPresented || session.panel != nil
                        || Platform.isMac && (session.textLookUp != nil || session.openHighlightID != nil)
                    if covered, !(key == .escape && ownLayer) { return nil }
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
        case .jumpToEnd(let forward):
            session.jumpToEnd(forward: forward)
        case .back:
            // One layer at a time, like Menu on Apple TV: a highlight's card,
            // picked text, Look Up, the options or Pages, the zoom, auto-scroll
            // or the page timer, then the reader.
            if let pdf = session.lookup.pdfText, pdf.openHighlight != nil {
                pdf.openHighlight = nil
            } else if let pdf = session.lookup.pdfText, pdf.picked != nil {
                pdf.clear()
            } else if session.lookup.isPanelPresented {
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
        if let player = session.wordByWord {
            perform(key, shift: shift, words: player)
            return nil
        }
        guard let action = ReaderKeyMapping.action(for: key, shift: shift, mode: .paged,
                                                   direction: session.readingDirection,
                                                   menuOpen: session.isMenuPresented || session.panel != nil) else { return nil }
        switch action {
        case .turn(let side):
            Task { await session.turn(toward: side) }
        case .jumpToEnd(let forward):
            Task { await session.jump(toPosition: forward ? 1 : 0) }
        case .back:
            // One layer at a time: the Chapters or Images panel, then the
            // options, then the book.
            if !session.back() { onClose() }
        case .scroll, .jumpPage:
            return nil
        }
        return action
    }

    /// Word by Word, over the page: Space plays, the arrows are Apple TV's.
    /// In One Sentence (the Mac) every key that turns a page goes on or back.
    private static func perform(_ key: ReaderKey, shift: Bool, words player: BookWordByWord) {
        if key == .home || key == .end { return }
        #if targetEnvironment(macCatalyst)
        if player.bySentence, key != .escape {
            let back = key == .left || key == .up || key == .pageUp || (key == .space && shift)
            return back ? player.back() : player.goOn()
        }
        #endif
        switch key {
        case .space, .enter: player.togglePlay()
        case .left, .pageUp: player.back()
        case .right, .pageDown: player.forward()
        case .up: player.step(1)
        case .down: player.step(-1)
        case .escape: player.close()
        case .home, .end: break
        }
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
        #if targetEnvironment(macCatalyst)
        case .keyboardHome: readerKey = .home
        case .keyboardEnd: readerKey = .end
        #endif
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
    /// The text ⌘C and Edit > Copy take.
    var pickedText: () -> String? = { nil }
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
        view.pickedText = pickedText
        view.takeKeys()
        #if targetEnvironment(macCatalyst)
        view.reading = context.environment[MacReadingWindowModel.self]
        context.coordinator.cameToFront(view.reading?.timesInFront ?? 0)
        #endif
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(handle: handle) }

    final class CatcherView: UIView {
        weak var coordinator: Coordinator?
        var takesKeys = true
        #if targetEnvironment(macCatalyst)
        weak var reading: MacReadingWindowModel?
        #endif

        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var canBecomeFirstResponder: Bool { true }

        var pickedText: () -> String? = { nil }

        override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
            action == #selector(copy(_:)) ? pickedText() != nil : super.canPerformAction(action, withSender: sender)
        }

        override func copy(_ sender: Any?) {
            if let text = pickedText() { UIPasteboard.general.string = text }
        }

        /// An empty view in place of the software keyboard: there is nothing
        /// to type here, and iOS 27 raised one over a pop-up menu opened
        /// while this view held the keys (reader options on an iPhone with
        /// no hardware keyboard).
        private let noKeyboard = UIView()
        override var inputView: UIView? { noKeyboard }

        /// A key's release goes to the first responder: once another view
        /// takes the keys (the ink canvas when Annotate turns on, a field),
        /// a key held here would never report its release and would repeat
        /// on, turning page after page.
        override func resignFirstResponder() -> Bool {
            let resigned = super.resignFirstResponder()
            if resigned { coordinator?.releaseHeldKey() }
            return resigned
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil { coordinator?.attach() } else { coordinator?.detach() }
            takeKeys()
        }

        /// Keys go to the first responder: be it whenever the reader is in
        /// front. Something presented over the reader keeps its own, and so
        /// does a field being typed in (search over the page bar): the
        /// keyboard coming up lays the reader out again, which asks here.
        func takeKeys() {
            DispatchQueue.main.async { [weak self] in
                guard let self, takesKeys, let window, !isFirstResponder,
                      coordinator?.isCovered == false, !Self.isTyping(in: window) else { return }
                becomeFirstResponder()
            }
        }

        private static func isTyping(in view: UIView) -> Bool {
            view.isFirstResponder && (view is UITextField || view is UITextView) || view.subviews.contains(where: isTyping)
        }

        // The reader's keys stop here; any other key goes on up the chain.
        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let others = presses.filter { press in
                #if targetEnvironment(macCatalyst)
                if let types = reading?.typesNumber, let key = press.key, key.modifierFlags.isDisjoint(with: [.command, .control, .alternate]),
                   key.characters.count == 1, "0123456789.".contains(key.characters) {
                    types(key.characters)
                    return false
                }
                #endif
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
            takeController()
            // A key still down when the app goes to the background never
            // reports its release.
            resignObserver = NotificationCenter.default.addObserver(
                forName: UIApplication.willResignActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.stopRepeating() }
            }
            // A field keeps the keyboard while it is typed in (`takeKeys`);
            // the keys come back when it is done, also when its panel goes.
            for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
                NotificationCenter.default.addObserver(self, selector: #selector(typingEnded), name: name, object: nil)
            }
        }

        @objc private func typingEnded() { (view as? CatcherView)?.takeKeys() }

        /// A game controller's d-pad and B arrive as keys too.
        private func takeController() {
            GameControllerHub.shared.pushKeys(owner: self) { [weak self] key, pressed in
                if pressed { self?.keyDown(key, shift: false) } else { self?.keyUp(key) }
            }
        }

        #if targetEnvironment(macCatalyst)
        private var timesInFront = 0

        /// With two books open, the controller follows the window in front.
        func cameToFront(_ times: Int) {
            guard times != timesInFront else { return }
            timesInFront = times
            if isAttached { takeController() }
        }
        #endif

        func detach() {
            stopRepeating()
            isAttached = false
            GameControllerHub.shared.removeKeys(owner: self)
            if let resignObserver { NotificationCenter.default.removeObserver(resignObserver) }
            resignObserver = nil
            NotificationCenter.default.removeObserver(self)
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
