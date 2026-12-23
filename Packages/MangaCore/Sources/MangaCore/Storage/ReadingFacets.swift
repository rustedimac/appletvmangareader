import Foundation

/// A genre or tag in the reading log's tally: how much reading went to
/// series that carry it.
public struct FacetReading: Hashable, Identifiable, Sendable {
    /// The app's name for a known genre ("Sci-Fi" for "SF"); a tag as its
    /// server spelled it the first time it was met.
    public var name: String
    public var kind: GenreVocabulary.Kind
    /// The whole reading of every series that carries the name.
    public var reading: ReadingDay
    /// How many of the series read carry it.
    public var series: Int
    /// "genre.mystery", "demographic.seinen", "tag.timetravel".
    public var id: String {
        let prefix = switch kind {
        case .genre: "genre"
        case .demographic: "demographic"
        case .tag: "tag"
        }
        return prefix + "." + GenreVocabulary.key(name)
    }
}

/// What the profile read by genre and by tag over some days, most time
/// first. A series with three genres counts in full toward each, so the
/// rows add up to more than the time read.
public struct ReadingFacetTally: Hashable, Sendable {
    /// Genres and demographics on the app's list (`GenreVocabulary`).
    public var genres: [FacetReading]
    /// Every other name.
    public var tags: [FacetReading]

    public init(genres: [FacetReading] = [], tags: [FacetReading] = []) {
        self.genres = genres
        self.tags = tags
    }

    public var isEmpty: Bool { genres.isEmpty && tags.isEmpty }
}

/// When a series came out and whether it still does, as its server says.
public struct SeriesRelease: Codable, Hashable, Sendable {
    /// `PublicationStatus`'s raw value.
    public var status: String?
    public var year: Int?

    public init(status: String? = nil, year: Int? = nil) {
        self.status = status
        self.year = year
    }

    /// Either may be missing or unreadable.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        status = try? c.decodeIfPresent(String.self, forKey: .status)
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
    }

    private enum CodingKeys: String, CodingKey { case status, year }
}

public extension AppState {
    /// Names kept per series: enough for any real series, and a bound on
    /// what a server with hundreds of tags can add to the saved state.
    static let facetLimit = 24

    /// Remembers a series' genres and tags from its server, for the tally.
    /// Only for series some profile has read (the reading log names them),
    /// so browsing doesn't grow the saved state. Returns whether anything
    /// changed.
    @discardableResult
    mutating func noteFacets(_ names: [String], for ref: SeriesRef) -> Bool {
        let key = ref.storageKey
        guard profileData.values.contains(where: { $0.activity?.seriesKeys.contains(key) == true }) else { return false }
        let kept = Array(GenreVocabulary.chipOrder(names).prefix(Self.facetLimit))
        guard (seriesFacets?[key] ?? []) != kept else { return false }
        var facets = seriesFacets ?? [:]
        facets[key] = kept.isEmpty ? nil : kept
        seriesFacets = facets.isEmpty ? nil : facets
        return true
    }

    /// Remembers a series' language from its server, for Stats' Languages
    /// split, under the same rule as `noteFacets`. Nil or blank forgets it.
    /// Returns whether anything changed.
    @discardableResult
    mutating func noteLanguage(_ language: String?, for ref: SeriesRef) -> Bool {
        let key = ref.storageKey
        guard profileData.values.contains(where: { $0.activity?.seriesKeys.contains(key) == true }) else { return false }
        let kept = language?.trimmingCharacters(in: .whitespacesAndNewlines).prefix(35).description
        let value = kept?.isEmpty == false ? kept : nil
        guard seriesLanguages?[key] != value else { return false }
        var languages = seriesLanguages ?? [:]
        languages[key] = value
        seriesLanguages = languages.isEmpty ? nil : languages
        return true
    }

    /// Remembers a series' publication status and year from its server, for
    /// Stats' Status and Release Years splits, under the same rule as
    /// `noteFacets`. A status or year that isn't one is left out. Returns
    /// whether anything changed.
    @discardableResult
    mutating func noteRelease(status: String?, year: Int?, for ref: SeriesRef) -> Bool {
        let key = ref.storageKey
        guard profileData.values.contains(where: { $0.activity?.seriesKeys.contains(key) == true }) else { return false }
        let release = SeriesRelease(status: status.flatMap(PublicationStatus.init(named:))?.rawValue,
                                    year: year.flatMap { (1000...9999).contains($0) ? $0 : nil })
        let value = release == SeriesRelease() ? nil : release
        guard seriesReleases?[key] != value else { return false }
        var releases = seriesReleases ?? [:]
        releases[key] = value
        seriesReleases = releases.isEmpty ? nil : releases
        return true
    }

    /// The profile's reading by genre and tag from `first` through `last`
    /// (local days; nil = no bound). Built from the series it can be shown
    /// by name (`readingBreakdown`, History's rule): a hidden or blurred
    /// series adds to no genre or tag, so the tally never hints at one.
    func readingFacets(profile: UUID, gates: [UUID: SeriesGate], from first: Date? = nil,
                       through last: Date? = nil, calendar: Calendar = .current) -> ReadingFacetTally {
        let breakdown = readingBreakdown(profile: profile, gates: gates, from: first, through: last, calendar: calendar)
        var order: [String] = []
        var rows: [String: FacetReading] = [:]
        for entry in breakdown.series {
            var seen = Set<String>()
            for raw in seriesFacets?[entry.series.ref.storageKey] ?? [] {
                let kind = GenreVocabulary.kind(of: raw)
                let name = GenreVocabulary.displayName(raw)
                let row = FacetReading(name: name, kind: kind, reading: entry.reading, series: 1)
                guard !name.isEmpty, seen.insert(row.id).inserted else { continue }
                if var known = rows[row.id] {
                    known.reading = known.reading + entry.reading
                    known.series += 1
                    rows[row.id] = known
                } else {
                    order.append(row.id)
                    rows[row.id] = row
                }
            }
        }
        let all = order.compactMap { rows[$0] }
            .sorted { ($0.reading.seconds, $1.name) > ($1.reading.seconds, $0.name) }
        return ReadingFacetTally(genres: all.filter { $0.kind != .tag }, tags: all.filter { $0.kind == .tag })
    }
}
