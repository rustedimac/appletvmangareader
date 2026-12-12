import Foundation

/// The 。 ring's finishing motions (docs/DESIGN_GUIDE.md "Chapter finished"):
/// what the ring, its dots and its ticks look like at a moment of the
/// motion. Every length is in points for the 40 pt ring and scales with
/// the ring's size, so the line stays 14/72 of the width.
///
/// - **Chapter finished:** the ring draws clockwise from 12 o'clock in
///   700 ms (cubic ease in and out), then swells to about 1.08 and settles
///   in 420 ms (`1 + 0.18 · sin(πu) · e^(−2u)`, starting at 1.0 with no
///   jump), while 5 to 9 dots scatter from its edge and fade.
/// - **Series finished:** the same draw and swell, then eight fixed ticks,
///   one every 45° from 12 o'clock, fly 4 pt outward and fade over 520 ms.
///   Nothing is random.
///
/// One soft haptic lands at 700 ms, the frame the ring closes. With Reduce
/// Motion the ring is drawn whole from the start and nothing moves.
public enum CompletionMotion {
    public enum Kind: Sendable, Equatable {
        /// A chapter ends: the ring and scattered dots.
        case chapter
        /// The last chapter ends: the ring and eight ticks.
        case series
    }

    // MARK: Ring (40 pt drawing)

    /// The drawing's size; every other length is in the same units.
    public static let diameter: Double = 40
    /// Radius of the line's centre.
    public static let ringRadius: Double = 16.1
    /// The line: 14/72 of the ring's outer width.
    public static let lineWidth: Double = 7.8

    // MARK: Timing (seconds)

    /// The arc draws all the way round.
    public static let drawDuration: Double = 0.7
    /// The swell after the arc closes.
    public static let swellDuration: Double = 0.42
    /// Dots and ticks fly and fade for at most this long after landing.
    public static let scatterDuration: Double = 0.52
    /// Slack after the last dot so it fades fully.
    public static let tail: Double = 0.09
    /// When the haptic fires: the frame the ring closes and lands.
    public static var landing: Double { drawDuration }
    /// The whole motion, after which the ring stands still.
    public static var total: Double { drawDuration + scatterDuration + tail }

    /// Cubic ease in and out: slow start, fast middle, slow stop.
    public static func ease(_ t: Double) -> Double {
        let t = min(max(t, 0), 1)
        return t < 0.5 ? 4 * t * t * t : 1 - pow(-2 * t + 2, 3) / 2
    }

    /// How much of the ring is drawn, 0 to 1, at `time` seconds.
    public static func drawn(at time: Double) -> Double {
        time >= drawDuration ? 1 : ease(time / drawDuration)
    }

    /// The ring's scale at `time`: 1 while it draws, then the swell.
    public static func scale(at time: Double) -> Double {
        guard time > drawDuration else { return 1 }
        let u = min((time - drawDuration) / swellDuration, 1)
        guard u < 1 else { return 1 }
        return 1 + 0.18 * sin(Double.pi * u) * exp(-2 * u)
    }

    /// The motion is over (Reduce Motion is always over).
    public static func isFinished(at time: Double) -> Bool { time >= total }

    // MARK: Dots (chapter finished)

    /// One dot of the scatter, in the 40 pt drawing's units.
    public struct Dot: Equatable, Sendable {
        /// Direction from the centre, radians clockwise from 3 o'clock.
        public var angle: Double
        public var radius: Double
        /// How far it travels beyond the ring's edge.
        public var travel: Double
        /// After landing, before it sets off (seconds).
        public var delay: Double
        /// How long it flies and fades (seconds).
        public var life: Double

        /// Where it is and how opaque, at `time` seconds into the motion;
        /// nil before it starts.
        public func state(at time: Double) -> (distance: Double, opacity: Double)? {
            let u = min(max((time - CompletionMotion.drawDuration - delay) / life, 0), 1)
            guard u > 0 else { return nil }
            let p = 1 - pow(1 - u, 3)
            return (21.5 + travel * p, 1 - u)
        }
    }

    /// 5 to 9 dots at uneven angles, a different scatter each time. Tests
    /// pass a seeded generator so screenshots hold still.
    public static func dots<G: RandomNumberGenerator>(using generator: inout G) -> [Dot] {
        let count = Int.random(in: 5...9, using: &generator)
        let base = Double.random(in: 0..<(2 * .pi), using: &generator)
        return (0..<count).map { k in
            Dot(angle: base + Double(k) / Double(count) * 2 * .pi + Double.random(in: -0.35...0.35, using: &generator),
                radius: Double.random(in: 0.9...1.5, using: &generator),
                travel: Double.random(in: 4...9, using: &generator),
                delay: Double.random(in: 0...0.07, using: &generator),
                life: Double.random(in: 0.38...0.52, using: &generator))
        }
    }

    // MARK: Ticks (series finished)

    /// Eight ticks, one every 45°.
    public static let tickCount = 8
    /// Each tick's width (square ends).
    public static let tickWidth: Double = 2.2

    /// Tick `index`'s direction: 12 o'clock first, then clockwise.
    public static func tickAngle(_ index: Int) -> Double {
        -Double.pi / 2 + Double(index) / Double(tickCount) * 2 * .pi
    }

    /// The ticks' inner and outer ends (distance from the centre) and their
    /// opacity at `time`; nil before landing and once they have faded.
    public static func ticks(at time: Double) -> (inner: Double, outer: Double, opacity: Double)? {
        let u = min(max((time - drawDuration) / scatterDuration, 0), 1)
        guard u > 0, u < 1 else { return nil }
        let p = 1 - pow(1 - u, 3)
        return (22 + 4 * p, 27 + 4 * p, 1 - u)
    }
}

/// A small seedable generator (SplitMix64), so a test can ask for the same
/// scatter every time.
public struct SeededGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    public init(seed: UInt64) { state = seed }

    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
