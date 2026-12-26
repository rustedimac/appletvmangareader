import Foundation

/// The stars a profile gave a series: Rate in the series page's "…" menu.
public struct SeriesRating: Codable, Hashable, Sendable {
    public static let choices = 1...5

    /// Enough to tell whether the profile may still see it (no secrets).
    public var series: SeriesSummary
    public var stars: Int
    public var ratedAt: Date

    public init(series: SeriesSummary, stars: Int, ratedAt: Date = Date()) {
        self.series = series.withoutSecrets
        self.stars = min(max(stars, Self.choices.lowerBound), Self.choices.upperBound)
        self.ratedAt = ratedAt
    }

    private enum CodingKeys: String, CodingKey { case series, stars, ratedAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(series: try c.decode(SeriesSummary.self, forKey: .series), stars: try c.decode(Int.self, forKey: .stars),
                  ratedAt: c.tolerant(.ratedAt, default: .distantPast))
    }

    /// One rating a series: the last one given.
    static func newest(_ ratings: [SeriesRating]) -> [SeriesRating] {
        var seen = Set<SeriesRef>()
        return ratings.sorted { $0.ratedAt > $1.ratedAt }.filter { seen.insert($0.series.ref).inserted }
    }

    /// "4 Stars".
    public static func title(_ stars: Int) -> String { stars == 1 ? "1 Star" : "\(stars) Stars" }
}

public extension AppState {
    func rating(of ref: SeriesRef, profile: UUID) -> Int? {
        profileData[profile.uuidString]?.ratings.first { $0.series.ref == ref }?.stars
    }

    /// Nil takes the rating away.
    mutating func setRating(_ stars: Int?, of series: SeriesSummary, profile: UUID, now: Date = Date()) {
        mutateData(profile) { data in
            data.ratings.removeAll { $0.series.ref == series.ref }
            if let stars { data.ratings.append(SeriesRating(series: series, stars: stars, ratedAt: now)) }
        }
    }

    /// How many series got each number of stars, five first; empty with no
    /// rating. Only series the profile can be shown by name, without Not
    /// Tracked ones and those with Hide Activity on.
    func ratingSpread(profile: UUID, gates: [UUID: SeriesGate]) -> [PatternBar] {
        let ratings = profileData[profile.uuidString]?.ratings ?? []
        let shown = Set(nameable(ratings.map(\.series), profile: profile, gates: gates)
            .filter { !isUntracked($0) && !hidesActivity(of: $0.ref, profile: profile) }.map(\.ref))
        guard !shown.isEmpty else { return [] }
        let counts = Dictionary(grouping: ratings.filter { shown.contains($0.series.ref) }, by: \.stars).mapValues(\.count)
        return SeriesRating.choices.reversed().map {
            PatternBar(id: "stars.\($0)", name: SeriesRating.title($0), seconds: Double(counts[$0] ?? 0))
        }
    }
}
