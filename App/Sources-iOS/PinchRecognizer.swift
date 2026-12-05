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

/// The same pinch, but on the window, for a view whose children have
/// gestures of their own. SwiftUI's arbitration let the paged reader's
/// double-tap zones (all over the page once it's zoomed) win the touches,
/// so on iPhone and iPad mini a pinch out of a zoomed page never began.
/// On the window it sees every two-finger pinch while the reader is up;
/// the location is reported in this view's own coordinates (put it in a
/// `.background` the size of the reader). When it recognizes it cancels
/// the touches below it, so a pinch's fingers never also tap or swipe.
struct WindowPinch: UIViewRepresentable {
    var isEnabled: Bool
    var began: (PinchRecognizer.Value) -> Void
    var changed: (PinchRecognizer.Value) -> Void
    var ended: (PinchRecognizer.Value) -> Void

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.isUserInteractionEnabled = false
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ view: HostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.space = view
        context.coordinator.recognizer.isEnabled = isEnabled
    }

    static func dismantleUIView(_ view: HostView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class HostView: UIView {
        weak var coordinator: Coordinator?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.space = self
            if let window { coordinator?.attach(to: window) } else { coordinator?.detach() }
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: WindowPinch
        let recognizer = UIPinchGestureRecognizer()
        /// The view whose coordinates the location is reported in.
        weak var space: UIView?
        private weak var host: UIView?

        init(_ parent: WindowPinch) {
            self.parent = parent
            super.init()
            recognizer.addTarget(self, action: #selector(handle(_:)))
            recognizer.delegate = self
            recognizer.isEnabled = parent.isEnabled
        }

        func attach(to view: UIView) {
            guard host !== view else { return }
            detach()
            view.addGestureRecognizer(recognizer)
            host = view
        }

        func detach() {
            host?.removeGestureRecognizer(recognizer)
            host = nil
        }

        @objc private func handle(_ pinch: UIPinchGestureRecognizer) {
            let value = PinchRecognizer.Value(scale: pinch.scale, location: pinch.location(in: space),
                                              touches: pinch.numberOfTouches)
            switch pinch.state {
            case .began: parent.began(value)
            case .changed: parent.changed(value)
            case .ended, .cancelled, .failed: parent.ended(value)
            default: break
            }
        }

        /// Only touches inside the reader's frame. Sheets and panels over
        /// the reader are left alone by the reader's own guards (a pinch
        /// doesn't start while the options, Pages or Look Up are open).
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            guard let space, space.window != nil else { return false }
            return space.bounds.contains(touch.location(in: space))
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}
