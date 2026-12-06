import Foundation

/// Chapter navigation inside one book: the stops that Previous Chapter and
/// Next Chapter move between, and which one the reader is in.
///
/// The stops are the rows of the book's Contents list, the flattened table
/// of contents (EPUB 3 nav or EPUB 2 NCX, or Kavita's chapter list). A
/// book without a table of contents uses its sections (spine items), as the
/// Contents list does. Books with fewer than two stops have no chapter
/// navigation (`hasChapters`).
///
/// A stop's start is its section and, once that section is laid out, the
/// screen page its anchor falls on (`page`). Until then it counts as the
/// section's start: chapters in sections that aren't laid out are compared
/// by section only, which is enough to order them and to pick one to open.
public struct BookChapterStop: Hashable, Sendable {
    public var entry: BookTOCEntry
    public var level: Int
    /// The row's index in the Contents list (`book.toc.<n>`).
    public var index: Int
    /// Screen page in `entry.section` where the chapter starts, when known.
    public var page: Int?

    public init(entry: BookTOCEntry, level: Int, index: Int, page: Int? = nil) {
        self.entry = entry
        self.level = level
        self.index = index
        self.page = page
    }

    var start: BookCursor { BookCursor(section: entry.section, page: page ?? 0) }
}

public enum BookChapterNav {
    /// The Contents rows: the flattened table of contents, or one row per
    /// section ("Section 3") when the book has none.
    public static func stops(toc: [BookTOCEntry], sectionCount: Int) -> [BookChapterStop] {
        let flat = BookTOCEntry.flatten(toc)
        if !flat.isEmpty {
            return flat.enumerated().map { BookChapterStop(entry: $0.element.entry, level: $0.element.level, index: $0.offset) }
        }
        return (0..<max(0, sectionCount)).map {
            BookChapterStop(entry: BookTOCEntry(title: "Section \($0 + 1)", section: $0), level: 0, index: $0)
        }
    }

    /// Stops in reading order: by section, then page, then Contents order
    /// (a table of contents is nearly always in reading order already).
    public static func ordered(_ stops: [BookChapterStop]) -> [BookChapterStop] {
        stops.sorted { a, b in
            if a.entry.section != b.entry.section { return a.entry.section < b.entry.section }
            if (a.page ?? 0) != (b.page ?? 0) { return (a.page ?? 0) < (b.page ?? 0) }
            return a.index < b.index
        }
    }

    /// True when the book has at least two places to move between.
    public static func hasChapters(_ stops: [BookChapterStop]) -> Bool {
        Set(stops.map(\.start)).count > 1
    }

    /// The chapter the cursor is in: the last stop starting at or before
    /// it. Nil before the first chapter (a cover or title page).
    public static func current(in stops: [BookChapterStop], at cursor: BookCursor) -> BookChapterStop? {
        ordered(stops).last { !isAfter($0.start, cursor) }
    }

    /// The first chapter that starts after the cursor.
    public static func next(in stops: [BookChapterStop], at cursor: BookCursor) -> BookChapterStop? {
        ordered(stops).first { isAfter($0.start, cursor) }
    }

    /// The chapter before the one the cursor is in (its start, not the start
    /// of the current chapter). Entries that start at the same place as the
    /// current one (a part and its first chapter) are skipped.
    public static func previous(in stops: [BookChapterStop], at cursor: BookCursor) -> BookChapterStop? {
        guard let current = current(in: stops, at: cursor) else { return nil }
        return ordered(stops).last { isAfter(current.start, $0.start) }
    }

    /// 1-based position of the current chapter among the distinct starts,
    /// and how many there are ("Chapter 3 of 12").
    public static func position(in stops: [BookChapterStop], at cursor: BookCursor) -> (number: Int, count: Int)? {
        let starts = ordered(stops).map(\.start).reduce(into: [BookCursor]()) { if $0.last != $1 { $0.append($1) } }
        guard starts.count > 1 else { return nil }
        guard let current = current(in: stops, at: cursor),
              let i = starts.firstIndex(of: current.start) else { return (0, starts.count) }
        return (i + 1, starts.count)
    }

    /// `a` comes strictly after `b`.
    static func isAfter(_ a: BookCursor, _ b: BookCursor) -> Bool {
        a.section != b.section ? a.section > b.section : a.page > b.page
    }
}
