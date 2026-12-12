import Foundation

/// One entry in Search's recent list: a query that was searched, or a
/// series, person or tag opened from the suggestions while typing.
public struct RecentSearch: Codable, Hashable, Sendable, Identifiable {
    public enum Kind: String, Codable, Sendable {
        /// Text that was searched (Search pressed).
        case query
        /// A series opened from the title suggestions.
        case series
        /// An author or artist opened from the suggestions.
        case person
        /// A genre or tag opened from the suggestions.
        case tag
    }

    public var kind: Kind
    /// The query, or the series title, person or tag name.
    public var text: String
    /// The series, for `.series`.
    public var series: SeriesSummary?
    public var date: Date

    public init(kind: Kind, text: String, series: SeriesSummary? = nil, date: Date = Date()) {
        self.kind = kind
        self.text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.series = series
        self.date = date
    }

    /// Same entry if searched again: kind plus folded text (plus the series).
    public var id: String {
        "\(kind.rawValue)|\(SearchMatch.fold(text))|\(series?.ref.storageKey ?? "")"
    }

    private enum CodingKeys: String, CodingKey { case kind, text, series, date }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(Kind.self, forKey: .kind)
        text = try c.decode(String.self, forKey: .text)
        series = c.tolerant(.series)
        date = c.tolerant(.date, default: Date(timeIntervalSince1970: 0))
    }
}

/// Search's saved state for one profile (John, 2026-12-05): the recent
/// list (shown when the search box is tapped and empty; swipe left or
/// Clear All removes entries), whether to keep it at all, and whether
/// results come By Server (the default) or Merged.
public struct SearchPreferences: Codable, Hashable, Sendable {
    /// How many recent entries are kept.
    public static let recentLimit = 10

    /// Newest first, at most `recentLimit`.
    public var recents: [RecentSearch] = []
    /// Settings off switch; turning it off also clears the list.
    public var keepsRecents: Bool = true
    /// Results as one list across servers instead of a shelf per server.
    public var mergesServers: Bool = false

    public init(recents: [RecentSearch] = [], keepsRecents: Bool = true, mergesServers: Bool = false) {
        self.recents = recents
        self.keepsRecents = keepsRecents
        self.mergesServers = mergesServers
    }

    /// Puts `entry` first (moving an earlier copy) and drops the oldest
    /// past the limit. Does nothing when recents are off or the text is empty.
    public mutating func record(_ entry: RecentSearch) {
        guard keepsRecents, !entry.text.isEmpty else { return }
        recents.removeAll { $0.id == entry.id }
        recents.insert(entry, at: 0)
        if recents.count > Self.recentLimit { recents.removeLast(recents.count - Self.recentLimit) }
    }

    public mutating func remove(_ id: RecentSearch.ID) {
        recents.removeAll { $0.id == id }
    }

    public mutating func setKeepsRecents(_ keeps: Bool) {
        keepsRecents = keeps
        if !keeps { recents = [] }
    }

    private enum CodingKeys: String, CodingKey { case recents, keepsRecents, mergesServers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One entry this build can't read costs that entry, never the list.
        recents = Array(c.tolerantArray(.recents).prefix(Self.recentLimit))
        keepsRecents = c.tolerant(.keepsRecents, default: true)
        mergesServers = c.tolerant(.mergesServers, default: false)
    }
}

public extension AppState {
    func searchPreferences(profile: UUID) -> SearchPreferences {
        profileData[profile.uuidString]?.search ?? SearchPreferences()
    }

    mutating func updateSearchPreferences(profile: UUID, _ change: (inout SearchPreferences) -> Void) {
        mutateData(profile) { data in
            var prefs = data.search ?? SearchPreferences()
            change(&prefs)
            data.search = prefs == SearchPreferences() ? nil : prefs
        }
    }
}
