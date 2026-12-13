import Foundation

/// The paged reader's page-turn timer as a countdown the ring can draw
/// (John, 2026-11-28: "a circular timer, without any numbers, to indicate
/// when it'll be turned"). Times are seconds on any one clock; the app uses
/// `Date.timeIntervalSinceReferenceDate` so a `TimelineView` date maps
/// straight onto it.
///
/// - A page turn (the timer's own or a remote press) restarts it, so every
///   page gets the whole interval.
/// - Zooming in pauses it where it is; zooming out resumes from there.
/// - Play/Pause pauses it the same way; the next Play resumes from there
///   (John, 2026-12-13), unless the page was turned by hand meanwhile.
public struct PageTurnCountdown: Equatable, Sendable {
    /// Seconds from a full ring to the page turn.
    public private(set) var duration: Double
    /// When the current interval started, shifted forward by any pause.
    public private(set) var startedAt: Double
    /// Elapsed seconds frozen by `pause(at:)`; nil while counting.
    public private(set) var pausedElapsed: Double?

    public init(duration: Double, now: Double) {
        self.duration = max(duration, 0.1)
        self.startedAt = now
        self.pausedElapsed = nil
    }

    public var isPaused: Bool { pausedElapsed != nil }

    /// Seconds of this interval that have passed, 0...duration.
    public func elapsed(at now: Double) -> Double {
        let raw = pausedElapsed ?? (now - startedAt)
        return min(max(raw, 0), duration)
    }

    /// Seconds left until the page turns. Infinite while paused.
    public func remaining(at now: Double) -> Double {
        isPaused ? .infinity : duration - elapsed(at: now)
    }

    /// How much of the ring is drawn: 0 just after a turn, 1 at the turn.
    public func progress(at now: Double) -> Double {
        elapsed(at: now) / duration
    }

    public func isDue(at now: Double) -> Bool {
        !isPaused && remaining(at: now) <= 0
    }

    /// A fresh interval from now, optionally at a new speed.
    public mutating func restart(at now: Double, duration newDuration: Double? = nil) {
        if let newDuration { duration = max(newDuration, 0.1) }
        startedAt = now
        pausedElapsed = nil
    }

    /// A new speed while paused: the ring keeps its place (the same share
    /// of the interval), so Play carries on from what it showed.
    public mutating func changeDuration(_ newDuration: Double) {
        let fraction = isPaused ? (pausedElapsed ?? 0) / duration : nil
        duration = max(newDuration, 0.1)
        if let fraction { pausedElapsed = fraction * duration }
    }

    public mutating func pause(at now: Double) {
        guard !isPaused else { return }
        pausedElapsed = elapsed(at: now)
    }

    public mutating func resume(at now: Double) {
        guard let frozen = pausedElapsed else { return }
        startedAt = now - frozen
        pausedElapsed = nil
    }
}
