import Foundation

/// What a Continue Reading card says about one series (Home, with
/// `ContinueReadingStyle.card`): the chapter Continue opens, where the
/// profile is in it, and how much is left.
///
/// Built from the series' detail, already filtered to the profile's release
/// (`SeriesDetail.filtered(by:)`), so the card names the same chapter as the
/// series page's Continue button.
public struct ContinueCard: Equatable, Sendable {
    /// The chapter Resume opens (`SeriesDetail.continueChapter`).
    public var chapter: Chapter
    /// Under the title: "Chapter 5 · Page 14 of 32" partway through a
    /// chapter, "Chapter 6 · 32 pages" before its first page, or only the
    /// chapter's title when the server doesn't know its length.
    public var place: String
    /// How far through `chapter` the profile is, 0...1. Zero before its
    /// first page and when the server doesn't know the chapter's length.
    public var fraction: Double
    /// "18 pages left" partway through a chapter, else "3 chapters left"
    /// (or volumes, or books); nil when every chapter is read.
    public var remaining: String?
    /// The button: "Resume" once anything is read, "Read" before that, and
    /// "Read Again" when every chapter is read.
    public var action: String

    /// Nil for a series with no chapters.
    public init?(detail: SeriesDetail) {
        guard let chapter = detail.continueChapter else { return nil }
        self.chapter = chapter
        place = [chapter.title, chapter.rowDetail].filter { !$0.isEmpty }.joined(separator: " · ")

        let unreadChapters = detail.chapters.filter { !$0.isRead }.count
        if case .inProgress(let page, let count?) = chapter.readState, count > 0 {
            fraction = min(1, max(0, Double(page) / Double(count)))
            let left = max(0, count - page)
            let unit = chapter.format?.isText == true ? "part" : "page"
            remaining = left == 1 ? "1 \(unit) left" : "\(left) \(unit)s left"
        } else {
            fraction = 0
            // Volumes or books where the series counts those (`SeriesCount`).
            let noun = (detail.summary.countUnit
                ?? SeriesCount(chapters: detail.chapters, seriesFormat: detail.summary.format).unit).noun
            remaining = unreadChapters == 0 ? nil
                : unreadChapters == 1 ? "1 \(noun) left" : "\(unreadChapters) \(noun)s left"
        }

        if unreadChapters == 0 {
            action = "Read Again"
        } else {
            action = detail.hasProgress ? "Resume" : "Read"
        }
    }
}
