import Foundation

/// Runs a `SearchQuery` with operators on every server (Search on iPhone
/// and iPad). Servers only search text, so each server is asked for:
/// 1. each piece of text in the query (`SearchQuery.textSearches`);
/// 2. each genre, tag, status or collection filter, through its library
///    filter or collection when it has one (`series(for:on:)`); a server
///    without one skips
///    that filter and says so (`ServerSearchResults.skippedFilters`);
/// 3. the profile's own series (favorites, reading, downloaded) when a
///    branch of the query names nothing to fetch (`is:unread is:favorite`).
/// For `progress:`, `pages:`, `chapters:` and `volumes:`, series whose
/// listing leaves the number out have it fetched (`countLimit` at most).
/// Every series found is then checked against the whole query in the app
/// (`SearchQuery.matches`), best title match first.
public enum OperatorSearch {
    /// What the app knows about the profile's own series.
    public struct Local: Sendable {
        /// Favorites, series with progress, downloads, list series and
        /// series with bookmarks or highlights, for queries that name only
        /// states or lists.
        public var series: [SeriesSummary]
        public var state: @Sendable (SearchQuery.State, SeriesSummary) -> Bool?
        /// Whether a series is in the profile's list of that name (`list:`;
        /// an empty name: in any list).
        public var inList: @Sendable (String, SeriesSummary) -> Bool?
        public var lastRead: [SeriesRef: Date]
        /// Counts the app already has.
        public var counts: [SeriesRef: SeriesCount]
        /// Keeps the counts a search fetched, so the next one needn't.
        public var saveCounts: @MainActor @Sendable ([SeriesRef: SeriesCount]) -> Void

        public init(series: [SeriesSummary] = [],
                    state: @escaping @Sendable (SearchQuery.State, SeriesSummary) -> Bool? = { _, _ in nil },
                    inList: @escaping @Sendable (String, SeriesSummary) -> Bool? = { _, _ in nil },
                    lastRead: [SeriesRef: Date] = [:], counts: [SeriesRef: SeriesCount] = [:],
                    saveCounts: @escaping @MainActor @Sendable ([SeriesRef: SeriesCount]) -> Void = { _ in }) {
            self.series = series
            self.state = state
            self.inList = inList
            self.lastRead = lastRead
            self.counts = counts
            self.saveCounts = saveCounts
        }
    }

    /// Series collected per facet list, and the most a list fetches.
    public static let facetLimit = 300
    /// Series per server whose count is fetched for a number filter.
    public static let countLimit = 150

    public static func run(_ query: SearchQuery, on servers: [MangaServer], local: Local) async -> [ServerSearchResults] {
        guard query.root != nil else { return [] }
        return await withTaskGroup(of: (Int, ServerSearchResults).self) { group in
            for (index, server) in servers.enumerated() {
                group.addTask { (index, await run(query, on: server, local: local)) }
            }
            var out = [ServerSearchResults?](repeating: nil, count: servers.count)
            for await (index, result) in group { out[index] = result }
            return out.compactMap { $0 }.filter { !$0.series.isEmpty || $0.errorMessage != nil || $0.narrowedPartly }
        }
    }

    static func run(_ query: SearchQuery, on server: MangaServer, local: Local) async -> ServerSearchResults {
        let config = server.config
        var found: [String: Set<SeriesRef>] = [:]
        var candidates: [SeriesSummary] = []
        var failure: String?
        for text in query.textSearches {
            do {
                let series = try await server.search(text)
                found[text] = Set(series.map(\.ref))
                candidates += series
            } catch {
                failure = failure ?? userMessage(error)
            }
        }
        var lists: [SearchQuery.Facet: Set<SeriesRef>] = [:]
        var skipped = 0
        for facet in query.facets {
            guard supports(server, facet) else { skipped += 1; continue }
            let result = await series(for: facet, on: server)
            if let message = result.errorMessage { failure = failure ?? message; continue }
            lists[facet] = Set(result.series.map(\.ref))
            candidates += result.series
        }
        if query.needsLocalSeries {
            candidates += local.series.filter { $0.ref.serverID == config.id }
        }
        let foundBy = found, facetLists = lists
        var context = SearchQuery.Context(
            serverFound: { term, series in
                let t = SearchMatch.fold(term)
                return foundBy.contains { SearchMatch.fold($0.key).contains(t) && $0.value.contains(series.ref) }
            },
            facet: { facet, series in facetLists[facet].map { $0.contains(series.ref) } },
            state: { state, series in local.state(state, series) },
            serverName: { _ in config.name },
            inList: local.inList,
            lastRead: { local.lastRead[$0.ref] })
        var seen = Set<SeriesRef>()
        candidates = candidates.filter { seen.insert($0.ref).inserted }
        var uncounted = false
        let numbers = query.numberFields
        if !numbers.isEmpty {
            candidates = candidates.filter { query.mayMatch($0, context: context) }
            let unknown = candidates.filter { s in numbers.contains { $0.value(s, local.counts[s.ref]) == nil } }
            uncounted = unknown.count > countLimit
            let fetched = await fetchCounts(unknown.prefix(countLimit).map(\.ref), on: server)
            await local.saveCounts(fetched)
            let counts = local.counts.merging(fetched) { $1 }
            context.count = { counts[$0.ref] }
        }
        let matched = candidates.filter { query.matches($0, context: context) }
        let ranked = SearchMatch.rank(matched, query: query.textSearches.first ?? "")
        var result = ServerSearchResults(server: config, series: ranked,
                                         errorMessage: ranked.isEmpty ? failure : nil)
        result.skippedFilters = skipped
        result.narrowedPartly = uncounted
        return result
    }

    /// A few at a time, like the posters' counts. One that fails stays
    /// unknown.
    private static func fetchCounts(_ refs: [SeriesRef], on server: MangaServer) async -> [SeriesRef: SeriesCount] {
        await withTaskGroup(of: (SeriesRef, SeriesCount?).self) { group in
            var waiting = refs[...]
            func next() {
                guard let ref = waiting.popFirst() else { return }
                group.addTask { (ref, try? await server.chapterCount(seriesID: ref.seriesID)) }
            }
            for _ in 0..<4 { next() }
            var out: [SeriesRef: SeriesCount] = [:]
            for await (ref, count) in group {
                out[ref] = count
                if !Task.isCancelled { next() }
            }
            return out
        }
    }

    private static func series(for facet: SearchQuery.Facet, on server: MangaServer) async -> ServerSearchResults {
        if let filter = facet.filter { return await GenreSearch.run(filter: filter, on: server, limit: facetLimit) }
        guard case .collection(let name) = facet else { return ServerSearchResults(server: server.config, series: []) }
        let wanted = SearchMatch.fold(name)
        func named(_ title: String) -> Bool { SearchMatch.fold(title).contains(wanted) }
        do {
            var found: [SeriesSummary] = []
            func collect(_ load: (Int) async throws -> Paged<SeriesSummary>) async throws {
                var page = 1
                while found.count < facetLimit {
                    let batch = try await load(page)
                    found += batch.items
                    guard batch.hasMore, !batch.items.isEmpty else { break }
                    page += 1
                }
            }
            if server.collectionSupport.contains(.collections) {
                for item in try await server.collections(.collection) where named(item.title) {
                    try await collect { try await server.series(in: item, page: $0, pageSize: 60) }
                }
            } else {
                for category in try await server.categories() where named(category.name) {
                    try await collect { try await server.series(in: category, page: $0, pageSize: 60) }
                }
            }
            return ServerSearchResults(server: server.config, series: found)
        } catch {
            return ServerSearchResults(server: server.config, series: [], errorMessage: userMessage(error))
        }
    }

    /// The names `collection:` can find on a server: Kavita's collections,
    /// Suwayomi's categories.
    public static func collectionNames(on server: MangaServer) async -> [String] {
        guard supports(server, .collection("")) else { return [] }
        if server.collectionSupport.contains(.collections) {
            return ((try? await server.collections(.collection)) ?? []).map(\.title)
        }
        return ((try? await server.categories()) ?? []).map(\.name)
    }

    private static func supports(_ server: MangaServer, _ facet: SearchQuery.Facet) -> Bool {
        let support = server.libraryFilterSupport
        switch facet {
        case .genre: return support.contains(.genres)
        case .status: return support.contains(.status)
        case .missing: return support.contains(.missingNames)
        // Suwayomi's categories are its collections.
        case .collection: return server.collectionSupport.contains(.collections) || server.config.kind == .suwayomi
        }
    }
}
