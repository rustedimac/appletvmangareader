import SwiftUI
import UIKit

/// A two-finger pinch as UIKit reports it: the scale, the fingers' current
/// midpoint and how many fingers are down. SwiftUI's `MagnifyGesture` only
/// gives where the pinch started, so a picture couldn't follow the fingers
/// as they move; this lets the paged reader and the cover popup zoom into
/// the pinched spot and pan at the same time, like Photos (MangaCore
/// `PinchZoom` has the rules). It recognizes alongside the reader's other
/// gestures (the one-finger drag, taps).
struct PinchRecognizer: UIGestureRecognizerRepresentable {
    struct Value {
        /// Cumulative scale since the pinch began.
        var scale: CGFloat
        /// The fingers' midpoint in the modified view's own coordinates.
        var location: CGPoint
        var touches: Int
    }

    var isEnabled: Bool = true
    var began: (Value) -> Void
    var changed: (Value) -> Void
    /// The fingers lifted (or the pinch was cancelled).
    var ended: (Value) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let recognizer = UIPinchGestureRecognizer()
        recognizer.delegate = context.coordinator
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: UIPinchGestureRecognizer, context: Context) {
        let value = Value(scale: recognizer.scale, location: context.converter.localLocation,
                          touches: recognizer.numberOfTouches)
        switch recognizer.state {
        case .began: began(value)
        case .changed: changed(value)
        case .ended, .cancelled, .failed: ended(value)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
