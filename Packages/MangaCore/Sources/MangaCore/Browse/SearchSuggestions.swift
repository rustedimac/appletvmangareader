import Foundation

/// What Search suggests while a query is being typed (John, 2026-12-05):
/// titles first, then authors and artists, then genres and tags. Built from
/// the servers' search results for the text so far and the genre and tag
/// names the servers list, so it needs no extra request per keystroke.
public struct SearchSuggestions: Equatable, Sendable {
    public struct Person: Hashable, Sendable {
        public var name: String
        /// Series by this person among the results.
        public var seriesCount: Int
        /// What they did on those series, where the servers say.
        public var roles: Set<MangaCore.Person.Role> = []
    }

    public struct Tag: Hashable, Sendable {
        /// The name as a server spells it, so it still matches that server.
        public var name: String
        public var kind: GenreVocabulary.Kind
    }

    public var titles: [SeriesSummary] = []
    public var people: [Person] = []
    public var tags: [Tag] = []

    public init(titles: [SeriesSummary] = [], people: [Person] = [], tags: [Tag] = []) {
        self.titles = titles
        self.people = people
        self.tags = tags
    }

    public var isEmpty: Bool { titles.isEmpty && people.isEmpty && tags.isEmpty }

    public static let titleLimit = 8
    public static let personLimit = 5
    public static let tagLimit = 6

    /// - Parameters:
    ///   - results: the servers' search results for `query`.
    ///   - tagNames: genre and tag names the servers list, already without
    ///     names the profile may not see (Hidden, Blurred and Locked).
    public static func build(query: String, results: [ServerSearchResults], tagNames: [String]) -> SearchSuggestions {
        guard let q = CrossServerSearch.normalize(query) else { return SearchSuggestions() }
        let series = results.flatMap(\.series)

        // Titles that contain the query, best match first (`SearchMatch`), then
        // those with its words apart.
        var seenTitles = Set<SeriesRef>()
        let splitsWords = !CrossServerSearch.isQuoted(query)
        let titles = series
            .compactMap { s in (SearchMatch.titleRank(s.title, query: q) ?? (splitsWords && ListSearch.matches(q, in: [s.title]) ? 4 : nil)).map { (rank: $0, series: s) } }
            .filter { seenTitles.insert($0.series.ref).inserted }
            .sorted { a, b in
                if a.rank != b.rank { return a.rank < b.rank }
                return a.series.title.localizedStandardCompare(b.series.title) == .orderedAscending
            }
            .prefix(titleLimit).map(\.series)

        // People whose name contains the query, starting with it first, then
        // the one with most series.
        var counts: [String: (name: String, count: Int, roles: Set<MangaCore.Person.Role>)] = [:]
        var seenSeries = Set<SeriesRef>()
        for s in series where seenSeries.insert(s.ref).inserted {
            var once = Set<String>()
            for name in s.authors ?? [] where SearchMatch.nameMatches(name, query: q) {
                let key = SearchMatch.fold(name)
                guard once.insert(key).inserted else { continue }
                counts[key, default: (name, 0, [])].count += 1
                if s.writers?.contains(where: { SearchMatch.fold($0) == key }) == true { counts[key]?.roles.insert(.writer) }
                if s.artists?.contains(where: { SearchMatch.fold($0) == key }) == true { counts[key]?.roles.insert(.artist) }
            }
        }
        let fq = SearchMatch.fold(q)
        let people = counts.values
            .sorted { a, b in
                let ap = SearchMatch.fold(a.name).hasPrefix(fq), bp = SearchMatch.fold(b.name).hasPrefix(fq)
                if ap != bp { return ap }
                if a.count != b.count { return a.count > b.count }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
            .prefix(personLimit).map { Person(name: $0.name, seriesCount: $0.count, roles: $0.roles) }

        // Genre and tag names containing the query, each once (aliases of a
        // genre count as that genre), names starting with it first, genres
        // before tags.
        var seenTags = Set<String>()
        let tags = tagNames
            .filter { SearchMatch.nameMatches($0, query: q) || matchesAlias($0, query: q) }
            .filter { seenTags.insert(GenreVocabulary.entry(for: $0).map { "=" + $0.name } ?? GenreVocabulary.key($0)).inserted }
            .map { (tag: Tag(name: $0.trimmingCharacters(in: .whitespacesAndNewlines), kind: GenreVocabulary.kind(of: $0)),
                    prefix: SearchMatch.fold($0).hasPrefix(fq)) }
            .sorted { a, b in
                if a.prefix != b.prefix { return a.prefix }
                if a.tag.kind != b.tag.kind { return a.tag.kind < b.tag.kind }
                return a.tag.name.localizedStandardCompare(b.tag.name) == .orderedAscending
            }
            .prefix(tagLimit).map(\.tag)

        return SearchSuggestions(titles: Array(titles), people: Array(people), tags: Array(tags))
    }

    /// "SF" or "恋愛" typed: a genre the server spells differently still shows.
    private static func matchesAlias(_ name: String, query: String) -> Bool {
        guard let entry = GenreVocabulary.entry(for: name) else { return false }
        return ([entry.name] + entry.aliases).contains { SearchMatch.fold($0) == SearchMatch.fold(query) }
    }
}

public extension SearchSuggestions {
    /// The arrows over the rows on screen: down from none is the first, up from
    /// the first is none again (the field), and the last stays.
    static func step(_ by: Int, from picked: String?, in rows: [String]) -> String? {
        let to = min((rows.firstIndex { $0 == picked } ?? -1) + by, rows.count - 1)
        return to < 0 ? nil : rows[to]
    }
}
