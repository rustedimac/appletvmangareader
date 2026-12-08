import Foundation

/// Moves a position toward a target that can change at any moment, with
/// no jump in speed: a critically damped spring (the same curve as Unity's
/// `SmoothDamp`). The vertical reader's remote clicks, holds and Apple TV
/// touch-surface drags all chase one target with it, so a second click
/// mid-glide, a click turning into a hold, or uneven touch samples never
/// change the strip's speed from one frame to the next (John, 2026-12-08:
/// "it skips around as I scroll down both using touchpad and buttons").
public struct SmoothFollower: Equatable, Sendable {
    public var position: Double
    /// Points per second.
    public var velocity: Double
    /// Roughly how long the position takes to reach a target that stopped
    /// moving, in seconds.
    public var smoothTime: Double

    public init(position: Double, velocity: Double = 0, smoothTime: Double) {
        self.position = position
        self.velocity = velocity
        self.smoothTime = smoothTime
    }

    /// Advances by `dt` seconds toward `target`. Never overshoots a target
    /// it approaches.
    public mutating func step(toward target: Double, dt: Double) {
        guard dt > 0 else { return }
        let time = max(0.0001, smoothTime)
        let omega = 2 / time
        let x = omega * dt
        let decay = 1 / (1 + x + 0.48 * x * x + 0.235 * x * x * x)
        let change = position - target
        let temp = (velocity + omega * change) * dt
        velocity = (velocity - omega * temp) * decay
        var output = target + (change + temp) * decay
        // Coming from one side, never pass the target.
        if (target - position > 0) == (output > target) {
            output = target
            velocity = 0
        }
        position = output
    }

    /// Close enough to `target` to stop: under a quarter point away and
    /// slower than a few points a second.
    public func hasSettled(at target: Double) -> Bool {
        abs(position - target) < 0.25 && abs(velocity) < 6
    }

    /// Where to aim so the motion eases out from its current speed and stops
    /// without coming back: the spring's own stopping distance.
    public var stopTarget: Double { position + velocity * smoothTime / 2 }
}

/// Apple TV touch surface: what a lift-off leaves behind. A finger that
/// stops and lifts off rolls a little on the way up, and that roll moved
/// the strip and set off a small coast back, "like a rubber band" (John,
/// 2026-12-08). The last moments before lift-off are a dead zone: small
/// movement there is dropped, and the coast speed is measured just before.
public enum TouchRelease {
    /// One drag sample: seconds and the drag's travel so far, in points.
    public struct Sample: Equatable, Sendable {
        public var time: Double
        public var travel: Double
        public init(time: Double, travel: Double) {
            self.time = time
            self.travel = travel
        }
    }

    /// The final moments before lift-off that count as the lift itself.
    public static let liftWindow: Double = 0.07
    /// Movement within the lift window up to this much (touch points) is
    /// the finger rolling off, not a drag.
    public static let slipLimit: Double = 40
    /// How far back the coast speed is measured, before the lift window.
    public static let velocityWindow: Double = 0.1
    /// Slower than this (touch points per second) is a stop, not a flick.
    public static let minimumFlick: Double = 220

    public struct Result: Equatable, Sendable {
        /// Where the drag ends, in travel points.
        public var travel: Double
        /// Touch points per second to coast at; 0 for none.
        public var velocity: Double
    }

    /// Where a drag that ended with `samples` (oldest first) should leave
    /// the strip, and how fast it should coast from there.
    public static func resolve(_ samples: [Sample]) -> Result {
        guard let last = samples.last else { return Result(travel: 0, velocity: 0) }
        let cut = last.time - liftWindow
        let before = samples.filter { $0.time <= cut }
        guard let rest = before.last else {
            // A short tap-like drag: all of it is the lift.
            return Result(travel: abs(last.travel) <= slipLimit ? (samples.first?.travel ?? 0) : last.travel,
                          velocity: 0)
        }
        let slip = last.travel - rest.travel
        let travel = abs(slip) <= slipLimit ? rest.travel : last.travel
        // Speed over the window just before the lift.
        let windowStart = rest.time - velocityWindow
        let first = before.first { $0.time >= windowStart } ?? rest
        let span = rest.time - first.time
        var velocity = span > 0.01 ? (rest.travel - first.travel) / span : 0
        if abs(velocity) < minimumFlick { velocity = 0 }
        // A real flick carries on through the lift; use the end of it.
        if velocity != 0, abs(slip) > slipLimit { return Result(travel: last.travel, velocity: velocity) }
        return Result(travel: travel, velocity: velocity)
    }
}

/// Apple TV library grid, fast slide (John, 2026-12-08, "similar to how
/// Plex does"): holding Down (or Up) for a few seconds on any sort but a
/// title sort (that one has the A–Z index) slides through the grid row
/// after row, faster the longer it's held. Covers are what you go by, so
/// no numbers or letters.
public enum LibraryFastSlide {
    /// How long Down or Up must be held before the slide starts.
    public static let holdDelay: Double = 3
    /// Rows per second when the slide starts, and at full speed.
    public static let startRate: Double = 6
    public static let topRate: Double = 16
    /// Seconds from the start rate to the top one.
    public static let ramp: Double = 3

    /// Rows per second after sliding for `seconds`.
    public static func rowsPerSecond(slidingFor seconds: Double) -> Double {
        let t = min(1, max(0, seconds / ramp))
        return startRate + (topRate - startRate) * t
    }

    /// The item to focus after moving `rows` rows from `index` in a grid of
    /// `count` items and `columns` columns, keeping the column; nil when
    /// there's no such row yet (the end of what's loaded).
    public static func index(from index: Int, rows: Int, columns: Int, count: Int) -> Int? {
        guard columns > 0, count > 0, rows != 0 else { return nil }
        let target = index + rows * columns
        if target < 0 { return index >= columns ? index % columns : nil }
        if target < count { return target }
        // Into the last, shorter row: its last item, if it's a new row.
        let lastRowStart = (count - 1) / columns * columns
        return lastRowStart > index ? count - 1 : nil
    }

    /// Whether a sort offers the fast slide: every sort but title order.
    public static func isOffered(titleOrder: Bool) -> Bool { !titleOrder }
}
