import Foundation

/// The paged reader's swipe to turn on touch screens (John, 2026-12-05,
/// "like Photos"): the spread follows the finger with the next one right
/// beside it, picture edge to picture edge with no gap when the art runs
/// across the edge (John, 2026-12-06: "complete seamless"; 2026-12-13: not
/// across a blank margin, `joins`), a swipe can start as soon as the finger moves,
/// and a page still sliding in can be caught by the next touch, so pages
/// flip as fast as the finger swipes. The app drives the slide with
/// `SwipeSpring`; these are the rules it follows.
public enum PageSwipe {
    /// How far (points) a finger moves before the page follows it: about a
    /// millimetre, the same small start the swipe down to close has. The
    /// travel isn't lost: the page jumps to the finger when it starts.
    public static let startDistance = 6.0

    /// From one spread's place to the next one's when both fill their
    /// screen: one screen width, so the spread sliding in touches the one
    /// sliding out.
    public static func pitch(width: Double) -> Double {
        max(0, width)
    }

    /// From one spread's place to its neighbor's on `side` so the pictures
    /// themselves touch, not the screens around them: a page narrower than
    /// the screen (Fit Height, an iPad, a phone sideways) brings its
    /// neighbor in against its own edge, with none of the black beside
    /// either page between them (John, 2026-12-06: "complete seamless").
    /// `current` and `neighbor` are where each spread's picture is drawn
    /// across its screen (points from the screen's left edge). Never less
    /// than a point, so a turn always moves.
    public static func pitch(toward side: ScreenDirection, current: ClosedRange<Double>,
                             neighbor: ClosedRange<Double>) -> Double {
        let pitch = side == .right ? current.upperBound - neighbor.lowerBound
                                   : neighbor.upperBound - current.lowerBound
        return pitch.isFinite ? max(1, pitch) : 1
    }

    /// Whether the neighbor joins the current spread picture to picture
    /// (`pitch(toward:current:neighbor:)`) or screen to screen
    /// (`pitch(width:)`), keeping the space beside each page (John,
    /// 2026-12-13: "keep the seamlessness only when two pages side by side
    /// are connected on the edge"). They join only when both facing edges
    /// are art; a blank margin on either, or one not measured yet (nil),
    /// keeps the space.
    public static func joins(currentEdgeBlank: Bool?, neighborEdgeBlank: Bool?) -> Bool {
        currentEdgeBlank == false && neighborEdgeBlank == false
    }

    /// Where the neighbor brought in by a swipe is drawn: to the right of
    /// the current spread while it moves left (`offset` < 0), else to the
    /// left, one `pitch` away.
    public static func neighborX(offset: Double, pitch: Double) -> Double {
        offset < 0 ? offset + pitch : offset - pitch
    }

    public static func neighborX(offset: Double, width: Double) -> Double {
        neighborX(offset: offset, pitch: pitch(width: width))
    }

    /// A swipe at a fold (`SpreadFold`) turns one page at the spine instead
    /// of sliding the spread: how each of the two spreads is drawn when the
    /// swipe has moved `offset` of a whole `width`. The page on the side the
    /// swipe brings in lifts and swings over the fold; past halfway its back
    /// is the new spread's page, which comes down on the other half.
    public static func leaf(offset: Double, width: Double) -> (current: SpreadLeaf, neighbor: SpreadLeaf)? {
        guard width > 0, let side = showing(offset: offset) else { return nil }
        let done = min(1, abs(offset) / width)
        // The right page swings toward the reader at negative angles.
        let sign: Double = side == .right ? -1 : 1
        let other: ScreenDirection = side == .right ? .left : .right
        let lifting = done < 0.5
        return (SpreadLeaf(side: side, degrees: lifting ? sign * 180 * done : nil, isOnTop: lifting),
                SpreadLeaf(side: other, degrees: lifting ? nil : -sign * 180 * (1 - done), isOnTop: !lifting))
    }

    /// The side the neighbor on screen comes from: dragging left brings in
    /// what's on the right, like pressing right. Nil at rest.
    public static func showing(offset: Double) -> ScreenDirection? {
        if offset < 0 { return .right }
        if offset > 0 { return .left }
        return nil
    }

    /// The offset a turn toward `direction` slides the current spread to:
    /// where the neighbor, `pitch` away, is at its own place.
    public static func target(_ direction: ScreenDirection, pitch: Double) -> Double {
        direction == .right ? -pitch : pitch
    }

    public static func target(_ direction: ScreenDirection, width: Double) -> Double {
        target(direction, pitch: pitch(width: width))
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
    /// - Otherwise a page past `ReaderTouch.swipeDistance` of the width
    ///   turns toward the neighbor on screen, if this finger pulled it that
    ///   way: a spread caught on its way in and let go, or helped along,
    ///   lands, whatever is left of its slide.
    public static func release(offset: Double, dx: Double, velocity: Double, width: Double) -> ScreenDirection? {
        guard width > 0, offset.isFinite, dx.isFinite, velocity.isFinite else { return nil }
        if abs(velocity) >= ReaderTouch.swipeVelocity {
            let flung: ScreenDirection = velocity < 0 ? .right : .left
            if abs(dx) > 20, (dx < 0) == (velocity < 0) { return flung }
            if let showing = showing(offset: offset), showing != flung { return nil }
        }
        guard abs(offset) >= width * ReaderTouch.swipeDistance, (offset < 0 ? -dx : dx) > 20 else { return nil }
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
    /// the old one. Either way nothing moves on screen. `pitch` is how far
    /// the pending neighbor sits from the current spread.
    public static func interrupt(offset: Double, pending: ScreenDirection?,
                                 pitch: Double) -> (turn: ScreenDirection?, offset: Double) {
        guard let pending, pitch > 0, pitch.isFinite, offset.isFinite else {
            return (nil, offset.isFinite ? offset : 0)
        }
        let target = target(pending, pitch: pitch)
        let remaining = offset - target
        guard abs(remaining) < abs(offset) else { return (nil, offset) }
        return (pending, remaining)
    }

    public static func interrupt(offset: Double, pending: ScreenDirection?,
                                 width: Double) -> (turn: ScreenDirection?, offset: Double) {
        interrupt(offset: offset, pending: pending, pitch: pitch(width: width))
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

/// One spread of a page turning at the spine (`PageSwipe.leaf`).
public struct SpreadLeaf: Hashable, Sendable {
    /// Which of its pages is the turning one.
    public var side: ScreenDirection
    /// How far that page is swung around the fold; nil while its other face
    /// shows instead.
    public var degrees: Double?
    /// Drawn over the other spread.
    public var isOnTop: Bool

    /// Whether the page at `frame` in a spread `width` wide is the turning
    /// one. By its middle: whole pixels can put its edge just past the fold.
    public func turns(_ frame: PageFrame, width: Double) -> Bool {
        (side == .right) == (frame.x + frame.width / 2 >= width / 2)
    }
}
