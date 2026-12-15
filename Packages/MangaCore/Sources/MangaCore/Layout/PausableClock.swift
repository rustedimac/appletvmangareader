import Foundation

/// Seconds of running time, not counting pauses: a pause freezes the reading
/// and a resume carries on from it, with no jump. The series backdrop's
/// drift runs on one, so Low Power Mode or a trip to the background stops the
/// art where it is.
public struct PausableClock: Equatable, Sendable {
    public private(set) var origin: Date
    public private(set) var pausedAt: Date?

    public init(start: Date = .now) {
        origin = start
    }

    public mutating func run(_ running: Bool, now: Date = .now) {
        if running, let pausedAt {
            origin += now.timeIntervalSince(pausedAt)
            self.pausedAt = nil
        } else if !running, pausedAt == nil {
            pausedAt = now
        }
    }

    public func seconds(at date: Date) -> TimeInterval {
        (pausedAt ?? date).timeIntervalSince(origin)
    }
}
