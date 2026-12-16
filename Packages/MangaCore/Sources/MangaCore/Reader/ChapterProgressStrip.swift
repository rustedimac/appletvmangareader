import Foundation

/// The always-on chapter progress strip in the image readers (John,
/// 2026-12-07): a very narrow line at the bottom of the screen while the
/// controls are hidden, with the chapter's progress (iPhone and iPad: the
/// bare line on the bottom edge, John 2026-12-16; Apple TV: with the
/// chapter numbers). No buttons, no plate or picture behind it,
/// smaller than the page bar. A tap that brings up the controls hides it,
/// and it comes back when they go: the two never show together.
/// `ReaderSettings.showsProgressStrip` turns it on or off (on by default).
public enum ChapterProgressStrip {
    /// What the strip says and how far its line is filled.
    public struct Content: Equatable, Sendable {
        /// The open chapter's number, at the strip's start ("12").
        public var current: String
        /// The next chapter's number, at the strip's end; nil on the last
        /// chapter, where the line simply ends.
        public var next: String?
        /// 0...1: the last page on screen out of the chapter's pages, so
        /// the last page (or spread) fills the line.
        public var fraction: Double

        public init(current: String, next: String?, fraction: Double) {
            self.current = current
            self.next = next
            self.fraction = fraction
        }
    }

    /// The strip's content for `chapters[index]` with `lastVisiblePage`
    /// (zero-based) on screen out of `pageCount` pages. Nil when there is
    /// nothing to show (no pages yet).
    public static func content(chapters: [Chapter], index: Int?, lastVisiblePage: Int,
                               pageCount: Int) -> Content? {
        guard pageCount > 0, let index, chapters.indices.contains(index) else { return nil }
        let next = index + 1 < chapters.count ? label(for: chapters[index + 1], at: index + 1) : nil
        return Content(current: label(for: chapters[index], at: index), next: next,
                       fraction: fraction(page: lastVisiblePage, count: pageCount))
    }

    /// A chapter's number as people know it: the server's own chapter
    /// number, else the number in its title ("Chapter 12", "Ch. 12",
    /// "#12"), else the volume in its title ("Vol. 5" for a whole-volume
    /// file), else its place in the list (`index` is zero-based).
    public static func label(for chapter: Chapter, at index: Int) -> String {
        if let number = chapter.chapterNumber, number.isFinite, number >= 0 {
            return OnDeckLabel.format(number)
        }
        if let number = OnDeckLabel.chapterNumber(in: chapter.title) {
            return OnDeckLabel.format(number)
        }
        // A whole-volume file ("Volume 5"), as On Deck names it.
        if let volume = OnDeckLabel.volumeNumber(in: chapter.title) {
            return "Vol. \(volume)"
        }
        return String(index + 1)
    }

    /// How far the line is filled: page `page` (zero-based) of `count`,
    /// counting the page on screen as read. 0 with no pages.
    public static func fraction(page: Int, count: Int) -> Double {
        guard count > 0 else { return 0 }
        return min(max(Double(page + 1) / Double(count), 0), 1)
    }

    /// Whether the strip shows: the setting is on, the chapter has loaded
    /// and is on a page (not an end card or a download), and nothing else
    /// is up (the controls, the options or Pages panel, annotating, the
    /// tutorial).
    public static func shows(enabled: Bool, controlsVisible: Bool, menuOpen: Bool, annotating: Bool,
                             loaded: Bool, onEndCard: Bool, tutorial: Bool) -> Bool {
        enabled && !controlsVisible && !menuOpen && !annotating && loaded && !onEndCard && !tutorial
    }
}
