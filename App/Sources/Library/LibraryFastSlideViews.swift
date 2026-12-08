#if os(tvOS)
import SwiftUI
import UIKit
import MangaCore

/// Apple TV: notices Down or Up held on the remote for
/// `LibraryFastSlide.holdDelay` seconds, and when it's let go. The arrow
/// presses still reach the focus engine as usual; this only listens (a
/// long-press recognizer on the window that never cancels the presses).
struct FastSlideCatcher: UIViewRepresentable {
    var isEnabled: Bool
    /// +1 Down held, -1 Up held, 0 let go.
    var onChange: (Int) -> Void

    func makeUIView(context: Context) -> CatcherView {
        let view = CatcherView()
        view.isUserInteractionEnabled = false
        view.isAccessibilityElement = false
        return view
    }

    func updateUIView(_ view: CatcherView, context: Context) {
        view.onChange = onChange
        view.isEnabled = isEnabled
    }

    static func dismantleUIView(_ view: CatcherView, coordinator: ()) {
        view.detach()
    }

    final class CatcherView: UIView, UIGestureRecognizerDelegate {
        var onChange: (Int) -> Void = { _ in }
        var isEnabled = true {
            didSet {
                guard isEnabled != oldValue else { return }
                recognizers.forEach { $0.isEnabled = isEnabled }
                if !isEnabled, sliding { sliding = false; onChange(0) }
            }
        }
        private var recognizers: [UILongPressGestureRecognizer] = []
        private var sliding = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            detach()
            guard let window else { return }
            for press in [UIPress.PressType.downArrow, .upArrow] {
                let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(handle(_:)))
                recognizer.allowedPressTypes = [NSNumber(value: press.rawValue)]
                recognizer.allowedTouchTypes = []
                recognizer.minimumPressDuration = LibraryFastSlide.holdDelay
                // Only listens: the presses still move focus as usual.
                recognizer.cancelsTouchesInView = false
                recognizer.delaysTouchesBegan = false
                recognizer.delaysTouchesEnded = false
                recognizer.delegate = self
                recognizer.isEnabled = isEnabled
                window.addGestureRecognizer(recognizer)
                recognizers.append(recognizer)
            }
        }

        func detach() {
            recognizers.forEach { $0.view?.removeGestureRecognizer($0) }
            recognizers = []
            if sliding { sliding = false; onChange(0) }
        }

        @objc private func handle(_ recognizer: UILongPressGestureRecognizer) {
            let down = recognizer.allowedPressTypes.first?.intValue == UIPress.PressType.downArrow.rawValue
            switch recognizer.state {
            case .began:
                sliding = true
                onChange(down ? 1 : -1)
            case .ended, .cancelled, .failed:
                guard sliding else { return }
                sliding = false
                onChange(0)
            default:
                break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}

/// "Fast Scroll" at the bottom of the library while it slides: information,
/// not a button (a flat plate like the reader's pills).
struct FastSlideBadge: View {
    let direction: Int

    var body: some View {
        Label("Fast Scroll", panelImage: direction > 0 ? "chevron.down" : "chevron.up")
            .textStyle(.caption)
            .padding(.horizontal, 20) // margin-ok: inside the badge
            .padding(.vertical, 8)
            .infoPlate(in: Capsule())
            .padding(.bottom, ReaderPill.bottomInset)
            .allowsHitTesting(false)
            .accessibilityElement(children: .ignore)
            .accessibilityIdentifier("library.fastSlide")
            .accessibilityLabel("Fast Scroll")
    }
}
#endif
