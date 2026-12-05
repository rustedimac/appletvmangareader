import Foundation

/// The paged reader's swipe to turn on touch screens (John, 2026-12-05,
/// "like Photos"): the spread follows the finger with the next one beside
/// it across a small gap, a swipe can start as soon as the finger moves,
/// and a page still sliding in can be caught by the next touch, so pages
/// flip as fast as the finger swipes. The app drives the slide with
/// `SwipeSpring`; these are the rules it follows.
public enum PageSwipe {
    /// How far (points) a finger moves before the page follows it: about a
    /// millimetre, the same small start the swipe down to close has. The
    /// travel isn't lost: the page jumps to the finger when it starts.
    public static let startDistance = 6.0

    /// The gap (points) between the spread sliding out and the one sliding
    /// in. The reader's background shows through it. One width on every
    /// device and orientation, like the gap between photos in Photos.
    public static let gap = 20.0

    /// From one spread's place to the next one's: a screen and the gap.
    public static func pitch(width: Double) -> Double {
        max(0, width) + gap
    }

    /// Where the neighbor brought in by a swipe is drawn: to the right of
    /// the current spread while it moves left (`offset` < 0), else to the
    /// left, one `pitch` away.
    public static func neighborX(offset: Double, width: Double) -> Double {
        offset < 0 ? offset + pitch(width: width) : offset - pitch(width: width)
    }

    /// The side the neighbor on screen comes from: dragging left brings in
    /// what's on the right, like pressing right. Nil at rest.
    public static func showing(offset: Double) -> ScreenDirection? {
        if offset < 0 { return .right }
        if offset > 0 { return .left }
        return nil
    }

    /// The offset a turn toward `direction` slides the current spread to.
    public static func target(_ direction: ScreenDirection, width: Double) -> Double {
        direction == .right ? -pitch(width: width) : pitch(width: width)
    }

    /// Where a swipe goes when the finger lifts: the direction to turn, or
    /// nil to slide back. `offset` is where the spread is drawn, `dx` how
    /// far this finger travelled, `velocity` its speed (points per second,
    /// negative leftward).
    ///
    /// - A flick (`ReaderTouch.swipeVelocity` or faster) that travelled
    ///   more than 20 points goes the way it was flung, even from a page
    ///   still sliding the other way: that's the next flick of a quick run.
    /// - A flick back toward rest cancels, however far the page was pulled.
    /// - Otherwise a page pulled past `ReaderTouch.swipeDistance` of the
    ///   width turns toward the neighbor on screen.
    public static func release(offset: Double, dx: Double, velocity: Double, width: Double) -> ScreenDirection? {
        guard width > 0, offset.isFinite, dx.isFinite, velocity.isFinite else { return nil }
        if abs(velocity) >= ReaderTouch.swipeVelocity {
            let flung: ScreenDirection = velocity < 0 ? .right : .left
            if abs(dx) > 20, (dx < 0) == (velocity < 0) { return flung }
            if let showing = showing(offset: offset), showing != flung { return nil }
        }
        guard abs(offset) >= width * ReaderTouch.swipeDistance else { return nil }
        return showing(offset: offset)
    }

    /// The tap gesture also reports a finger that dragged the page and
    /// lifted, late when the double-tap zones hold it back. Such a release
    /// isn't a tap: it would turn again or toggle the bars (CI,
    /// 2026-12-05). A tap is a drag's release when it lands within
    /// `releaseRadius` (points) of where that drag started or ended, up to
    /// `releaseWindow` seconds after the finger lifted. A new tap anywhere
    /// else, or later, counts.
    public static func isDragRelease(tapX: Double, tapY: Double, dragPoints: [(x: Double, y: Double)],
                                     secondsSinceDrag: Double) -> Bool {
        guard secondsSinceDrag.isFinite, secondsSinceDrag >= 0, secondsSinceDrag < releaseWindow else { return false }
        return dragPoints.contains { hypot($0.x - tapX, $0.y - tapY) <= releaseRadius }
    }

    public static let releaseRadius = 30.0
    public static let releaseWindow = 0.6

    /// A finger caught a spread still sliding (`pending` is the turn it was
    /// sliding toward, nil when sliding back). If the incoming spread is
    /// nearer its place than the old one is, the turn happens now and the
    /// finger holds the new spread where it is drawn (`offset` measured from
    /// the new spread); otherwise the turn is dropped and the finger holds
    /// the old one. Either way nothing moves on screen.
    public static func interrupt(offset: Double, pending: ScreenDirection?,
                                 width: Double) -> (turn: ScreenDirection?, offset: Double) {
        guard let pending, width > 0, offset.isFinite else { return (nil, offset.isFinite ? offset : 0) }
        let target = target(pending, width: width)
        let remaining = offset - target
        guard abs(remaining) < abs(offset) else { return (nil, offset) }
        return (pending, remaining)
    }
}

/// A critically damped spring that slides a swiped spread to its place
/// (no bounce, like SwiftUI's `.spring(duration: 0.3, bounce: 0)`), stepped
/// by the app's display link so the position is known at every frame and a
/// touch can stop it anywhere. The finger's speed carries into the slide,
/// but never so much that the spread passes its place and comes back.
public struct SwipeSpring: Equatable, Sendable {
    public private(set) var position: Double
    public private(set) var velocity: Double
    public let target: Double

    /// Seconds for the slide: the spring's period, as SwiftUI counts it.
    public static let response = 0.3
    static let omega = 2 * Double.pi / response

    public init(position: Double, velocity: Double, target: Double) {
        let position = position.isFinite ? position : target
        var velocity = velocity.isFinite ? velocity : 0
        // Toward the target faster than the spring alone would go
        // overshoots it: cap the speed there (the slide then eases out from
        // the finger's own speed or less).
        let away = position - target
        if away != 0, (velocity < 0) == (away > 0), abs(velocity) > Self.omega * abs(away) {
            velocity = -Self.omega * away
        }
        self.position = position
        self.velocity = velocity
        self.target = target
    }

    /// At its place (within half a point, nearly still).
    public var isAtRest: Bool { position == target }

    /// Moves `dt` seconds on. Snaps to the target once within half a point
    /// and slower than 10 points per second; returns whether it's at rest.
    @discardableResult
    public mutating func advance(_ dt: Double) -> Bool {
        guard !isAtRest else { return true }
        let t = max(0, dt.isFinite ? dt : 0)
        let omega = Self.omega
        let x0 = position - target
        let b = velocity + omega * x0
        let decay = exp(-omega * t)
        let x = (x0 + b * t) * decay
        let v = (velocity - omega * b * t) * decay
        if abs(x) < 0.5, abs(v) < 10 {
            position = target
            velocity = 0
            return true
        }
        position = target + x
        velocity = v
        return false
    }
}
