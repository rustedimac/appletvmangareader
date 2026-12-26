import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import MangaCore

/// When the reading-direction arrow shows and for how long.
///
/// It shows for 1.5 seconds when a book opens (John, 2026-11-29: "a quick
/// overlay that lasts for maybe a second or two"). UI tests get no arrow
/// (it would sit over what they check) unless they pass
/// `-readerDirectionCue`; `-readerDirectionCueSeconds N` makes it stay
/// longer so a slow CI simulator can still see it before it fades.
enum ReaderDirectionCuePolicy {
    static let isEnabled: Bool = {
        let args = ProcessInfo.processInfo.arguments
        return !args.contains("-uiTesting") || args.contains("-readerDirectionCue")
    }()

    static let duration: Duration = {
        let seconds = UserDefaults.standard.double(forKey: "readerDirectionCueSeconds")
        return seconds > 0 ? .milliseconds(Int(seconds * 1000)) : .milliseconds(1500)
    }()

    /// Fade out after the time runs out.
    static let fadeOut: Double = 0.45
}

/// A see-through arrow in the middle of the screen for a moment when a book
/// opens, pointing the way it reads: left for right-to-left (manga), right
/// for left-to-right, down for vertical scroll (`ReaderSettings.directionCue`).
///
/// It is only a picture: no focus, no hit testing, never a button look. It
/// fades out on its own, and goes at once on any press, touch or controller
/// input (`ReaderInputWatcher`, `ReaderSession.hideDirectionCue`). With
/// Reduce Motion the arrow fades in and out without its small nudge.
struct ReaderDirectionCue: View {
    let session: ReaderSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The arrow's nudge toward the reading direction has played.
    @State private var nudged = false

    #if os(tvOS)
    private static let arrowSize: CGFloat = 150
    private static let platter: CGFloat = 300
    private static let nudge: CGFloat = 36
    #else
    private static let arrowSize: CGFloat = 72
    private static let platter: CGFloat = 148
    private static let nudge: CGFloat = 18
    #endif

    var body: some View {
        let cue = session.settings.directionCue
        ZStack {
            if session.isDirectionCueVisible, !session.isMenuPresented {
                VStack(spacing: Platform.isTV ? Space.m : Space.s) {
                    Image(panelName: cue.systemImage)
                        .font(.system(size: Self.arrowSize, weight: .bold))
                        .offset(nudgeOffset(cue))
                    Text(cue.label)
                        .font(AppFont.ui(.callout, weight: .semibold))
                        .lineLimit(1) // full-text: fixed label
                        .fixedSize()
                }
                .padding(.horizontal, Space.l)
                .frame(minWidth: Self.platter, minHeight: Self.platter)
                // The platter is see-through, so the page shows around the
                // arrow; the arrow and words stay nearly solid, so the page's
                // own lines never cut across them. An info plate, so it turns
                // opaque with Reduce Transparency (Glass.swift).
                .infoPlate(in: RoundedRectangle(cornerRadius: Radius.panel), opacity: 0.4)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .transition(.opacity)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(cue.label)
                .accessibilityValue(cue.rawValue)
                .accessibilityIdentifier("reader.directionCue")
                .onAppear {
                    nudged = false
                    guard !reduceMotion else { nudged = true; return }
                    withAnimation(.easeOut(duration: 0.6)) { nudged = true }
                }
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        // Fades when its time runs out; input takes it away at once.
        .animation(session.directionCueEndedByInput && !session.isDirectionCueVisible
                   ? nil : .easeInOut(duration: ReaderDirectionCuePolicy.fadeOut),
                   value: session.isDirectionCueVisible)
    }

    /// Starts a little behind and slides toward the way the book reads.
    private func nudgeOffset(_ cue: ReadingDirectionCue) -> CGSize {
        guard !nudged else { return .zero }
        switch cue {
        case .right: return CGSize(width: -Self.nudge, height: 0)
        case .left: return CGSize(width: Self.nudge, height: 0)
        case .down: return CGSize(width: 0, height: -Self.nudge)
        }
    }
}

/// Sees every press and touch in the reader's window without taking any:
/// its recognizer fails as soon as something begins, so the readers, the
/// focus engine and the other recognizers get the input as usual. Put it
/// in the reader's background; `onInput` runs once per press or touch.
struct ReaderInputWatcher: UIViewRepresentable {
    var onInput: () -> Void

    func makeUIView(context: Context) -> WatcherView {
        let view = WatcherView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: WatcherView, context: Context) {
        context.coordinator.onInput = onInput
    }

    static func dismantleUIView(_ view: WatcherView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(onInput: onInput) }

    final class WatcherView: UIView {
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
        var onInput: () -> Void
        private var recognizer: InputSeenRecognizer?

        init(onInput: @escaping () -> Void) {
            self.onInput = onInput
        }

        func attach(to window: UIWindow) {
            guard recognizer?.view !== window else { return }
            detach()
            let seen = InputSeenRecognizer { [weak self] in self?.onInput() }
            // Every remote button and every kind of touch (on tvOS a plain
            // recognizer may otherwise be offered none of the presses).
            let presses: [UIPress.PressType] = [.upArrow, .downArrow, .leftArrow, .rightArrow,
                                                .select, .menu, .playPause]
            seen.allowedPressTypes = presses.map { NSNumber(value: $0.rawValue) }
            seen.allowedTouchTypes = [UITouch.TouchType.direct, .indirect]
                .map { NSNumber(value: $0.rawValue) }
            seen.cancelsTouchesInView = false
            seen.delaysTouchesBegan = false
            seen.delaysTouchesEnded = false
            seen.delegate = self
            window.addGestureRecognizer(seen)
            recognizer = seen
        }

        func detach() {
            if let recognizer { recognizer.view?.removeGestureRecognizer(recognizer) }
            recognizer = nil
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive press: UIPress) -> Bool {
            // Noted here and declined, so the recognizer never takes part.
            onInput()
            return false
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            onInput()
            // Only noted: the recognizer never takes part in the touch, so
            // nothing about how the reader handles it changes.
            return false
        }
    }

    /// Reports the start of any press or touch, then fails at once, so it
    /// never recognizes and never holds anything back.
    final class InputSeenRecognizer: UIGestureRecognizer {
        private let seen: () -> Void

        init(seen: @escaping () -> Void) {
            self.seen = seen
            super.init(target: nil, action: nil)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            seen()
            state = .failed
        }

        override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
            seen()
            state = .failed
        }
    }
}
