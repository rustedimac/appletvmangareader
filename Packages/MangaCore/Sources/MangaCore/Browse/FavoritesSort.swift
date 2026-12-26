import Foundation

/// What the Favorites tab can be sorted by, in menu order
/// (`LibrarySort.fields`).
public enum FavoritesSortKey: String, Codable, CaseIterable, Identifiable, Sendable {
    case title
    /// The series' first author (`AuthorOrder.sortName`).
    case author
    /// When the newest chapter was added to the server ("Last Updated").
    case latestChapter
    /// When the series was added to the server ("Date Added").
    case serverAdded
    /// When this profile last read the series.
    case lastRead
    case dateFavorited
    /// Unread chapter count.
    case unread
    /// Server name, then title.
    case server
    /// Shuffled by the sort's seed (`RandomOrder`), until the next Shuffle.
    case random

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .dateFavorited: return "Date Favorited"
        case .title: return "Title"
        case .author: return "Author"
        case .latestChapter: return "Last Updated"
        case .serverAdded: return "Date Added"
        case .lastRead: return "Last Read"
        case .unread: return "Unread"
        case .server: return "Server"
        case .random: return "Random"
        }
    }

    /// The direction a key starts in when picked: A to Z for names,
    /// newest or most first for dates and counts.
    public var defaultAscending: Bool {
        switch self {
        case .title, .author, .server, .random: return true
        case .dateFavorited, .latestChapter, .serverAdded, .lastRead, .unread: return false
        }
    }

    /// Random has no direction to flip.
    public var hasDirection: Bool { self != .random }

    /// Whether sorting by this key needs data refreshed from the server.
    public var needsServerData: Bool {
        self == .latestChapter || self == .serverAdded || self == .unread || self == .author
    }
}

/// A profile's Favorites sort: a key, a direction and, for Random, the
/// shuffle's seed.
public struct FavoritesSort: Codable, Hashable, Sendable {
    public var key: FavoritesSortKey
    public var ascending: Bool
    /// The Random order's seed: the same seed gives the same order, so the
    /// posters stay put until Shuffle picks a new one. Nil for other keys.
    public var seed: UInt64?

    /// Last Updated, newest first (John, 2026-12-15): the favorites with a
    /// new chapter come first.
    public static let `default` = FavoritesSort(key: .latestChapter, ascending: false)

    public init(key: FavoritesSortKey, ascending: Bool, seed: UInt64? = nil) {
        self.key = key
        self.ascending = ascending
        self.seed = key == .random ? seed : nil
    }

    private enum CodingKeys: String, CodingKey { case key, ascending, seed }

    /// A key this build doesn't know falls back to the default key; the
    /// direction is kept either way.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = c.tolerant(.key, default: FavoritesSort.default.key)
        ascending = c.tolerant(.ascending, default: key.defaultAscending)
        seed = c.tolerant(.seed)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(key, forKey: .key)
        try c.encode(ascending, forKey: .ascending)
        try c.encodeIfPresent(seed, forKey: .seed)
    }

    /// Picking a key switches to it in its natural direction (Random
    /// reshuffles); the current key keeps its direction.
    public func selecting(_ newKey: FavoritesSortKey, newSeed: () -> UInt64 = RandomOrder.newSeed) -> FavoritesSort {
        if newKey == .random { return .shuffled(seed: newSeed()) }
        return newKey == key ? self : FavoritesSort(key: newKey, ascending: newKey.defaultAscending)
    }

    public func reversed() -> FavoritesSort {
        key.hasDirection ? FavoritesSort(key: key, ascending: !ascending) : self
    }

    /// Random order with a seed.
    public static func shuffled(seed: UInt64 = RandomOrder.newSeed()) -> FavoritesSort {
        FavoritesSort(key: .random, ascending: true, seed: seed)
    }

    /// Nil for Random, which has no direction.
    public var directionLabel: String? {
        switch key {
        case .title, .author, .server: return ascending ? "A to Z" : "Z to A"
        case .unread: return ascending ? "Fewest First" : "Most First"
        case .dateFavorited, .latestChapter, .serverAdded, .lastRead: return ascending ? "Oldest First" : "Newest First"
        case .random: return nil
        }
    }

    /// Sorts favorites. Series missing the value being sorted on (never
    /// read, not refreshed yet) go last in either direction. Ties fall back
    /// to title A to Z.
    public func sorted(_ favorites: [Favorite], lastRead: (SeriesRef) -> Date?,
                       serverName: (UUID) -> String) -> [Favorite] {
        if key == .random {
            return RandomOrder.shuffled(favorites, seed: seed ?? 0) { $0.series.ref.storageKey }
        }
        func byTitle(_ a: Favorite, _ b: Favorite) -> Bool {
            let r = a.series.title.localizedStandardCompare(b.series.title)
            if r != .orderedSame { return r == .orderedAscending }
            return a.series.ref.storageKey < b.series.ref.storageKey
        }
        func compare<T: Comparable>(_ x: T?, _ y: T?) -> Bool? {
            switch (x, y) {
            case let (x?, y?): return x == y ? nil : (ascending ? x < y : x > y)
            case (_?, nil): return true
            case (nil, _?): return false
            case (nil, nil): return nil
            }
        }
        // Compute keys once rather than in the comparator.
        let reads = Dictionary(favorites.map { ($0.series.ref, lastRead($0.series.ref)) }, uniquingKeysWith: { a, _ in a })
        let servers = Dictionary(favorites.map { ($0.series.ref.serverID, serverName($0.series.ref.serverID)) },
                                 uniquingKeysWith: { a, _ in a })
        return favorites.sorted { a, b in
            let decided: Bool?
            switch key {
            case .dateFavorited:
                decided = compare(a.addedAt, b.addedAt)
            case .title:
                let r = a.series.title.localizedStandardCompare(b.series.title)
                decided = r == .orderedSame ? nil : ((r == .orderedAscending) == ascending)
            case .latestChapter:
                decided = compare(a.latestChapterAt ?? a.series.latestChapterAt, b.latestChapterAt ?? b.series.latestChapterAt)
            case .serverAdded:
                decided = compare(a.series.serverAddedAt, b.series.serverAddedAt)
            case .lastRead:
                decided = compare(reads[a.series.ref] ?? nil, reads[b.series.ref] ?? nil)
            case .unread:
                decided = compare(a.unreadChapters ?? a.series.unreadChapterCount, b.unreadChapters ?? b.series.unreadChapterCount)
            case .author:
                // No author goes last either way; one author's series by title.
                switch (AuthorOrder.sortName(a.series), AuthorOrder.sortName(b.series)) {
                case let (x?, y?):
                    let same = x.compare(y, options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]) == .orderedSame
                    decided = same ? nil : (AlphabetIndex.areInIncreasingOrder(x, y) == ascending)
                case (_?, nil): decided = true
                case (nil, _?): decided = false
                case (nil, nil): decided = nil
                }
            case .server:
                let x = servers[a.series.ref.serverID] ?? "", y = servers[b.series.ref.serverID] ?? ""
                let r = x.localizedStandardCompare(y)
                decided = r == .orderedSame ? nil : ((r == .orderedAscending) == ascending)
            case .random:
                decided = nil
            }
            return decided ?? byTitle(a, b)
        }
    }
}

public extension SeriesDetail {
    /// When the newest chapter arrived: the server's own value when it has
    /// one (Kavita's `lastChapterAdded`), else the newest chapter date.
    var latestChapterDate: Date? {
        latestChapterAt ?? summary.latestChapterAt ?? chapters.compactMap(\.updatedAt).max()
    }

    /// When the series was added to the server, from the detail or its
    /// summary.
    var serverAddedDate: Date? {
        serverAddedAt ?? summary.serverAddedAt
    }
}

public extension AppState {
    func favoritesSort(profile: UUID) -> FavoritesSort {
        profileData[profile.uuidString]?.favoritesSort ?? .default
    }

    mutating func setFavoritesSort(_ sort: FavoritesSort, profile: UUID) {
        mutateData(profile) { $0.favoritesSort = sort }
    }

    /// Shuffle: Favorites go to Random with a new seed.
    mutating func shuffleFavorites(profile: UUID, seed: UInt64 = RandomOrder.newSeed()) {
        setFavoritesSort(.shuffled(seed: seed), profile: profile)
    }

    /// `favorites` in the profile's chosen order.
    func sorted(_ favorites: [Favorite], profile: UUID) -> [Favorite] {
        favoritesSort(profile: profile).sorted(
            favorites,
            lastRead: { progress($0, profile: profile)?.updatedAt },
            serverName: { server($0)?.name ?? "" }
        )
    }

    /// Refreshes a favorite's sort data and new chapters from series detail. Does nothing if
    /// the series isn't a favorite of this profile.
    mutating func updateFavorite(from detail: SeriesDetail, profile: UUID, now: Date = Date()) {
        let ref = detail.summary.ref
        refreshListedSeriesDates(from: detail, profile: profile)
        guard let i = profileData[profile.uuidString]?.favorites.firstIndex(where: { $0.series.ref == ref }) else { return }
        // A list that came back empty says nothing about what's new.
        let followed = detail.filtered(by: releaseChoice(for: ref, profile: profile))
        func updates(_ f: Favorite) -> FavoriteUpdates? {
            detail.chapters.isEmpty ? f.updates
                : FavoriteUpdates(followed, favoritedAt: f.addedAt, previous: f.updates, now: now)
        }
        mutateData(profile) { data in
            var f = data.favorites[i]
            f.latestChapterAt = detail.latestChapterDate ?? f.latestChapterAt
            f.series.serverAddedAt = detail.serverAddedDate ?? f.series.serverAddedAt
            f.unreadChapters = detail.chapters.isEmpty ? f.unreadChapters : detail.chapters.filter { !$0.isRead }.count
            if let unread = detail.summary.unreadCount { f.series.unreadCount = unread }
            // A listing that said neither keeps saying neither.
            if !detail.chapters.isEmpty, (f.series.pageCount ?? f.series.chapterCount) != nil {
                f.series = SeriesProgressOverride(detail: detail).applied(to: f.series)
            }
            f.series.authors = detail.authors
            f.facts = detail.facts
            f.updates = updates(f)
            if !detail.chapters.isEmpty { f.rhythm = ReleaseRhythm(followed.chapters, status: detail.status) }
            f.refreshedAt = now
            data.favorites[i] = f
        }
    }

    /// Notes a refresh attempt without new data (the server didn't answer).
    mutating func markFavoriteRefreshed(_ ref: SeriesRef, profile: UUID, now: Date = Date()) {
        guard let i = profileData[profile.uuidString]?.favorites.firstIndex(where: { $0.series.ref == ref }) else { return }
        mutateData(profile) { $0.favorites[i].refreshedAt = now }
    }

    /// Favorites whose sort data is missing or older than `maxAge`.
    func favoritesNeedingRefresh(profile: UUID, maxAge: TimeInterval, now: Date = Date()) -> [Favorite] {
        (profileData[profile.uuidString]?.favorites ?? []).filter {
            guard let at = $0.refreshedAt else { return true }
            return now.timeIntervalSince(at) > maxAge
        }
        .sorted { ($0.refreshedAt ?? .distantPast) < ($1.refreshedAt ?? .distantPast) }
    }
}
