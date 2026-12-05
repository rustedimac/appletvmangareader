import UIKit

/// Two-finger tap undoes, three-finger tap redoes, while annotating (as in
/// Procreate and GoodNotes), through the palette's history
/// (`ReaderAnnotations.undo()` / `redo()`). Installed on the window, so the
/// taps are caught wherever they land (on iPad a finger isn't the ink
/// canvas's). Every other gesture waits for these to fail, so a two-finger
/// tap never draws a dot, turns the page or zooms; a single finger fails
/// them at once by lifting or moving.
@MainActor
final class InkUndoGestures: NSObject, UIGestureRecognizerDelegate {
    private let twoFingers = UITapGestureRecognizer()
    private let threeFingers = UITapGestureRecognizer()
    private weak var window: UIWindow?
    private let onUndo: () -> Void
    private let onRedo: () -> Void

    init(onUndo: @escaping () -> Void, onRedo: @escaping () -> Void) {
        self.onUndo = onUndo
        self.onRedo = onRedo
        super.init()
        twoFingers.numberOfTouchesRequired = 2
        threeFingers.numberOfTouchesRequired = 3
        for (recognizer, action) in [(twoFingers, #selector(undoTap)), (threeFingers, #selector(redoTap))] {
            recognizer.addTarget(self, action: action)
            recognizer.delegate = self
            recognizer.name = "reader.inkUndo"
        }
    }

    /// On `window` while `active`, off otherwise.
    func update(window: UIWindow?, active: Bool) {
        let target = active ? window : nil
        guard target !== self.window else { return }
        for recognizer in [twoFingers, threeFingers] {
            recognizer.view?.removeGestureRecognizer(recognizer)
            target?.addGestureRecognizer(recognizer)
        }
        self.window = target
    }

    @objc private func undoTap() { onUndo() }
    @objc private func redoTap() { onRedo() }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        // The palette's hold-to-move must start on time, or the palette
        // jumps to catch up with the finger.
        other.name != "reader.inkUndo" && other.name != AnnotationPaletteMoveGesture.name
    }
}
