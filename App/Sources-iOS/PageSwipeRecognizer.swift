import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import QuartzCore
import MangaCore

// The paged reader's one-finger drag on iPhone and iPad (MangaCore
// `PageSwipe` has the rules). John, 2026-12-05: the page started following
// only after 3-5 mm, a swipe couldn't start until the last slide had ended,
// and fast swipes showed a black blank and ghosted pages. Two pieces:
//
// - `PageSwipeRecognizer`, a UIKit recognizer instead of SwiftUI's
//   `DragGesture(minimumDistance: 12)`: it starts after
//   `PageSwipe.startDistance` and reports the moment a finger touches
//   down, so a sliding page stops under it at once.
// - `SwipeSettler`, which slides the page to its place frame by frame on a
//   display link (MangaCore `SwipeSpring`), instead of `withAnimation`,
//   whose in-between positions SwiftUI never reveals: a touch can stop it
//   anywhere and carry on from exactly what's on screen.

/// One finger dragging on the page. Recognizes alongside the reader's
/// other gestures (taps, double-tap zones, the window pinch) and never
/// cancels their touches. Extra fingers are ignored: the window pinch
/// takes two-finger gestures.
struct PageSwipeRecognizer: UIGestureRecognizerRepresentable {
    struct Value {
        /// Since the finger touched down, in window points (the reader
        /// itself moves during a swipe down to close).
        var translation: CGSize
        /// Where the finger touched down, in the modified view's space.
        var startLocation: CGPoint
        /// Points per second, from the last few moves.
        var velocity: CGSize
        /// The system took the drag away (a call, Control Center).
        var isCancelled: Bool
    }

    var isEnabled: Bool
    /// A finger touched down (before it's known to be a drag).
    var touchDown: () -> Void
    /// The finger lifted without dragging.
    var touchUp: () -> Void
    /// The drag started or moved.
    var changed: (Value) -> Void
    /// The finger lifted, or the drag was cancelled.
    var ended: (Value) -> Void

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> SwipePanRecognizer {
        let recognizer = SwipePanRecognizer()
        recognizer.delegate = context.coordinator
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesEnded = false
        let coordinator = context.coordinator
        recognizer.onTouchDown = { [weak coordinator] in coordinator?.parent?.touchDown() }
        recognizer.onTouchUp = { [weak coordinator] in coordinator?.parent?.touchUp() }
        return recognizer
    }

    func updateUIGestureRecognizer(_ recognizer: SwipePanRecognizer, context: Context) {
        context.coordinator.parent = self
        recognizer.isEnabled = isEnabled
    }

    func handleUIGestureRecognizerAction(_ recognizer: SwipePanRecognizer, context: Context) {
        let local = context.converter.localLocation
        let translation = recognizer.translation
        let value = Value(translation: translation,
                          startLocation: CGPoint(x: local.x - translation.width, y: local.y - translation.height),
                          velocity: recognizer.velocity, isCancelled: recognizer.state == .cancelled)
        switch recognizer.state {
        case .began, .changed: changed(value)
        case .ended, .cancelled: ended(value)
        default: break
        }
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: PageSwipeRecognizer?

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

/// Tracks the first finger down; begins once it has moved
/// `PageSwipe.startDistance` points.
final class SwipePanRecognizer: UIGestureRecognizer {
    var onTouchDown: (() -> Void)?
    var onTouchUp: (() -> Void)?
    private(set) var translation: CGSize = .zero
    private weak var tracked: UITouch?
    private var start: CGPoint = .zero
    private var samples: [(time: TimeInterval, point: CGPoint)] = []

    /// From the moves in the last 80 ms, so a finger that stopped before
    /// lifting lifts at rest.
    var velocity: CGSize {
        guard let last = samples.last,
              let first = samples.first(where: { last.time - $0.time <= 0.08 }) else { return .zero }
        let dt = last.time - first.time
        guard dt > 0.004 else { return .zero }
        return CGSize(width: (last.point.x - first.point.x) / dt, height: (last.point.y - first.point.y) / dt)
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard tracked == nil, let touch = touches.first else { return }
        tracked = touch
        start = touch.location(in: nil)
        translation = .zero
        samples = [(touch.timestamp, start)]
        onTouchDown?()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        record(touch)
        switch state {
        case .possible:
            if hypot(translation.width, translation.height) >= PageSwipe.startDistance { state = .began }
        case .began, .changed:
            state = .changed
        default:
            break
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        record(touch)
        if state == .possible {
            state = .failed
            onTouchUp?()
        } else {
            state = .ended
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = tracked, touches.contains(touch) else { return }
        if state == .possible {
            state = .failed
            onTouchUp?()
        } else {
            state = .cancelled
        }
    }

    override func reset() {
        super.reset()
        tracked = nil
        samples = []
        translation = .zero
    }

    private func record(_ touch: UITouch) {
        let point = touch.location(in: nil)
        translation = CGSize(width: point.x - start.x, height: point.y - start.y)
        samples.append((touch.timestamp, point))
        if samples.count > 12 { samples.removeFirst(samples.count - 12) }
    }
}

/// Slides a swiped spread to its place, one display frame at a time, up
/// to 120 Hz on ProMotion. `pause` stops it where it is (a finger touched
/// down) and `resume` carries on (the touch was only a tap); `stop` drops
/// it. The reader keeps the turn the slide is heading for in `pending`.
@MainActor
final class SwipeSettler {
    private var spring: SwipeSpring?
    private var link: CADisplayLink?
    private var lastTime: CFTimeInterval = 0
    private var frame: ((CGFloat) -> Void)?
    private var rest: (() -> Void)?
    /// The turn the slide ends in (nil: sliding back to rest).
    private(set) var pending: ScreenDirection?
    /// What was on screen when the slide began, so a turn made meanwhile
    /// (a tap, a key) isn't made twice.
    private(set) var from: PageNeighbor?
    private(set) var isPaused = false

    /// Sliding or paused mid-slide.
    var isActive: Bool { spring != nil }
    /// Points per second now (0 at rest).
    var velocity: Double { spring?.velocity ?? 0 }

    func start(_ spring: SwipeSpring, pending: ScreenDirection?, from: PageNeighbor?,
               frame: @escaping (CGFloat) -> Void, rest: @escaping () -> Void) {
        stop()
        self.spring = spring
        self.pending = pending
        self.from = from
        self.frame = frame
        self.rest = rest
        run()
    }

    /// Holds the spread where it is (velocity dropped).
    func pause() {
        guard let spring, !isPaused else { return }
        isPaused = true
        link?.invalidate()
        link = nil
        self.spring = SwipeSpring(position: spring.position, velocity: 0, target: spring.target)
    }

    /// Carries on to the same place from where it was held.
    func resume() {
        guard spring != nil, isPaused else { return }
        isPaused = false
        run()
    }

    func stop() {
        link?.invalidate()
        link = nil
        spring = nil
        pending = nil
        from = nil
        frame = nil
        rest = nil
        isPaused = false
    }

    private func run() {
        lastTime = CACurrentMediaTime()
        let link = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func tick(_ link: CADisplayLink) {
        guard var spring else { return }
        // Where it should be when this frame shows.
        let now = link.targetTimestamp
        let done = spring.advance(now - lastTime)
        lastTime = now
        self.spring = spring
        frame?(CGFloat(spring.position))
        if done {
            let rest = self.rest
            link.invalidate()
            self.link = nil
            rest?()
        }
    }

    /// The display link holds its target strongly; this holds the settler weakly.
    private final class Ticker: NSObject {
        weak var settler: SwipeSettler?
        init(_ settler: SwipeSettler) { self.settler = settler }
        @MainActor @objc func tick(_ link: CADisplayLink) {
            guard let settler else { link.invalidate(); return }
            settler.tick(link)
        }
    }
}
