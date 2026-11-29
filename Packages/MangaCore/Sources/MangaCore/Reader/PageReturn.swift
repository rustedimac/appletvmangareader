import Foundation

/// The way back after jumping around a chapter: looking ahead with the page
/// thumbnails or the page slider remembers the page you were reading, and
/// one press goes back to it (Kobo's and BookWalker's dot on the page bar,
/// Apple Books' "back to page" arrow).
///
/// - Only a jump of `minJump` pages or more is remembered; a jump next door
///   is undone with one page turn.
/// - Skimming on from where a jump landed keeps the first page: the place
///   you were reading, not the last place you looked.
/// - Going back swaps the two, so a second press returns to where you
///   looked.
/// - Reading on for `settledAfter` page turns means you stayed; the way
///   back is forgotten. So is it when the chapter changes.
public struct PageReturn: Equatable, Sendable {
    /// Pages a jump must cover to be worth a way back.
    public static let minJump = 3
    /// Page turns after a jump that mean the reader stayed there.
    public static let settledAfter = 5

    /// The page to go back to, if any.
    public private(set) var origin: Int?
    private var turnsSince = 0

    public init() {}

    /// The reader jumped from `page` to `target` (thumbnails, slider, grid).
    public mutating func jumped(from page: Int, to target: Int) {
        let start = origin ?? page
        turnsSince = 0
        origin = abs(target - start) >= Self.minJump ? start : nil
    }

    /// An ordinary page turn (or scroll onto another page).
    public mutating func turned() {
        guard origin != nil else { return }
        turnsSince += 1
        if turnsSince >= Self.settledAfter { clear() }
    }

    /// Going back from `current`: the page to open. `current` becomes the
    /// page a second press returns to.
    public mutating func goBack(from current: Int) -> Int? {
        guard let target = origin else { return nil }
        turnsSince = 0
        origin = abs(current - target) >= Self.minJump ? current : nil
        return target
    }

    public mutating func clear() {
        origin = nil
        turnsSince = 0
    }

    /// "Back to page 12" (pages are counted from 1 on screen).
    public static func label(page: Int) -> String { "Back to page \(page + 1)" }

    /// The Apple TV prompt: "Click to go back to page 12".
    public static func remotePrompt(page: Int) -> String { "Click to go back to page \(page + 1)" }
}
