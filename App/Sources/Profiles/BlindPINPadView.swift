import SwiftUI
import UIKit
import MangaCore

/// Entry for a button PIN (`PINKind.buttons`): a sequence of remote presses
/// (Up, Down, Left, Right, center click) made with nothing on screen to
/// follow. The number pad gives the PIN away to anyone watching the TV,
/// because the highlight walks from digit to digit; here the screen shows a
/// fixed row of dots that fill one per press, the same for every button,
/// and nothing else moves.
///
/// - It finishes by itself after `slots` presses (the PIN's length).
/// - Play/Pause starts over. It clears the dots and says nothing about what
///   was entered.
/// - Menu (Back) takes back the last press (one dot empties, whichever
///   button it was); with no presses in, it leaves, as on any screen
///   (John 2026-12-08).
/// - Swipes on the touch surface do nothing: only clicks count, and focus
///   can't leave the screen (`RemotePressCatcher`).
///
/// The dots are `pin.dots` (value: presses entered), like the number pad's.
struct BlindPINPadView: View {
    let title: String
    var message: String? = nil
    let slots: Int
    let onComplete: (String) -> PINPadFeedback

    @State private var entry: ButtonPINEntry
    @State private var error: String?

    init(title: String, message: String? = nil, slots: Int, onComplete: @escaping (String) -> PINPadFeedback) {
        self.title = title
        self.message = message
        self.slots = slots
        self.onComplete = onComplete
        _entry = State(initialValue: ButtonPINEntry(slots: slots))
    }

    var body: some View {
        VStack(spacing: 44) {
            VStack(spacing: 14) {
                Image(panelName: "lock.fill")
                    .font(.system(size: 50))
                    .foregroundStyle(.secondary)
                Text(title)
                    .font(.title2.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("pin.title")
                if let message {
                    Text(message)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: Size.messageText)
                }
            }

            HStack(spacing: 30) {
                ForEach(0..<entry.slots, id: \.self) { i in
                    Circle()
                        .strokeBorder(Color.primary.opacity(0.6), lineWidth: 3)
                        .background(Circle().fill(i < entry.count ? Color.primary : Color.clear))
                        .frame(width: 34, height: 34)
                }
            }
            // No animation: a dot fills the same way whichever button it was.
            .transaction { $0.animation = nil }
            .accessibilityElement()
            .accessibilityIdentifier("pin.dots")
            .accessibilityLabel("PIN")
            .accessibilityValue("\(entry.count)")

            Text(error ?? " ")
                .foregroundStyle(.red)
                .accessibilityIdentifier("pin.message")
                .opacity(error == nil ? 0 : 1)

            input
        }
        .padding(60)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    #if os(tvOS)
    private var input: some View {
        Text("Press Up, Down, Left, Right or the center button on the remote. Keep the remote out of sight.\nPlay/Pause starts over. Back takes back the last press.")
            .font(TextStyle.detail)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: Size.messageText)
            .accessibilityIdentifier("pin.blind.hint")
            .background {
                RemotePressCatcher(label: "\(title). Press your PIN on the remote. Presses are not spoken. Play/Pause starts over. Back takes back the last press.",
                                   onPress: press, onStartOver: startOver, onBack: deleteLast)
            }
    }
    #else
    // No remote on iPhone and iPad, where a button PIN can't be chosen; this
    // only keeps a record of that kind enterable if one ever turns up.
    private var input: some View {
        VStack(spacing: Space.m) {
            HStack(spacing: Space.m) {
                key(.up, "arrow.up", "Up")
                key(.down, "arrow.down", "Down")
                key(.left, "arrow.left", "Left")
                key(.right, "arrow.right", "Right")
                key(.select, "circle", "Center")
            }
            Button("Start Over", action: startOver)
                .accessibilityIdentifier("pin.blind.startOver")
        }
    }

    private func key(_ button: PINButton, _ symbol: String, _ name: String) -> some View {
        Button {
            press(button, at: ProcessInfo.processInfo.systemUptime)
        } label: {
            Image(panelName: symbol)
                .frame(width: Size.minTarget, height: Size.minTarget)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(name)
        .accessibilityIdentifier("pin.blind.\(button.rawValue)")
    }
    #endif

    private func press(_ button: PINButton, at time: TimeInterval) {
        guard entry.append(button, at: time) else { return }
        error = nil
        guard entry.isComplete else { return }
        let pin = entry.sequence
        entry.clear()
        if case .reject(let message) = onComplete(pin) {
            error = message
        }
    }

    private func startOver() {
        entry.clear()
        error = nil
    }

    /// Back: takes back the last press. False with none in, so Back
    /// leaves the screen instead.
    private func deleteLast() -> Bool {
        guard entry.count > 0 else { return false }
        entry.deleteLast()
        error = nil
        return true
    }
}

#if os(tvOS)
/// Takes the Siri Remote for the blind PIN screen. It is an invisible,
/// focused UIKit view, because SwiftUI can't do either half of the job:
///
/// - **Presses, not moves.** `onMoveCommand` also fires for swipes on the
///   touch surface and repeats while a direction is held. Here only a
///   button going down counts (`pressesBegan`): one click, one press, a hold
///   counts once, and a swipe is nothing.
/// - **Focus stays put.** If an arrow press moved focus (say, up to the tab
///   bar), the highlight would show which button it was. The view refuses
///   every focus move away from itself while it is on screen.
///
/// Up, Down, Left, Right and Select are taken and go to `onPress`;
/// Play/Pause goes to `onStartOver`; Menu goes to `onBack` first, and is
/// taken when that took back a press, else it passes through, so Back
/// still leaves the screen. Everything else passes through. Game
/// controller d-pads arrive as the same presses.
struct RemotePressCatcher: UIViewRepresentable {
    /// Read by VoiceOver when the screen opens. Presses are never spoken.
    var label: String
    var onPress: (PINButton, TimeInterval) -> Void
    var onStartOver: () -> Void
    /// Back: true when it took back a press (then the press stops here).
    var onBack: () -> Bool = { false }

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.handlers = self
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.handlers = self
        view.accessibilityLabel = label
    }

    final class CatcherView: UIView {
        var handlers: RemotePressCatcher?

        override init(frame: CGRect) {
            super.init(frame: frame)
            backgroundColor = .clear
            isAccessibilityElement = true
            accessibilityIdentifier = "pin.blind.input"
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override var canBecomeFocused: Bool { true }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else {
                stopWatchingFocus()
                return
            }
            watchFocus()
            // After SwiftUI has placed its own focus for the new screen, and
            // again until it lands: pushed from a tab's first page (Settings
            // > Content & PIN), the screen is still sliding in on the first
            // tries and can't take focus yet, and nothing tries again after,
            // so focus fell back to the tab bar and the push stopped half
            // faded in (2026-12-02).
            for delay in Self.focusRetries {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in self?.takeFocus() }
            }
        }

        /// Seconds after appearing at which focus is asked for, until it's here.
        private static let focusRetries: [TimeInterval] = [0, 0.15, 0.35, 0.6, 1.0, 1.5, 2.5]

        private func takeFocus() {
            guard window != nil, !isFocused,
                  let system = UIFocusSystem.focusSystem(for: self) else { return }
            // Only this view is asked for. Asking the root view controller
            // to update as well handed focus to its preferred item, the tab
            // bar, whenever this view couldn't take it yet.
            system.requestFocusUpdate(to: self)
            system.updateFocusIfNeeded()
        }

        /// Watches focus app-wide while in a window (`reclaimIfFocusEscaped`).
        private var focusObserver: NSObjectProtocol?

        /// In a window, not hidden, inside the window's bounds, and in the
        /// screen that's in front (not under a sheet or a cover presented
        /// over it, which keeps its own focus).
        private var isOnScreen: Bool {
            guard let window else { return false }
            var view: UIView? = self
            while let v = view {
                if v.isHidden || v.alpha < 0.01 { return false }
                view = v.superview
            }
            guard convert(bounds, to: window).intersects(window.bounds) else { return false }
            guard var front = window.rootViewController else { return true }
            while let presented = front.presentedViewController, !presented.isBeingDismissed {
                front = presented
            }
            return isDescendant(of: front.view)
        }

        private func watchFocus() {
            guard focusObserver == nil else { return }
            focusObserver = NotificationCenter.default.addObserver(
                forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reclaimIfFocusEscaped() }
            }
        }

        private func stopWatchingFocus() {
            if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
            focusObserver = nil
        }

        /// While this screen is in front, focus belongs here. If it ends up
        /// anywhere else after the retries (the tab bar, when the screen is
        /// shown again after a tab switch: John, 2026-12-01, Add Server),
        /// take it straight back, so a PIN press never moves around the tab
        /// bar or switches tabs.
        private func reclaimIfFocusEscaped() {
            guard isOnScreen, !isFocused else { return }
            DispatchQueue.main.async { [weak self] in
                guard let self, self.isOnScreen else { return }
                self.takeFocus()
            }
        }

        override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
            // While this screen is up, focus doesn't leave for a neighbour.
            if window != nil, context.previouslyFocusedItem === self, context.nextFocusedItem !== self {
                return false
            }
            return super.shouldUpdateFocus(in: context)
        }

        override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
            super.didUpdateFocus(in: context, with: coordinator)
            // For UI tests: whether the remote is going to this screen.
            accessibilityValue = isFocused ? "focused" : "unfocused"
        }

        private static func button(_ type: UIPress.PressType) -> PINButton? {
            switch type {
            case .upArrow: return .up
            case .downArrow: return .down
            case .leftArrow: return .left
            case .rightArrow: return .right
            case .select: return .select
            default: return nil
            }
        }

        /// Menu presses that took back a press: their later phases stop
        /// here too, so the system never sees half a Back.
        private var takenBacks: Set<ObjectIdentifier> = []

        private func isTaken(_ press: UIPress) -> Bool {
            Self.button(press.type) != nil || press.type == .playPause || takenBacks.contains(ObjectIdentifier(press))
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            for press in presses {
                if let button = Self.button(press.type) {
                    handlers?.onPress(button, press.timestamp)
                } else if press.type == .playPause {
                    handlers?.onStartOver()
                } else if press.type == .menu, handlers?.onBack() == true {
                    takenBacks.insert(ObjectIdentifier(press))
                }
            }
            let rest = presses.filter { !isTaken($0) }
            if !rest.isEmpty { super.pressesBegan(rest, with: event) }
        }

        override func pressesChanged(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let rest = presses.filter { !isTaken($0) }
            if !rest.isEmpty { super.pressesChanged(rest, with: event) }
        }

        override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let rest = presses.filter { !isTaken($0) }
            presses.forEach { takenBacks.remove(ObjectIdentifier($0)) }
            if !rest.isEmpty { super.pressesEnded(rest, with: event) }
        }

        override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
            let rest = presses.filter { !isTaken($0) }
            presses.forEach { takenBacks.remove(ObjectIdentifier($0)) }
            if !rest.isEmpty { super.pressesCancelled(rest, with: event) }
        }
    }
}
#endif
