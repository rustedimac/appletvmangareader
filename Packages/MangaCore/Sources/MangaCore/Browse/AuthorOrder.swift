import Foundation

/// The Author library sort (`LibrarySort.authorAscending`). No server
/// sorts by author (Kavita's FilterV2 has no such field, Suwayomi and
/// Komga neither), so the app loads the category in title order (with
/// the library's filter, like `RandomOrder`), fills in authors the
/// listing left out (`MangaServer.withAuthors`), sorts here and pages
/// through the list locally.
///
/// A series sorts under its first author, A to Z in the A–Z index's
/// order (Latin, then Korean, then Japanese); one author's series go by
/// title. Series with no known author go last, by title.
public enum AuthorOrder {
    /// The name a series sorts under: its first author, nil when none.
    public static func sortName(_ series: SeriesSummary) -> String? {
        series.authors?.lazy.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty }
    }

    /// `series` by first author, then title; no author last.
    public static func sorted(_ series: [SeriesSummary]) -> [SeriesSummary] {
        let byTitle = AlphabetIndex.sortedByTitle(series, title: \.title)
        let titleRank = Dictionary(byTitle.enumerated().map { ($1.ref, $0) }, uniquingKeysWith: { a, _ in a })
        let named = byTitle.compactMap { s in sortName(s).map { (name: $0, series: s) } }
        let unnamed = byTitle.filter { sortName($0) == nil }
        let ordered = named.sorted { a, b in
            if a.name.compare(b.name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame {
                return (titleRank[a.series.ref] ?? 0) < (titleRank[b.series.ref] ?? 0)
            }
            return AlphabetIndex.areInIncreasingOrder(a.name, b.name)
        }
        return ordered.map(\.series) + unnamed
    }

    /// The category's series, loaded a page at a time in title order with
    /// `fetch(page, pageSize)` (pages count from 1), authors filled in by
    /// `fill`, then sorted by author. `truncated` is true when the
    /// category had more than `maxItems`.
    public static func load(maxItems: Int = RandomOrder.maxItems, pageSize: Int = RandomOrder.loadPageSize,
                            fetch: (_ page: Int, _ pageSize: Int) async throws -> Paged<SeriesSummary>,
                            fill: ([SeriesSummary]) async throws -> [SeriesSummary])
        async throws -> (series: [SeriesSummary], truncated: Bool) {
        let all = try await WholeCategory.load(maxItems: maxItems, pageSize: pageSize, fetch: fetch)
        try Task.checkCancellation()
        // Authors are a nicety: a failed lookup still sorts what's known.
        let filled = (try? await fill(all.series)) ?? all.series
        return (sorted(filled), all.truncated)
    }
}

/// Loads a whole category a page at a time, for orders no server can page
/// through itself (`RandomOrder`, `AuthorOrder`).
public enum WholeCategory {
    public static func load(maxItems: Int, pageSize: Int,
                            fetch: (_ page: Int, _ pageSize: Int) async throws -> Paged<SeriesSummary>)
        async throws -> (series: [SeriesSummary], truncated: Bool) {
        var all: [SeriesSummary] = []
        var seen = Set<String>()
        var page = 1
        var hasMore = true
        while hasMore, all.count < maxItems {
            try Task.checkCancellation()
            let result = try await fetch(page, pageSize)
            let before = all.count
            for item in result.items where seen.insert(item.ref.storageKey).inserted {
                all.append(item)
            }
            // A page with nothing new (a feed whose next link loops, or a
            // server that ignores the page number) ends it.
            hasMore = result.hasMore && all.count > before
            page += 1
        }
        return (Array(all.prefix(maxItems)), hasMore || all.count > maxItems)
    }
}

public extension SeriesSummary {
    /// The line under a grid poster's title and in a list row: the
    /// authors, comma separated. Nil when none are known.
    var authorLine: String? {
        let names = (authors ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        return names.isEmpty ? nil : names.joined(separator: ", ")
    }
}
