import Foundation

/// The Random library sort (`LibrarySort.random`). No server shuffles with
/// a seed, so a server's "random" would change between pages and repeat or
/// skip series. Instead the app loads the category in title order (with the
/// library's filter), shuffles it here with a seed, and pages through that
/// list locally: the same seed always gives the same order, so scrolling,
/// paging and coming back keep it; reshuffling picks a new seed.
///
/// Limitation: it loads the whole category first (`maxItems` series, a few
/// requests for a big Kavita library). Past `maxItems` only the first
/// `maxItems` titles are shuffled.
public enum RandomOrder {
    /// Enough for big libraries; ~15 requests at `loadPageSize`.
    public static let maxItems = 3000
    /// Page size used to load the category before shuffling.
    public static let loadPageSize = 200

    /// A fresh seed for a new shuffle.
    public static func newSeed() -> UInt64 {
        UInt64.random(in: 1...UInt64.max)
    }

    /// `items` in the order `seed` gives. Each item's place depends only on
    /// the seed and its `id`, so the order doesn't depend on how the items
    /// arrived, and an item added later doesn't move the others.
    public static func shuffled<T>(_ items: [T], seed: UInt64, id: (T) -> String) -> [T] {
        items
            .map { (rank: rank(id($0), seed: seed), item: $0) }
            .sorted { $0.rank < $1.rank }
            .map(\.item)
    }

    /// Series shuffled by `seed`.
    public static func shuffled(_ series: [SeriesSummary], seed: UInt64) -> [SeriesSummary] {
        shuffled(series, seed: seed) { $0.ref.storageKey }
    }

    /// The category's series, loaded a page at a time in title order with
    /// `fetch(page, pageSize)` (pages count from 1), then shuffled by
    /// `seed`. `truncated` is true when the category had more than
    /// `maxItems`.
    public static func load(seed: UInt64, maxItems: Int = maxItems, pageSize: Int = loadPageSize,
                            fetch: (_ page: Int, _ pageSize: Int) async throws -> Paged<SeriesSummary>)
        async throws -> (series: [SeriesSummary], truncated: Bool) {
        var all: [SeriesSummary] = []
        var seen = Set<String>()
        var page = 1
        var hasMore = true
        while hasMore, all.count < maxItems {
            try Task.checkCancellation()
            let result = try await fetch(page, pageSize)
            for item in result.items where seen.insert(item.ref.storageKey).inserted {
                all.append(item)
            }
            hasMore = result.hasMore && !result.items.isEmpty
            page += 1
        }
        let truncated = hasMore || all.count > maxItems
        return (shuffled(Array(all.prefix(maxItems)), seed: seed), truncated)
    }

    /// One page (from 1) of an already shuffled list.
    public static func page<T>(_ page: Int, of items: [T], pageSize: Int) -> Paged<T> {
        let start = max(0, (page - 1) * pageSize)
        guard start < items.count else { return Paged(items: [], hasMore: false) }
        let end = min(items.count, start + pageSize)
        return Paged(items: Array(items[start..<end]), hasMore: end < items.count)
    }

    /// A stable 64-bit rank: FNV-1a of the id, mixed with the seed by
    /// SplitMix64. Not `Hasher`, which changes between launches.
    static func rank(_ id: String, seed: UInt64) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in id.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01b3
        }
        var z = hash ^ seed &+ 0x9e37_79b9_7f4a_7c15
        z = (z ^ (z >> 30)) &* 0xbf58_476d_1ce4_e5b9
        z = (z ^ (z >> 27)) &* 0x94d0_49bb_1331_11eb
        return z ^ (z >> 31)
    }
}
