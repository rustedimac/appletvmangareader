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
    /// Times the reading position moved to another page while moving.
    public private(set) var pageChanges = 0
    /// Frames that came late right after a page change (the change's own
    /// frame or the next one): the work a page change sets off.
    public private(set) var pageChangeHitches = 0
    /// Longest gap between two frames right after a page change, in seconds.
    public private(set) var pageChangeWorst: Double = 0
    /// Frames still to come that count as right after a page change.
    private var pageChangeFrames = 0
    /// Frames whose movement differed sharply from the frame before: the
    /// strip changed speed in one frame, which reads as a skip even when no
    /// frame is late (a click restarting a glide, uneven touch samples).
    public private(set) var jumps = 0
    /// The previous frame's movement in points (0 when resting).
    private var lastStep: Double = 0
    /// Moving frames since the strip last rested.
    private var framesMoving = 0

    /// How many frames after a page change count towards it: the frame the
    /// change happened in can only come late at the next callback, and a
    /// SwiftUI update it starts may land one frame later.
    public static let framesPerPageChange = 2

    public init() {}

    /// The reading position moved to another page; the next frames are
    /// counted towards it (`pageChangeHitches`, `pageChangeWorst`).
    public mutating func notePageChange() {
        pageChanges += 1
        pageChangeFrames = Self.framesPerPageChange
    }

    /// Adds one frame: `interval` is the time since the previous frame and
    /// `duration` the display's frame duration at the time (both seconds).
    public mutating func add(interval: Double, duration: Double) {
        guard interval > 0, duration > 0 else { return }
        // A long gap is the strip starting to move again, not a hitch.
        guard interval < 0.5 else { pageChangeFrames = 0; return }
        let afterPageChange = pageChangeFrames > 0
        if afterPageChange {
            pageChangeFrames -= 1
            pageChangeWorst = max(pageChangeWorst, interval)
        }
        frames += 1
        movingTime += interval
        worstInterval = max(worstInterval, interval)
        shortestDuration = shortestDuration == 0 ? duration : min(shortestDuration, duration)
        if interval > duration * 1.5 {
            hitches += 1
            if afterPageChange { pageChangeHitches += 1 }
            hitchTime += interval - duration
            droppedFrames += max(1, Int((interval / duration).rounded()) - 1)
        }
    }

    /// Adds one frame's movement in points (signed). A frame that moves
    /// much more or less than the one before counts as a jump; starting
    /// from rest (the first few frames' ramp) and coming to rest don't.
    public mutating func addMotion(step: Double) {
        defer { lastStep = step }
        guard abs(step) > 0.5 else { framesMoving = 0; return }
        framesMoving += 1
        guard abs(lastStep) > 0.5, framesMoving > Self.rampFrames else { return }
        let change = abs(step - lastStep)
        if change > max(Self.jumpPoints, Self.jumpShare * max(abs(step), abs(lastStep))) { jumps += 1 }
    }

    /// A frame-to-frame change in movement past both of these is a jump.
    public static let jumpPoints: Double = 4
    public static let jumpShare: Double = 0.6
    /// Frames after a start from rest that may ramp up freely.
    public static let rampFrames = 3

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

    /// Share of page changes that made a frame late, 0...1.
    public var pageChangeHitchRate: Double {
        pageChanges > 0 ? min(1, Double(pageChangeHitches) / Double(pageChanges)) : 0
    }

    /// Machine-readable for UI tests: "frames=… fps=… hz=… hitch=… dropped=…
    /// worstms=… pages=… pagehitches=… pageworstms=… jumps=…".
    public var report: String {
        String(format: "frames=%ld fps=%.1f hz=%ld hitch=%.2f dropped=%ld worstms=%.1f pages=%ld pagehitches=%ld pageworstms=%.1f jumps=%ld",
               frames, fps, refreshRate, hitchRatio, droppedFrames, worstInterval * 1000,
               pageChanges, pageChangeHitches, pageChangeWorst * 1000, jumps)
    }
}
