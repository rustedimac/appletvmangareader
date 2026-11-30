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
        do {
            guard server.libraryFilterSupport.contains(.genres) else {
                return ServerSearchResults(server: server.config, series: try await server.search(query))
            }
            let filter = LibraryFilter(genres: [query])
            var seen = Set<SeriesRef>()
            var found: [SeriesSummary] = []
            for category in try await server.categories() {
                var page = 1
                while found.count < limit {
                    try Task.checkCancellation()
                    let batch = try await server.series(in: category, page: page, pageSize: pageSize,
                                                        sort: .titleAscending, filter: filter)
                    for series in batch.items where seen.insert(series.ref).inserted { found.append(series) }
                    guard batch.hasMore, !batch.items.isEmpty else { break }
                    page += 1
                }
                if found.count >= limit { break }
            }
            return ServerSearchResults(server: server.config, series: Array(found.prefix(limit)))
        } catch {
            return ServerSearchResults(server: server.config, series: [], errorMessage: userMessage(error))
        }
    }
}
