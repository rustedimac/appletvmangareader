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
}

/// Loads a whole category in title order, for orders no server can page
/// through itself (`RandomOrder`, `AuthorOrder`). The app keeps the result
/// for the session (`AppModel.wholeCategory`).
public enum WholeCategory {
    /// A safety limit far above real libraries; past it the screen says the
    /// sort covers only the first `maxItems` series.
    public static let maxItems = 50_000
    /// Series per request.
    public static let pageSize = 200
    /// Requests in flight at once, on servers that can open any page
    /// (`MangaServer.loadsPagesInParallel`).
    public static let parallelPages = 4

    /// Every page from 1 through `fetch(page, pageSize)`: the first alone,
    /// then up to `parallel` at once. Pages are added in order: repeats are
    /// dropped, and a page that ends the category or brings nothing new (a
    /// feed whose next link loops, a server that ignores the page number)
    /// stops it; pages asked for past it are dropped. `progress` gets the
    /// count so far. `truncated` is true when there were more than `maxItems`.
    public static func load(maxItems: Int = maxItems, pageSize: Int = pageSize, parallel: Int = parallelPages,
                            fetch: @escaping @Sendable (_ page: Int, _ pageSize: Int) async throws -> Paged<SeriesSummary>,
                            progress: (Int) async -> Void = { _ in })
        async throws -> (series: [SeriesSummary], truncated: Bool) {
        var all: [SeriesSummary] = []
        var seen = Set<String>()
        var hasMore = true
        try await withThrowingTaskGroup(of: (Int, Paged<SeriesSummary>).self) { group in
            var next = 1   // the next page to ask for
            var taken = 1  // the next page to add, in order
            var arrived: [Int: Paged<SeriesSummary>] = [:]
            func ask() {
                let page = next
                next += 1
                group.addTask { (page, try await fetch(page, pageSize)) }
            }
            ask()
            while hasMore, all.count < maxItems, let (page, result) = try await group.next() {
                arrived[page] = result
                while hasMore, all.count < maxItems, let result = arrived.removeValue(forKey: taken) {
                    taken += 1
                    let before = all.count
                    for item in result.items where seen.insert(item.ref.storageKey).inserted {
                        all.append(item)
                    }
                    hasMore = result.hasMore && all.count > before
                }
                await progress(min(all.count, maxItems))
                // Ask ahead while the pages in flight could still fit.
                while hasMore, next - taken < max(1, parallel), all.count + (next - taken) * pageSize < maxItems {
                    try Task.checkCancellation()
                    ask()
                }
            }
            group.cancelAll()
        }
        return (Array(all.prefix(maxItems)), all.count > maxItems || (all.count == maxItems && hasMore))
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
