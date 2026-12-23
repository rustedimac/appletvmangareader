import Foundation

/// The visibility levels every profile shares: one set for the whole
/// Apple TV, like the parental PIN. Genre, tag and age-limit levels
/// (`filter`) apply the same on every shared server; each server's
/// libraries and categories have levels of their own (`categoryLevels`).
///
/// The exception is a server added for one profile only
/// (`ServerConfig.onlyForProfileID`): the genres, tags and age limit there
/// are that profile's own (`ProfileData.contentFilter`), since nobody else
/// sees that server. Its libraries' levels live here with every other
/// server's (they're keyed by server, so nothing is shared by accident).
/// `AppState.contentFilter(profile:server:)` puts the two together.
///
/// Anything not listed is Visible, so a genre, tag, library or category
/// that appears on a server later starts out Visible.
///
/// Libraries and categories can also be Not Tracked (`untrackedCategories`),
/// apart from their level: reading there adds nothing to Stats or History,
/// never marks a chapter read by itself, sends no progress to the server and
/// stays out of Continue Reading. The page is still kept on this device so
/// the series opens where it was left. New ones start tracked. A whole
/// server can be Not Tracked with one switch (`isServerUntracked`), which
/// also covers series whose library isn't known.
///
/// Stays on this device (not iCloud, like the PIN); with tvOS user
/// management it's kept with the shared servers so every Apple TV user has
/// the same set (`SharedServerDirectory.contentRules`).
public struct ContentRules: Codable, Hashable, Sendable {
    /// Genre, tag and age-limit levels for every shared server.
    public var filter: ContentFilter
    /// Server id (uuidString) to library or category id to level. Visible
    /// entries aren't stored.
    public var categoryLevels: [String: [String: ContentLevel]]
    /// Server id (uuidString) to the library or category ids set to Not
    /// Tracked. Empty sets aren't stored. A whole server set to Not Tracked
    /// is `wholeServerID` in its set, beside its libraries' own choices.
    public var untrackedCategories: [String: Set<String>]
    /// Server id (uuidString) to the library or category ids marked Adult:
    /// every series there counts as rated X18+, whatever its own rating
    /// (or none), and none of them is ever on the Top Shelf. Empty sets
    /// aren't stored.
    public var adultCategories: [String: Set<String>]

    public init(filter: ContentFilter = .none, categoryLevels: [String: [String: ContentLevel]] = [:],
                untrackedCategories: [String: Set<String>] = [:], adultCategories: [String: Set<String>] = [:]) {
        self.filter = filter
        self.categoryLevels = categoryLevels.mapValues { $0.filter { $0.value != .visible } }.filter { !$0.value.isEmpty }
        self.untrackedCategories = untrackedCategories.filter { !$0.value.isEmpty }
        self.adultCategories = adultCategories.filter { !$0.value.isEmpty }
    }

    public static let none = ContentRules()

    private enum CodingKeys: String, CodingKey { case filter, categoryLevels, untrackedCategories, adultCategories }

    /// Tolerant: an unreadable filter becomes "nothing hidden" only if
    /// it's missing; one that's there but damaged keeps what it can (see
    /// `ContentFilter.init(from:)`). An unreadable library level becomes
    /// Hidden, never Visible. When it can't be told which libraries have a
    /// level or are Adult, `ContentFilter.unreadable` applies as well.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        filter = c.tolerant(.filter) ?? .none
        let raw: [String: [String: Lossy<String>]] = c.tolerantDictionary(.categoryLevels)
        var levels: [String: [String: ContentLevel]] = [:]
        for (server, categories) in raw {
            var out: [String: ContentLevel] = [:]
            for (id, value) in categories {
                let level = value.value.flatMap(ContentLevel.init(rawValue:)) ?? .hidden
                if level != .visible { out[id] = level }
            }
            if !out.isEmpty { levels[server] = out }
        }
        categoryLevels = levels
        // Missing (saved before Not Tracked existed) or unreadable: tracked.
        let untracked: [String: [Lossy<String>]] = c.tolerantDictionary(.untrackedCategories)
        untrackedCategories = untracked.mapValues { Set($0.compactMap(\.value)) }.filter { !$0.value.isEmpty }
        // Missing (saved before Adult existed): none marked.
        let adult: [String: [Lossy<String>]] = c.tolerantDictionary(.adultCategories)
        adultCategories = adult.mapValues { Set($0.compactMap(\.value)) }.filter { !$0.value.isEmpty }
        let adultUnreadable = c.isUnreadable(.adultCategories, as: [String: [String]].self)
        if adultUnreadable || c.isUnreadable(.categoryLevels, as: [String: [String: Lossy<String>]].self) {
            filter = .strictest([filter, .unreadable])
        }
        if adultUnreadable || c.isUnreadable(.categoryLevels, as: [String: [String: ContentLevel]].self)
            || c.isUnreadable(.untrackedCategories, as: [String: [String]].self) {
            decoder.noteReplacedLevels()
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(filter, forKey: .filter)
        if !categoryLevels.isEmpty {
            try c.encode(categoryLevels.mapValues { $0.mapValues(\.rawValue) }, forKey: .categoryLevels)
        }
        if !untrackedCategories.isEmpty {
            try c.encode(untrackedCategories.mapValues { $0.sorted() }, forKey: .untrackedCategories)
        }
        if !adultCategories.isEmpty {
            try c.encode(adultCategories.mapValues { $0.sorted() }, forKey: .adultCategories)
        }
    }

    public var isActive: Bool { filter.isActive || !categoryLevels.isEmpty }

    /// One server's library and category levels (only the non-Visible ones).
    public func levels(server: UUID) -> [String: ContentLevel] {
        categoryLevels[server.uuidString] ?? [:]
    }

    /// A library's or category's level; Visible unless set.
    public func level(ofCategory id: String, server: UUID) -> ContentLevel {
        levels(server: server)[id] ?? .visible
    }

    public mutating func setLevel(_ level: ContentLevel, category id: String, server: UUID) {
        var levels = self.levels(server: server)
        levels[id] = level == .visible ? nil : level
        categoryLevels[server.uuidString] = levels.isEmpty ? nil : levels
    }

    /// Drops a removed server's levels and Not Tracked choices.
    public mutating func removeServer(_ id: UUID) {
        categoryLevels[id.uuidString] = nil
        untrackedCategories[id.uuidString] = nil
        adultCategories[id.uuidString] = nil
    }

    // MARK: Adult

    /// One server's libraries or categories marked Adult.
    public func adultCategoryIDs(server: UUID) -> Set<String> {
        adultCategories[server.uuidString] ?? []
    }

    public func isAdult(category id: String, server: UUID) -> Bool {
        adultCategoryIDs(server: server).contains(id)
    }

    public mutating func setAdult(_ adult: Bool, category id: String, server: UUID) {
        var ids = adultCategoryIDs(server: server)
        if adult { ids.insert(id) } else { ids.remove(id) }
        adultCategories[server.uuidString] = ids.isEmpty ? nil : ids
    }

    /// `levels` for a profile whose filter is `filter`: each Adult library
    /// or category gets the filter's age-limit level when the limit is
    /// below X18+ (the stricter of that and its own level).
    public func levels(server: UUID, under filter: ContentFilter) -> [String: ContentLevel] {
        var out = levels(server: server)
        guard filter.hidesRating(.x18Plus) else { return out }
        for id in adultCategoryIDs(server: server) {
            out[id] = max(out[id] ?? .visible, filter.ageLimitLevel)
        }
        return out
    }

    // MARK: Not Tracked

    /// Stands for "everything on this server" in `untrackedCategories`.
    /// Assumes no server ever gives a library or category the id "*".
    /// A build from before this value reads it as an unknown library, so
    /// that server is tracked again there, nothing else changes.
    public static let wholeServerID = "*"

    /// One server's libraries or categories set to Not Tracked (with
    /// `wholeServerID` when the whole server is).
    public func untrackedCategoryIDs(server: UUID) -> Set<String> {
        untrackedCategories[server.uuidString] ?? []
    }

    /// Whether everything on `server` is Not Tracked, whatever its
    /// libraries' own switches say.
    public func isServerUntracked(_ server: UUID) -> Bool {
        isUntracked(category: Self.wholeServerID, server: server)
    }

    public mutating func setServerUntracked(_ untracked: Bool, server: UUID) {
        setUntracked(untracked, category: Self.wholeServerID, server: server)
    }

    public func isUntracked(category id: String, server: UUID) -> Bool {
        untrackedCategoryIDs(server: server).contains(id)
    }

    public mutating func setUntracked(_ untracked: Bool, category id: String, server: UUID) {
        var ids = untrackedCategoryIDs(server: server)
        if untracked { ids.insert(id) } else { ids.remove(id) }
        untrackedCategories[server.uuidString] = ids.isEmpty ? nil : ids
    }

    /// Moves one server's rules onto the ids its sections are listed under
    /// (`OPDSClient.asListed`), so that each has one switch: the strictest
    /// level where two ids were the same section.
    public mutating func renameCategories(server: UUID, _ listed: (String) -> String) {
        let server = server.uuidString
        categoryLevels[server] = categoryLevels[server].map {
            Dictionary($0.map { (listed($0.key), $0.value) }, uniquingKeysWith: max)
        }
        adultCategories[server] = adultCategories[server].map { Set($0.map(listed)) }
        untrackedCategories[server] = untrackedCategories[server].map { Set($0.map(listed)) }
    }

    /// Whether reading a series in `member` goes untracked, against its
    /// server's Not Tracked ids (`AppState.untrackedCategoryIDs(server:)`):
    /// the whole server is, or a library or category it's in. A series whose
    /// library isn't known is tracked unless the whole server isn't.
    public static func isUntracked(memberOf member: [String]?, in ids: Set<String>) -> Bool {
        if ids.contains(wholeServerID) { return true }
        guard !ids.isEmpty, let member else { return false }
        return member.contains(where: ids.contains)
    }

    /// The strictest of several sets, item by item (see
    /// `ContentFilter.strictest`). Used when two Apple TV users' sets meet.
    public static func strictest(_ all: [ContentRules]) -> ContentRules {
        var out = ContentRules(filter: .strictest(all.map(\.filter)))
        for rules in all {
            for (server, categories) in rules.categoryLevels {
                var merged = out.categoryLevels[server] ?? [:]
                for (id, level) in categories { merged[id] = max(merged[id] ?? .visible, level) }
                out.categoryLevels[server] = merged
            }
            // Not tracking is the stricter choice.
            for (server, ids) in rules.untrackedCategories {
                out.untrackedCategories[server, default: []].formUnion(ids)
            }
            // Marking Adult is the stricter choice.
            for (server, ids) in rules.adultCategories {
                out.adultCategories[server, default: []].formUnion(ids)
            }
        }
        return out
    }

    /// One line for Settings: "Hides 2 genres · Blurs 1 library".
    public var summary: String {
        let libraries = categoryLevels.values.flatMap(\.values)
        guard filter.isActive || !libraries.isEmpty else { return "Everything is shown" }
        var parts = filter.isActive ? [filter.summary] : []
        func count(_ n: Int, _ noun: String) -> String { "\(n) \(n == 1 ? noun : "libraries")" }
        let hidden = libraries.filter { $0 == .hidden }.count, blurred = libraries.filter(\.blursCover).count
        let offHome = libraries.filter { $0 == .offHome }.count
        if hidden > 0 { parts.append("Hides " + count(hidden, "library")) }
        if blurred > 0 { parts.append("Blurs " + count(blurred, "library")) }
        if offHome > 0 { parts.append(count(offHome, "library") + " not on Home") }
        return parts.joined(separator: " · ")
    }
}
