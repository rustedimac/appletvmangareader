import Foundation

/// How a chapter row shows its progress.
public enum ChapterReadState: Equatable, Sendable {
    case unread
    /// `page` is one-based for display. `pageCount` is nil when the server
    /// doesn't know it yet (Suwayomi reports -1 before pages are fetched).
    case inProgress(page: Int, pageCount: Int?)
    case read

    public var label: String {
        switch self {
        case .unread: return ""
        case .read: return "Read"
        case .inProgress(let page, let count?): return "Page \(page) of \(count)"
        case .inProgress(let page, nil): return "Page \(page)"
        }
    }
}

public extension Chapter {
    var readState: ChapterReadState {
        if isRead { return .read }
        if lastPageRead > 0 { return .inProgress(page: lastPageRead + 1, pageCount: pageCount > 0 ? pageCount : nil) }
        return .unread
    }

    /// The row label. Books count sections, not pages.
    var readLabel: String {
        guard format?.isText == true, case .inProgress(let page, let count) = readState else { return readState.label }
        return count.map { "Part \(page) of \($0)" } ?? "Part \(page)"
    }

    /// The right-hand text of a chapter row: the read state, or the page
    /// count of an unread chapter when the server knows it.
    var rowDetail: String {
        if readState == .unread, pageCount > 0, format?.isText != true { return pageCount == 1 ? "1 page" : "\(pageCount.formatted()) pages" }
        return readLabel
    }

    /// The second line of a chapter row: "Jan 26, 2023 · 17 pages ·
    /// Kizen Manga". The date comes first because it's what people look
    /// for, and the release group last, so a long group name is what gets
    /// cut short when the line runs out of room (John, 2026-12-08). The
    /// date is passed in already formatted, so the order is testable on
    /// any locale.
    static func detailLine(date: String?, rowDetail: String, group: String?) -> String {
        [date ?? "", rowDetail, group ?? ""].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    /// `detailLine` with this chapter's own date and progress.
    func detailLine(group: String?) -> String {
        // An unreadable server date decodes as `.distantPast`: no date, not "1 Jan 1".
        let date = updatedAt.flatMap { $0.timeIntervalSince1970 > 86_400 ? $0 : nil }
        return Self.detailLine(date: date?.formatted(.dateTime.year().month().day()), rowDetail: rowDetail, group: group)
    }
}

/// The main button on series detail.
public struct ContinueAction: Equatable, Sendable {
    public var chapter: Chapter
    public var label: String
}

public extension SeriesDetail {
    /// "Start Reading" with no progress, "Continue <chapter>" partway, and
    /// "Read Again" once every chapter is read. Nil with no chapters.
    var continueAction: ContinueAction? {
        guard let chapter = continueChapter else { return nil }
        if chapters.allSatisfy(\.isRead) {
            return ContinueAction(chapter: chapter, label: "Read Again")
        }
        let started = chapters.contains { $0.isRead || $0.lastPageRead > 0 }
        return ContinueAction(chapter: chapter, label: started ? "Continue \(chapter.title)" : "Start Reading")
    }

    var readCount: Int { chapters.filter(\.isRead).count }

    /// True when any chapter is read or started.
    var hasProgress: Bool { chapters.contains { $0.readState != .unread } }

    /// The same detail with these chapters shown as unread, for updating
    /// the screen before the server answers. Nil ids means every chapter.
    func markingUnread(_ chapterIDs: Set<String>? = nil) -> SeriesDetail {
        var d = self
        for i in d.chapters.indices where chapterIDs?.contains(d.chapters[i].id) ?? true {
            d.chapters[i].isRead = false
            d.chapters[i].lastPageRead = 0
        }
        return d
    }

    /// The same detail with these chapters shown as read, for an instant
    /// update before the server confirms.
    func markingRead(_ chapterIDs: Set<String>) -> SeriesDetail {
        var d = self
        for i in d.chapters.indices where chapterIDs.contains(d.chapters[i].id) {
            d.chapters[i].isRead = true
        }
        return d
    }

    /// Chapters before `chapter` in reading order.
    func chapters(before chapter: Chapter) -> [Chapter] {
        guard let i = chapters.firstIndex(where: { $0.id == chapter.id }) else { return [] }
        return Array(chapters[..<i])
    }

    /// The chapters with nothing unread before them in reading order. Worked
    /// out once for a whole list: `chapters(before:)` per row is a pass over
    /// every chapter for each row.
    var chapterIDsUpToFirstUnread: Set<String> {
        let end = chapters.firstIndex { !$0.isRead } ?? chapters.count - 1
        return Set(chapters.prefix(end + 1).map(\.id))
    }

    /// Unread count for a poster badge: the server's count when it has one,
    /// otherwise the number of unread chapters.
    var posterUnreadCount: Int {
        summary.unreadChapterCount ?? chapters.filter { !$0.isRead }.count
    }

    /// Chapters in display order. `chapters` is always reading order.
    func displayChapters(newestFirst: Bool) -> [Chapter] {
        newestFirst ? chapters.reversed() : chapters
    }
}
