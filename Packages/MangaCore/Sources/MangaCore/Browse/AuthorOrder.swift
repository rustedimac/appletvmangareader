import Foundation

/// The Author library sort (`LibrarySort.authorAscending` and its reverse). No server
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

    /// `series` by first author, then title; no author last, either way.
    public static func sorted(_ series: [SeriesSummary], ascending: Bool = true) -> [SeriesSummary] {
        let byTitle = AlphabetIndex.sortedByTitle(series, title: \.title)
        let titleRank = Dictionary(byTitle.enumerated().map { ($1.ref, $0) }, uniquingKeysWith: { a, _ in a })
        let named = byTitle.compactMap { s in sortName(s).map { (name: $0, series: s) } }
        let unnamed = byTitle.filter { sortName($0) == nil }
        let ordered = named.sorted { a, b in
            if a.name.compare(b.name, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame {
                return (titleRank[a.series.ref] ?? 0) < (titleRank[b.series.ref] ?? 0)
            }
            return AlphabetIndex.areInIncreasingOrder(a.name, b.name) == ascending
        }
        return ordered.map(\.series) + unnamed
    }
}

/// Loads a whole category in title order, for orders no server can page
/// through itself (`RandomOrder`, `AuthorOrder`). The app reuses the result
/// for up to `lifetime` (`WholeCategory.list`, `AppModel.wholeCategory`).
public enum WholeCategory {
    /// A safety limit far above real libraries; past it the screen says the
    /// sort covers only the first `maxItems` series.
    public static let maxItems = 50_000
    /// Series per request.
    public static let pageSize = 200
    /// Requests in flight at once, on servers that can open any page
    /// (`MangaServer.loadsPagesInParallel`).
    public static let parallelPages = 4
    /// Requests in flight until the category has shown it's big (more than
    /// `rampPages` pages), so a small one asks for few pages past its end.
    static let rampPages = 3
    /// Pages in a row with nothing new before loading stops. A content
    /// filter answers for a hidden page with the next shown one
    /// (`ContentFilteredServer.maxSkippedPages`), so a run of hidden pages
    /// repeats one page; a feed whose next link loops repeats forever.
    static let maxRepeatedPages = ContentFilteredServer.maxSkippedPages + 1
    /// How long a loaded list is used again: a browsing session, going back
    /// and switching sorts, but new series show within the hour on an
    /// Apple TV left running for days.
    public static let lifetime: TimeInterval = 3600

    /// Every page from 1 through `fetch(page, pageSize)`: the first alone,
    /// then 2 at once, then up to `parallel` once `rampPages` have come. Pages are added in order: repeats are
    /// dropped, and a page that ends the category, or `maxRepeatedPages`
    /// in a row with nothing new (a feed whose next link loops, a server
    /// that ignores the page number), stops it; pages asked for past it are
    /// dropped. `progress` gets the
    /// count so far. `truncated` is true when there were more than `maxItems`.
    public static func load(maxItems: Int = maxItems, pageSize: Int = pageSize, parallel: Int = parallelPages,
                            fetch: @escaping @Sendable (_ page: Int, _ pageSize: Int) async throws -> Paged<SeriesSummary>,
                            progress: @MainActor (Int) -> Void = { _ in })
        async throws -> (series: [SeriesSummary], truncated: Bool) {
        var all: [SeriesSummary] = []
        var seen = Set<String>()
        var hasMore = true
        var repeats = 0  // pages in a row that brought nothing new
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
                    repeats = all.count > before ? 0 : repeats + 1
                    hasMore = result.hasMore && repeats <= maxRepeatedPages
                }
                await progress(min(all.count, maxItems))
                // Ask ahead while the pages in flight could still fit.
                let window = taken > rampPages ? max(1, parallel) : min(max(1, parallel), 2)
                while hasMore, next - taken < window, all.count + (next - taken) * pageSize < maxItems {
                    try Task.checkCancellation()
                    ask()
                }
            }
            group.cancelAll()
        }
        return (Array(all.prefix(maxItems)), all.count > maxItems || (all.count == maxItems && hasMore))
    }

    /// `cached` while under `lifetime` old (`WholeCategory.lifetime` by default), else the category loaded with `load`, with the authors the
    /// listing left out filled in by `fill` when `authors`. Authors are a
    /// nicety: a failed lookup still returns what's known, and the next
    /// call tries again. `save` gets each new state, to keep for next time;
    /// `progress` gets the series loaded so far, then nil while authors are
    /// looked up.
    public static func list(cached: WholeCategoryList?, now: Date = Date(), lifetime: TimeInterval = lifetime,
                            authors: Bool, parallel: Int = parallelPages,
                            fetch: @escaping @Sendable (_ page: Int, _ pageSize: Int) async throws -> Paged<SeriesSummary>,
                            fill: ([SeriesSummary]) async throws -> [SeriesSummary],
                            progress: @MainActor (Int?) -> Void = { _ in },
                            save: @MainActor (WholeCategoryList) -> Void) async throws -> WholeCategoryList {
        var whole: WholeCategoryList
        if let cached, now.timeIntervalSince(cached.loadedAt) < lifetime {
            whole = cached
        } else {
            let loaded = try await load(parallel: parallel, fetch: fetch, progress: { progress($0) })
            whole = WholeCategoryList(series: loaded.series, truncated: loaded.truncated, loadedAt: now)
            await save(whole)
        }
        guard authors, !whole.hasAuthors else { return whole }
        await progress(nil)
        if let filled = try? await fill(whole.series) {
            try Task.checkCancellation()
            whole.series = filled
            whole.hasAuthors = true
            await save(whole)
        }
        return whole
    }
}

/// A category's whole series list in title order (`WholeCategory.list`).
public struct WholeCategoryList: Sendable {
    public var series: [SeriesSummary]
    /// More than `WholeCategory.maxItems` series: the rest were left out.
    public var truncated: Bool
    /// Authors the listing left out were filled in.
    public var hasAuthors = false
    public var loadedAt: Date

    public init(series: [SeriesSummary], truncated: Bool, hasAuthors: Bool = false, loadedAt: Date = Date()) {
        self.series = series
        self.truncated = truncated
        self.hasAuthors = hasAuthors
        self.loadedAt = loadedAt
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
