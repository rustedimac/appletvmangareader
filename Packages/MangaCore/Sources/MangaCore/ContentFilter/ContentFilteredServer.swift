import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Wraps a server client so every list it returns leaves out what a
/// profile's `ContentFilter` hides: Home feeds, a library's series, search,
/// and series detail (a hidden series reads as not found).
///
/// Series at a partial level (Not on Home, Blurred, Blurred and Locked)
/// stay in Library lists, search and collections, marked with their
/// `filterLevel` so the poster is blurred and the series page asks for the
/// PIN where the level says so; they're left out of Home feeds. Reading
/// lists (which open the reader without the series page) leave out the
/// Blurred and Locked ones.
///
/// The ids come from `seriesGate(for:)`, fetched once and cached for `ttl`
/// seconds, so a feed costs one or two extra requests at most every few
/// minutes. If they can't be loaded, the call fails instead of showing
/// unfiltered results.
public final class ContentFilteredServer: MangaServer, @unchecked Sendable {
    public let base: MangaServer
    public let filter: ContentFilter
    private let cache: HiddenSeriesCache<SeriesGate>
    /// Names `people()` leaves out (everything they wrote is Hidden).
    private let peopleCache: HiddenSeriesCache<Set<String>>

    /// Most extra pages fetched when a whole library page is hidden.
    // shortcut: a run of 1,000 hidden pages ends the list (48,000 series in
    // a grid); raise it with `WholeCategory.maxItems`. It also stops a feed
    // whose next link loops.
    static let maxSkippedPages = 1_000

    /// The client itself when the filter hides nothing, otherwise a wrapper.
    /// How long the hidden series are trusted before they're asked again.
    public static let gateLifetime: TimeInterval = 300

    public static func wrapping(_ server: MangaServer, filter: ContentFilter, ttl: TimeInterval = gateLifetime) -> MangaServer {
        guard filter.isActive else { return server }
        return ContentFilteredServer(base: server, filter: filter, ttl: ttl)
    }

    public init(base: MangaServer, filter: ContentFilter, ttl: TimeInterval = gateLifetime) {
        self.base = base
        self.filter = filter
        self.cache = HiddenSeriesCache(ttl: ttl)
        self.peopleCache = HiddenSeriesCache(ttl: ttl)
    }

    public var config: ServerConfig { base.config }

    /// Which series this server hides and blurs for the filter, cached.
    public func gate() async throws -> SeriesGate {
        guard filter.needsGate else { return .open }
        let base = self.base, filter = self.filter
        return try await cache.get { try await base.seriesGate(for: filter) }
    }

    /// The ids hidden on this server, cached.
    public func hiddenIDs() async throws -> Set<String> { try await gate().hidden }

    /// A series' level here: its genres, tags and age rating (`gate`) and
    /// its libraries or categories, whichever is stricter.
    func level(of series: SeriesSummary, gate: SeriesGate) -> ContentLevel {
        max(gate.level(of: series.ref.seriesID), filter.categoryLevel(of: series))
    }

    /// Library-style lists: Hidden series left out, the others marked
    /// with their level.
    func visible(_ series: [SeriesSummary], gate: SeriesGate) -> [SeriesSummary] {
        series.compactMap { s in
            let level = level(of: s, gate: gate)
            switch level {
            case .hidden: return nil
            case .visible: return s
            case .offHome, .coverBlurred, .blurred:
                var s = s
                s.filterLevel = level
                return s
            }
        }
    }

    /// Home-style lists: only Visible series.
    func onHome(_ series: [SeriesSummary], gate: SeriesGate) -> [SeriesSummary] {
        series.filter { level(of: $0, gate: gate) == .visible }
    }

    // MARK: MangaServer

    public func validate() async throws -> String { try await base.validate() }

    /// Without the libraries and categories set to Hidden.
    public func categories() async throws -> [MangaCategory] {
        let hidden = filter.hiddenCategoryIDs
        return try await base.categories().filter { !hidden.contains($0.id) }
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        let base = self.base
        return try await filteredPage(from: page) { try await base.series(in: category, page: $0, pageSize: pageSize) }
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        let base = self.base
        return try await filteredPage(from: page) {
            try await base.series(in: category, page: $0, pageSize: pageSize, sort: sort)
        }
    }

    public var libraryFilterSupport: LibraryFilterSupport { base.libraryFilterSupport }

    public var filtersTitles: Bool { base.filtersTitles }

    public var loadsPagesInParallel: Bool { base.loadsPagesInParallel }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                       filter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        let base = self.base
        return try await filteredPage(from: page) {
            try await base.series(in: category, page: $0, pageSize: pageSize, sort: sort, filter: filter)
        }
    }

    /// The library's genres, without the ones this filter hides.
    public func filterGenres(in category: MangaCategory) async throws -> [String] {
        let filter = self.filter
        return try await base.filterGenres(in: category).filter { !filter.isGenreHidden($0) }
    }

    /// The base server's letters. A letter holding only hidden series
    /// still shows; it lands on the next series.
    public func titleIndexLetters(in category: MangaCategory, filter: LibraryFilter) async throws -> Set<String>? {
        try await base.titleIndexLetters(in: category, filter: filter)
    }

    public func withAuthors(_ series: [SeriesSummary], in category: MangaCategory) async throws -> [SeriesSummary] {
        try await base.withAuthors(series, in: category)
    }

    /// One page with hidden series left out. An empty page would end
    /// paging, so this keeps going until something shows, and says how far
    /// it got (`lastPage`), so those pages aren't asked for again.
    private func filteredPage(from page: Int,
                              _ fetch: (Int) async throws -> Paged<SeriesSummary>) async throws -> Paged<SeriesSummary> {
        let gate = try await gate()
        var current = page
        var result = try await fetch(current)
        var items = visible(result.items, gate: gate)
        while items.isEmpty && result.hasMore && !result.items.isEmpty && current - page < Self.maxSkippedPages {
            try Task.checkCancellation()
            current += 1
            result = try await fetch(current)
            items = visible(result.items, gate: gate)
        }
        return Paged(items: items, hasMore: result.hasMore && !items.isEmpty, leftOut: result.leftOut, lastPage: current)
    }

    // MARK: Collections, reading lists, smart filters

    /// Forwarded, so a filtered profile still has its reading lists and
    /// collections; what's in them is filtered like any other list.
    public var collectionSupport: ServerCollectionSupport { base.collectionSupport }

    /// The server composes a collection's or reading list's cover from its
    /// members (Kavita uses a series' or chapter's cover), so it could be a
    /// Blurred or Hidden series' cover, unblurred. With anything blurred
    /// or hidden, covers are left out and the neutral placeholder shows.
    public func collections(_ kind: ServerCollectionKind) async throws -> [ServerCollection] {
        let lists = try await base.collections(kind)
        guard filter.isActive else { return lists }
        return lists.map { var list = $0; list.coverURL = nil; return list }
    }

    public func series(in collection: ServerCollection, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        let base = self.base
        return try await filteredPage(from: page) {
            try await base.series(in: collection, page: $0, pageSize: pageSize)
        }
    }

    /// A reading list's chapters, leaving out those from Hidden and
    /// Blurred and Locked series (an entry opens the reader without the
    /// series page, so it couldn't ask for the PIN first).
    public func readingListEntries(_ list: ServerCollection) async throws -> [ReadingListEntry] {
        let gate = try await gate()
        return try await base.readingListEntries(list).filter { level(of: $0.seriesSummary, gate: gate) <= .strictestOpen }
    }

    /// With nothing hidden, the server's own count. Otherwise the
    /// category's ids minus the hidden ones, so a count never gives away
    /// how many series the filter hides; nil (no count shown) when the
    /// server can't list the category.
    public func seriesCount(in category: MangaCategory) async throws -> Int? {
        if filter.hiddenCategoryIDs.contains(category.id) { return 0 }
        let hidden = try await hiddenIDs()
        if hidden.isEmpty { return try await base.seriesCount(in: category) }
        return try await seriesIDs(in: category)?.count
    }

    public func seriesIDs(in category: MangaCategory) async throws -> [String]? {
        if filter.hiddenCategoryIDs.contains(category.id) { return [] }
        let gate = try await gate()
        return try await base.seriesIDs(in: category)?.filter { gate.level(of: $0) != .hidden }
    }

    public var categoriesShareSeries: Bool { base.categoriesShareSeries }

    public var countsServerTotal: Bool { base.countsServerTotal }

    /// Home rows: only Visible series.
    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        let gate = try await gate()
        let out = gate.notOnHome.count + (filter.hasCategoryLevels ? limit : 0)
        // Ask for a few more so left-out series don't leave the row short.
        let fetch = out == 0 ? limit : limit + min(out, limit)
        return Array(onHome(try await base.feed(feed, limit: fetch), gate: gate).prefix(limit))
    }

    /// Search lists Blurred series, blurred, like Library does. A result
    /// that may be from a Hidden or a Blurred and Locked section is left
    /// out (OPDS never says which section it's from).
    public func search(_ query: String) async throws -> [SeriesSummary] {
        visible(try await base.search(query).filter { !filter.mayHide($0) }, gate: try await gate())
    }

    /// A series at a partial level loads, marked with it (for Blurred and
    /// Locked the series page asks for the PIN before it shows any of it);
    /// a Hidden one reads as not found.
    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        let gate = try await gate()
        if gate.level(of: seriesID) == .hidden { throw MangaError.notFound }
        var detail = try await base.seriesDetail(seriesID)
        let level = level(of: detail.summary, gate: gate)
        if level == .hidden { throw MangaError.notFound }
        detail.summary.filterLevel = level
        return detail
    }

    public func chapterCount(seriesID: String) async throws -> SeriesCount {
        if try await gate().level(of: seriesID) == .hidden { throw MangaError.notFound }
        return try await base.chapterCount(seriesID: seriesID)
    }

    public func markRead(chapters: [Chapter], libraryID: String?) async throws {
        try await base.markRead(chapters: chapters, libraryID: libraryID)
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        try await base.pages(for: chapter)
    }

    public func page(_ index: Int, of chapter: Chapter) async throws -> PageDescriptor? {
        try await base.page(index, of: chapter)
    }

    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        await base.chapterCoverURL(for: chapter)
    }

    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        try await base.saveProgress(chapter: chapter, libraryID: libraryID, page: page, completed: completed)
    }

    public func markUnread(chapters: [Chapter]) async throws {
        try await base.markUnread(chapters: chapters)
    }

    public func markSeriesUnread(_ seriesID: String) async throws {
        try await base.markSeriesUnread(seriesID)
    }

    public func authorize(_ request: URLRequest) -> URLRequest { base.authorize(request) }

    public func contentFacets() async throws -> ContentFacets { try await base.contentFacets() }
    public func readingStyle(for series: SeriesSummary) async -> LibraryReadingStyle? {
        await base.readingStyle(for: series)
    }
    /// The base list while nothing is Hidden. With Hidden series none:
    /// servers list publishers without their series, so a publisher of
    /// only Hidden series can't be told apart (fails closed, like the gate).
    public func publishers() async throws -> [String] {
        try await gate().hidden.isEmpty ? base.publishers() : []
    }

    /// Every language: a language names no series, so nothing is given away.
    public func languages() async throws -> [String] { try await base.languages() }

    /// The base list, less anyone whose every series is Hidden: the
    /// writers of hidden series are looked up and kept only if a search
    /// for them finds a series this profile sees. The dropped names are
    /// cached like the gate.
    public func people() async throws -> [Person] {
        let all = try await base.people()
        let hidden = try await gate().hidden
        guard !hidden.isEmpty, !all.isEmpty else { return all }
        let base = self.base, listed = Set(all.map(\.id))
        let dropped = try await peopleCache.get {
            await Self.hiddenOnlyPeople(listed: listed, hidden: hidden, on: base)
        }
        return all.filter { !dropped.contains($0.id) }
    }

    /// Hidden series whose writers `people()` looks up, at most.
    // shortcut: past 200 hidden series, writers of the rest stay listed;
    // fine while a filter hides a few hundred series at most.
    static let maxPeopleChecks = 200
    /// Requests `people()` runs at once.
    static let peopleWidth = 8

    static func hiddenOnlyPeople(listed: Set<String>, hidden: Set<String>, on base: MangaServer) async -> Set<String> {
        let ids = Array(hidden.sorted().prefix(maxPeopleChecks))
        let credits = await inBatches(ids) { id in (try? await base.seriesDetail(id))?.authors ?? [] }
        let suspects = Set(credits.joined().flatMap(Person.names(inCredit:)).map(LibraryFilter.fold)).intersection(listed)
        let seen = await inBatches(Array(suspects)) { name -> String? in
            let found = (try? await base.search(name)) ?? []
            let visible = found.contains { s in
                !hidden.contains(s.ref.seriesID) && (s.authors.map { $0.contains { LibraryFilter.fold($0).contains(name) } } ?? true)
            }
            return visible ? name : nil
        }
        return suspects.subtracting(seen.compactMap { $0 })
    }

    /// `work` over `items`, `peopleWidth` at a time.
    static func inBatches<T: Sendable, R: Sendable>(_ items: [T], _ work: @escaping @Sendable (T) async -> R) async -> [R] {
        var out: [R] = []
        for start in stride(from: 0, to: items.count, by: peopleWidth) {
            let batch = items[start..<min(start + peopleWidth, items.count)]
            out += await withTaskGroup(of: R.self) { group in
                for item in batch { group.addTask { await work(item) } }
                var rs: [R] = []
                for await r in group { rs.append(r) }
                return rs
            }
        }
        return out
    }

    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        if filter == self.filter.hidingPart { return try await hiddenIDs() }
        for level in ContentLevel.partial where self.filter.usesByMetadata(level) && filter == self.filter.part(level) {
            return try await gate().ids(at: level)
        }
        return try await base.hiddenSeriesIDs(for: filter)
    }

    public func seriesGate(for filter: ContentFilter) async throws -> SeriesGate {
        guard filter == self.filter else { return try await base.seriesGate(for: filter) }
        do {
            return try await gate()
        } catch {
            // For series already listed or open: while the server doesn't
            // answer, they go by what it said last.
            guard let last = await cache.value else { throw error }
            return last
        }
    }
}

public extension MangaServer {
    /// The client under a `ContentFilteredServer`, for optional
    /// capabilities such as `BookProviding` and `BookmarkSyncing` that the
    /// wrapper doesn't forward. Lists still go through the wrapper.
    var unfiltered: MangaServer {
        if let filtered = self as? ContentFilteredServer { return filtered.base.unfiltered }
        // The book reader's offline server is the book provider itself.
        if self is OfflineBookServer { return self }
        if let offline = self as? OfflineServer { return offline.base.unfiltered }
        return self
    }
}

/// One cached value with a time limit. Concurrent callers share a fetch.
actor HiddenSeriesCache<Value: Sendable> {
    let ttl: TimeInterval
    private(set) var value: Value?
    private var fetchedAt: Date?
    private var inFlight: Task<Value, Error>?

    init(ttl: TimeInterval) {
        self.ttl = ttl
    }

    func get(_ fetch: @escaping @Sendable () async throws -> Value) async throws -> Value {
        if let value, let fetchedAt, Date().timeIntervalSince(fetchedAt) < ttl { return value }
        if let inFlight { return try await inFlight.value }
        let task = Task { try await fetch() }
        inFlight = task
        do {
            let fresh = try await task.value
            value = fresh
            fetchedAt = Date()
            inFlight = nil
            return fresh
        } catch {
            inFlight = nil
            throw error
        }
    }

    func invalidate() {
        value = nil
        fetchedAt = nil
    }
}
