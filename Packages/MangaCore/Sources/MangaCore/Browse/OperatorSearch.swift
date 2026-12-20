import Foundation

/// Runs a `SearchQuery` with operators on every server (Search on iPhone
/// and iPad). Servers only search text, so each server is asked for:
/// 1. each piece of text in the query (`SearchQuery.textSearches`);
/// 2. each genre, tag or status filter, through its library filter when it
///    has one (`GenreSearch.run(filter:on:)`); a server without one skips
///    that filter and says so (`ServerSearchResults.skippedFilters`);
/// 3. the profile's own series (favorites, reading, downloaded) when a
///    branch of the query names nothing to fetch (`is:unread is:favorite`).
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
        /// Whether a series is in the profile's list of that name (`list:`).
        public var inList: @Sendable (String, SeriesSummary) -> Bool?

        public init(series: [SeriesSummary] = [],
                    state: @escaping @Sendable (SearchQuery.State, SeriesSummary) -> Bool? = { _, _ in nil },
                    inList: @escaping @Sendable (String, SeriesSummary) -> Bool? = { _, _ in nil }) {
            self.series = series
            self.state = state
            self.inList = inList
        }
    }

    /// Series collected per facet list, and the most a list fetches.
    public static let facetLimit = 300

    public static func run(_ query: SearchQuery, on servers: [MangaServer], local: Local) async -> [ServerSearchResults] {
        guard query.root != nil else { return [] }
        return await withTaskGroup(of: (Int, ServerSearchResults).self) { group in
            for (index, server) in servers.enumerated() {
                group.addTask { (index, await run(query, on: server, local: local)) }
            }
            var out = [ServerSearchResults?](repeating: nil, count: servers.count)
            for await (index, result) in group { out[index] = result }
            return out.compactMap { $0 }.filter { !$0.series.isEmpty || $0.errorMessage != nil }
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
            guard supports(server.libraryFilterSupport, facet) else { skipped += 1; continue }
            let result = await GenreSearch.run(filter: facet.filter, on: server, limit: facetLimit)
            if let message = result.errorMessage { failure = failure ?? message; continue }
            lists[facet] = Set(result.series.map(\.ref))
            candidates += result.series
        }
        if query.needsLocalSeries {
            candidates += local.series.filter { $0.ref.serverID == config.id }
        }
        let foundBy = found, facetLists = lists
        let context = SearchQuery.Context(
            serverFound: { term, series in
                let t = SearchMatch.fold(term)
                return foundBy.contains { SearchMatch.fold($0.key).contains(t) && $0.value.contains(series.ref) }
            },
            facet: { facet, series in facetLists[facet].map { $0.contains(series.ref) } },
            state: { state, series in local.state(state, series) },
            serverName: { _ in config.name },
            inList: local.inList)
        var seen = Set<SeriesRef>()
        let matched = candidates.filter { seen.insert($0.ref).inserted && query.matches($0, context: context) }
        let ranked = SearchMatch.rank(matched, query: query.textSearches.first ?? "")
        var result = ServerSearchResults(server: config, series: ranked,
                                         errorMessage: ranked.isEmpty ? failure : nil)
        result.skippedFilters = skipped
        return result
    }

    private static func supports(_ support: LibraryFilterSupport, _ facet: SearchQuery.Facet) -> Bool {
        switch facet {
        case .genre: return support.contains(.genres)
        case .status: return support.contains(.status)
        }
    }
}
