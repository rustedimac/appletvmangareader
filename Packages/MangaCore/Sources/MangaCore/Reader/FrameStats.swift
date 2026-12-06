import Foundation

/// Frame timing for the reader's frame-rate meter (docs/PERFORMANCE.md).
///
/// Fed one display-link callback at a time while the strip moves. A frame
/// counts as a hitch when it arrives more than half a frame late; the
/// hitch time is how long the screen showed a stale frame. The headline
/// number is Apple's *hitch time ratio*: milliseconds of hitches per second
/// of motion. Under 5 ms/s reads as smooth, 5 to 10 is noticeable, and over
/// 10 feels choppy.
public struct FrameStats: Equatable, Sendable {
    /// Frames shown while moving.
    public private(set) var frames = 0
    /// Frames that came late.
    public private(set) var hitches = 0
    /// Frames the screen skipped (a 3-frame-long gap is 2 dropped).
    public private(set) var droppedFrames = 0
    /// Seconds of motion measured.
    public private(set) var movingTime: Double = 0
    /// Seconds the screen waited on late frames.
    public private(set) var hitchTime: Double = 0
    /// Longest gap between two frames, in seconds.
    public private(set) var worstInterval: Double = 0
    /// Shortest frame duration seen, in seconds: the refresh rate the
    /// display actually ran at (1/120 on ProMotion when it's allowed to).
    public private(set) var shortestDuration: Double = 0

    public init() {}

    /// Adds one frame: `interval` is the time since the previous frame and
    /// `duration` the display's frame duration at the time (both seconds).
    public mutating func add(interval: Double, duration: Double) {
        guard interval > 0, duration > 0 else { return }
        // A long gap is the strip starting to move again, not a hitch.
        guard interval < 0.5 else { return }
        frames += 1
        movingTime += interval
        worstInterval = max(worstInterval, interval)
        shortestDuration = shortestDuration == 0 ? duration : min(shortestDuration, duration)
        if interval > duration * 1.5 {
            hitches += 1
            hitchTime += interval - duration
            droppedFrames += max(1, Int((interval / duration).rounded()) - 1)
        }
    }

    /// Milliseconds of hitches per second of motion.
    public var hitchRatio: Double { movingTime > 0 ? hitchTime * 1000 / movingTime : 0 }

    /// Average frames per second while moving.
    public var fps: Double { movingTime > 0 ? Double(frames) / movingTime : 0 }

    /// The refresh rate the display ran at, rounded (60, 120...).
    public var refreshRate: Int { shortestDuration > 0 ? Int((1 / shortestDuration).rounded()) : 0 }

    public enum Rating: String, Sendable { case smooth, noticeable, choppy }

    public var rating: Rating {
        switch hitchRatio {
        case ..<5: return .smooth
        case ..<10: return .noticeable
        default: return .choppy
        }
    }

    /// "120 Hz · 118 fps · 1.2 ms/s hitches · 3 dropped" for the meter.
    public var summary: String {
        String(format: "%ld Hz · %.0f fps · %.1f ms/s hitches · %ld dropped",
               refreshRate, fps, hitchRatio, droppedFrames)
    }

    /// Machine-readable for UI tests: "frames=… fps=… hz=… hitch=… dropped=… worst=…".
    public var report: String {
        String(format: "frames=%ld fps=%.1f hz=%ld hitch=%.2f dropped=%ld worstms=%.1f",
               frames, fps, refreshRate, hitchRatio, droppedFrames, worstInterval * 1000)
    }
}
