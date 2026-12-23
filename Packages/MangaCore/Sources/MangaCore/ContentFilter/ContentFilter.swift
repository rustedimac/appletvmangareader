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
    /// "Not on Home": left off Home and Top Shelf, and otherwise as usual
    /// (Library, Search, Favorites, collections, Bookmarks, History), with
    /// its cover as it is. Opens freely.
    case offHome
    /// "Blurred": like `offHome`, with the cover blurred wherever it's
    /// listed. Opens freely: no PIN is asked for and none has to be set.
    case coverBlurred
    /// "Blurred and Locked" (saved as `blurred`, which is what Blurred
    /// meant before `coverBlurred` existed, so saved choices keep their
    /// behaviour): listed in Library, Search, Favorites and collections
    /// with its title and a blurred poster; opening it asks for the
    /// parental PIN every time. Never on Home, Top Shelf, Bookmarks,
    /// History or reading lists, which open the reader or show pages
    /// without the series page.
    case blurred
    /// Gone everywhere, as if the server didn't have it.
    case hidden

    public var id: String { rawValue }

    private var rank: Int {
        switch self {
        case .visible: return 0
        case .offHome: return 1
        case .coverBlurred: return 2
        case .blurred: return 3
        case .hidden: return 4
        }
    }

    public static func < (a: ContentLevel, b: ContentLevel) -> Bool { a.rank < b.rank }

    public var title: String {
        switch self {
        case .visible: return "Visible"
        case .offHome: return "Not on Home"
        case .coverBlurred: return "Blurred"
        case .blurred: return "Blurred and Locked"
        case .hidden: return "Hidden"
        }
    }

    /// The levels between Visible and Hidden, mildest first: all of them
    /// keep a series off Home and Top Shelf and in Library.
    public static let partial: [ContentLevel] = [.offHome, .coverBlurred, .blurred]

    /// The partial levels that open freely (no PIN).
    public static let mild: [ContentLevel] = [.offHome, .coverBlurred]

    /// The strictest level that still opens without the PIN: what lists
    /// that open the reader directly (Bookmarks, History, reading lists)
    /// may show.
    public static let strictestOpen: ContentLevel = .coverBlurred

    /// Whether the cover is blurred wherever the series is listed.
    public var blursCover: Bool { self == .coverBlurred || self == .blurred }

    /// Whether opening the series asks for the parental PIN (when one is set).
    public var asksPIN: Bool { self == .blurred }
}

/// What a profile is not allowed to see, on every server. Libraries and
/// categories are chosen per server (`ProfileServerSettings.selectedCategoryIDs`);
/// this covers what cuts across servers: genres, tags and an age limit.
///
/// Each genre and tag has a `ContentLevel`; so does whatever is over the
/// age limit. `hiddenGenres`/`hiddenTags` hold the Hidden ones,
/// `blurredGenres`/`blurredTags` the Blurred and Locked ones, and
/// `mildGenres`/`mildTags` the Not on Home and Blurred ones (a name is in
/// one place only). Server clients only ever see one level at a time,
/// written as a filter that hides it (`part(_:)`), through
/// `hiddenSeriesIDs(for:)`, so each client's filter code is the same for
/// every level.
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
    /// Genres at the levels that open freely (`ContentLevel.mild`: Not on
    /// Home, Blurred), by display name.
    public var mildGenres: [String: ContentLevel]
    /// Tags at the levels that open freely, by display name.
    public var mildTags: [String: ContentLevel]
    /// The highest age rating shown, or nil for no limit (Kavita and Komga).
    public var maxAgeRating: AgeRating?
    /// With an age limit, also hide series that have no rating. Most
    /// libraries have no ratings unless ComicInfo.xml sets them, so this is
    /// off by default.
    public var hideUnrated: Bool
    /// What happens to series over the age limit (and unrated ones, with
    /// `hideUnrated`): `.hidden` (the default) or one of the partial levels.
    public var ageLimitLevel: ContentLevel
    /// One server's libraries or categories set to Hidden or Blurred
    /// (`ContentRules.categoryLevels`), by `MangaCategory.id`. Only in the
    /// filter a client is made with (`AppState.contentFilter(profile:server:)`),
    /// never saved with it: the levels are saved per server in
    /// `ContentRules`. Matched against `SeriesSummary.memberCategoryIDs`.
    public var hiddenCategoryIDs: Set<String> = []
    public var blurredCategoryIDs: Set<String> = []
    /// The same for the levels that open freely, id to level.
    public var mildCategoryLevels: [String: ContentLevel] = [:]

    public init(hiddenGenres: Set<String> = [], hiddenTags: Set<String> = [], maxAgeRating: AgeRating? = nil,
                hideUnrated: Bool = false, blurredGenres: Set<String> = [], blurredTags: Set<String> = [],
                ageLimitLevel: ContentLevel = .hidden,
                mildGenres: [String: ContentLevel] = [:], mildTags: [String: ContentLevel] = [:]) {
        self.hiddenGenres = hiddenGenres
        self.hiddenTags = hiddenTags
        self.maxAgeRating = maxAgeRating
        self.hideUnrated = hideUnrated
        self.ageLimitLevel = ageLimitLevel == .visible ? .hidden : ageLimitLevel
        // Hidden wins over Blurred for the same name.
        let hiddenG = Set(hiddenGenres.map(Self.normalize)), hiddenT = Set(hiddenTags.map(Self.normalize))
        self.blurredGenres = blurredGenres.filter { !hiddenG.contains(Self.normalize($0)) }
        self.blurredTags = blurredTags.filter { !hiddenT.contains(Self.normalize($0)) }
        // The stricter level wins for the same name here too.
        let takenG = hiddenG.union(self.blurredGenres.map(Self.normalize))
        let takenT = hiddenT.union(self.blurredTags.map(Self.normalize))
        self.mildGenres = mildGenres.filter { ContentLevel.mild.contains($0.value) && !takenG.contains(Self.normalize($0.key)) }
        self.mildTags = mildTags.filter { ContentLevel.mild.contains($0.value) && !takenT.contains(Self.normalize($0.key)) }
    }

    public static let none = ContentFilter()

    /// Stands in for a saved filter that can't be read: the lowest age
    /// limit, unrated series included. Never "no limit".
    static let unreadable = ContentFilter(maxAgeRating: AgeRating.allCases.min(), hideUnrated: true)

    /// Whether `unreadable` is part of it (Settings doesn't offer that
    /// limit). A server without age ratings can't apply it, so it shows
    /// nothing.
    var isUnreadable: Bool { maxAgeRating == Self.unreadable.maxAgeRating }

    enum CodingKeys: String, CodingKey {
        case hiddenGenres, hiddenTags, maxAgeRating, hideUnrated, blurredGenres, blurredTags, ageLimitLevel
        case mildGenres = "genreLevels", mildTags = "tagLevels"
    }

    /// Tolerant, like all saved data (see `TolerantDecoding.swift`): a
    /// missing field or an age rating from a newer build falls back
    /// instead of losing the filter. A value that isn't a filter at all
    /// becomes `unreadable`, and one whose Hidden names can't all be read
    /// gets that limit as well as what it can read.
    ///
    /// Saved filters from before Blurred existed have only `hiddenGenres`
    /// and `hiddenTags`, and those stay Hidden. Blurred names are saved in
    /// `hiddenGenres` too (see `encode(to:)`), so a build that doesn't know
    /// Blurred hides them rather than showing them: it fails closed. The
    /// same goes for the Not on Home and Blurred names (`genreLevels`,
    /// `tagLevels`); a level this build can't read leaves its name Hidden.
    /// A saved `blurredGenres` name is Blurred and Locked, as it always was.
    public init(from decoder: Decoder) throws {
        guard let c = try? decoder.container(keyedBy: CodingKeys.self) else {
            decoder.noteReplacedLevels()
            self = .unreadable
            return
        }
        let blurredG = Set(c.tolerantArray(.blurredGenres) as [String])
        let blurredT = Set(c.tolerantArray(.blurredTags) as [String])
        let blurredGKeys = Set(blurredG.map(Self.normalize)), blurredTKeys = Set(blurredT.map(Self.normalize))
        func mild(_ key: CodingKeys, not taken: Set<String>) -> [String: ContentLevel] {
            let raw: [String: String] = c.tolerant(key) ?? [:]
            var out: [String: ContentLevel] = [:]
            for (name, value) in raw {
                guard let level = ContentLevel(rawValue: value), ContentLevel.mild.contains(level),
                      !taken.contains(Self.normalize(name)) else { continue }
                out[name] = level
            }
            return out
        }
        mildGenres = mild(.mildGenres, not: blurredGKeys)
        mildTags = mild(.mildTags, not: blurredTKeys)
        let notHiddenG = blurredGKeys.union(mildGenres.keys.map(Self.normalize))
        let notHiddenT = blurredTKeys.union(mildTags.keys.map(Self.normalize))
        hiddenGenres = Set((c.tolerantArray(.hiddenGenres) as [String]).filter { !notHiddenG.contains(Self.normalize($0)) })
        hiddenTags = Set((c.tolerantArray(.hiddenTags) as [String]).filter { !notHiddenT.contains(Self.normalize($0)) })
        blurredGenres = blurredG
        blurredTags = blurredT
        // An age limit this build can't read (from a newer build, say)
        // becomes the strictest one, never "no limit".
        if c.contains(.maxAgeRating), (try? c.decodeNil(forKey: .maxAgeRating)) != true {
            maxAgeRating = c.tolerant(.maxAgeRating) ?? AgeRating.allCases.min()
        } else {
            maxAgeRating = nil
        }
        let unratedUnreadable = c.isUnreadable(.hideUnrated, as: Bool.self)
        hideUnrated = unratedUnreadable || c.tolerant(.hideUnrated, default: false)
        // Unreadable or "visible" (never written) falls back to Hidden.
        let level: ContentLevel = c.tolerant(.ageLimitLevel, default: .hidden)
        ageLimitLevel = level == .visible ? .hidden : level
        let namesUnreadable = c.isUnreadable(.hiddenGenres, as: [String].self) || c.isUnreadable(.hiddenTags, as: [String].self)
        if namesUnreadable { self = .strictest([self, .unreadable]) }
        let partialUnreadable = [.blurredGenres, .blurredTags].contains { c.isUnreadable($0, as: [String].self) }
            || [.mildGenres, .mildTags].contains { c.isUnreadable($0, as: [String: ContentLevel].self) }
            || c.isUnreadable(.ageLimitLevel, as: ContentLevel.self)
        if namesUnreadable || unratedUnreadable || partialUnreadable || c.isUnreadable(.maxAgeRating, as: AgeRating.self) {
            decoder.noteReplacedLevels()
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        // Names at the partial levels also go in the Hidden lists, for
        // builds that don't know those levels (they hide those series);
        // this build takes them back out when it reads `blurredGenres` and
        // `genreLevels`.
        try c.encode(hiddenGenres.union(blurredGenres).union(mildGenres.keys).sorted(), forKey: .hiddenGenres)
        try c.encode(hiddenTags.union(blurredTags).union(mildTags.keys).sorted(), forKey: .hiddenTags)
        try c.encodeIfPresent(maxAgeRating, forKey: .maxAgeRating)
        try c.encode(hideUnrated, forKey: .hideUnrated)
        if !blurredGenres.isEmpty { try c.encode(blurredGenres.sorted(), forKey: .blurredGenres) }
        if !blurredTags.isEmpty { try c.encode(blurredTags.sorted(), forKey: .blurredTags) }
        if ageLimitLevel != .hidden { try c.encode(ageLimitLevel, forKey: .ageLimitLevel) }
        if !mildGenres.isEmpty { try c.encode(mildGenres.mapValues(\.rawValue), forKey: .mildGenres) }
        if !mildTags.isEmpty { try c.encode(mildTags.mapValues(\.rawValue), forKey: .mildTags) }
    }

    /// False when every series is Visible.
    public var isActive: Bool { hidesAnything || keepsAnythingOffHome }

    /// True when some series can be Hidden.
    public var hidesAnything: Bool { hidesByMetadata || !hiddenCategoryIDs.isEmpty }

    /// True when some series can be at a partial level (Not on Home,
    /// Blurred, Blurred and Locked): off Home, still in Library.
    public var keepsAnythingOffHome: Bool { ContentLevel.partial.contains(where: uses) }

    /// True when some series can show with a blurred cover (Blurred, or
    /// Blurred and Locked).
    public var blursAnything: Bool { uses(.coverBlurred) || uses(.blurred) }

    /// True when some series can ask for the parental PIN (Blurred and Locked).
    public var locksAnything: Bool { uses(.blurred) }

    /// Whether anything (genre, tag, age limit, library or category) is
    /// set to `level`.
    public func uses(_ level: ContentLevel) -> Bool {
        usesByMetadata(level) || !categoryIDs(at: level).isEmpty
    }

    /// Genres, tags or the age limit put something at `level`: the server
    /// has to be asked which series (`MangaServer.seriesGate(for:)`).
    public func usesByMetadata(_ level: ContentLevel) -> Bool {
        level != .visible
            && (!genres(at: level).isEmpty || !tags(at: level).isEmpty || (maxAgeRating != nil && ageLimitLevel == level))
    }

    /// Genres, tags or the age limit hide something.
    public var hidesByMetadata: Bool { usesByMetadata(.hidden) }

    /// Genres, tags or the age limit put something at a partial level.
    public var blursByMetadata: Bool { ContentLevel.partial.contains(where: usesByMetadata) }

    /// Whether a server must report a `SeriesGate` for this filter. Library
    /// and category levels don't need one: series carry their library.
    public var needsGate: Bool { hidesByMetadata || blursByMetadata }

    /// The genres set to `level`.
    public func genres(at level: ContentLevel) -> Set<String> {
        switch level {
        case .visible: return []
        case .hidden: return hiddenGenres
        case .blurred: return blurredGenres
        case .offHome, .coverBlurred: return Set(mildGenres.filter { $0.value == level }.keys)
        }
    }

    /// The tags set to `level`.
    public func tags(at level: ContentLevel) -> Set<String> {
        switch level {
        case .visible: return []
        case .hidden: return hiddenTags
        case .blurred: return blurredTags
        case .offHome, .coverBlurred: return Set(mildTags.filter { $0.value == level }.keys)
        }
    }

    /// This server's libraries and categories set to `level`.
    public func categoryIDs(at level: ContentLevel) -> Set<String> {
        switch level {
        case .visible: return []
        case .hidden: return hiddenCategoryIDs
        case .blurred: return blurredCategoryIDs
        case .offHome, .coverBlurred: return Set(mildCategoryLevels.filter { $0.value == level }.keys)
        }
    }

    /// Whether any library or category has a level.
    public var hasCategoryLevels: Bool {
        !hiddenCategoryIDs.isEmpty || !blurredCategoryIDs.isEmpty || !mildCategoryLevels.isEmpty
    }

    /// The level a series gets from its libraries or categories alone: the
    /// strictest among them. A series whose library isn't known shows, the
    /// same as with a profile's library choices.
    public func categoryLevel(of series: SeriesSummary) -> ContentLevel {
        guard hasCategoryLevels, let ids = series.memberCategoryIDs else { return .visible }
        if ids.contains(where: hiddenCategoryIDs.contains) { return .hidden }
        if ids.contains(where: blurredCategoryIDs.contains) { return .blurred }
        return ids.compactMap { mildCategoryLevels[$0] }.max() ?? .visible
    }

    /// Whether `series` may be from a Hidden or a Blurred and Locked
    /// library or section: this server has one, and the series doesn't say
    /// where it's from.
    public func mayHide(_ series: SeriesSummary) -> Bool {
        !(hiddenCategoryIDs.isEmpty && blurredCategoryIDs.isEmpty) && series.memberCategoryIDs == nil
    }

    /// The same filter with one server's library and category levels.
    public func withCategories(_ levels: [String: ContentLevel]) -> ContentFilter {
        var f = self
        f.hiddenCategoryIDs = Set(levels.filter { $0.value == .hidden }.keys)
        f.blurredCategoryIDs = Set(levels.filter { $0.value == .blurred }.keys)
        f.mildCategoryLevels = levels.filter { ContentLevel.mild.contains($0.value) }
        return f
    }

    /// The strictest of several filters, item by item: a genre Hidden in one
    /// and Blurred in another is Hidden; the lowest age limit wins, with
    /// the strictest level among the limits, and unrated series are left
    /// out if any filter did.
    /// Used to move each profile's own choices into the one set every
    /// profile shares (`ContentRules`).
    public static func strictest(_ filters: [ContentFilter]) -> ContentFilter {
        var out = ContentFilter()
        for f in filters {
            for level in ContentLevel.partial + [.hidden] {
                for g in f.genres(at: level) where out.level(ofGenre: g) < level { out.setGenre(g, level: level) }
                for t in f.tags(at: level) where out.level(ofTag: t) < level { out.setTag(t, level: level) }
            }
            if let limit = f.maxAgeRating {
                out.maxAgeRating = out.maxAgeRating.map { min($0, limit) } ?? limit
                if f.hideUnrated { out.hideUnrated = true }
            }
        }
        // The strictest level among the limits that were set.
        if let level = filters.filter({ $0.maxAgeRating != nil }).map(\.ageLimitLevel).max() { out.ageLimitLevel = level }
        return out
    }

    /// What this filter puts at `level`, written as a filter that hides
    /// it, so a server client's `hiddenSeriesIDs(for:)` finds the series
    /// at any level with the same code that finds Hidden ones.
    public func part(_ level: ContentLevel) -> ContentFilter {
        ContentFilter(hiddenGenres: genres(at: level), hiddenTags: tags(at: level),
                      maxAgeRating: ageLimitLevel == level ? maxAgeRating : nil,
                      hideUnrated: ageLimitLevel == level && maxAgeRating != nil && hideUnrated)
    }

    /// Only what this filter hides, as a filter of its own.
    /// Server clients get this one to find the Hidden series.
    public var hidingPart: ContentFilter { part(.hidden) }

    /// What this filter blurs and locks, written as a filter that hides it.
    public var blurringPart: ContentFilter { part(.blurred) }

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

    /// One genre's level.
    public func level(ofGenre name: String) -> ContentLevel {
        let key = Self.normalize(name)
        if hiddenGenreKeys.contains(key) { return .hidden }
        if blurredGenreKeys.contains(key) { return .blurred }
        return Self.mildLevel(key, in: mildGenres)
    }

    /// One tag's level.
    public func level(ofTag name: String) -> ContentLevel {
        let key = Self.normalize(name)
        if hiddenTagKeys.contains(key) { return .hidden }
        if blurredTagKeys.contains(key) { return .blurred }
        return Self.mildLevel(key, in: mildTags)
    }

    private static func mildLevel(_ key: String, in levels: [String: ContentLevel]) -> ContentLevel {
        guard !levels.isEmpty else { return .visible }
        return levels.filter { normalize($0.key) == key }.values.max() ?? .visible
    }

    /// Sets a genre's level, keeping one entry per normalized name.
    public mutating func setGenre(_ name: String, level: ContentLevel) {
        Self.set(name, level: level, hidden: &hiddenGenres, blurred: &blurredGenres, mild: &mildGenres)
    }

    /// Sets a tag's level, keeping one entry per normalized name.
    public mutating func setTag(_ name: String, level: ContentLevel) {
        Self.set(name, level: level, hidden: &hiddenTags, blurred: &blurredTags, mild: &mildTags)
    }

    /// Hides or shows a genre, keeping one entry per normalized name.
    public mutating func setGenre(_ name: String, hidden: Bool) {
        setGenre(name, level: hidden ? .hidden : .visible)
    }

    public mutating func setTag(_ name: String, hidden: Bool) {
        setTag(name, level: hidden ? .hidden : .visible)
    }

    private static func set(_ name: String, level: ContentLevel, hidden: inout Set<String>, blurred: inout Set<String>,
                            mild: inout [String: ContentLevel]) {
        let key = normalize(name)
        hidden = hidden.filter { normalize($0) != key }
        blurred = blurred.filter { normalize($0) != key }
        mild = mild.filter { normalize($0.key) != key }
        guard !key.isEmpty else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        switch level {
        case .visible: break
        case .offHome, .coverBlurred: mild[trimmed] = level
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
        let levels: [ContentLevel] = genres.map(level(ofGenre:)) + tags.map(level(ofTag:))
            + (supportsAgeRating && hidesRating(ageRating) ? [ageLimitLevel] : [])
        return levels.max() ?? .visible
    }

    /// A stable string for cache keys and `.task(id:)`.
    public var cacheKey: String {
        guard isActive else { return "none" }
        let g = hiddenGenreKeys.sorted().joined(separator: ",")
        let t = hiddenTagKeys.sorted().joined(separator: ",")
        func ageMark(_ level: ContentLevel) -> String {
            switch level {
            case .blurred: return "b"
            case .coverBlurred: return "c"
            case .offHome: return "o"
            case .hidden, .visible: return ""
            }
        }
        let a = maxAgeRating.map { "\($0.rawValue)\(hideUnrated ? "u" : "")\(ageMark(ageLimitLevel))" } ?? "-"
        var key = "g:\(g)|t:\(t)|a:\(a)"
        if !blurredGenres.isEmpty || !blurredTags.isEmpty {
            key += "|bg:\(blurredGenreKeys.sorted().joined(separator: ","))|bt:\(blurredTagKeys.sorted().joined(separator: ","))"
        }
        func mild(_ levels: [String: ContentLevel], normalized: Bool) -> String {
            levels.map { "\(normalized ? Self.normalize($0.key) : $0.key)=\($0.value.rawValue)" }.sorted().joined(separator: ",")
        }
        if !mildGenres.isEmpty || !mildTags.isEmpty {
            key += "|mg:\(mild(mildGenres, normalized: true))|mt:\(mild(mildTags, normalized: true))"
        }
        if !hiddenCategoryIDs.isEmpty || !blurredCategoryIDs.isEmpty {
            key += "|hc:\(hiddenCategoryIDs.sorted().joined(separator: ","))|bc:\(blurredCategoryIDs.sorted().joined(separator: ","))"
        }
        if !mildCategoryLevels.isEmpty { key += "|mc:\(mild(mildCategoryLevels, normalized: false))" }
        return key
    }

    /// One line for Settings: "Hides 2 genres, 1 tag · Blurs 1 genre · 1 genre not on Home · Up to Teen".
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
        let blurred = list(blurredGenres.union(genres(at: .coverBlurred)), blurredTags.union(tags(at: .coverBlurred)))
        if !blurred.isEmpty { parts.append("Blurs " + blurred) }
        let offHome = list(genres(at: .offHome), tags(at: .offHome))
        if !offHome.isEmpty { parts.append(offHome + " not on Home") }
        if let max = maxAgeRating {
            let others: String
            switch ageLimitLevel {
            case .blurred, .coverBlurred: others = ", others blurred"
            case .offHome: others = ", others not on Home"
            case .hidden, .visible: others = ""
            }
            parts.append("Up to \(max.title)" + others)
        }
        return parts.joined(separator: " · ")
    }
}

/// Which of a server's series a profile's filter puts at each level.
/// A series in several lists takes the most restrictive level.
public struct SeriesGate: Hashable, Sendable {
    public var hidden: Set<String>
    /// Blurred and Locked.
    public var blurred: Set<String>
    /// Blurred (cover only, opens freely).
    public var coverBlurred: Set<String>
    /// Not on Home.
    public var offHome: Set<String>

    public init(hidden: Set<String> = [], blurred: Set<String> = [], coverBlurred: Set<String> = [],
                offHome: Set<String> = []) {
        self.hidden = hidden
        self.blurred = blurred.subtracting(hidden)
        self.coverBlurred = coverBlurred.subtracting(hidden).subtracting(blurred)
        self.offHome = offHome.subtracting(hidden).subtracting(blurred).subtracting(coverBlurred)
    }

    public static let open = SeriesGate()

    /// A series' level. A Folder server lists a top-level folder it can't
    /// open by the folder's own id, which counts for everything in it.
    public func level(of seriesID: String) -> ContentLevel {
        max(listedLevel(seriesID), FolderItemID(seriesID)?.topFolder.map { listedLevel($0.rawValue) } ?? .visible)
    }

    private func listedLevel(_ seriesID: String) -> ContentLevel {
        if hidden.contains(seriesID) { return .hidden }
        if blurred.contains(seriesID) { return .blurred }
        if coverBlurred.contains(seriesID) { return .coverBlurred }
        return offHome.contains(seriesID) ? .offHome : .visible
    }

    /// The series at one level.
    public func ids(at level: ContentLevel) -> Set<String> {
        switch level {
        case .visible: return []
        case .offHome: return offHome
        case .coverBlurred: return coverBlurred
        case .blurred: return blurred
        case .hidden: return hidden
        }
    }

    /// Everything that isn't Visible: what Home and Top Shelf leave out.
    public var notOnHome: Set<String> { hidden.union(blurred).union(coverBlurred).union(offHome) }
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
        return ContentFacets(genres: merge(all.map(\.genres), filter.hiddenGenres.union(filter.blurredGenres).union(filter.mildGenres.keys)),
                             tags: merge(all.map(\.tags), filter.hiddenTags.union(filter.blurredTags).union(filter.mildTags.keys)),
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
    /// (Continue Reading, Top Shelf), `.strictestOpen` for lists that open
    /// the reader directly (Bookmarks, History), `.blurred` for
    /// Library-style lists (Favorites) that show Blurred series blurred.
    public static func visible(_ series: [SeriesSummary], filter: ContentFilter, gates: [UUID: SeriesGate],
                               upTo maxLevel: ContentLevel) -> [SeriesSummary] {
        visible(series, filter: { _ in filter }, gates: gates, upTo: maxLevel)
    }

    /// The same with each server's own filter (`AppState.contentFilter(profile:server:)`).
    public static func visible(_ series: [SeriesSummary], filter: (UUID) -> ContentFilter,
                               gates: [UUID: SeriesGate], upTo maxLevel: ContentLevel) -> [SeriesSummary] {
        var filters: [UUID: ContentFilter] = [:]
        return series.filter { s in
            let own = filters[s.ref.serverID] ?? filter(s.ref.serverID)
            filters[s.ref.serverID] = own
            return level(of: s, filter: own, gates: gates) <= maxLevel
        }
    }
}
