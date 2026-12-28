import Foundation

/// Series counts for one server: per library/category and in total. Shown
/// under server names in the Library and on category buttons. Counts come
/// through the profile's client, so a `ContentFilteredServer` leaves hidden
/// series out, and a category scope leaves unpicked libraries out.
public struct LibraryStats: Hashable, Sendable {
    /// Category id → series in it. A category is missing when its count
    /// couldn't be loaded (or the server can't count it); the UI then
    /// shows no number for it rather than a wrong one.
    public var categories: [String: Int]
    /// Distinct series across the server's imported categories. Nil when
    /// any category's count is missing, or the server's categories don't
    /// add up to one (`MangaServer.countsServerTotal`, OPDS).
    public var totalSeries: Int?
    /// How many libraries/categories the profile imports from the server.
    public var categoryCount: Int
    /// Those libraries/categories in the server's order, for the buttons on
    /// its card in the Library.
    public var libraries: [MangaCategory]

    public init(categories: [String: Int] = [:], totalSeries: Int? = nil, categoryCount: Int = 0,
                libraries: [MangaCategory] = []) {
        self.categories = categories
        self.totalSeries = totalSeries
        self.categoryCount = categoryCount
        self.libraries = libraries
    }

    public func seriesCount(in categoryID: String) -> Int? { categories[categoryID] }

    /// Loads counts for `categories` (the server's `categories()` when nil),
    /// a few at a time. One failing category leaves only that count out; a
    /// failing `categories()` throws.
    public static func load(from server: MangaServer, categories given: [MangaCategory]? = nil,
                            maxConcurrent: Int = 4) async throws -> LibraryStats {
        let categories: [MangaCategory]
        if let given { categories = given } else { categories = try await server.categories() }
        let shared = server.categoriesShareSeries
        var counts: [String: Int] = [:]
        var ids: [String: [String]] = [:]
        try await withThrowingTaskGroup(of: (String, Int?, [String]?).self) { group in
            var next = 0
            func add() {
                guard next < categories.count else { return }
                let category = categories[next]
                next += 1
                group.addTask {
                    if shared {
                        let list = try? await server.seriesIDs(in: category)
                        return (category.id, list?.count, list)
                    }
                    return (category.id, (try? await server.seriesCount(in: category)) ?? nil, nil)
                }
            }
            for _ in 0..<max(1, maxConcurrent) { add() }
            for try await (id, count, list) in group {
                try Task.checkCancellation()
                if let count { counts[id] = count }
                if let list { ids[id] = list }
                add()
            }
        }
        var total: Int?
        if server.countsServerTotal, counts.count == categories.count {
            if shared {
                total = Set(ids.values.joined()).count
            } else {
                total = counts.values.reduce(0, +)
            }
        }
        return LibraryStats(categories: counts, totalSeries: total, categoryCount: categories.count,
                            libraries: categories.sorted { ($0.order, $0.name) < ($1.order, $1.name) })
    }
}

/// Limits for counting by listing.
public enum SeriesListing {
    /// Most series ids listed to count one category. Bigger categories on
    /// servers without a total show no count.
    public static let maxIDs = 5_000
    /// Page size used when listing ids.
    static let pageSize = 250
}

public extension MangaServer {
    func seriesCount(in category: MangaCategory) async throws -> Int? {
        try await seriesIDs(in: category)?.count
    }

    func seriesIDs(in category: MangaCategory) async throws -> [String]? {
        try await listSeriesIDs(in: category)
    }

    var categoriesShareSeries: Bool { false }

    var countsServerTotal: Bool { true }

    /// Pages through the category and collects distinct ids, giving up
    /// (nil) past `SeriesListing.maxIDs`.
    func listSeriesIDs(in category: MangaCategory) async throws -> [String]? {
        var seen = Set<String>()
        var ids: [String] = []
        var page = 1
        while true {
            try Task.checkCancellation()
            let result = try await series(in: category, page: page, pageSize: SeriesListing.pageSize)
            var added = 0
            for item in result.items where seen.insert(item.ref.seriesID).inserted {
                ids.append(item.ref.seriesID)
                added += 1
            }
            if ids.count > SeriesListing.maxIDs { return nil }
            // A page with nothing new would loop forever on a server that
            // repeats its last page.
            if !result.hasMore || added == 0 { return ids }
            page += 1
        }
    }
}

public extension LibraryStats {
    /// "1 series" / "1,280 series".
    static func seriesLabel(_ count: Int) -> String {
        "\(grouped(count)) series"
    }

    /// The line under a server name: "128 series · 3 libraries". Leaves
    /// out the series total when it's unknown, and says nothing (nil) when
    /// there's nothing to say.
    func summary(for kind: ServerKind) -> String? {
        var parts: [String] = []
        if let totalSeries { parts.append(Self.seriesLabel(totalSeries)) }
        if categoryCount > 0 {
            let noun = categoryCount == 1 ? kind.categoryNounSingular : kind.categoryNoun.lowercased()
            parts.append("\(categoryCount) \(noun)")
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 1280 → "1,280" in the user's locale.
    static func grouped(_ count: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        return formatter.string(from: NSNumber(value: count)) ?? String(count)
    }
}

public extension ServerKind {
    /// "library", "category", "section", "collection".
    var categoryNounSingular: String {
        switch self {
        case .kavita, .komga, .stump, .calibre: return "library"
        case .opds: return "section"
        case .folder: return "folder"
        case .suwayomi: return "category"
        case .freeLibrary: return "collection"
        }
    }
}
