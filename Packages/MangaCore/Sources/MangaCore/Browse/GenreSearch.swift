import Foundation

/// The series page's tappable genres and tags (John, 2026-11-29): every
/// series on the same server with that genre.
public enum GenreSearch {
    /// Series per library request, and the most collected in all.
    static let pageSize = 60

    /// Series on `server` with the genre `name`. Servers that filter by
    /// genre are asked library by library (pages start at 1), with series
    /// in several libraries listed once; others get a text search for the
    /// name, the closest they offer.
    public static func run(_ name: String, on server: MangaServer, limit: Int = 180) async -> ServerSearchResults {
        guard let query = CrossServerSearch.normalize(name) else {
            return ServerSearchResults(server: server.config, series: [])
        }
        guard server.libraryFilterSupport.contains(.genres) else {
            do {
                return ServerSearchResults(server: server.config, series: try await server.search(query))
            } catch {
                return ServerSearchResults(server: server.config, series: [], errorMessage: userMessage(error))
            }
        }
        return await run(filter: LibraryFilter(genres: [query]), on: server, limit: limit)
    }

    /// Series on `server` that pass a library filter, library by library,
    /// each once. The caller checks the server supports the filter.
    public static func run(filter: LibraryFilter, on server: MangaServer, limit: Int = 180,
                           sort: LibrarySort = .titleAscending) async -> ServerSearchResults {
        do {
            var seen = Set<SeriesRef>()
            var found: [SeriesSummary] = []
            for category in try await server.categories() {
                var page = 1
                while found.count < limit {
                    try Task.checkCancellation()
                    let batch = try await server.series(in: category, page: page, pageSize: pageSize,
                                                        sort: sort, filter: filter)
                    for series in batch.items where seen.insert(series.ref).inserted { found.append(series) }
                    guard batch.hasMore, !batch.items.isEmpty else { break }
                    page = (batch.lastPage ?? page) + 1
                }
                if found.count >= limit { break }
            }
            // Libraries were asked one after another: put them in one order.
            return ServerSearchResults(server: server.config, series: sort.ordered(Array(found.prefix(limit))))
        } catch {
            return ServerSearchResults(server: server.config, series: [], errorMessage: userMessage(error))
        }
    }

    /// A Browse page's genre or tag (`name`, under every spelling the app
    /// knows, `GenreVocabulary.spellings`) on `server`, narrowed by the
    /// page's status and read filter and in its order. A server that can't
    /// filter by genre gets a text search for the name.
    public static func facet(_ name: String, on server: MangaServer, filter: LibraryFilter = .empty,
                             sort: LibrarySort = .titleAscending, limit: Int = 180) async -> ServerSearchResults {
        guard server.libraryFilterSupport.contains(.genres) else {
            var found = await run(name, on: server, limit: limit)
            found.series = sort.ordered(found.series)
            return found
        }
        var wanted = filter
        wanted.genres = Set(GenreVocabulary.spellings(name))
        return await run(filter: wanted.limited(to: server.libraryFilterSupport), on: server, limit: limit, sort: sort)
    }

    /// A Browse page narrowed further (D8): series that also carry every
    /// name in `also` and none in `without`. Each extra name is one more
    /// genre listing on the server, matched by series, so it works the same
    /// on every server that filters by genre; others ignore them.
    public static func facet(_ name: String, on server: MangaServer, also: Set<String>, without: Set<String>,
                             filter: LibraryFilter = .empty, sort: LibrarySort = .titleAscending,
                             limit: Int = 180, cache: GenreRefCache? = nil) async -> ServerSearchResults {
        var found = await facet(name, on: server, filter: filter, sort: sort, limit: limit)
        guard found.errorMessage == nil, !found.series.isEmpty,
              server.libraryFilterSupport.contains(.genres) else { return found }
        for other in also.union(without) {
            let key = "\(server.config.id)|\(LibraryFilter.fold(other))"
            let listed: (refs: Set<SeriesRef>, capped: Bool)
            if let cached = await cache?.get(key) {
                listed = cached
            } else {
                let series = await facet(other, on: server, limit: narrowLimit + 1).series
                listed = (Set(series.prefix(narrowLimit).map(\.ref)), series.count > narrowLimit)
                await cache?.set(key, listed)
            }
            if listed.capped { found.narrowedPartly = true }
            found.series.removeAll { listed.refs.contains($0.ref) != also.contains(other) }
        }
        return found
    }

    /// Series per extra name when narrowing a page.
    public static let narrowLimit = 600
}

public extension SmartListRules {
    /// A Browse page as smart list rules: every name in `including` (one
    /// rule each, so all must match) and none in `excluding`. Names on the
    /// app's genre list are Genre rules, the rest Tag rules. From the whole
    /// library, or `server` alone.
    static func browsePage(including: [String], excluding: [String], server: String? = nil) -> SmartListRules {
        func field(_ name: String) -> SmartListField { GenreVocabulary.kind(of: name) == .tag ? .tag : .genre }
        var rules = including.map { SmartListRule(field: field($0), comparison: .isAny, values: [$0]) }
        for (f, names) in Dictionary(grouping: excluding, by: field).sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            rules.append(SmartListRule(field: f, comparison: .isNone, values: names.sorted()))
        }
        if let server { rules.append(SmartListRule(field: .server, values: [server])) }
        return SmartListRules(match: .all, rules: rules, limit: 100, onlyFavorites: false)
    }
}

/// Each extra genre's series per server, kept while a page is open, so
/// changing its Sort or Filter doesn't list them again.
public actor GenreRefCache {
    private var sets: [String: (refs: Set<SeriesRef>, capped: Bool)] = [:]
    public init() {}
    func get(_ key: String) -> (refs: Set<SeriesRef>, capped: Bool)? { sets[key] }
    func set(_ key: String, _ value: (refs: Set<SeriesRef>, capped: Bool)) { sets[key] = value }
}
