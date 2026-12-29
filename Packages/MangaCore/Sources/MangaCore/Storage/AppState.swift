import Foundation

/// A favorited series, kept per profile. Stores enough to draw a poster
/// without asking the server.
public struct Favorite: Codable, Hashable, Identifiable, Sendable {
    public var series: SeriesSummary
    public var addedAt: Date
    /// When the series' newest chapter was added, for sorting. Refreshed
    /// from series detail (see `AppState.updateFavorite(from:)`).
    public var latestChapterAt: Date?
    /// Unread chapters as of the last refresh, for sorting.
    public var unreadChapters: Int?
    /// When `latestChapterAt` and `unreadChapters` were last refreshed.
    public var refreshedAt: Date?
    /// Authors, genres, tags, language, status and ratings as of the last
    /// refresh, for smart lists. Nil until the series detail first loads.
    public var facts: SeriesFacts?
    /// New chapters as of the last refresh. Nil while there are none.
    public var updates: FavoriteUpdates?
    /// How often it gets a chapter, as of the last refresh. Nil without a
    /// steady pace.
    public var rhythm: ReleaseRhythm?

    public var id: SeriesRef { series.ref }

    private enum CodingKeys: String, CodingKey { case series, addedAt, latestChapterAt, unreadChapters, refreshedAt, facts, updates, rhythm }

    /// A favorite saved without a date (or with one this build can't read)
    /// is kept and sorts as the oldest.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        series = try c.decode(SeriesSummary.self, forKey: .series)
        addedAt = c.tolerant(.addedAt, default: .distantPast)
        latestChapterAt = c.tolerant(.latestChapterAt)
        unreadChapters = c.tolerant(.unreadChapters)
        refreshedAt = c.tolerant(.refreshedAt)
        facts = c.tolerant(.facts)
        updates = c.tolerant(.updates)
        rhythm = c.tolerant(.rhythm)
    }

    public init(series: SeriesSummary, addedAt: Date = Date(), latestChapterAt: Date? = nil,
                unreadChapters: Int? = nil, refreshedAt: Date? = nil, facts: SeriesFacts? = nil) {
        self.series = series
        self.addedAt = addedAt
        self.latestChapterAt = latestChapterAt
        self.unreadChapters = unreadChapters
        self.refreshedAt = refreshedAt
        self.facts = facts
    }
}

/// Local reading progress for one series. Always written, so a profile that
/// doesn't sync to the server (e.g. a second profile on a Suwayomi server)
/// still resumes where it left off.
public struct SeriesProgress: Codable, Hashable, Sendable {
    public var chapterID: String
    /// Zero-based page within `chapterID`.
    public var page: Int
    /// The last change of any kind: reading, or a mark made by hand.
    public var updatedAt: Date
    /// When the reader was last at this place, if marks made by hand have
    /// changed `updatedAt` since. Read `lastAtPlace`.
    public var placeAt: Date?
    public var readChapterIDs: Set<String>
    /// Enough to draw the series on a local Continue Reading row (no
    /// secrets, see `SeriesSummary.withoutSecrets`).
    public var series: SeriesSummary?
    /// Changes not yet confirmed by the server, oldest first.
    public var pending: [PendingProgress]
    /// Chapters this profile marked unread. They show as unread even when
    /// the server (another profile's progress) says they're read.
    public var unreadChapterIDs: Set<String>
    /// Set when this profile marked the whole series unread: from then on
    /// only local progress counts and the server's read state is ignored.
    public var ignoresServerProgress: Bool
    /// When chapters were marked read or unread here, until a sync has sent
    /// it. Empty while sync is off (`AppState.keepsMarkTimes`).
    public var markTimes: [String: Date] = [:]

    public init(chapterID: String, page: Int, updatedAt: Date = Date(), readChapterIDs: Set<String> = [],
                unreadChapterIDs: Set<String> = [], ignoresServerProgress: Bool = false,
                series: SeriesSummary? = nil, pending: [PendingProgress] = []) {
        self.chapterID = chapterID
        self.page = page
        self.updatedAt = updatedAt
        self.readChapterIDs = readChapterIDs
        self.unreadChapterIDs = unreadChapterIDs
        self.ignoresServerProgress = ignoresServerProgress
        self.series = series
        self.pending = pending
    }

    /// Whether it says where the reader is. The whole series marked unread
    /// does: at its start.
    public var hasPlace: Bool { !chapterID.isEmpty || ignoresServerProgress }
    public var lastAtPlace: Date { placeAt ?? (hasPlace ? updatedAt : .distantPast) }

    private enum CodingKeys: String, CodingKey {
        case chapterID, page, updatedAt, placeAt, readChapterIDs, unreadChapterIDs, ignoresServerProgress, series, pending, markTimes
    }

    // Older saved state has no unread, series or pending fields.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        chapterID = try c.decode(String.self, forKey: .chapterID)
        page = try c.decode(Int.self, forKey: .page)
        // Undated progress loses to any dated progress, but is kept.
        updatedAt = c.tolerant(.updatedAt, default: .distantPast)
        placeAt = c.tolerant(.placeAt)
        readChapterIDs = c.tolerant(.readChapterIDs, default: [])
        unreadChapterIDs = c.tolerant(.unreadChapterIDs, default: [])
        ignoresServerProgress = c.tolerant(.ignoresServerProgress, default: false)
        // Only for drawing the Continue Reading row; never worth the position.
        series = c.tolerant(.series)
        pending = c.tolerantArray(.pending)
        markTimes = c.tolerantDictionary(.markTimes)
    }

    // Skip empty optional fields to keep AppState small.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(chapterID, forKey: .chapterID)
        try c.encode(page, forKey: .page)
        try c.encode(updatedAt, forKey: .updatedAt)
        try c.encodeIfPresent(placeAt, forKey: .placeAt)
        try c.encode(readChapterIDs, forKey: .readChapterIDs)
        if !unreadChapterIDs.isEmpty { try c.encode(unreadChapterIDs, forKey: .unreadChapterIDs) }
        if ignoresServerProgress { try c.encode(true, forKey: .ignoresServerProgress) }
        try c.encodeIfPresent(series, forKey: .series)
        if !pending.isEmpty { try c.encode(pending, forKey: .pending) }
        if !markTimes.isEmpty { try c.encode(markTimes, forKey: .markTimes) }
    }
}

/// Everything that belongs to one profile.
public struct ProfileData: Codable, Hashable, Sendable {
    /// Keyed by server id (uuidString).
    public var serverSettings: [String: ProfileServerSettings]
    public var favorites: [Favorite]
    /// Keyed by `SeriesRef.storageKey`.
    public var progress: [String: SeriesProgress]
    public var defaultReaderSettings: ReaderSettings
    /// The default for PDFs. Nil until changed: PDFs then read like
    /// `defaultReaderSettings`, left to right
    /// (`AppState.pdfReaderSettings(profile:)`).
    public var pdfReaderSettings: ReaderSettings? = nil
    /// Per-series reader overrides, keyed by `SeriesRef.storageKey`.
    public var readerOverrides: [String: ReaderSettingsOverride]
    /// Genres, tags and age limit hidden for this profile. Nil (the
    /// default, and for data saved before filters existed) hides nothing.
    public var contentFilter: ContentFilter?
    /// Whether opening the profile asks for the parental PIN (`ParentalPIN`,
    /// in the Keychain); without one set this does nothing.
    public var requiresPINToOpen: Bool?
    /// Book (EPUB/text) reader settings. Nil until changed.
    public var bookSettings: BookSettings?
    /// Bookmarked pages across every server.
    public var bookmarks: [Bookmark]
    /// How the Favorites tab is sorted.
    public var favoritesSort: FavoritesSort
    /// Home layout, library sorts and reading styles, poster size. Nil
    /// until changed (see `AppState+Browse.swift`).
    public var browse: BrowsePreferences?
    /// Webtoon auto-scroll speed (1...10); nil uses the default. Use
    /// `autoScrollLevel`.
    public var webtoonAutoScrollLevel: Int? = nil
    /// Title and cover of series this profile has read, keyed by
    /// `SeriesRef.storageKey`, so Continue Reading on the Top Shelf can draw
    /// them without the server. Optional so older saved state decodes.
    public var recentSeries: [String: SeriesSummary]?
    /// True once this profile finished the first-run welcome (see
    /// `Welcome`). Nil in older state and until then.
    public var welcomeCompleted: Bool? = nil
    /// Remove After Reading (iPhone/iPad downloads). Nil until changed.
    public var downloads: DownloadPreferences? = nil
    /// Reading time, pages and chapters per day, and what History leaves
    /// out (`ReadingActivity`). Nil until the profile first reads.
    public var activity: ReadingActivity? = nil
    /// Release groups picked per series, and Fill Gaps (`ReleasePreferences`).
    /// Nil until changed.
    public var releases: ReleasePreferences? = nil
    /// Search's recent list, its off switch and By Server or Merged
    /// results (`SearchPreferences`). Nil until changed.
    public var search: SearchPreferences? = nil
    /// The profile's own lists of series (Collection > Lists, see
    /// `ReadingLists`). Nil until the first list is made.
    public var readingLists: ReadingLists? = nil
    /// Reading goals the profile set (Collection > Stats); nil = none.
    public var goals: ReadingGoals? = nil
    /// Pause Stats and Show Stats (`StatsPreferences`). Nil until changed.
    public var stats: StatsPreferences? = nil
    /// Passages marked in books, with notes (`BookHighlight`).
    public var bookHighlights: [BookHighlight] = []
    /// Picture Presets the profile saved (`PicturePreset`); the built-in
    /// starters aren't saved.
    public var picturePresets: [PicturePreset] = []
    /// The stars the profile gave series (`SeriesRating`), one a series.
    public var ratings: [SeriesRating] = []

    public init(serverSettings: [String: ProfileServerSettings] = [:],
                favorites: [Favorite] = [],
                progress: [String: SeriesProgress] = [:],
                defaultReaderSettings: ReaderSettings = .default,
                readerOverrides: [String: ReaderSettingsOverride] = [:],
                bookSettings: BookSettings? = nil,
                bookmarks: [Bookmark] = [],
                favoritesSort: FavoritesSort = .default,
                recentSeries: [String: SeriesSummary]? = nil,
                browse: BrowsePreferences? = nil,
                contentFilter: ContentFilter? = nil,
                requiresPINToOpen: Bool? = nil) {
        self.bookSettings = bookSettings
        self.serverSettings = serverSettings
        self.favorites = favorites
        self.progress = progress
        self.defaultReaderSettings = defaultReaderSettings
        self.readerOverrides = readerOverrides
        self.bookmarks = bookmarks
        self.favoritesSort = favoritesSort
        self.recentSeries = recentSeries
        self.browse = browse
        self.contentFilter = contentFilter
        self.requiresPINToOpen = requiresPINToOpen
    }

    private enum CodingKeys: String, CodingKey {
        case serverSettings, favorites, progress, defaultReaderSettings, readerOverrides, bookSettings, bookmarks, favoritesSort, webtoonAutoScrollLevel, recentSeries, browse, welcomeCompleted,
             contentFilter, requiresPINToOpen, downloads, activity, releases, search, readingLists, goals, stats,
             bookHighlights, picturePresets, pdfReaderSettings, ratings
    }

    // State saved by older versions lacks the newer fields.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        serverSettings = try c.decodeIfPresent([String: ProfileServerSettings].self, forKey: .serverSettings) ?? [:]
        favorites = try c.decodeIfPresent([Favorite].self, forKey: .favorites) ?? []
        progress = try c.decodeIfPresent([String: SeriesProgress].self, forKey: .progress) ?? [:]
        defaultReaderSettings = try c.decodeIfPresent(ReaderSettings.self, forKey: .defaultReaderSettings) ?? .default
        readerOverrides = try c.decodeIfPresent([String: ReaderSettingsOverride].self, forKey: .readerOverrides) ?? [:]
        // A bad value falls back to the defaults instead of failing the profile.
        bookSettings = try? c.decodeIfPresent(BookSettings.self, forKey: .bookSettings)
        bookmarks = try c.decodeIfPresent([Bookmark].self, forKey: .bookmarks) ?? []
        favoritesSort = (try? c.decodeIfPresent(FavoritesSort.self, forKey: .favoritesSort)) ?? .default
        webtoonAutoScrollLevel = c.tolerant(.webtoonAutoScrollLevel)
        // A damaged list only loses Top Shelf titles, never the profile.
        recentSeries = try? c.decodeIfPresent([String: SeriesSummary].self, forKey: .recentSeries)
        // A browse shape this build can't read falls back to defaults.
        browse = (try? c.decodeIfPresent(BrowsePreferences.self, forKey: .browse)) ?? nil
        welcomeCompleted = try? c.decodeIfPresent(Bool.self, forKey: .welcomeCompleted)
        contentFilter = try c.decodeIfPresent(ContentFilter.self, forKey: .contentFilter)
        requiresPINToOpen = try c.decodeIfPresent(Bool.self, forKey: .requiresPINToOpen)
        // A shape this build can't read falls back to the defaults.
        downloads = c.tolerant(.downloads)
        // A log this build can't read costs the stats, never the profile.
        activity = try? c.decodeIfPresent(ReadingActivity.self, forKey: .activity)
        // A shape this build can't read puts every series on All Releases.
        releases = c.tolerant(.releases)
        // A shape this build can't read costs the recent list, never the profile.
        search = c.tolerant(.search)
        // A list this build can't read costs that list, never the profile.
        readingLists = c.tolerant(.readingLists)
        // Goals this build can't read are off, never the profile.
        goals = c.tolerant(.goals)
        stats = c.tolerant(.stats)
        // A highlight this build can't read costs that highlight only.
        bookHighlights = c.tolerantArray(.bookHighlights)
        // A preset this build can't read costs that preset only.
        picturePresets = c.tolerantArray(.picturePresets)
        // A rating this build can't read costs that rating only.
        ratings = c.tolerantArray(.ratings)
        // A shape this build can't read falls back to following the default.
        pdfReaderSettings = c.tolerant(.pdfReaderSettings)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(serverSettings, forKey: .serverSettings)
        try c.encode(favorites, forKey: .favorites)
        try c.encode(progress, forKey: .progress)
        try c.encode(defaultReaderSettings, forKey: .defaultReaderSettings)
        try c.encodeIfPresent(pdfReaderSettings, forKey: .pdfReaderSettings)
        try c.encode(readerOverrides, forKey: .readerOverrides)
        try c.encodeIfPresent(bookSettings, forKey: .bookSettings)
        if !bookmarks.isEmpty { try c.encode(bookmarks, forKey: .bookmarks) }
        if favoritesSort != .default { try c.encode(favoritesSort, forKey: .favoritesSort) }
        try c.encodeIfPresent(webtoonAutoScrollLevel, forKey: .webtoonAutoScrollLevel)
        try c.encodeIfPresent(recentSeries, forKey: .recentSeries)
        try c.encodeIfPresent(browse, forKey: .browse)
        try c.encodeIfPresent(welcomeCompleted, forKey: .welcomeCompleted)
        try c.encodeIfPresent(contentFilter, forKey: .contentFilter)
        try c.encodeIfPresent(requiresPINToOpen, forKey: .requiresPINToOpen)
        try c.encodeIfPresent(downloads, forKey: .downloads)
        try c.encodeIfPresent(activity, forKey: .activity)
        try c.encodeIfPresent(releases, forKey: .releases)
        try c.encodeIfPresent(search, forKey: .search)
        try c.encodeIfPresent(readingLists, forKey: .readingLists)
        try c.encodeIfPresent(goals, forKey: .goals)
        try c.encodeIfPresent(stats, forKey: .stats)
        if !bookHighlights.isEmpty { try c.encode(bookHighlights, forKey: .bookHighlights) }
        if !picturePresets.isEmpty { try c.encode(picturePresets, forKey: .picturePresets) }
        if !ratings.isEmpty { try c.encode(ratings, forKey: .ratings) }
    }
}

public extension SeriesRef {
    var storageKey: String { "\(serverID.uuidString)|\(seriesID)" }

    /// The ref a `storageKey` was made from (series ids may hold "|").
    init?(storageKey: String) {
        guard let bar = storageKey.firstIndex(of: "|"),
              let server = UUID(uuidString: String(storageKey[..<bar])) else { return nil }
        self.init(serverID: server, seriesID: String(storageKey[storageKey.index(after: bar)...]))
    }
}

/// The app's persisted, non-secret state. Value type with pure mutations so
/// it's easy to test; `StateStore` loads and saves it.
public struct AppState: Codable, Hashable, Sendable {
    public static let currentVersion = 1

    public var version: Int
    public var profiles: [Profile]
    public var activeProfileID: UUID?
    public var servers: [ServerConfig]
    /// Keyed by profile id (uuidString).
    public var profileData: [String: ProfileData]
    /// The profile to open without asking "Who's reading?". Only used when
    /// the app runs as the current Apple TV user, where this state belongs
    /// to that user alone (see `ProfileLaunch`).
    public var rememberedProfileID: UUID?
    /// True once the user removed the built-in Free Library, so it isn't
    /// added back on the next launch. Nil in state saved before it existed.
    public var freeLibraryRemoved: Bool?
    /// This device syncs, so it keeps when each mark was made
    /// (`SeriesProgress.markTimes`). Nil while sync is off.
    public var keepsMarkTimes: Bool?
    /// The visibility levels every profile shares (`ContentRules`). Nil
    /// only in states made in code; reading a state saved before it
    /// existed fills it from the profiles' own filters (`migratedRules`).
    public var contentRules: ContentRules?
    /// The genres and tags of series someone here has read, as their
    /// server last listed them, keyed by `SeriesRef.storageKey`
    /// (`ReadingFacets.swift`). A cache for the Stats tally, refilled
    /// whenever a series page loads; stays on this device. Nil while empty.
    public var seriesFacets: [String: [String]]?
    /// The language of series someone here has read, as their server last
    /// gave it ("ja", "pt-BR"), keyed like `seriesFacets`: a cache for
    /// Stats' Languages split (`noteLanguage`), on this device only. Nil
    /// while empty.
    public var seriesLanguages: [String: String]?
    /// The publication status and year of series someone here has read,
    /// the same kind of cache, for Stats' Status and Release Years splits
    /// (`noteRelease`). Nil while empty.
    public var seriesReleases: [String: SeriesRelease]?

    private enum CodingKeys: String, CodingKey {
        case version, profiles, activeProfileID, servers, profileData, rememberedProfileID, freeLibraryRemoved,
             contentRules, seriesFacets, seriesLanguages, seriesReleases, keepsMarkTimes
    }

    /// Missing fields get defaults. Only the profile list is required:
    /// without it, and for any entry that can't be read, `AppStateUpgrade`
    /// salvages (keeping a backup of the original), bringing back a profile
    /// for each set of profile data.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = c.tolerant(.version, default: 1)
        profiles = try c.decode([Profile].self, forKey: .profiles)
        activeProfileID = c.tolerant(.activeProfileID)
        servers = try c.decodeIfPresent([ServerConfig].self, forKey: .servers) ?? []
        profileData = try c.decodeIfPresent([String: ProfileData].self, forKey: .profileData) ?? [:]
        try readTolerantFields(from: decoder)
    }

    /// The fields that can't fail the load. `SalvagedAppState` reads them
    /// here too, so damage elsewhere in the save never costs them: read new
    /// top-level fields here. Needs `profileData`.
    mutating func readTolerantFields(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        rememberedProfileID = c.tolerant(.rememberedProfileID)
        freeLibraryRemoved = c.tolerant(.freeLibraryRemoved)
        keepsMarkTimes = c.tolerant(.keepsMarkTimes)
        let facets: [String: [String]] = c.tolerantDictionary(.seriesFacets)
        seriesFacets = facets.isEmpty ? nil : facets
        let languages: [String: String] = c.tolerantDictionary(.seriesLanguages)
        seriesLanguages = languages.isEmpty ? nil : languages
        let releases: [String: SeriesRelease] = c.tolerantDictionary(.seriesReleases)
        seriesReleases = releases.isEmpty ? nil : releases
        if c.isUnreadable(.contentRules, as: ContentRules.self) {
            // Damaged levels: the profiles' own filters plus the lowest age
            // limit, never "everything shown".
            contentRules = ContentRules(filter: .strictest([Self.migratedRules(profileData).filter, .unreadable]))
            decoder.noteReplacedLevels()
        } else if let saved: ContentRules = c.tolerant(.contentRules) {
            contentRules = saved
        } else {
            // Nothing to migrate stays nil, so an untouched state saves
            // exactly as it loaded.
            let migrated = Self.migratedRules(profileData)
            contentRules = migrated == .none ? nil : migrated
        }
    }

    /// Saved before the levels were shared: each profile had its own
    /// genres, tags and age limit. The shared set starts as the strictest
    /// of them, item by item, so nothing a profile hid shows for it now
    /// (it may hide more on other profiles: change it in Content & PIN).
    /// The profiles' own filters stay, for servers added for them only.
    static func migratedRules(_ data: [String: ProfileData]) -> ContentRules {
        ContentRules(filter: .strictest(data.keys.sorted().compactMap { data[$0]?.contentFilter }))
    }

    public init(version: Int = AppState.currentVersion, profiles: [Profile] = [], activeProfileID: UUID? = nil,
                servers: [ServerConfig] = [], profileData: [String: ProfileData] = [:],
                rememberedProfileID: UUID? = nil) {
        self.version = version
        self.profiles = profiles
        self.activeProfileID = activeProfileID
        self.servers = servers
        self.profileData = profileData
        self.rememberedProfileID = rememberedProfileID
    }

    /// A fresh install has one profile so the app works without setup.
    public static func initial() -> AppState {
        let profile = Profile(name: "Me")
        return AppState(profiles: [profile], activeProfileID: profile.id,
                        profileData: [profile.id.uuidString: ProfileData()])
    }

    public var activeProfile: Profile? {
        profiles.first { $0.id == activeProfileID } ?? profiles.first
    }

    // MARK: Profiles

    @discardableResult
    public mutating func addProfile(name: String, symbol: String = "person.fill", colorIndex: Int? = nil) -> Profile {
        let profile = Profile(name: name, symbol: symbol, colorIndex: colorIndex ?? profiles.count)
        profiles.append(profile)
        var data = ProfileData()
        // Suwayomi keeps a single progress per server, owned by the first
        // profile. New profiles read locally there unless they opt in.
        for server in servers where server.kind == .suwayomi || server.kind == .freeLibrary {
            data.serverSettings[server.id.uuidString] = ProfileServerSettings(syncProgressToServer: false)
        }
        profileData[profile.id.uuidString] = data
        if activeProfileID == nil { activeProfileID = profile.id }
        return profile
    }

    public mutating func updateProfile(_ profile: Profile) {
        guard let i = profiles.firstIndex(where: { $0.id == profile.id }) else { return }
        profiles[i] = profile
    }

    /// Removes a profile and its data. The last profile can't be removed.
    /// Returns false if nothing was removed.
    @discardableResult
    public mutating func removeProfile(_ id: UUID) -> Bool {
        guard profiles.count > 1, let i = profiles.firstIndex(where: { $0.id == id }) else { return false }
        profiles.remove(at: i)
        profileData[id.uuidString] = nil
        // Servers added for this profile only go with it. The caller
        // deletes their logins (`serversOnlyFor(_:)` before removing).
        for server in serversOnlyFor(id) { removeServer(server.id) }
        if activeProfileID == id { activeProfileID = profiles.first?.id }
        if rememberedProfileID == id { rememberedProfileID = nil }
        return true
    }

    public mutating func setActiveProfile(_ id: UUID) {
        guard profiles.contains(where: { $0.id == id }) else { return }
        activeProfileID = id
    }

    // MARK: Servers

    public mutating func addServer(_ server: ServerConfig) {
        // The built-in Free Library stays after the user's own servers.
        if server.kind != .freeLibrary, let i = servers.firstIndex(where: { $0.kind == .freeLibrary }) {
            servers.insert(server, at: i)
        } else {
            servers.append(server)
        }
        // Default sync rule: Kavita always syncs (progress is per Kavita user);
        // Suwayomi syncs only for the active profile that added it. The Free
        // Library has no server progress, so it never syncs.
        for profile in profiles {
            let syncs = server.kind != .freeLibrary && (server.kind == .kavita || profile.id == activeProfile?.id)
            mutateData(profile.id) { $0.serverSettings[server.id.uuidString] = ProfileServerSettings(syncProgressToServer: syncs) }
        }
    }

    public mutating func updateServer(_ server: ServerConfig) {
        guard let i = servers.firstIndex(where: { $0.id == server.id }) else { return }
        servers[i] = server
    }

    /// Removes a server and everything that refers to it in every profile.
    /// The caller also deletes its credentials from the `SecretStore`.
    public mutating func removeServer(_ id: UUID) {
        servers.removeAll { $0.id == id }
        contentRules?.removeServer(id)
        let prefix = id.uuidString + "|"
        if let facets = seriesFacets?.filter({ !$0.key.hasPrefix(prefix) }) {
            seriesFacets = facets.isEmpty ? nil : facets
        }
        if let languages = seriesLanguages?.filter({ !$0.key.hasPrefix(prefix) }) {
            seriesLanguages = languages.isEmpty ? nil : languages
        }
        if let releases = seriesReleases?.filter({ !$0.key.hasPrefix(prefix) }) {
            seriesReleases = releases.isEmpty ? nil : releases
        }
        for key in Array(profileData.keys) {
            guard var data = profileData[key] else { continue }
            data.serverSettings[id.uuidString] = nil
            data.favorites.removeAll { $0.series.ref.serverID == id }
            data.bookmarks.removeAll { $0.series.ref.serverID == id }
            data.bookHighlights.removeAll { $0.series.ref.serverID == id }
            data.ratings.removeAll { $0.series.ref.serverID == id }
            data.search?.recents.removeAll { $0.series?.ref.serverID == id }
            data.progress = data.progress.filter { !$0.key.hasPrefix(prefix) }
            data.readerOverrides = data.readerOverrides.filter { !$0.key.hasPrefix(prefix) }
            data.recentSeries = data.recentSeries?.filter { !$0.key.hasPrefix(prefix) }
            data.browse?.removeServer(id)
            data.bookSettings?.removeServer(id)
            if var downloads = data.downloads {
                downloads.removeAfterReadingOverrides = downloads.removeAfterReadingOverrides.filter { !$0.key.hasPrefix(prefix) }
                downloads.keepNextUnreadOverrides = downloads.keepNextUnreadOverrides.filter { !$0.key.hasPrefix(prefix) }
                downloads.autoDownloadNewOverrides = downloads.autoDownloadNewOverrides.filter { !$0.key.hasPrefix(prefix) }
                data.downloads = downloads.isEmpty ? nil : downloads
            }
            if var releases = data.releases {
                releases.groups = releases.groups.filter { !$0.key.hasPrefix(prefix) }
                releases.fillsGapsOverrides = releases.fillsGapsOverrides.filter { !$0.key.hasPrefix(prefix) }
                data.releases = releases.isEmpty ? nil : releases
            }
            if var lists = data.readingLists {
                lists.removeServer(id)
                data.readingLists = lists.isEmpty ? nil : lists
            }
            // Time already read stays in the stats, except of series with
            // Hide Activity on; its History choices go.
            let excluded: Set<String> = data.stats?.activityHiddenSeries.filter { $0.hasPrefix(prefix) } ?? []
            if var activity = data.activity {
                if !excluded.isEmpty { activity = activity.leavingOut(excluded) }
                activity.hiddenFromHistory = activity.hiddenFromHistory.filter { !$0.key.hasPrefix(prefix) }
                activity.forgetSeries(withPrefix: prefix)
                data.activity = activity
            }
            if var stats = data.stats {
                stats.activityHiddenSeries.subtract(excluded)
                data.stats = stats.isDefault ? nil : stats
            }
            profileData[key] = data
        }
    }

    public func server(_ id: UUID) -> ServerConfig? { servers.first { $0.id == id } }

    // MARK: Who can use a server

    /// Whether a profile can use a server: it's for every user, or for
    /// that profile only. A server whose profile is gone (say, state
    /// restored without it) counts as everyone's, so it can't get stuck
    /// where nobody can see or remove it.
    public func isServer(_ server: ServerConfig, availableTo profile: UUID) -> Bool {
        guard let owner = server.onlyForProfileID else { return true }
        return owner == profile || !profiles.contains { $0.id == owner }
    }

    /// The servers a profile can use, turned off or not: what Settings
    /// lists for it.
    public func servers(availableTo profile: UUID) -> [ServerConfig] {
        servers.filter { isServer($0, availableTo: profile) }
    }

    /// The servers a profile reads from: the ones it can use and hasn't
    /// turned off. Every browse screen, search, Home and the Top Shelf use
    /// these.
    public func servers(shownTo profile: UUID) -> [ServerConfig] {
        servers(availableTo: profile).filter { !serverSettings(profile: profile, server: $0.id).isTurnedOff }
    }

    /// True when a server the state knows is hidden from a profile (not
    /// for it, or turned off), so nothing saved from it shows: favorites,
    /// bookmarks, Continue Reading, the Top Shelf. Unknown ids are left to
    /// the caller.
    public func hidesServer(_ id: UUID, from profile: UUID) -> Bool {
        guard let server = server(id) else { return false }
        return !isServer(server, availableTo: profile)
            || serverSettings(profile: profile, server: id).isTurnedOff
    }

    /// Servers added for one profile only.
    public func serversOnlyFor(_ profile: UUID) -> [ServerConfig] {
        servers.filter { $0.onlyForProfileID == profile }
    }

    /// Makes a server everyone's (nil) or one profile's only.
    public mutating func setServerScope(_ server: UUID, onlyFor profile: UUID?) {
        guard var config = self.server(server), config.onlyForProfileID != profile else { return }
        config.onlyForProfileID = profile
        updateServer(config)
    }

    /// Turns a server off or on for one profile.
    public mutating func setServerTurnedOff(_ off: Bool, profile: UUID, server: UUID) {
        var settings = serverSettings(profile: profile, server: server)
        settings.turnedOff = off ? true : nil
        setServerSettings(settings, profile: profile, server: server)
    }

    public func serverSettings(profile: UUID, server: UUID) -> ProfileServerSettings {
        profileData[profile.uuidString]?.serverSettings[server.uuidString] ?? ProfileServerSettings()
    }

    public mutating func setServerSettings(_ settings: ProfileServerSettings, profile: UUID, server: UUID) {
        mutateData(profile) { $0.serverSettings[server.uuidString] = settings }
    }

    /// The libraries/categories a profile imports from a server (nil = all).
    public func selectedCategories(profile: UUID, server: UUID) -> Set<String>? {
        serverSettings(profile: profile, server: server).selectedCategoryIDs
    }

    public mutating func setSelectedCategories(_ ids: Set<String>?, profile: UUID, server: UUID) {
        var settings = serverSettings(profile: profile, server: server)
        settings.selectedCategoryIDs = ids
        setServerSettings(settings, profile: profile, server: server)
    }

    // MARK: Favorites

    public func favorites(profile: UUID) -> [Favorite] {
        (profileData[profile.uuidString]?.favorites ?? []).sorted { $0.addedAt > $1.addedAt }
    }

    /// Favorites from libraries/categories the profile imports, newest first.
    public func visibleFavorites(profile: UUID) -> [Favorite] {
        favorites(profile: profile).filter {
            !hidesServer($0.series.ref.serverID, from: profile)
                && imports($0.series, profile: profile)
        }
    }

    public func isFavorite(_ ref: SeriesRef, profile: UUID) -> Bool {
        profileData[profile.uuidString]?.favorites.contains { $0.series.ref == ref } ?? false
    }

    public mutating func setFavorite(_ series: SeriesSummary, _ favorite: Bool, profile: UUID, now: Date = Date()) {
        mutateData(profile) { data in
            data.favorites.removeAll { $0.series.ref == series.ref }
            if favorite { data.favorites.append(Favorite(series: series, addedAt: now)) }
        }
    }

    /// Undo for removing a favorite: it comes back exactly as it was
    /// (date favorited and sort details included).
    public mutating func restoreFavorite(_ favorite: Favorite, profile: UUID) {
        mutateData(profile) { data in
            data.favorites.removeAll { $0.series.ref == favorite.series.ref }
            data.favorites.append(favorite)
        }
    }

    // MARK: Progress

    public func progress(_ ref: SeriesRef, profile: UUID) -> SeriesProgress? {
        profileData[profile.uuidString]?.progress[ref.storageKey]
    }

    /// Records where the profile is. `series` (when given) is kept, minus
    /// secrets, for the local Continue Reading row.
    public mutating func recordProgress(_ ref: SeriesRef, chapterID: String, page: Int, completed: Bool,
                                        profile: UUID, now: Date = Date(), series: SeriesSummary? = nil) {
        changeProgress(ref, profile: profile, now: now) { data in
            var p = data.progress[ref.storageKey] ?? SeriesProgress(chapterID: chapterID, page: page, updatedAt: now)
            p.chapterID = chapterID
            p.page = page
            p.updatedAt = now
            p.placeAt = nil
            if let series { p.series = series.withoutSecrets }
            if completed { p.readChapterIDs.insert(chapterID) }
            // Reading a chapter again means its progress is real, not a reset.
            p.unreadChapterIDs.remove(chapterID)
            data.progress[ref.storageKey] = p
        }
    }

    /// Marks chapters of one series unread for this profile: drops them
    /// from the read set and resets the page if one was the open chapter.
    public mutating func markUnread(_ ref: SeriesRef, chapterIDs: Set<String>, profile: UUID, now: Date = Date()) {
        guard !chapterIDs.isEmpty else { return }
        changeProgress(ref, profile: profile, now: now) { data in
            var p = data.progress[ref.storageKey] ?? SeriesProgress(chapterID: "", page: 0, updatedAt: now)
            p.readChapterIDs.subtract(chapterIDs)
            if !p.ignoresServerProgress { p.unreadChapterIDs.formUnion(chapterIDs) }
            if chapterIDs.contains(p.chapterID) { p.page = 0 }
            if p.hasPlace { p.placeAt = p.lastAtPlace }
            p.updatedAt = now
            data.progress[ref.storageKey] = p
        }
    }

    /// Marks chapters of one series read for this profile. The open
    /// chapter and page (where Continue resumes) stay as they are.
    public mutating func markRead(_ ref: SeriesRef, chapterIDs: Set<String>, profile: UUID, now: Date = Date()) {
        guard !chapterIDs.isEmpty else { return }
        changeProgress(ref, profile: profile, now: now) { data in
            var p = data.progress[ref.storageKey] ?? SeriesProgress(chapterID: "", page: 0, updatedAt: now)
            p.readChapterIDs.formUnion(chapterIDs)
            p.unreadChapterIDs.subtract(chapterIDs)
            if p.hasPlace { p.placeAt = p.lastAtPlace }
            p.updatedAt = now
            data.progress[ref.storageKey] = p
        }
    }

    /// Marks a whole series unread for this profile. Server read state is
    /// ignored from now on, so profiles that don't sync see it unread too.
    public mutating func markSeriesUnread(_ ref: SeriesRef, profile: UUID, now: Date = Date()) {
        changeProgress(ref, profile: profile, now: now) { data in
            data.progress[ref.storageKey] = SeriesProgress(chapterID: "", page: 0, updatedAt: now,
                                                           ignoresServerProgress: true)
        }
    }

    /// Puts a series' local progress back exactly as `progress` was (nil:
    /// none), for Undo after Mark Series as Read or Unread.
    public mutating func restoreProgress(_ ref: SeriesRef, _ progress: SeriesProgress?, profile: UUID, now: Date = Date()) {
        changeProgress(ref, profile: profile, now: now) { $0.progress[ref.storageKey] = progress }
    }

    /// Every change to a series' marks goes through here, so sync knows when
    /// each was made.
    private mutating func changeProgress(_ ref: SeriesRef, profile: UUID, now: Date, _ change: (inout ProfileData) -> Void) {
        let before = progress(ref, profile: profile)
        mutateData(profile, change)
        guard keepsMarkTimes == true, var p = progress(ref, profile: profile) else { return }
        let changed = p.readChapterIDs.symmetricDifference(before?.readChapterIDs ?? [])
            .union(p.unreadChapterIDs.symmetricDifference(before?.unreadChapterIDs ?? []))
        guard !changed.isEmpty else { return }
        p.markTimes = (before?.markTimes ?? [:]).merging(changed.map { ($0, now) }) { _, new in new }
        mutateData(profile) { $0.progress[ref.storageKey] = p }
    }

    /// On while this device syncs; off forgets the times it has.
    mutating func keepMarkTimes(_ on: Bool) {
        keepsMarkTimes = on ? true : nil
        guard !on else { return }
        for profile in profileData.keys {
            for key in profileData[profile]!.progress.keys { profileData[profile]!.progress[key]!.markTimes = [:] }
        }
    }

    /// Progress record id → when its marks were made.
    var markTimes: [String: [String: Date]] {
        var out: [String: [String: Date]] = [:]
        for (profile, data) in profileData {
            for (key, p) in data.progress where !p.markTimes.isEmpty { out["\(profile)/\(key)"] = p.markTimes }
        }
        return out
    }

    /// A sync has sent these. A mark changed again since keeps its time.
    mutating func forgetMarkTimes(_ sent: [String: [String: Date]]) {
        for (id, times) in sent {
            guard let (profile, key) = SyncMapper.split(id), var p = profileData[profile.uuidString]?.progress[key] else { continue }
            p.markTimes = p.markTimes.filter { times[$0.key] != $0.value }
            profileData[profile.uuidString]!.progress[key] = p
        }
    }

    /// Applies local progress on top of what the server reported, for
    /// profiles that don't sync to this server.
    public func applyingLocalProgress(to detail: SeriesDetail, profile: UUID) -> SeriesDetail {
        guard let p = progress(detail.summary.ref, profile: profile) else { return detail }
        var d = detail
        for i in d.chapters.indices {
            let id = d.chapters[i].id
            if p.ignoresServerProgress || p.unreadChapterIDs.contains(id) {
                d.chapters[i].isRead = false
                d.chapters[i].lastPageRead = 0
            }
            if p.readChapterIDs.contains(id) { d.chapters[i].isRead = true }
            if id == p.chapterID { d.chapters[i].lastPageRead = p.page }
        }
        return d
    }

    // MARK: Reader settings

    /// The series' settings: its own override on top of the profile
    /// default. Without the series' library or format (the reader uses
    /// `readerSettings(for: SeriesSummary, profile:)`).
    public func readerSettings(for ref: SeriesRef, profile: UUID) -> ReaderSettings {
        let data = profileData[profile.uuidString]
        let base = data?.defaultReaderSettings ?? .default
        return (data?.readerOverrides[ref.storageKey]?.applied(to: base) ?? base).normalizedPairing
    }

    /// Saves `settings` as the series' own settings: only the ones that
    /// differ from the profile default are kept, so the rest keep following
    /// it. Settings equal to the default leave no override.
    public mutating func setReaderSettings(_ settings: ReaderSettings, for ref: SeriesRef, profile: UUID) {
        mutateData(profile) { data in
            let override = ReaderSettingsOverride(differences: settings.normalizedPairing,
                                                  from: data.defaultReaderSettings.normalizedPairing)
            data.readerOverrides[ref.storageKey] = override.isEmpty ? nil : override
        }
    }

    /// Saves an edit made while reading (`ReaderSettingsOverride`
    /// `recording(from:to:base:)`): only the settings the edit changed are
    /// added to the series' override, and settings equal to `base` (what
    /// the series shows without an override) are dropped from it.
    /// `keepsLayout`: not its page layout (`recording`).
    public mutating func recordReaderSettingsChange(from old: ReaderSettings, to new: ReaderSettings,
                                                    base: ReaderSettings, keepsLayout: Bool = false,
                                                    for ref: SeriesRef, profile: UUID) {
        mutateData(profile) { data in
            let current = data.readerOverrides[ref.storageKey] ?? ReaderSettingsOverride()
            let next = current.recording(from: old.normalizedPairing, to: new.normalizedPairing,
                                         base: base.normalizedPairing, keepsLayout: keepsLayout)
            data.readerOverrides[ref.storageKey] = next.isEmpty ? nil : next
        }
    }

    /// Reset to Default: removes the series' own settings, so it follows
    /// the profile default (and its library's reading direction) again.
    public mutating func removeReaderSettings(for ref: SeriesRef, profile: UUID) {
        guard profileData[profile.uuidString]?.readerOverrides[ref.storageKey] != nil else { return }
        mutateData(profile) { $0.readerOverrides[ref.storageKey] = nil }
    }

    /// Whether `adoptSparseReaderOverrides()` would trim anything.
    public var hasLegacyReaderOverrides: Bool {
        var copy = self
        return copy.adoptSparseReaderOverrides()
    }

    /// Trims series settings saved as full copies (every build before
    /// 2026-12-06) to the settings that differ from the profile default, so
    /// later changes to the default reach those series. Mode and direction
    /// are kept as they are: a copy may have taken them from the library's
    /// reading style or the PDF rule, and the series must read the way it
    /// did. A copy left with nothing is removed. Never touches overrides
    /// that are already sparse. Returns whether anything changed.
    @discardableResult
    public mutating func adoptSparseReaderOverrides() -> Bool {
        var changed = false
        for (key, var data) in profileData {
            var touched = false
            for (series, override) in data.readerOverrides where override.isLegacyFullCopy {
                let trimmed = override.pruned(against: data.defaultReaderSettings,
                                              keeping: ReaderSettingsOverride.seriesShapedKeys)
                // A copy that differs from the default in every setting it
                // holds stays as it is (and still looks like a full copy).
                guard trimmed != override else { continue }
                data.readerOverrides[series] = trimmed.isEmpty ? nil : trimmed
                touched = true
            }
            if touched {
                profileData[key] = data
                changed = true
            }
        }
        return changed
    }

    /// `keepsLayout`: `settings` shows a device's own page layout (the Mac's),
    /// which must not be saved, or it would reach the other devices.
    public mutating func setDefaultReaderSettings(_ settings: ReaderSettings, profile: UUID, keepsLayout: Bool = false) {
        mutateData(profile) {
            var settings = settings
            if keepsLayout { settings.layout = $0.defaultReaderSettings.layout }
            $0.defaultReaderSettings = settings.normalizedPairing
        }
    }

    /// Changes every saved Two Pages layout (each profile's default and
    /// each series' own settings) to `layout`. Returns whether anything
    /// changed.
    ///
    /// iPhone and iPad run this once after updating to the build that made
    /// Two Pages real there: until then Two Pages was the default nobody
    /// chose, and it drew one page on an upright screen anyway, so it
    /// becomes the new default (Single Page) instead of two slivers.
    @discardableResult
    public mutating func replaceTwoPageLayouts(with layout: PageLayout) -> Bool {
        var changed = false
        for (key, var data) in profileData {
            var touched = false
            if data.defaultReaderSettings.layout == .double {
                data.defaultReaderSettings.layout = layout
                touched = true
            }
            for (series, override) in data.readerOverrides where override.layout == .double {
                data.readerOverrides[series]?["layout"] = .string(layout.rawValue)
                touched = true
            }
            if touched {
                profileData[key] = data
                changed = true
            }
        }
        return changed
    }

    // MARK: Content filter and PIN

    public func contentFilter(profile: UUID) -> ContentFilter {
        profileData[profile.uuidString]?.contentFilter ?? .none
    }

    public mutating func setContentFilter(_ filter: ContentFilter, profile: UUID) {
        // Saves the shared set too (empty if none yet), so the next load
        // doesn't take this profile's own filter for one saved before the
        // set was shared (`migratedRules`).
        if contentRules == nil { contentRules = .none }
        mutateData(profile) { $0.contentFilter = filter.isActive ? filter : nil }
    }

    /// The levels every profile shares (empty when none are set).
    public var rules: ContentRules { contentRules ?? .none }

    public mutating func setContentRules(_ rules: ContentRules) {
        contentRules = rules
    }

    /// Whether a server was added for this profile only (and the profile
    /// still exists): its genres, tags and age limit are the profile's own.
    public func isPrivate(_ server: UUID, to profile: UUID) -> Bool {
        guard let config = self.server(server), config.onlyForProfileID == profile else { return false }
        return profiles.contains { $0.id == profile }
    }

    /// What a profile may see on one server: the shared genre, tag and
    /// age-limit levels (or, on a server added for this profile only, the
    /// profile's own), plus that server's library and category levels. When
    /// those couldn't be read, the strictest limit applies here too.
    public func contentFilter(profile: UUID, server: UUID) -> ContentFilter {
        var base = isPrivate(server, to: profile) ? contentFilter(profile: profile) : rules.filter
        if rules.filter.isUnreadable { base = .strictest([base, .unreadable]) }
        return base.withCategories(atEveryAddress(rules.levels(server: server, under: base), server: server))
    }

    /// The Top Shelf's filter for one server: the profile's, made Top Shelf
    /// safe, with every Adult library or category hidden whoever is active.
    public func topShelfFilter(profile: UUID, server: UUID) -> ContentFilter {
        TopShelfSafety.filter(contentFilter(profile: profile, server: server),
                              adultCategoryIDs: rules.adultCategoryIDs(server: server))
    }

    public func requiresPINToOpen(profile: UUID) -> Bool {
        profileData[profile.uuidString]?.requiresPINToOpen ?? false
    }

    public mutating func setRequiresPINToOpen(_ on: Bool, profile: UUID) {
        mutateData(profile) { $0.requiresPINToOpen = on ? true : nil }
    }

    /// Favorites the profile may see, Blurred ones included (Favorites is a
    /// Library-style list: they show blurred and ask for the PIN to open).
    /// `gates` maps server ids to `MangaServer.seriesGate(for:)`; with an
    /// active filter, servers missing from it show none of their favorites.
    public func visibleFavorites(profile: UUID, gates: [UUID: SeriesGate]) -> [Favorite] {
        let favorites = visibleFavorites(profile: profile)
        let allowed = Set(ContentVisibility.visible(favorites.map(\.series),
                                                    filter: { contentFilter(profile: profile, server: $0) },
                                                    gates: gates, upTo: .blurred).map(\.ref))
        return favorites.filter { allowed.contains($0.series.ref) }
    }

    // MARK: Book settings

    public func bookSettings(profile: UUID) -> BookSettings {
        profileData[profile.uuidString]?.bookSettings ?? .default
    }

    public mutating func setBookSettings(_ settings: BookSettings, profile: UUID) {
        mutateData(profile) { $0.bookSettings = settings }
    }

    // MARK: Helpers

    mutating func mutateData(_ profile: UUID, _ body: (inout ProfileData) -> Void) {
        var data = profileData[profile.uuidString] ?? ProfileData()
        body(&data)
        profileData[profile.uuidString] = data
    }
}
