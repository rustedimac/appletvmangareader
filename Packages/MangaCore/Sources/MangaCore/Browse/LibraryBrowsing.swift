import Foundation

/// How a library grid is ordered. Kavita sorts on the server; Suwayomi
/// returns a whole category, so the client sorts it.
public enum LibrarySort: String, Codable, CaseIterable, Sendable, Identifiable {
    case titleAscending
    case titleDescending
    /// By first author, A to Z; no author last (`AuthorOrder`).
    case authorAscending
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
        case .authorAscending: return "Author A–Z"
        case .recentlyAdded: return "Recently Added"
        case .recentlyUpdated: return "Recently Updated"
        case .recentlyRead: return "Recently Read"
        case .random: return "Random"
        }
    }

    /// Title sorts are the ones the A–Z jump bar works with.
    public var isTitleOrder: Bool { self == .titleAscending || self == .titleDescending }

    /// Sorts no server can page through itself: the app loads the whole
    /// category in title order and orders it locally (`RandomOrder`,
    /// `AuthorOrder`).
    public var isLocalOrder: Bool { self == .random || self == .authorAscending }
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

    /// The choices of Customize Home's Poster Size (John, 2026-12-08:
    /// "Normal/Large. I don't think we need posters smaller than it
    /// already is"). List is a library's own layout or See All's switch.
    public static let posterSizes: [GridDensity] = [.standard, .large]

    /// The name in Poster Size: Normal or Large. List never shows there.
    public var sizeTitle: String {
        switch self {
        case .list, .standard: return "Normal"
        case .large: return "Large"
        }
    }

    /// As a poster size: a List (which has no poster size) is Normal.
    public var posterSize: GridDensity { self == .list ? .standard : self }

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

    /// `settings` with this style applied. Right to Left and Left to Right
    /// set only the direction (John, 2026-12-06, Q-O3): a profile that
    /// reads in Vertical Scroll stays vertical. Vertical Scroll sets the
    /// mode. A series' own settings still win, setting by setting.
    public func apply(to settings: ReaderSettings) -> ReaderSettings {
        var s = settings
        switch self {
        case .rightToLeft: s.direction = .rightToLeft
        case .leftToRight: s.direction = .leftToRight
        case .vertical: s.mode = .webtoon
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
        case .automatic: return "Match Reading"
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
    /// automatically when the library reads right to left. A library on My
    /// Default reads the way the profile default does (`defaultDirection`),
    /// so "Match Reading" follows it (overlap audit O-21).
    public func gridIsRightToLeft(defaultDirection: ReadingDirection) -> Bool {
        switch gridOrder ?? .automatic {
        case .automatic:
            switch readingStyle {
            case .rightToLeft?: return true
            case .leftToRight?, .vertical?: return false
            case nil: return defaultDirection == .rightToLeft
            }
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

public extension Array where Element == SeriesSummary {
    /// Sorted by `sort`, for servers that hand back a whole category.
    /// `dates` gives each series' added/updated/read date where known;
    /// series without one go last, by title.
    func sorted(by sort: LibrarySort, dates: [SeriesRef: Date] = [:]) -> [SeriesSummary] {
        // Title order is the A–Z index's order (`AlphabetIndex`): Latin,
        // then Korean, then Japanese, so the index and the list agree.
        func titleOrder(_ a: SeriesSummary, _ b: SeriesSummary) -> Bool {
            AlphabetIndex.areInIncreasingOrder(a.title, b.title)
        }
        switch sort {
        case .titleAscending, .random:
            // Random is shuffled from the title order (`RandomOrder`).
            return AlphabetIndex.sortedByTitle(self, title: \.title)
        case .titleDescending:
            return Array(AlphabetIndex.sortedByTitle(self, title: \.title).reversed())
        case .authorAscending:
            return AuthorOrder.sorted(self)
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
