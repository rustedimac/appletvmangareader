import Foundation

/// A genre or tag in Search's Browse lists: one entry per name across every
/// server. The app's genre list decides what is a genre (`GenreVocabulary`,
/// John 2026-12-05 D1), whichever list a server put the name in.
public struct BrowseFacet: Hashable, Identifiable, Sendable {
    /// The app's name for a known genre ("Sci-Fi" for "SF"); a tag as the
    /// first server spelled it.
    public var name: String
    public var kind: GenreVocabulary.Kind

    public init(name: String, kind: GenreVocabulary.Kind) {
        self.name = name
        self.kind = kind
    }

    public var id: String { "\(kind.rawValue).\(GenreVocabulary.key(name))" }

    /// Every name from the servers' genre and tag lists, each once, sorted
    /// by name. "SF" on one server and "Science Fiction" on another are the
    /// one genre Sci-Fi.
    public static func build<S: Sequence>(_ names: S) -> [BrowseFacet] where S.Element == String {
        var seen = Set<String>()
        var out: [BrowseFacet] = []
        for raw in names {
            let name = GenreVocabulary.displayName(raw)
            let facet = BrowseFacet(name: name, kind: GenreVocabulary.kind(of: raw))
            guard !GenreVocabulary.key(name).isEmpty, seen.insert(facet.id).inserted else { continue }
            out.append(facet)
        }
        return out.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

public extension GenreVocabulary {
    /// The spellings to ask a server for when listing `name`: a known genre
    /// under its app name and every alias (a server may call Sci-Fi "SF"),
    /// any other name as it is. Servers treat the list as alternatives.
    static func spellings(_ name: String) -> [String] {
        guard let entry = entry(for: name) else { return [name] }
        var seen = Set<String>()
        return ([name, entry.name] + entry.aliases).filter { seen.insert(LibraryFilter.fold($0)).inserted }
    }
}

public extension LibrarySort {
    /// The fields a genre, tag or search page offers (`ordered(_:)`): no
    /// Random, Last Read or Author, which need a whole library.
    static let browseFields: [LibrarySort] = [.titleAscending, .recentlyUpdated, .recentlyAdded]

    /// `series` in this order, on the app's side, for lists merged from
    /// several libraries or servers. Last Updated and Date Added go by the
    /// dates the listings carry; series without one come last, by title.
    func ordered(_ series: [SeriesSummary]) -> [SeriesSummary] {
        func byTitle(_ a: SeriesSummary, _ b: SeriesSummary) -> Bool {
            a.title.localizedStandardCompare(b.title) == .orderedAscending
        }
        func byDate(_ date: (SeriesSummary) -> Date?) -> [SeriesSummary] {
            series.sorted { a, b in
                switch (date(a), date(b)) {
                case let (x?, y?) where x != y: return (x < y) == ascending
                case (_?, nil): return true
                case (nil, _?): return false
                default: return byTitle(a, b)
                }
            }
        }
        switch self {
        case .titleDescending: return series.sorted { byTitle($1, $0) }
        case .recentlyUpdated, .oldestUpdated: return byDate(\.latestChapterAt)
        case .recentlyAdded, .oldestAdded: return byDate(\.serverAddedAt)
        case .titleAscending, .authorAscending, .authorDescending, .recentlyRead, .oldestRead, .random:
            return series.sorted(by: byTitle)
        }
    }
}
