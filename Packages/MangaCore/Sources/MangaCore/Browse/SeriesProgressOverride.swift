import Foundation

/// Fresh read progress for one series, taken from its detail after the
/// user reads or marks chapters. Home rows, library grids and Favorites
/// keep the summaries they loaded, so posters lay this on top and show the
/// new badge, bar and percentage without reloading every row.
public struct SeriesProgressOverride: Equatable, Sendable {
    public var unreadCount: Int
    public var chapterCount: Int
    /// Total and read pages, from the chapters, when they all know their
    /// page count. Used only for series whose listing reports pages
    /// (Kavita), so a poster keeps the same kind of progress it had.
    public var pageCount: Int?
    public var pagesRead: Int?
    /// Read chapters plus the read share of started ones, by pages (see
    /// `SeriesSummary.chaptersRead`). Nil when nothing is started.
    public var chaptersRead: Double?

    public init(unreadCount: Int, chapterCount: Int, pageCount: Int? = nil, pagesRead: Int? = nil,
                chaptersRead: Double? = nil) {
        self.unreadCount = unreadCount
        self.chapterCount = chapterCount
        self.pageCount = pageCount
        self.pagesRead = pagesRead
        self.chaptersRead = chaptersRead
    }

    /// From a detail whose chapters already carry this profile's progress
    /// (`AppModel.seriesDetail` resolves local and queued changes).
    public init(detail: SeriesDetail) {
        let chapters = detail.chapters
        let unread = chapters.filter { !$0.isRead }.count
        var pages: Int?
        var read: Int?
        if !chapters.isEmpty, chapters.allSatisfy({ $0.pageCount > 0 }) {
            pages = chapters.reduce(0) { $0 + $1.pageCount }
            read = chapters.reduce(0) { sum, c in
                sum + (c.isRead ? c.pageCount : min(c.pageCount, max(0, c.lastPageRead)))
            }
        }
        // A started chapter counts by its pages, so the first pages of a
        // series never read before already show on the bar.
        let started = chapters.reduce(0.0) { sum, c in
            guard !c.isRead, c.pageCount > 0, c.lastPageRead > 0 else { return sum }
            return sum + min(1, Double(c.lastPageRead) / Double(c.pageCount))
        }
        let whole = Double(chapters.count - unread)
        self.init(unreadCount: unread, chapterCount: chapters.count, pageCount: pages, pagesRead: read,
                  chaptersRead: started > 0 ? whole + started : nil)
    }

    /// Whether something was read, or came out, since `series` was listed, or
    /// the listing said neither. A chapter that was only started isn't in a
    /// listing that counts chapters.
    public func isNews(for series: SeriesSummary) -> Bool {
        if let read = series.pagesRead, series.pageCount != nil {
            return pagesRead.map { $0 != read || pageCount != series.pageCount } ?? ((series.unreadChapters ?? unreadCount) != unreadCount)
        }
        return series.unreadCount != unreadCount || series.chapterCount != chapterCount
    }

    /// `series` with this progress. A listing that reports pages keeps a
    /// page-based bar; one that reports chapters keeps a chapter count.
    public func applied(to series: SeriesSummary) -> SeriesSummary {
        var s = series
        if series.pageCount != nil, series.pagesRead != nil {
            if let pageCount, let pagesRead {
                s.pageCount = pageCount
                s.pagesRead = pagesRead
                s.unreadCount = max(0, pageCount - pagesRead)
                s.unreadChapters = unreadCount
                return s
            }
            // Pages unknown now: fall back to chapters.
            s.pagesRead = nil
        }
        s.unreadCount = unreadCount
        s.unreadChapters = unreadCount
        // A listing that counts volumes (Kavita) keeps its own count.
        if s.countUnit == nil || s.countUnit == .chapter || s.chapterCount == nil {
            s.chapterCount = chapterCount
        }
        // Started chapters count only where the poster counts chapters.
        s.chaptersRead = s.chapterCount == chapterCount ? chaptersRead : nil
        return s
    }
}
