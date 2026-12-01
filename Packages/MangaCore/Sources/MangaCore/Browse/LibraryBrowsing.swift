import Foundation

/// How a library grid is ordered. Kavita sorts on the server; Suwayomi
/// returns a whole category, so the client sorts it.
public enum LibrarySort: String, Codable, CaseIterable, Sendable, Identifiable {
    case titleAscending
    case titleDescending
    case recentlyAdded
    case recentlyUpdated
    case recentlyRead
    /// A shuffled order (`RandomOrder`): the same seed gives the same order,
    /// so paging and scrolling stay put; reshuffling picks a new seed.
    case random

    public static let `default` = LibrarySort.titleAscending

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .titleAscending: return "Title A–Z"
        case .titleDescending: return "Title Z–A"
        case .recentlyAdded: return "Recently Added"
        case .recentlyUpdated: return "Recently Updated"
        case .recentlyRead: return "Recently Read"
        case .random: return "Random"
        }
    }

    /// Title sorts are the ones the A–Z jump bar works with.
    public var isTitleOrder: Bool { self == .titleAscending || self == .titleDescending }
}

/// How Library and Favorites show series: a list of rows, or a poster grid
/// in one of two sizes. Saved as `gridDensity` (global) and per library in
/// `LibraryOptions.display`. "compact" (the old Small poster size) reads
/// as `.list` (John 2026-11-29: Small became the list layout).
public enum GridDensity: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Rows with a small cover, title and a detail line.
    case list
    case standard
    case large

    public static let `default` = GridDensity.standard

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .list: return "List"
        case .standard: return "Grid"
        case .large: return "Large Grid"
        }
    }

    public var isList: Bool { self == .list }

    /// Accepts the old "compact" value as `.list`; other unknown values
    /// throw, so the tolerant decoders fall back to the default.
    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        if raw == "compact" {
            self = .list
            return
        }
        guard let value = GridDensity(rawValue: raw) else {
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath,
                                                    debugDescription: "Unknown layout \(raw)"))
        }
        self = value
    }

    /// Poster width in points on the 1080p TV canvas. Height is 1.5×. The
    /// list has no grid; where a platform doesn't draw a list yet it falls
    /// back to the standard grid.
    public var posterWidth: Double {
        switch self {
        case .list, .standard: return 230
        case .large: return 300
        }
    }

    /// Gap between posters in points.
    public var spacing: Double {
        switch self {
        case .list, .standard: return 48
        case .large: return 56
        }
    }
}

/// The reading style a library or category opens its series in, unless a
/// series has its own settings.
public enum LibraryReadingStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    case rightToLeft
    case leftToRight
    case vertical

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .rightToLeft: return "Right to Left"
        case .leftToRight: return "Left to Right"
        case .vertical: return "Vertical Scroll"
        }
    }

    /// `settings` with this style's mode and direction.
    public func apply(to settings: ReaderSettings) -> ReaderSettings {
        var s = settings
        switch self {
        case .rightToLeft:
            s.mode = .paged
            s.direction = .rightToLeft
        case .leftToRight:
            s.mode = .paged
            s.direction = .leftToRight
        case .vertical:
            s.mode = .webtoon
        }
        return s
    }
}

/// Which way a poster grid fills.
public enum GridOrder: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Right to left when the library reads right to left.
    case automatic
    case leftToRight
    case rightToLeft

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .automatic: return "Match Reading Direction"
        case .leftToRight: return "Left to Right"
        case .rightToLeft: return "Right to Left"
        }
    }
}

/// A profile's settings for one library (Kavita) or category (Suwayomi).
/// Nil fields use the profile's `LibraryDefaults` (reading style: the
/// profile's default reader settings); `resolved(with:)` fills them in.
public struct LibraryOptions: Codable, Hashable, Sendable {
    public var sort: LibrarySort?
    /// Nil uses the profile's default reader settings.
    public var readingStyle: LibraryReadingStyle?
    public var gridOrder: GridOrder?
    /// Nil uses the default filter (status and read progress).
    public var filter: LibraryFilter?
    /// List or grid size. Nil uses the profile's `BrowsePreferences.gridDensity`.
    public var display: GridDensity?

    public init(sort: LibrarySort? = nil, readingStyle: LibraryReadingStyle? = nil, gridOrder: GridOrder? = nil,
                filter: LibraryFilter? = nil, display: GridDensity? = nil) {
        self.sort = sort
        self.readingStyle = readingStyle
        self.gridOrder = gridOrder
        self.filter = filter
        self.display = display
    }

    public var isEmpty: Bool { sort == nil && readingStyle == nil && gridOrder == nil && filter == nil && display == nil }

    private enum CodingKeys: String, CodingKey { case sort, readingStyle, gridOrder, filter, display }

    /// A value this build doesn't know falls back to the profile's default
    /// for that one option; the library's other options are kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sort = c.tolerant(.sort)
        readingStyle = c.tolerant(.readingStyle)
        gridOrder = c.tolerant(.gridOrder)
        filter = c.tolerant(.filter)
        display = c.tolerant(.display)
    }

    /// These options with every unset sort, grid order and filter taken
    /// from `defaults`. The reading style stays as it is.
    public func resolved(with defaults: LibraryDefaults) -> LibraryOptions {
        LibraryOptions(sort: sort ?? defaults.sort, readingStyle: readingStyle,
                       gridOrder: gridOrder ?? defaults.gridOrder, filter: filter ?? defaults.filter,
                       display: display)
    }

    /// The effective filter (`.empty` when unset and not resolved).
    public var activeFilter: LibraryFilter { filter ?? .empty }

    /// Whether the grid fills right to left: when asked to, or
    /// automatically when the library reads right to left.
    public var gridIsRightToLeft: Bool {
        switch gridOrder ?? .automatic {
        case .automatic: return readingStyle == .rightToLeft
        case .leftToRight: return false
        case .rightToLeft: return true
        }
    }
}

/// Identifies a library or category on a server, for per-library settings.
public struct LibraryKey: Hashable, Sendable {
    public var serverID: UUID
    public var categoryID: String

    public init(serverID: UUID, categoryID: String) {
        self.serverID = serverID
        self.categoryID = categoryID
    }

    public var storageKey: String { "\(serverID.uuidString)|\(categoryID)" }
}

/// The letter index beside a title-sorted grid.
public enum AlphabetIndex {
    /// "#" for digits, symbols and non-Latin titles, then A–Z.
    public static let letters: [String] = ["#"] + (65...90).map { String(UnicodeScalar(UInt8($0))) }

    /// The index letter for a title: its first letter or digit, with
    /// accents removed, and leading quotes or brackets skipped.
    public static func letter(for title: String) -> String {
        let folded = title.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
        guard let first = folded.unicodeScalars.first(where: { CharacterSet.alphanumerics.contains($0) }) else { return "#" }
        let upper = String(first).uppercased()
        if upper.count == 1, let scalar = upper.unicodeScalars.first, (65...90).contains(scalar.value) {
            return upper
        }
        return "#"
    }

    static func rank(_ letter: String) -> Int { letters.firstIndex(of: letter) ?? 0 }

    public enum Jump: Equatable, Sendable {
        /// Scroll to this item.
        case index(Int)
        /// The letter may be on a page that isn't loaded yet.
        case needsMore
        /// Nothing is loaded.
        case none
    }

    /// Where to jump for `letter` in `titles`, which are sorted by title
    /// (`descending` for Z–A). The first A–Z title at or past the letter
    /// wins, so a letter with no titles lands on the next one. "#" lands on
    /// the first title outside A–Z.
    ///
    /// Servers put titles in other scripts (Korean, Japanese) before or
    /// after the Latin ones (Kavita: after Z), so those never count as
    /// "past" a letter: otherwise every letter after the last Latin title
    /// fell through to the end of the list, and in Z–A order every letter
    /// matched the non-Latin titles at the top. Once the Latin run is over
    /// (a non-Latin title follows it), a missing letter lands just past
    /// where it would be without loading more pages. When the loaded
    /// titles end before the letter and more pages exist, returns
    /// `.needsMore`; when everything is loaded, the last item.
    public static func jump(to letter: String, in titles: [String], descending: Bool = false, hasMore: Bool) -> Jump {
        let target = rank(letter)
        let ranks = titles.map { rank(Self.letter(for: $0)) }
        if target == 0 {
            // Ascending: digits and symbols sort first, so the top.
            if !descending, !ranks.isEmpty { return .index(0) }
            if let found = ranks.firstIndex(of: 0) { return .index(found) }
        } else {
            let found = ranks.firstIndex { r in r > 0 && (descending ? r <= target : r >= target) }
            if let found { return .index(found) }
            // The Latin run is over when a non-Latin title follows it.
            if let lastLatin = ranks.lastIndex(where: { $0 > 0 }), lastLatin < ranks.count - 1 {
                return .index(lastLatin + 1)
            }
        }
        if hasMore { return .needsMore }
        return titles.isEmpty ? .none : .index(titles.count - 1)
    }
}

public extension Array where Element == SeriesSummary {
    /// Sorted by `sort`, for servers that hand back a whole category.
    /// `dates` gives each series' added/updated/read date where known;
    /// series without one go last, by title.
    func sorted(by sort: LibrarySort, dates: [SeriesRef: Date] = [:]) -> [SeriesSummary] {
        func titleOrder(_ a: SeriesSummary, _ b: SeriesSummary) -> Bool {
            a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        switch sort {
        case .titleAscending, .random:
            // Random is shuffled from the title order (`RandomOrder`).
            return self.sorted(by: titleOrder)
        case .titleDescending:
            return self.sorted { titleOrder($1, $0) }
        case .recentlyAdded, .recentlyUpdated, .recentlyRead:
            return self.sorted { a, b in
                switch (dates[a.ref], dates[b.ref]) {
                case let (x?, y?) where x != y: return x > y
                case (_?, nil): return true
                case (nil, _?): return false
                default: return titleOrder(a, b)
                }
            }
        }
    }
}
