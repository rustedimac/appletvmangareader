import Foundation

/// Apple TV page picker (the scrubber's thumbnail strip), holding an arrow
/// (John, 2026-12-08): "left right for 1 page, up down for 10 page, then
/// holding down to speed up and skip through after holding down for about
/// 3 seconds."
///
/// - Left or right held: the focus engine's own repeat moves one page at a
///   time (its sound and speed); after `skipAfter` seconds the strip skips
///   `skipPages` at a time instead.
/// - Up or down held: 10 pages a step from `holdDelay`, faster after
///   `skipAfter` seconds.
public enum ScrubberHold {
    /// Seconds up or down is held before the 10-page jumps repeat.
    public static let holdDelay: Double = 0.5
    /// Seconds an arrow is held before the strip skips faster.
    public static let skipAfter: Double = 3
    /// Pages a skip moves.
    public static let skipPages = 10

    /// One step of a hold: how many pages, and the seconds to the next.
    public struct Step: Equatable, Sendable {
        public let pages: Int
        public let interval: Double

        public init(pages: Int, interval: Double) {
            self.pages = pages
            self.interval = interval
        }
    }

    /// The step `held` seconds after the arrow went down. Left and right
    /// only have steps from `skipAfter` (before that the focus engine moves
    /// one page at a time).
    public static func step(vertical: Bool, held: Double) -> Step {
        if vertical {
            return Step(pages: skipPages, interval: held < skipAfter ? 0.4 : 0.15)
        }
        return Step(pages: skipPages, interval: held < skipAfter + 2 ? 0.3 : 0.15)
    }

    /// Where a step lands, kept in the chapter.
    public static func target(from page: Int, by pages: Int, forward: Bool, pageCount: Int) -> Int {
        guard pageCount > 0 else { return 0 }
        return min(pageCount - 1, max(0, page + (forward ? pages : -pages)))
    }
}

/// Apple TV chapter list, holding up or down (John, 2026-12-08: "holding
/// down should gradually make it faster, but after 30 item scrolls, it
/// should instead stop for a second, and allow user to press up or down to
/// jump by 10 chapters at a time … chapters need to be precise numbers").
///
/// - Held: one chapter at a time, faster and faster, for `rowsBeforeJumps`
///   rows.
/// - Then it stops for `pauseBeforeJumps` and switches to jumps of
///   `jumpSize` chapters: still held, it jumps every `jumpInterval`; let
///   go, each press of up or down jumps by `jumpSize` until nothing is
///   pressed for `jumpModeIdle` seconds (or left, right or Select is).
public enum ChapterHold {
    /// Seconds up or down is held before rows repeat.
    public static let holdDelay: Double = 0.4
    /// Rows moved one at a time before the jumps start.
    public static let rowsBeforeJumps = 30
    /// The stop between the last row and the first jump.
    public static let pauseBeforeJumps: Double = 1
    /// Chapters a jump moves.
    public static let jumpSize = 10
    /// Seconds between jumps while still held.
    public static let jumpInterval: Double = 0.6
    /// Jump mode ends this long after the last press.
    public static let jumpModeIdle: Double = 3

    public enum Step: Equatable, Sendable {
        /// Move this many rows.
        case rows(Int)
        /// Jump this many chapters (jump mode).
        case jump(Int)
    }

    /// Seconds to the next row after `rows` rows in this hold: about 4 a
    /// second, then 7, then 12.
    public static func rowInterval(afterRows rows: Int) -> Double {
        switch rows {
        case ..<6: return 0.25
        case ..<16: return 0.14
        default: return 0.08
        }
    }

    /// The next step of a hold after `rows` single rows and `jumps` jumps,
    /// and how long to wait before it.
    public static func next(rows: Int, jumps: Int) -> (step: Step, wait: Double) {
        if rows < rowsBeforeJumps { return (.rows(1), rowInterval(afterRows: rows)) }
        return (.jump(jumpSize), jumps == 0 ? pauseBeforeJumps : jumpInterval)
    }

    /// Where a move lands in a list of `count` rows.
    public static func target(from index: Int, by delta: Int, down: Bool, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(count - 1, max(0, index + (down ? delta : -delta)))
    }

    /// Seconds from the press until the jumps start, holding all the way:
    /// the hold delay, every row, then the pause (for tests and docs).
    public static var secondsUntilJumps: Double {
        var t = holdDelay
        for r in 0..<rowsBeforeJumps { t += rowInterval(afterRows: r) }
        return t + pauseBeforeJumps
    }
}
