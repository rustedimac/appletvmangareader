import Foundation

/// Kavita's age ratings (`API/Entities/Enums/AgeRating.cs`). Raw values are
/// Kavita's, so "at most Teen" is `rawValue <= 8`, the same comparison
/// Kavita's own filters use. Komga ages map onto it (`KomgaClient.ageRating(years:)`).
public enum AgeRating: Int, Codable, CaseIterable, Comparable, Sendable, Identifiable {
    case notApplicable = -1
    case unknown = 0
    case ratingPending = 1
    case earlyChildhood = 2
    case everyone = 3
    case g = 4
    case everyone10Plus = 5
    case pg = 6
    case kidsToAdults = 7
    case teen = 8
    case mature15Plus = 9
    case mature17Plus = 10
    case mature = 11
    case r18Plus = 12
    case adultsOnly = 13
    case x18Plus = 14

    public var id: Int { rawValue }

    public static func < (a: AgeRating, b: AgeRating) -> Bool { a.rawValue < b.rawValue }

    public var title: String {
        switch self {
        case .notApplicable: return "Not Applicable"
        case .unknown: return "Unknown"
        case .ratingPending: return "Rating Pending"
        case .earlyChildhood: return "Early Childhood"
        case .everyone: return "Everyone"
        case .g: return "G"
        case .everyone10Plus: return "Everyone 10+"
        case .pg: return "PG"
        case .kidsToAdults: return "Kids to Adults"
        case .teen: return "Teen"
        case .mature15Plus: return "Mature 15+"
        case .mature17Plus: return "Mature 17+"
        case .mature: return "Mature"
        case .r18Plus: return "R18+"
        case .adultsOnly: return "Adults Only 18+"
        case .x18Plus: return "X18+"
        }
    }

    /// Ratings at or below this count as "no rating".
    public static let unratedCeiling: AgeRating = .ratingPending

    public var isUnrated: Bool { self <= Self.unratedCeiling }

    /// The limits offered in the profile's content settings, mildest first.
    public static let limitChoices: [AgeRating] = [.earlyChildhood, .everyone, .everyone10Plus, .teen,
                                                   .mature15Plus, .mature17Plus, .adultsOnly]
}

/// How much of a series a profile sees, mildest first. A series with
/// several genres or tags takes the most restrictive level among them.
public enum ContentLevel: String, Codable, CaseIterable, Comparable, Sendable, Identifiable {
    /// Shown everywhere, as usual.
    case visible
    /// Listed in Library, Search, Favorites and collections with its title
    /// and a blurred poster; opening it asks for the parental PIN every
    /// time. Never on Home, Top Shelf, Bookmarks or reading lists, which
    /// open the reader or show pages without the series page.
    case blurred
    /// Gone everywhere, as if the server didn't have it.
    case hidden

    public var id: String { rawValue }

    private var rank: Int {
        switch self {
        case .visible: return 0
        case .blurred: return 1
        case .hidden: return 2
        }
    }

    public static func < (a: ContentLevel, b: ContentLevel) -> Bool { a.rank < b.rank }

    public var title: String {
        switch self {
        case .visible: return "Visible"
        case .blurred: return "Blurred"
        case .hidden: return "Hidden"
        }
    }
}

/// What a profile is not allowed to see, on every server. Libraries and
/// categories are chosen per server (`ProfileServerSettings.selectedCategoryIDs`);
/// this covers what cuts across servers: genres, tags and an age limit.
///
/// Each genre and tag is Visible, Blurred or Hidden (`ContentLevel`); so is
/// whatever is over the age limit. `hiddenGenres`/`hiddenTags` hold the
/// Hidden ones, `blurredGenres`/`blurredTags` the Blurred ones (never both).
/// Server clients only ever see the Hidden half (`hidingPart`) or the
/// Blurred half (`blurringPart`) through `hiddenSeriesIDs(for:)`, so each
/// client's filter code is the same for both levels.
///
/// Genre and tag names are matched without regard to case, accents or
/// surrounding spaces, so hiding "Horror" also hides "horror".
public struct ContentFilter: Codable, Hashable, Sendable {
    /// Genres to hide, as their display names.
    public var hiddenGenres: Set<String>
    /// Tags to hide (Kavita and Komga; Suwayomi has genres only).
    public var hiddenTags: Set<String>
    /// Genres whose series show blurred and need the PIN to open.
    public var blurredGenres: Set<String>
    /// Tags whose series show blurred and need the PIN to open.
    public var blurredTags: Set<String>
    /// The highest age rating shown, or nil for no limit (Kavita and Komga).
    public var maxAgeRating: AgeRating?
    /// With an age limit, also hide series that have no rating. Most
    /// libraries have no ratings unless ComicInfo.xml sets them, so this is
    /// off by default.
    public var hideUnrated: Bool
    /// What happens to series over the age limit (and unrated ones, with
    /// `hideUnrated`): `.hidden` (the default) or `.blurred`.
    public var ageLimitLevel: ContentLevel
    /// One server's libraries or categories set to Hidden or Blurred
    /// (`ContentRules.categoryLevels`), by `MangaCategory.id`. Only in the
    /// filter a client is made with (`AppState.contentFilter(profile:server:)`),
    /// never saved with it: the levels are saved per server in
    /// `ContentRules`. Matched against `SeriesSummary.memberCategoryIDs`.
    public var hiddenCategoryIDs: Set<String> = []
    public var blurredCategoryIDs: Set<String> = []

    public init(hiddenGenres: Set<String> = [], hiddenTags: Set<String> = [], maxAgeRating: AgeRating? = nil,
                hideUnrated: Bool = false, blurredGenres: Set<String> = [], blurredTags: Set<String> = [],
                ageLimitLevel: ContentLevel = .hidden) {
        self.hiddenGenres = hiddenGenres
        self.hiddenTags = hiddenTags
        self.maxAgeRating = maxAgeRating
        self.hideUnrated = hideUnrated
        self.ageLimitLevel = ageLimitLevel == .visible ? .hidden : ageLimitLevel
        // Hidden wins over Blurred for the same name.
        let hiddenG = Set(hiddenGenres.map(Self.normalize)), hiddenT = Set(hiddenTags.map(Self.normalize))
        self.blurredGenres = blurredGenres.filter { !hiddenG.contains(Self.normalize($0)) }
        self.blurredTags = blurredTags.filter { !hiddenT.contains(Self.normalize($0)) }
    }

    public static let none = ContentFilter()

    enum CodingKeys: String, CodingKey {
        case hiddenGenres, hiddenTags, maxAgeRating, hideUnrated, blurredGenres, blurredTags, ageLimitLevel
    }

    /// Tolerant, like all saved data (see `TolerantDecoding.swift`): a
    /// missing field or an age rating from a newer build falls back
    /// instead of losing the filter.
    ///
    /// Saved filters from before Blurred existed have only `hiddenGenres`
    /// and `hiddenTags`, and those stay Hidden. Blurred names are saved in
    /// `hiddenGenres` too (see `encode(to:)`), so a build that doesn't know
    /// Blurred hides them rather than showing them: it fails closed.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let blurredG = Set(c.tolerantArray(.blurredGenres) as [String])
        let blurredT = Set(c.tolerantArray(.blurredTags) as [String])
        let blurredGKeys = Set(blurredG.map(Self.normalize)), blurredTKeys = Set(blurredT.map(Self.normalize))
        hiddenGenres = Set((c.tolerantArray(.hiddenGenres) as [String]).filter { !blurredGKeys.contains(Self.normalize($0)) })
        hiddenTags = Set((c.tolerantArray(.hiddenTags) as [String]).filter { !blurredTKeys.contains(Self.normalize($0)) })
        blurredGenres = blurredG
        blurredTags = blurredT
        // An age limit this build can't read (from a newer build, say)
        // becomes the strictest one, never "no limit".
        if c.contains(.maxAgeRating), (try? c.decodeNil(forKey: .maxAgeRating)) != true {
            maxAgeRating = c.tolerant(.maxAgeRating) ?? AgeRating.allCases.min()
        } else {
            maxAgeRating = nil
        }
        hideUnrated = c.tolerant(.hideUnrated, default: false)
        // Unreadable or "visible" (never written) falls back to Hidden.
        let level: ContentLevel = c.tolerant(.ageLimitLevel, default: .hidden)
        ageLimitLevel = level == .blurred ? .blurred : .hidden
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // Blurred names also go in the Hidden lists, for builds that don't
        // know Blurred (they hide those series); this build takes them back
        // out when it reads `blurredGenres`.
        try c.encode(hiddenGenres.union(blurredGenres).sorted(), forKey: .hiddenGenres)
        try c.encode(hiddenTags.union(blurredTags).sorted(), forKey: .hiddenTags)
        try c.encodeIfPresent(maxAgeRating, forKey: .maxAgeRating)
        try c.encode(hideUnrated, forKey: .hideUnrated)
        if !blurredGenres.isEmpty { try c.encode(blurredGenres.sorted(), forKey: .blurredGenres) }
        if !blurredTags.isEmpty { try c.encode(blurredTags.sorted(), forKey: .blurredTags) }
        if ageLimitLevel != .hidden { try c.encode(ageLimitLevel, forKey: .ageLimitLevel) }
    }

    /// False when the filter hides and blurs nothing.
    public var isActive: Bool { hidesAnything || blursAnything }

    /// True when some series can be Hidden.
    public var hidesAnything: Bool { hidesByMetadata || !hiddenCategoryIDs.isEmpty }

    /// True when some series can be Blurred.
    public var blursAnything: Bool { blursByMetadata || !blurredCategoryIDs.isEmpty }

    /// Genres, tags or the age limit hide something: the server has to be
    /// asked which series (`MangaServer.seriesGate(for:)`).
    public var hidesByMetadata: Bool {
        !hiddenGenres.isEmpty || !hiddenTags.isEmpty || (maxAgeRating != nil && ageLimitLevel == .hidden)
    }

    /// Genres, tags or the age limit blur something.
    public var blursByMetadata: Bool {
        !blurredGenres.isEmpty || !blurredTags.isEmpty || (maxAgeRating != nil && ageLimitLevel == .blurred)
    }

    /// Whether a server must report a `SeriesGate` for this filter. Library
    /// and category levels don't need one: series carry their library.
    public var needsGate: Bool { hidesByMetadata || blursByMetadata }

    /// The level a series gets from its libraries or categories alone: the
    /// strictest among them. A series whose library isn't known shows, the
    /// same as with a profile's library choices.
    public func categoryLevel(of series: SeriesSummary) -> ContentLevel {
        guard !hiddenCategoryIDs.isEmpty || !blurredCategoryIDs.isEmpty,
              let ids = series.memberCategoryIDs else { return .visible }
        if ids.contains(where: hiddenCategoryIDs.contains) { return .hidden }
        return ids.contains(where: blurredCategoryIDs.contains) ? .blurred : .visible
    }

    /// The same filter with one server's library and category levels.
    public func withCategories(_ levels: [String: ContentLevel]) -> ContentFilter {
        var f = self
        f.hiddenCategoryIDs = Set(levels.filter { $0.value == .hidden }.keys)
        f.blurredCategoryIDs = Set(levels.filter { $0.value == .blurred }.keys)
        return f
    }

    /// The strictest of several filters, item by item: a genre Hidden in one
    /// and Blurred in another is Hidden; the lowest age limit wins, Hidden
    /// over Blurred, and unrated series are left out if any filter did.
    /// Used to move each profile's own choices into the one set every
    /// profile shares (`ContentRules`).
    public static func strictest(_ filters: [ContentFilter]) -> ContentFilter {
        var out = ContentFilter()
        for f in filters {
            for g in f.blurredGenres where out.level(ofGenre: g) < .blurred { out.setGenre(g, level: .blurred) }
            for g in f.hiddenGenres { out.setGenre(g, level: .hidden) }
            for t in f.blurredTags where out.level(ofTag: t) < .blurred { out.setTag(t, level: .blurred) }
            for t in f.hiddenTags { out.setTag(t, level: .hidden) }
            if let limit = f.maxAgeRating {
                out.maxAgeRating = out.maxAgeRating.map { min($0, limit) } ?? limit
                if f.hideUnrated { out.hideUnrated = true }
                if f.ageLimitLevel == .hidden { out.ageLimitLevel = .hidden }
            }
        }
        // Blurred only when every limit that was set blurred.
        let limits = filters.filter { $0.maxAgeRating != nil }
        if !limits.isEmpty { out.ageLimitLevel = limits.allSatisfy { $0.ageLimitLevel == .blurred } ? .blurred : .hidden }
        return out
    }

    /// Only what this filter hides, as a filter of its own (no Blurred).
    /// Server clients get this one to find the Hidden series.
    public var hidingPart: ContentFilter {
        ContentFilter(hiddenGenres: hiddenGenres, hiddenTags: hiddenTags,
                      maxAgeRating: ageLimitLevel == .hidden ? maxAgeRating : nil,
                      hideUnrated: ageLimitLevel == .hidden && maxAgeRating != nil && hideUnrated)
    }

    /// What this filter blurs, written as a filter that hides it, so a
    /// server client's `hiddenSeriesIDs(for:)` finds the Blurred series
    /// with the same code that finds Hidden ones.
    public var blurringPart: ContentFilter {
        ContentFilter(hiddenGenres: blurredGenres, hiddenTags: blurredTags,
                      maxAgeRating: ageLimitLevel == .blurred ? maxAgeRating : nil,
                      hideUnrated: ageLimitLevel == .blurred && maxAgeRating != nil && hideUnrated)
    }

    /// Matching key for a genre or tag name.
    public static func normalize(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    var hiddenGenreKeys: Set<String> { Set(hiddenGenres.map(Self.normalize)) }
    var hiddenTagKeys: Set<String> { Set(hiddenTags.map(Self.normalize)) }
    var blurredGenreKeys: Set<String> { Set(blurredGenres.map(Self.normalize)) }
    var blurredTagKeys: Set<String> { Set(blurredTags.map(Self.normalize)) }

    public func isGenreHidden(_ name: String) -> Bool { hiddenGenreKeys.contains(Self.normalize(name)) }
    public func isTagHidden(_ name: String) -> Bool { hiddenTagKeys.contains(Self.normalize(name)) }

    /// Visible, Blurred or Hidden, for one genre.
    public func level(ofGenre name: String) -> ContentLevel {
        let key = Self.normalize(name)
        if hiddenGenreKeys.contains(key) { return .hidden }
        return blurredGenreKeys.contains(key) ? .blurred : .visible
    }

    /// Visible, Blurred or Hidden, for one tag.
    public func level(ofTag name: String) -> ContentLevel {
        let key = Self.normalize(name)
        if hiddenTagKeys.contains(key) { return .hidden }
        return blurredTagKeys.contains(key) ? .blurred : .visible
    }

    /// Sets a genre's level, keeping one entry per normalized name.
    public mutating func setGenre(_ name: String, level: ContentLevel) {
        Self.set(name, level: level, hidden: &hiddenGenres, blurred: &blurredGenres)
    }

    /// Sets a tag's level, keeping one entry per normalized name.
    public mutating func setTag(_ name: String, level: ContentLevel) {
        Self.set(name, level: level, hidden: &hiddenTags, blurred: &blurredTags)
    }

    /// Hides or shows a genre, keeping one entry per normalized name.
    public mutating func setGenre(_ name: String, hidden: Bool) {
        setGenre(name, level: hidden ? .hidden : .visible)
    }

    public mutating func setTag(_ name: String, hidden: Bool) {
        setTag(name, level: hidden ? .hidden : .visible)
    }

    private static func set(_ name: String, level: ContentLevel, hidden: inout Set<String>, blurred: inout Set<String>) {
        let key = normalize(name)
        hidden = hidden.filter { normalize($0) != key }
        blurred = blurred.filter { normalize($0) != key }
        guard !key.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch level {
        case .visible: break
        case .blurred: blurred.insert(trimmed)
        case .hidden: hidden.insert(trimmed)
        }
    }

    /// Whether the age rating alone hides a series. `nil` means the server
    /// has no rating for it (treated like Unknown).
    public func hidesRating(_ rating: AgeRating?) -> Bool {
        guard let max = maxAgeRating else { return false }
        let r = rating ?? .unknown
        if r.isUnrated { return hideUnrated }
        return r > max
    }

    /// Whether a series with this metadata is Hidden (only the Hidden
    /// level; see `level(genres:tags:ageRating:supportsAgeRating:)`). Pass
    /// nil for an age rating the server doesn't have.
    public func hides(genres: [String], tags: [String] = [], ageRating: AgeRating? = nil,
                      supportsAgeRating: Bool = true) -> Bool {
        let genreKeys = hiddenGenreKeys
        if !genreKeys.isEmpty, genres.contains(where: { genreKeys.contains(Self.normalize($0)) }) { return true }
        let tagKeys = hiddenTagKeys
        if !tagKeys.isEmpty, tags.contains(where: { tagKeys.contains(Self.normalize($0)) }) { return true }
        return supportsAgeRating && ageLimitLevel == .hidden && hidesRating(ageRating)
    }

    /// The level of a series with this metadata: the most restrictive of
    /// its genres, tags and age rating.
    public func level(genres: [String], tags: [String] = [], ageRating: AgeRating? = nil,
                      supportsAgeRating: Bool = true) -> ContentLevel {
        let levels = genres.map(level(ofGenre:)) + tags.map(level(ofTag:))
            + (supportsAgeRating && hidesRating(ageRating) ? [ageLimitLevel] : [])
        return levels.max() ?? .visible
    }

    /// A stable string for cache keys and `.task(id:)`.
    public var cacheKey: String {
        guard isActive else { return "none" }
        let g = hiddenGenreKeys.sorted().joined(separator: ",")
        let t = hiddenTagKeys.sorted().joined(separator: ",")
        let a = maxAgeRating.map { "\($0.rawValue)\(hideUnrated ? "u" : "")\(ageLimitLevel == .blurred ? "b" : "")" } ?? "-"
        var key = "g:\(g)|t:\(t)|a:\(a)"
        if !blurredGenres.isEmpty || !blurredTags.isEmpty {
            key += "|bg:\(blurredGenreKeys.sorted().joined(separator: ","))|bt:\(blurredTagKeys.sorted().joined(separator: ","))"
        }
        if !hiddenCategoryIDs.isEmpty || !blurredCategoryIDs.isEmpty {
            key += "|hc:\(hiddenCategoryIDs.sorted().joined(separator: ","))|bc:\(blurredCategoryIDs.sorted().joined(separator: ","))"
        }
        return key
    }

    /// One line for Settings: "Hides 2 genres, 1 tag · Blurs 1 genre · Up to Teen".
    public var summary: String {
        guard isActive else { return "Everything is shown" }
        var parts: [String] = []
        func count(_ n: Int, _ noun: String) -> String { "\(n) \(noun)\(n == 1 ? "" : "s")" }
        func list(_ genres: Set<String>, _ tags: Set<String>) -> String {
            var out: [String] = []
            if !genres.isEmpty { out.append(count(genres.count, "genre")) }
            if !tags.isEmpty { out.append(count(tags.count, "tag")) }
            return out.joined(separator: ", ")
        }
        let hidden = list(hiddenGenres, hiddenTags)
        if !hidden.isEmpty { parts.append("Hides " + hidden) }
        let blurred = list(blurredGenres, blurredTags)
        if !blurred.isEmpty { parts.append("Blurs " + blurred) }
        if let max = maxAgeRating {
            parts.append("Up to \(max.title)" + (ageLimitLevel == .blurred ? ", others blurred" : ""))
        }
        return parts.joined(separator: " · ")
    }
}

/// Which of a server's series a profile's filter hides and which it blurs.
/// A series in both lists is Hidden (the most restrictive level wins).
public struct SeriesGate: Hashable, Sendable {
    public var hidden: Set<String>
    public var blurred: Set<String>

    public init(hidden: Set<String> = [], blurred: Set<String> = []) {
        self.hidden = hidden
        self.blurred = blurred.subtracting(hidden)
    }

    public static let open = SeriesGate()

    public func level(of seriesID: String) -> ContentLevel {
        if hidden.contains(seriesID) { return .hidden }
        return blurred.contains(seriesID) ? .blurred : .visible
    }

    /// Hidden and Blurred together: what Home and Top Shelf leave out.
    public var notOnHome: Set<String> { hidden.union(blurred) }
}

/// The genres and tags a server knows about, for the filter checklist.
public struct ContentFacets: Hashable, Sendable {
    public var genres: [String]
    public var tags: [String]
    /// Whether series on this server carry age ratings (Kavita, Komga).
    public var supportsAgeRating: Bool

    public init(genres: [String] = [], tags: [String] = [], supportsAgeRating: Bool = false) {
        self.genres = genres
        self.tags = tags
        self.supportsAgeRating = supportsAgeRating
    }

    /// Facets from several servers, merged: one entry per normalized name,
    /// sorted by name. Names already hidden by `filter` are kept even when
    /// no server reports them anymore, so they can be shown again.
    public static func merged(_ all: [ContentFacets], keeping filter: ContentFilter = .none) -> ContentFacets {
        func merge(_ lists: [[String]], _ keep: Set<String>) -> [String] {
            var byKey: [String: String] = [:]
            for name in lists.joined() + keep.sorted() {
                let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                let key = ContentFilter.normalize(trimmed)
                guard !key.isEmpty, byKey[key] == nil else { continue }
                byKey[key] = trimmed
            }
            return byKey.values.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        }
        return ContentFacets(genres: merge(all.map(\.genres), filter.hiddenGenres.union(filter.blurredGenres)),
                             tags: merge(all.map(\.tags), filter.hiddenTags.union(filter.blurredTags)),
                             supportsAgeRating: all.contains(where: \.supportsAgeRating))
    }

    /// Facets for the Content & PIN checklist, one entry per server (nil
    /// where it couldn't be loaded). Each server reports only what it
    /// imports for the profile, so a genre found only in switched-off
    /// libraries or categories isn't listed, even if it was hidden earlier
    /// (hiding it has no effect there). Hidden names are kept only while a
    /// server is unreachable, since they may belong to it and should stay
    /// visible so they can be shown again.
    public static func merged(loaded: [ContentFacets?], filter: ContentFilter) -> ContentFacets {
        let all = loaded.compactMap { $0 }
        return merged(all, keeping: all.count < loaded.count ? filter : .none)
    }
}

/// Which series to leave out of lists that come from local data (Favorites,
/// Top Shelf) rather than from a filtered server client.
public enum ContentVisibility {
    /// Drops series the filter hides. `hidden` maps a server id to the ids
    /// `MangaServer.hiddenSeriesIDs(for:)` returned. With an active filter, a
    /// server missing from `hidden` (not loaded yet, or offline) hides all of
    /// its series: the filter fails closed.
    public static func visible(_ series: [SeriesSummary], filter: ContentFilter,
                               hidden: [UUID: Set<String>]) -> [SeriesSummary] {
        guard filter.isActive else { return series }
        return series.filter { s in
            guard let ids = hidden[s.ref.serverID] else { return false }
            return !ids.contains(s.ref.seriesID)
        }
    }

    /// The level of one series from local data. `gates` maps a server id
    /// to `MangaServer.seriesGate(for:)`. With an active filter, a server
    /// missing from `gates` (not loaded yet, or offline) hides all of its
    /// series: the filter fails closed.
    public static func level(of series: SeriesSummary, filter: ContentFilter,
                             gates: [UUID: SeriesGate]) -> ContentLevel {
        guard filter.isActive else { return .visible }
        let byCategory = filter.categoryLevel(of: series)
        guard filter.needsGate else { return byCategory }
        guard let gate = gates[series.ref.serverID] else { return .hidden }
        return max(gate.level(of: series.ref.seriesID), byCategory)
    }

    /// Series at or below `maxLevel`: `.visible` for Home-style lists
    /// (Continue Reading, Top Shelf, Bookmarks), `.blurred` for
    /// Library-style lists (Favorites) that show Blurred series blurred.
    public static func visible(_ series: [SeriesSummary], filter: ContentFilter, gates: [UUID: SeriesGate],
                               upTo maxLevel: ContentLevel) -> [SeriesSummary] {
        visible(series, filter: { _ in filter }, gates: gates, upTo: maxLevel)
    }

    /// The same with each server's own filter (`AppState.contentFilter(profile:server:)`).
    public static func visible(_ series: [SeriesSummary], filter: (UUID) -> ContentFilter,
                               gates: [UUID: SeriesGate], upTo maxLevel: ContentLevel) -> [SeriesSummary] {
        series.filter { level(of: $0, filter: filter($0.ref.serverID), gates: gates) <= maxLevel }
    }
}
