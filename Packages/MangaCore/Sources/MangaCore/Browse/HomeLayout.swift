import Foundation

/// A kind of row on the Home screen. Favorites, Pick Up Again and Up to
/// Date are one row each; the server feeds get one row per server.
public enum HomeRowKind: String, Codable, CaseIterable, Sendable, Identifiable {
    case continueReading
    /// Today against the daily goal (or today's minutes) and the streak, on
    /// one line under Continue Reading (`AppState.homeGlance`).
    case atAGlance
    case favorites
    /// Series and books started but not read for `PickUpAgain.days`
    /// (`AppState.pickUpAgain`).
    case pickUpAgain
    case recentlyUpdated
    case newlyAdded
    case caughtUp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .continueReading: return HomeFeed.continueReading.title
        case .atAGlance: return "At a Glance"
        case .favorites: return "Favorites"
        case .pickUpAgain: return "Pick Up Again"
        case .recentlyUpdated: return HomeFeed.recentlyUpdated.title
        case .newlyAdded: return HomeFeed.newlyAdded.title
        case .caughtUp: return "Up to Date"
        }
    }

    /// The server feed behind this row, or nil for rows kept on the device.
    public var feed: HomeFeed? {
        switch self {
        case .continueReading: return .continueReading
        case .recentlyUpdated: return .recentlyUpdated
        case .newlyAdded: return .newlyAdded
        case .atAGlance, .favorites, .pickUpAgain, .caughtUp: return nil
        }
    }
}

/// How Home shows the server feeds (Continue Reading, Recently Updated,
/// Newly Added) when there are several servers.
public enum HomeServerRows: String, Codable, CaseIterable, Sendable, Identifiable {
    /// One row per feed with every server's series merged in the feed's
    /// order (`HomeMerge`). The default.
    case merged
    /// One row per feed and server ("Newly Added · Kavita").
    case perServer

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .merged: return "All in One Row"
        case .perServer: return "Row per Server"
        }
    }
}

/// Where a poster names its server, in rows and grids that mix servers.
/// Builds before 2026-12-08 also offered "On Cover" (a tag in the cover's
/// corner); John dropped it ("it makes no sense and does not look
/// fitting"), and a saved "onCover" reads as Under Title.
public enum PosterServerLabel: String, Codable, CaseIterable, Sendable, Identifiable {
    /// After the poster's caption, on the same line, or on its own line.
    case underTitle
    case off

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .underTitle: return "Under Title"
        case .off: return "Off"
        }
    }
}

/// How a Home row opened with See All lays out its series: posters in the
/// profile's poster size, or a list of rows with a small cover. Chosen
/// with the switch in the See All screen's top right corner (John,
/// 2026-12-08: list and grid are their own setting, not a poster size).
public enum HomeGridLayout: String, Codable, CaseIterable, Sendable, Identifiable {
    case grid
    case list

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .grid: return "Grid"
        case .list: return "List"
        }
    }
}

/// How Home draws the Continue Reading row (John, 2026-12-04: "I like
/// that iteration of continue reading, but I also prefer the original way.
/// Should be something a user can decide").
public enum ContinueReadingStyle: String, Codable, CaseIterable, Sendable, Identifiable {
    /// Covers, like every other Home row. The default.
    case posters
    /// Wide cards: a small cover, the chapter and page the profile is on,
    /// how much of the chapter is left, and Resume (`ContinueCard`).
    case card

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .posters: return "Posters"
        case .card: return "Card"
        }
    }
}

/// The order of Home rows, which are hidden, how Continue Reading is drawn
/// and how servers are shown, per profile.
public struct HomeLayout: Codable, Hashable, Sendable {
    /// Rows in display order. Kinds missing here (added in a later
    /// version) are put back in their default place by `rows`.
    public var order: [HomeRowKind]
    public var hidden: Set<HomeRowKind>
    /// Merged rows (default) or one row per server.
    public var serverRows: HomeServerRows
    /// Where posters name their server when a row or grid mixes servers.
    public var serverLabel: PosterServerLabel
    /// Posters (default) or cards for the Continue Reading row.
    public var continueReadingStyle: ContinueReadingStyle
    /// Grid (default) or list for a row opened with See All.
    public var seeAllLayout: HomeGridLayout

    public static let defaultOrder: [HomeRowKind] = [.continueReading, .atAGlance, .favorites, .pickUpAgain, .recentlyUpdated, .newlyAdded, .caughtUp]
    public static let `default` = HomeLayout()

    public init(order: [HomeRowKind] = HomeLayout.defaultOrder, hidden: Set<HomeRowKind> = [],
                serverRows: HomeServerRows = .merged, serverLabel: PosterServerLabel = .underTitle,
                continueReadingStyle: ContinueReadingStyle = .posters, seeAllLayout: HomeGridLayout = .grid) {
        self.order = order
        self.hidden = hidden
        self.serverRows = serverRows
        self.serverLabel = serverLabel
        self.continueReadingStyle = continueReadingStyle
        self.seeAllLayout = seeAllLayout
    }

    private enum CodingKeys: String, CodingKey { case order, hidden, serverRows, serverLabel, continueReadingStyle, seeAllLayout }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // Unknown kinds (from a newer version) are dropped, not fatal.
        let rawOrder = (try? c.decodeIfPresent([String].self, forKey: .order)) ?? nil
        let rawHidden = (try? c.decodeIfPresent([String].self, forKey: .hidden)) ?? nil
        order = rawOrder?.compactMap(HomeRowKind.init(rawValue:)) ?? HomeLayout.defaultOrder
        hidden = Set(rawHidden?.compactMap(HomeRowKind.init(rawValue:)) ?? [])
        // Layouts saved before these options existed get the defaults:
        // merged rows, server name under the title. The removed "onCover"
        // reads as under the title too.
        serverRows = ((try? c.decodeIfPresent(String.self, forKey: .serverRows)) ?? nil)
            .flatMap(HomeServerRows.init(rawValue:)) ?? .merged
        serverLabel = ((try? c.decodeIfPresent(String.self, forKey: .serverLabel)) ?? nil)
            .flatMap(PosterServerLabel.init(rawValue:)) ?? .underTitle
        // Posters for older layouts, and for a style a newer version added.
        continueReadingStyle = ((try? c.decodeIfPresent(String.self, forKey: .continueReadingStyle)) ?? nil)
            .flatMap(ContinueReadingStyle.init(rawValue:)) ?? .posters
        seeAllLayout = ((try? c.decodeIfPresent(String.self, forKey: .seeAllLayout)) ?? nil)
            .flatMap(HomeGridLayout.init(rawValue:)) ?? .grid
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(order.map(\.rawValue), forKey: .order)
        try c.encode(hidden.map(\.rawValue).sorted(), forKey: .hidden)
        if serverRows != .merged { try c.encode(serverRows.rawValue, forKey: .serverRows) }
        if serverLabel != .underTitle { try c.encode(serverLabel.rawValue, forKey: .serverLabel) }
        if continueReadingStyle != .posters {
            try c.encode(continueReadingStyle.rawValue, forKey: .continueReadingStyle)
        }
        if seeAllLayout != .grid { try c.encode(seeAllLayout.rawValue, forKey: .seeAllLayout) }
    }

    /// Whether `kind`'s row shows every server's series in one row.
    /// Continue Reading always does (John, 2026-12-08: Row per Server
    /// "should not affect Continue Reading"); the other feeds follow
    /// `serverRows`.
    public func mergesServers(_ kind: HomeRowKind) -> Bool {
        kind == .continueReading || serverRows == .merged
    }

    /// Puts the rows back in the default order, all shown. Keeps the
    /// server options, the Continue Reading style and the See All layout.
    public mutating func resetRows() {
        order = HomeLayout.defaultOrder
        hidden = []
    }

    /// Whether the rows are in the default order and all shown.
    public var rowsAreDefault: Bool { rows == HomeLayout.defaultOrder && hidden.isEmpty }

    /// Every kind once, in display order (hidden ones included). Kinds
    /// missing from `order` go back after the kind that precedes them in
    /// the default order.
    public var rows: [HomeRowKind] {
        var result: [HomeRowKind] = []
        for kind in order where !result.contains(kind) { result.append(kind) }
        for (i, kind) in HomeLayout.defaultOrder.enumerated() where !result.contains(kind) {
            let previous = HomeLayout.defaultOrder[..<i].last { result.contains($0) }
            let at = previous.flatMap { result.firstIndex(of: $0) }.map { $0 + 1 } ?? 0
            result.insert(kind, at: at)
        }
        return result
    }

    /// The rows to show, in order.
    public var visibleRows: [HomeRowKind] { rows.filter { !hidden.contains($0) } }

    public func isHidden(_ kind: HomeRowKind) -> Bool { hidden.contains(kind) }

    public mutating func setHidden(_ kind: HomeRowKind, _ isHidden: Bool) {
        if isHidden { hidden.insert(kind) } else { hidden.remove(kind) }
    }

    public func canMove(_ kind: HomeRowKind, by offset: Int) -> Bool {
        guard let i = rows.firstIndex(of: kind) else { return false }
        return rows.indices.contains(i + offset) && offset != 0
    }

    /// Moves a row up (negative) or down (positive), clamped to the ends.
    public mutating func move(_ kind: HomeRowKind, by offset: Int) {
        var current = rows
        guard let i = current.firstIndex(of: kind) else { return }
        let target = min(max(0, i + offset), current.count - 1)
        guard target != i else { return }
        current.remove(at: i)
        current.insert(kind, at: target)
        order = current
    }

    public var isDefault: Bool {
        rowsAreDefault && serverRows == .merged && serverLabel == .underTitle && continueReadingStyle == .posters
            && seeAllLayout == .grid
    }
}

/// A series the profile has read to the end, for the Up to Date row.
public struct CaughtUpEntry: Codable, Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    public var chapterCount: Int
    public var caughtUpAt: Date

    public var id: SeriesRef { series.ref }

    public init(series: SeriesSummary, chapterCount: Int, caughtUpAt: Date) {
        self.series = series
        self.chapterCount = chapterCount
        self.caughtUpAt = caughtUpAt
    }

    private enum CodingKeys: String, CodingKey { case series, chapterCount, caughtUpAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        series = try c.decode(SeriesSummary.self, forKey: .series)
        // Zero means "caught up with whatever there is".
        chapterCount = c.tolerant(.chapterCount, default: 0)
        caughtUpAt = c.tolerant(.caughtUpAt, default: .distantPast)
    }
}

/// Browsing preferences for one profile: Home layout, library sorts and
/// reading styles, poster size, and the Home rows the app keeps itself.
public struct BrowsePreferences: Codable, Hashable, Sendable {
    public var home: HomeLayout
    /// The profile's poster size, Normal (`.standard`, the default) or
    /// Large, and the layout of libraries that don't set their own. Since
    /// 2026-12-08 the profile-wide setting is never List (John: list and
    /// grid are their own setting, and Home's rows never drew a list): a
    /// saved List reads as Normal and moves to See All's list
    /// (`HomeLayout.seeAllLayout`); a library keeps its own List
    /// (`LibraryOptions.display`). Grid by
    /// default. Saved as "posterLayout" since 2026-12-01, when Grid became
    /// the default for every library (John): the older "gridDensity" key is
    /// read only for Large Grid, so a List that came from the old Small
    /// poster size ("compact") or an earlier default reads as Grid. A
    /// library's own layout (`LibraryOptions.display`) is kept as chosen.
    /// A Large Grid read from the old key is saved back under it until it
    /// changes, so loading and saving never moves a value between keys
    /// (`SavedDataUpgradeTests.testEveryFieldMayBeMissing`).
    public var gridDensity: GridDensity {
        didSet { layoutKey.isOld = false }
    }
    /// Whether `gridDensity` came from the old "gridDensity" key and is
    /// unchanged. Not part of equality.
    private var layoutKey = LayoutKey()
    /// What posters showed under the title. Kept so old data decodes; posters
    /// show only the title now (2026-11-30) and nothing reads it.
    public var posterCaption: PosterCaption
    /// Shows "40%" as a badge in the bottom right corner of a started
    /// poster, and "(40%)" on series pages. Off by default (John, 2026-11-30:
    /// an option); saved data from before, which only stored it when off,
    /// reads as off too.
    public var showsProgressPercent: Bool
    /// Shows the series' author under the title on Library and Collection
    /// posters, in a smaller, lighter line (John, 2026-12-02). On by
    /// default; saved only when off. Home posters keep their
    /// "Server · Library" line instead (John's pick, 2026-12-02).
    public var showsAuthor: Bool
    /// Shows a heart in the top-left corner of a favorite's poster (John,
    /// 2026-12-13). On by default; saved only when off.
    public var showsFavoriteMark: Bool
    /// Keyed by `LibraryKey.storageKey`.
    public var libraries: [String: LibraryOptions]
    /// Sort, grid order and filter for libraries without their own.
    public var libraryDefaults: LibraryDefaults
    /// Series removed from Continue Reading, keyed by `SeriesRef.storageKey`,
    /// with when. A series comes back once it's read again after that.
    public var dismissedContinueReading: [String: Date]
    /// Newest first, at most `caughtUpLimit`.
    public var caughtUp: [CaughtUpEntry]
    /// The series page's Bookmarks section for series without their own
    /// choice: collapsed to its header by default, out of the way until
    /// needed (John, 2026-11-30).
    public var bookmarksSection: SectionDisclosure
    /// Series whose Bookmarks section differs from `bookmarksSection`
    /// (the header was tapped there), keyed by `SeriesRef.storageKey`.
    /// Only differences are kept, at most `seriesSectionLimit`.
    public var seriesBookmarksSection: [String: SectionDisclosure]
    /// Group by Volume (`VolumeSections`) for series without their own
    /// choice: on, so series whose files carry volumes list them by volume
    /// (John, 2026-12-08).
    public var groupsByVolume: Bool
    /// Series with their own Group by Volume, keyed by
    /// `SeriesRef.storageKey`, kept until reset; at most
    /// `seriesSectionLimit`.
    public var seriesGroupsByVolume: [String: Bool]
    /// How series pages show chapters (grid or list) unless a series
    /// has its own: rows.
    public var chapterLayout: HomeGridLayout
    /// Series whose chapter layout differs from `chapterLayout`, keyed by
    /// `SeriesRef.storageKey`. Only differences are kept, at most
    /// `seriesSectionLimit`.
    public var seriesChapterLayout: [String: HomeGridLayout]
    /// Series pages list chapters oldest first when they open; off, newest
    /// first (the default; John, 2026-12-14). The arrow on a page's
    /// Chapters line flips it for that visit.
    public var chaptersOldestFirst: Bool

    /// Keeps AppState small (tvOS UserDefaults is about 1 MB).
    public static let caughtUpLimit = 30
    public static let dismissedLimit = 100
    public static let seriesSectionLimit = 200

    public init(home: HomeLayout = .default, gridDensity: GridDensity = .default,
                posterCaption: PosterCaption = .default, showsProgressPercent: Bool = false, showsAuthor: Bool = true, showsFavoriteMark: Bool = true, libraries: [String: LibraryOptions] = [:], dismissedContinueReading: [String: Date] = [:],
                caughtUp: [CaughtUpEntry] = [], libraryDefaults: LibraryDefaults = .default,
                bookmarksSection: SectionDisclosure = .collapsed,
                seriesBookmarksSection: [String: SectionDisclosure] = [:],
                groupsByVolume: Bool = true, seriesGroupsByVolume: [String: Bool] = [:],
                chapterLayout: HomeGridLayout = .list, seriesChapterLayout: [String: HomeGridLayout] = [:],
                chaptersOldestFirst: Bool = false) {
        self.home = home
        self.chaptersOldestFirst = chaptersOldestFirst
        self.chapterLayout = chapterLayout
        self.seriesChapterLayout = seriesChapterLayout
        self.groupsByVolume = groupsByVolume
        self.seriesGroupsByVolume = seriesGroupsByVolume
        self.bookmarksSection = bookmarksSection
        self.seriesBookmarksSection = seriesBookmarksSection
        self.libraryDefaults = libraryDefaults
        self.gridDensity = gridDensity
        self.posterCaption = posterCaption
        self.showsProgressPercent = showsProgressPercent
        self.showsAuthor = showsAuthor
        self.showsFavoriteMark = showsFavoriteMark
        self.libraries = libraries
        self.dismissedContinueReading = dismissedContinueReading
        self.caughtUp = caughtUp
    }

    // No `theme` key: Settings > Theme was removed (2026-11-28). A stored
    // "theme" value from an older version is ignored, and dropped on save.
    private enum CodingKeys: String, CodingKey { case home, gridDensity, posterLayout, posterCaption, showsProgressPercent, showsAuthor, showsFavoriteMark, libraries, dismissedContinueReading, caughtUp, libraryDefaults, bookmarksSection, seriesBookmarksSection, groupsByVolume, seriesGroupsByVolume, chapterLayout, seriesChapterLayout, chaptersOldestFirst }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        home = (try? c.decodeIfPresent(HomeLayout.self, forKey: .home)) ?? .default
        if let layout = try? c.decodeIfPresent(GridDensity.self, forKey: .posterLayout) {
            gridDensity = layout
        } else {
            let old = try? c.decodeIfPresent(GridDensity.self, forKey: .gridDensity)
            gridDensity = old == .large ? .large : .default
            layoutKey.isOld = old == .large
        }
        if gridDensity == .list {
            // List left the poster sizes (2026-12-08): Normal posters, and
            // See All keeps the list this profile chose.
            gridDensity = .standard
            home.seeAllLayout = .list
        }
        posterCaption = (try? c.decodeIfPresent(PosterCaption.self, forKey: .posterCaption)) ?? .default
        showsProgressPercent = (try? c.decodeIfPresent(Bool.self, forKey: .showsProgressPercent)) ?? false
        showsAuthor = (try? c.decodeIfPresent(Bool.self, forKey: .showsAuthor)) ?? true
        showsFavoriteMark = (try? c.decodeIfPresent(Bool.self, forKey: .showsFavoriteMark)) ?? true
        // One unreadable entry costs that entry, not the list.
        libraries = c.tolerantDictionary(.libraries)
        dismissedContinueReading = c.tolerantDictionary(.dismissedContinueReading)
        caughtUp = c.tolerantArray(.caughtUp)
        libraryDefaults = (try? c.decodeIfPresent(LibraryDefaults.self, forKey: .libraryDefaults)) ?? .default
        bookmarksSection = (try? c.decodeIfPresent(SectionDisclosure.self, forKey: .bookmarksSection)) ?? .collapsed
        seriesBookmarksSection = c.tolerantDictionary(.seriesBookmarksSection)
        groupsByVolume = (try? c.decodeIfPresent(Bool.self, forKey: .groupsByVolume)) ?? true
        seriesGroupsByVolume = c.tolerantDictionary(.seriesGroupsByVolume)
        chapterLayout = (try? c.decodeIfPresent(HomeGridLayout.self, forKey: .chapterLayout)) ?? .list
        seriesChapterLayout = c.tolerantDictionary(.seriesChapterLayout)
        chaptersOldestFirst = (try? c.decodeIfPresent(Bool.self, forKey: .chaptersOldestFirst)) ?? false
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if !home.isDefault { try c.encode(home, forKey: .home) }
        if gridDensity != .default {
            try c.encode(gridDensity, forKey: layoutKey.isOld ? .gridDensity : .posterLayout)
        }
        if posterCaption != .default { try c.encode(posterCaption, forKey: .posterCaption) }
        if showsProgressPercent { try c.encode(showsProgressPercent, forKey: .showsProgressPercent) }
        if !showsAuthor { try c.encode(showsAuthor, forKey: .showsAuthor) }
        if !showsFavoriteMark { try c.encode(showsFavoriteMark, forKey: .showsFavoriteMark) }
        if !libraries.isEmpty { try c.encode(libraries, forKey: .libraries) }
        if !dismissedContinueReading.isEmpty { try c.encode(dismissedContinueReading, forKey: .dismissedContinueReading) }
        if !caughtUp.isEmpty { try c.encode(caughtUp, forKey: .caughtUp) }
        if !libraryDefaults.isDefault { try c.encode(libraryDefaults, forKey: .libraryDefaults) }
        if bookmarksSection != .collapsed { try c.encode(bookmarksSection, forKey: .bookmarksSection) }
        if !seriesBookmarksSection.isEmpty { try c.encode(seriesBookmarksSection, forKey: .seriesBookmarksSection) }
        if !groupsByVolume { try c.encode(groupsByVolume, forKey: .groupsByVolume) }
        if !seriesGroupsByVolume.isEmpty { try c.encode(seriesGroupsByVolume, forKey: .seriesGroupsByVolume) }
        if chapterLayout != .list { try c.encode(chapterLayout, forKey: .chapterLayout) }
        if !seriesChapterLayout.isEmpty { try c.encode(seriesChapterLayout, forKey: .seriesChapterLayout) }
        if chaptersOldestFirst { try c.encode(chaptersOldestFirst, forKey: .chaptersOldestFirst) }
    }

    /// The series page's Bookmarks section for `series`: its own choice,
    /// else `bookmarksSection`.
    public func bookmarksSection(for series: SeriesRef) -> SectionDisclosure {
        seriesBookmarksSection[series.storageKey] ?? bookmarksSection
    }

    /// Remembers `series`' choice; one that matches the default is not an
    /// override and is dropped.
    public mutating func setBookmarksSection(_ value: SectionDisclosure, for series: SeriesRef) {
        let key = series.storageKey
        seriesBookmarksSection[key] = value == bookmarksSection ? nil : value
        while seriesBookmarksSection.count > Self.seriesSectionLimit,
              let drop = seriesBookmarksSection.keys.filter({ $0 != key }).min() {
            seriesBookmarksSection[drop] = nil
        }
    }

    /// Changes the default; series choices that now match it are dropped.
    public mutating func setBookmarksSectionDefault(_ value: SectionDisclosure) {
        bookmarksSection = value
        seriesBookmarksSection = seriesBookmarksSection.filter { $0.value != value }
    }

    /// How `series`' page shows its chapters: its own choice, else
    /// `chapterLayout`.
    public func chapterLayout(for series: SeriesRef) -> HomeGridLayout {
        seriesChapterLayout[series.storageKey] ?? chapterLayout
    }

    /// Remembers `series`' layout; one that matches the default is not an
    /// override and is dropped.
    public mutating func setChapterLayout(_ value: HomeGridLayout, for series: SeriesRef) {
        let key = series.storageKey
        seriesChapterLayout[key] = value == chapterLayout ? nil : value
        while seriesChapterLayout.count > Self.seriesSectionLimit,
              let drop = seriesChapterLayout.keys.filter({ $0 != key }).min() {
            seriesChapterLayout[drop] = nil
        }
    }

    /// Changes the default; series layouts that now match it are dropped.
    public mutating func setChapterLayoutDefault(_ value: HomeGridLayout) {
        chapterLayout = value
        seriesChapterLayout = seriesChapterLayout.filter { $0.value != value }
    }

    public func options(for key: LibraryKey) -> LibraryOptions {
        libraries[key.storageKey] ?? LibraryOptions()
    }

    /// The library's own options with unset sort, grid order and filter
    /// taken from `libraryDefaults`.
    public func resolvedOptions(for key: LibraryKey) -> LibraryOptions {
        options(for: key).resolved(with: libraryDefaults)
    }

    public mutating func setOptions(_ options: LibraryOptions, for key: LibraryKey) {
        libraries[key.storageKey] = options.isEmpty ? nil : options
    }

    /// The reading style of the first of `series`' libraries/categories
    /// that has one.
    public func readingStyle(for series: SeriesSummary) -> LibraryReadingStyle? {
        for id in series.memberCategoryIDs ?? [] {
            if let style = libraries[LibraryKey(serverID: series.ref.serverID, categoryID: id).storageKey]?.readingStyle {
                return style
            }
        }
        return nil
    }

    // MARK: Continue Reading

    public mutating func dismissFromContinueReading(_ ref: SeriesRef, at now: Date) {
        dismissedContinueReading[ref.storageKey] = now
        if dismissedContinueReading.count > Self.dismissedLimit,
           let oldest = dismissedContinueReading.min(by: { $0.value < $1.value })?.key {
            dismissedContinueReading[oldest] = nil
        }
    }

    /// Drops finished series and dismissed ones (John, 2026-12-09: "once
    /// finished, it should be dropped from continue reading").
    ///
    /// A series is finished when the server's listing says every chapter
    /// is read (`SeriesSummary.isFinished`) and that listing is this
    /// profile's own reading (`listingIsOwn`: it syncs progress there;
    /// otherwise the server's counts are someone else's), or when it's in
    /// this profile's Up to Date and wasn't read after it got there
    /// (`lastRead`), which covers lists whose summaries don't carry counts
    /// or carry old ones (this profile's own Continue Reading, the Top
    /// Shelf). It comes back once
    /// a new chapter shows up: the listing has an unread chapter again,
    /// and the reload takes it out of Up to Date (`pruneCaughtUp`) or its
    /// series page does (`noteCaughtUp`).
    ///
    /// A dismissed series comes back once `lastRead` says it was read
    /// after being dismissed.
    public func filterContinueReading(_ series: [SeriesSummary], lastRead: (SeriesRef) -> Date?,
                                      listingIsOwn: (SeriesRef) -> Bool = { _ in true }) -> [SeriesSummary] {
        let caughtUpAt = Dictionary(caughtUp.map { ($0.series.ref, $0.caughtUpAt) }, uniquingKeysWith: { a, _ in a })
        return series.filter { s in
            if s.isFinished, listingIsOwn(s.ref) { return false }
            if let at = caughtUpAt[s.ref], lastRead(s.ref).map({ $0 <= at }) ?? true { return false }
            guard let dismissed = dismissedContinueReading[s.ref.storageKey] else { return true }
            guard let read = lastRead(s.ref) else { return false }
            return read > dismissed
        }
    }

    // MARK: Up to Date

    /// Updates the Up to Date row from a freshly loaded series: in it when
    /// every chapter is read, out of it otherwise.
    public mutating func noteCaughtUp(_ detail: SeriesDetail, summary: SeriesSummary? = nil, now: Date) {
        let ref = detail.summary.ref
        let isCaughtUp = !detail.chapters.isEmpty && detail.chapters.allSatisfy(\.isRead)
        let existing = caughtUp.first { $0.series.ref == ref }
        guard isCaughtUp else {
            if existing != nil { caughtUp.removeAll { $0.series.ref == ref } }
            return
        }
        // The listing's counts are from before the reading.
        let series = SeriesProgressOverride(detail: detail).applied(to: summary ?? detail.summary)
        if let existing, existing.chapterCount == detail.chapters.count, existing.series == series { return }
        caughtUp.removeAll { $0.series.ref == ref }
        let date = existing?.chapterCount == detail.chapters.count ? existing!.caughtUpAt : now
        caughtUp.append(CaughtUpEntry(series: series, chapterCount: detail.chapters.count, caughtUpAt: date))
        caughtUp.sort { $0.caughtUpAt > $1.caughtUpAt }
        if caughtUp.count > Self.caughtUpLimit { caughtUp.removeLast(caughtUp.count - Self.caughtUpLimit) }
    }

    /// Drops Up to Date series that a server feed shows with unread
    /// chapters again, or, where the feed's counts are another reader's
    /// (`listingIsOwn`), with more chapters than before. Returns true if
    /// anything changed.
    @discardableResult
    public mutating func pruneCaughtUp(seenIn feeds: [SeriesSummary],
                                       listingIsOwn: (SeriesRef) -> Bool = { _ in true }) -> Bool {
        let listed = Dictionary(grouping: feeds, by: \.ref)
        let before = caughtUp.count
        caughtUp.removeAll { entry in
            (listed[entry.series.ref] ?? []).contains {
                listingIsOwn($0.ref) ? ($0.unreadCount ?? 0) > 0 : ($0.chapterCount ?? 0) > entry.chapterCount
            }
        }
        return caughtUp.count != before
    }

    /// Removes everything that belongs to a server.
    public mutating func removeServer(_ id: UUID) {
        let prefix = id.uuidString + "|"
        libraries = libraries.filter { !$0.key.hasPrefix(prefix) }
        dismissedContinueReading = dismissedContinueReading.filter { !$0.key.hasPrefix(prefix) }
        caughtUp.removeAll { $0.series.ref.serverID == id }
        seriesBookmarksSection = seriesBookmarksSection.filter { !$0.key.hasPrefix(prefix) }
        seriesGroupsByVolume = seriesGroupsByVolume.filter { !$0.key.hasPrefix(prefix) }
        seriesChapterLayout = seriesChapterLayout.filter { !$0.key.hasPrefix(prefix) }
    }

    public var isDefault: Bool { self == BrowsePreferences() }
}

/// Which key `BrowsePreferences.gridDensity` is saved under. Always equal,
/// so it never makes two preferences differ.
private struct LayoutKey: Hashable, Sendable {
    var isOld = false
    static func == (_: LayoutKey, _: LayoutKey) -> Bool { true }
    func hash(into hasher: inout Hasher) {}
}
