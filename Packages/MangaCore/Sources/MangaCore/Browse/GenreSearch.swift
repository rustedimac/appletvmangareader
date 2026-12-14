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
                    page += 1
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
}
