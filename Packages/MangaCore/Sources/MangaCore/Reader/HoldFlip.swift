import Foundation

/// Holding left or right in the page reader flips through pages (Kobo's
/// "quick page turn"), for skimming back to a scene or on to the end.
///
/// - The first press turns one page as always. Held for `holdDelay`, pages
///   start flipping, slowly at first and then faster, so a short hold moves
///   a few pages and a long one covers a chapter.
/// - The page number shows while flipping and for `pageNumberLinger` after.
/// - Flipping stops on the chapter's first or last page; it never opens the
///   chapter card or another chapter by itself.
public enum HoldFlip {
    /// Seconds an arrow is held before pages start flipping.
    public static let holdDelay: Double = 0.5
    /// Seconds the page number stays after letting go.
    public static let pageNumberLinger: Double = 1.5

    /// Seconds until the next flip, after `flips` pages have flipped in
    /// this hold: about 3 pages a second, then 5, then 10.
    public static func interval(afterFlips flips: Int) -> Double {
        switch flips {
        case ..<4: return 0.32
        case ..<12: return 0.2
        default: return 0.1
        }
    }

    /// Pages flipped after holding for `seconds` (counted from the press
    /// going down), for tests and docs.
    public static func flips(heldFor seconds: Double) -> Int {
        var time = holdDelay
        var count = 0
        while time <= seconds {
            count += 1
            time += interval(afterFlips: count)
        }
        return count
    }
}
