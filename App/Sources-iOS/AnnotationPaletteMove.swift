import SwiftUI
import UIKit

// Moving the annotation palette (docs/ANNOTATIONS.md): touch and hold
// anywhere on it, then drag (John, 2026-12-05: no handle). A UIKit long
// press on the window, not a SwiftUI gesture on the palette, because:
// - it starts the moment the hold is long enough, with the finger still,
//   so the palette never jumps to catch up with a finger that already
//   moved (what a drag with a minimum distance does);
// - once it starts it cancels the touch for everything else under the
//   finger (the tool buttons, the Layers menu, the two-finger undo tap),
//   so dropping the palette never also taps the button under the finger;
// - SwiftUI gives a button's own gesture priority over a drag on its
//   parent, so a drag that began on a button only moved the palette when
//   the finger lifted.

/// The long press itself. `frame` is the palette's frame in `area`'s
/// coordinates; only touches that begin inside it are taken.
@MainActor
final class AnnotationPaletteMoveGesture: NSObject, UIGestureRecognizerDelegate {
    /// `InkUndoGestures` lets this one run without waiting for its taps.
    static let name = "reader.annotations.paletteMove"
    /// Long enough that a tap or a tool button's press never moves the
    /// palette, short enough to feel like picking it up.
    static let holdDuration: TimeInterval = 0.25

    private let recognizer = UILongPressGestureRecognizer()
    private weak var window: UIWindow?
    weak var area: UIView?
    var frame: CGRect = .zero
    var onBegan: () -> Void = {}
    /// The finger's travel since the hold began, in points.
    var onMoved: (CGSize) -> Void = { _ in }
    /// Whether the finger moved the palette at all; a hold that never
    /// moved is a hold, not a move (the collapsed button's settings).
    var onEnded: (_ moved: Bool) -> Void = { _ in }

    private var start: CGPoint = .zero
    private var moved = false
    private weak var touch: UITouch?
    private let feedback = UIImpactFeedbackGenerator(style: .light)

    override init() {
        super.init()
        recognizer.name = Self.name
        recognizer.minimumPressDuration = Self.holdDuration
        // A finger resting on glass drifts a little before the hold counts.
        recognizer.allowableMovement = 10
        recognizer.cancelsTouchesInView = true
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        recognizer.addTarget(self, action: #selector(changed(_:)))
    }

    func install(on window: UIWindow?) {
        guard window !== self.window else { return }
        recognizer.view?.removeGestureRecognizer(recognizer)
        window?.addGestureRecognizer(recognizer)
        self.window = window
    }

    @objc private func changed(_ recognizer: UILongPressGestureRecognizer) {
        guard let area else { return }
        let point = recognizer.location(in: area)
        switch recognizer.state {
        case .began:
            start = point
            moved = false
            cancelOthers()
            feedback.impactOccurred()
            onBegan()
        case .changed:
            if hypot(point.x - start.x, point.y - start.y) > 4 { moved = true }
            onMoved(CGSize(width: point.x - start.x, height: point.y - start.y))
        case .ended, .cancelled, .failed:
            onEnded(moved)
        default:
            break
        }
    }

    /// Ends every other gesture and control tracking this touch, so the
    /// button under the finger doesn't fire when the palette is dropped.
    private func cancelOthers() {
        feedback.prepare()
        for other in touch?.gestureRecognizers ?? [] where other !== recognizer && other.isEnabled {
            other.isEnabled = false
            other.isEnabled = true
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let area, area.window != nil, !frame.isEmpty,
              frame.contains(touch.location(in: area)), !isCovered(area) else { return false }
        self.touch = touch
        feedback.prepare()
        return true
    }

    /// A popover (a tool's settings) or a sheet is up over the palette:
    /// a touch there is for it.
    private func isCovered(_ view: UIView) -> Bool {
        var responder: UIResponder? = view
        while let next = responder?.next {
            if let controller = next as? UIViewController { return controller.presentedViewController != nil }
            responder = next
        }
        return false
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Puts `AnnotationPaletteMoveGesture` on the window while it is in one.
/// Fills the palette's area (for coordinates) and never takes a touch.
struct AnnotationPaletteMoveInstaller: UIViewRepresentable {
    let frame: CGRect
    let onBegan: () -> Void
    let onMoved: (CGSize) -> Void
    let onEnded: (_ moved: Bool) -> Void

    func makeCoordinator() -> AnnotationPaletteMoveGesture { AnnotationPaletteMoveGesture() }

    func makeUIView(context: Context) -> WindowWatcher {
        let view = WindowWatcher()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        let gesture = context.coordinator
        gesture.area = view
        view.onWindow = { [weak gesture] window in gesture?.install(on: window) }
        return view
    }

    func updateUIView(_ view: WindowWatcher, context: Context) {
        let gesture = context.coordinator
        gesture.frame = frame
        gesture.onBegan = onBegan
        gesture.onMoved = onMoved
        gesture.onEnded = onEnded
        gesture.install(on: view.window)
    }

    static func dismantleUIView(_ view: WindowWatcher, coordinator: AnnotationPaletteMoveGesture) {
        coordinator.install(on: nil)
    }

    final class WindowWatcher: UIView {
        var onWindow: (UIWindow?) -> Void = { _ in }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            onWindow(window)
        }
    }
}
