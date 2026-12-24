import XCTest
@testable import MangaCore

/// Every persisted field must be classified: synced by `SyncMapper`, kept on
/// the device on purpose, or a known sync gap. A new field that is none of
/// these fails here, so whoever adds it decides whether it syncs (and adds a
/// `SyncMapper` domain) instead of it silently staying on one Apple TV.
/// See docs/ICLOUD.md and docs/CONSISTENCY_AUDIT.md.
final class SyncCoverageTests: XCTestCase {
    /// `ProfileData` fields with a `SyncMapper` domain.
    static let syncedProfileFields: Set<String> = [
        "serverSettings", "favorites", "progress", "defaultReaderSettings", "pdfReaderSettings", "readerOverrides", "browse",
        // Added by the first-run welcome PR (#43) with its own `welcome` kind.
        "welcomeCompleted",
        // Own kinds since the paid-membership PR: bookmark, bookSettings,
        // favoritesSort, autoScroll.
        "bookmarks", "bookSettings", "favoritesSort", "webtoonAutoScrollLevel",
        // Collection tab: readingDay and readingSessions (per day and
        // device), historyHidden,
        // historyCleared. Only its own device id stays local.
        "activity",
        // Collection > Lists: readingList (one record per list, with its
        // series' titles), readingListSort (the default sort),
        // readingListSkipsFinished (Start Reading's default),
        // readingListMoveOnAfter (when lists move on to the next series) and
        // readingListOffersFavorites (Ask to Add to Favorites).
        "readingLists",
    ]

    /// `ProfileData` fields that stay on this device by design.
    static let localProfileFields: Set<String> = [
        // A cache of titles and covers for the Top Shelf, rebuilt from progress.
        "recentSeries",
        // Profile PIN settings stay out of iCloud (docs/ICLOUD.md, #19).
        "requiresPINToOpen",
        // Content filters are a parental control set on this device behind
        // its PIN, and PINs don't sync: a filter that synced could be
        // loosened from a device that has no PIN. Kept local on purpose.
        "contentFilter",
        // Search's recent list stays on the device it was typed on, like a
        // browser's; the off switch and By Server or Merged go with it.
        "search",
    ]

    /// `ProfileData` fields that should sync but have no domain yet.
    /// Remove a field from here when its domain lands.
    static let profileSyncGaps: Set<String> = [
        // Remove After Reading and Keep Next Chapters Downloaded
        // (docs/DOWNLOADS.md §2) are meant to follow the
        // profile to its other iPhones and iPads; its SyncMapper domain
        // comes with the downloads sync PR. Until then it stays on this device.
        "downloads",
        // Release group per series and Fill Gaps are meant to follow the profile
        // to its other iPhones, iPads and Apple TVs; its SyncMapper domain comes
        // with the release choices sync PR. Until then it stays on this device.
        "releases",
        // Reading goals belong to the profile on every device; they have
        // no SyncMapper domain, so a goal stays on the device it was set on.
        "goals",
        // Pause Stats, Show Stats and Hide Activity on a series are
        // this device's choices for the profile; they have no SyncMapper domain.
        "stats",
        // Book highlights and their notes follow the profile; they have no
        // SyncMapper domain yet, so they stay on the device they were made on.
        "bookHighlights",
        // Picture Presets follow the profile; they have no SyncMapper
        // domain yet, so a preset stays on the device it was saved on.
        "picturePresets",
        // Ratings follow the profile; they have no SyncMapper domain yet, so
        // a series' stars stay on the device they were given on.
        "ratings",
    ]

    /// `AppState` top-level fields.
    static let syncedStateFields: Set<String> = ["profiles", "servers", "profileData",
                                                 // `freeLibrary` kind.
                                                 "freeLibraryRemoved"]
    static let localStateFields: Set<String> = [
        "version",
        // Which profile is open on this device, and the Apple TV user's
        // remembered profile, are per device.
        "activeProfileID", "rememberedProfileID",
        // The visibility levels every profile shares: a parental control
        // behind this device's PIN, so local like profiles' filters.
        "contentRules",
        // Genres and tags of series that were read: a cache of what the
        // servers say, refilled when a series page loads on this device.
        "seriesFacets",
        // Languages of series that were read: the same kind of cache.
        "seriesLanguages",
        // Publication status and year: the same.
        "seriesReleases",
        // Whether this device syncs, and so keeps when marks are made.
        "keepsMarkTimes",
    ]
    static let stateSyncGaps: Set<String> = []

    func testEveryProfileFieldIsClassified() throws {
        let keys = try jsonKeys(of: Self.fullyPopulatedProfileData())
        let classified = Self.syncedProfileFields.union(Self.localProfileFields).union(Self.profileSyncGaps)
        let unclassified = keys.subtracting(classified)
        XCTAssertTrue(unclassified.isEmpty,
                      "ProfileData fields \(unclassified.sorted()) aren't classified. Add a SyncMapper domain "
                      + "(and list them as synced) or list them as local or as a sync gap in SyncCoverageTests.")
    }

    func testEveryStateFieldIsClassified() throws {
        var state = AppState.initial()
        state.rememberedProfileID = state.activeProfileID
        state.freeLibraryRemoved = true
        state.contentRules = ContentRules(filter: ContentFilter(blurredGenres: ["Romance"]))
        state.seriesFacets = ["server|1": ["Fantasy"]]
        state.seriesLanguages = ["server|1": "ja"]
        state.seriesReleases = ["server|1": SeriesRelease(status: "ongoing", year: 1998)]
        state.keepsMarkTimes = true
        let keys = try jsonKeys(of: state)
        let classified = Self.syncedStateFields.union(Self.localStateFields).union(Self.stateSyncGaps)
        let unclassified = keys.subtracting(classified)
        XCTAssertTrue(unclassified.isEmpty,
                      "AppState fields \(unclassified.sorted()) aren't classified in SyncCoverageTests.")
    }

    func testListsDontOverlap() {
        let lists = [Self.syncedProfileFields, Self.localProfileFields, Self.profileSyncGaps]
        for (i, a) in lists.enumerated() {
            for b in lists[(i + 1)...] {
                XCTAssertTrue(a.isDisjoint(with: b), "\(a.intersection(b)) is in two lists")
            }
        }
    }

    /// The fields classified as synced really reach iCloud: a profile with
    /// them set produces records of their kinds.
    func testSyncedProfileFieldsProduceRecords() {
        var state = AppState.initial()
        let p = state.activeProfile!.id
        state.profileData[p.uuidString] = Self.fullyPopulatedProfileData()
        let kinds = Set(SyncMapper.payloads(from: state).values.map { $0.kind })
        for kind in [SyncKind.serverSettings, .favorite, .progress, .readerDefaults, .pdfReaderDefaults, .readerOverride, .browse,
                     .bookmark, .bookSettings, .favoritesSort, .autoScroll,
                     .readingDay, .readingSessions, .historyHidden, .historyCleared, .readingList, .readingListSort,
                     .readingListSkipsFinished, .readingListMoveOnAfter, .readingListOffersFavorites] {
            XCTAssertTrue(kinds.contains(kind), "no \(kind) record")
        }
    }

    /// `ReaderSettings` fields have no list of their own: the whole struct
    /// is one synced field (`defaultReaderSettings`, `readerOverrides`).
    /// Apple Pencil Draws is classified with them, as synced: it is a
    /// reading preference like the others, set per series with a default,
    /// and iPhones and Apple TVs that receive it ignore it.
    func testPencilDrawsSyncsWithReaderSettings() {
        var source = SyncFixtures.populated()
        let p = source.activeProfile!.id
        let ref = SeriesRef(serverID: source.servers[0].id, seriesID: "1")
        source.setReaderSettings(ReaderSettings(pencilDraws: .whileAnnotating), for: ref, profile: p)
        source.setDefaultReaderSettings(ReaderSettings(pencilDraws: .whileAnnotating), profile: p)
        let records = SyncMapper.payloads(from: source).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: Date(), deviceID: "t")
        }
        var target = AppState()
        SyncMapper.apply(SyncPatch(records: records), to: &target)
        XCTAssertEqual(target.readerSettings(for: ref, profile: p).pencilDraws, .whileAnnotating)
        XCTAssertEqual(target.profileData[p.uuidString]?.defaultReaderSettings.pencilDraws, .whileAnnotating)
    }

    /// Half Page Zoom (Apple TV) is classified with `ReaderSettings` as
    /// synced, like the other reader preferences: it is set per series with
    /// a default, and iPhones and iPads that receive it ignore it.
    func testHalfPageZoomSyncsWithReaderSettings() {
        var source = SyncFixtures.populated()
        let p = source.activeProfile!.id
        let ref = SeriesRef(serverID: source.servers[0].id, seriesID: "1")
        source.setReaderSettings(ReaderSettings(halfPageZoom: true), for: ref, profile: p)
        source.setDefaultReaderSettings(ReaderSettings(halfPageZoom: true), profile: p)
        let records = SyncMapper.payloads(from: source).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: Date(), deviceID: "t")
        }
        var target = AppState()
        SyncMapper.apply(SyncPatch(records: records), to: &target)
        XCTAssertTrue(target.readerSettings(for: ref, profile: p).halfPageZoom)
        XCTAssertEqual(target.profileData[p.uuidString]?.defaultReaderSettings.halfPageZoom, true)
    }

    /// The page timer's border colour (Apple TV) syncs with the other
    /// reader settings, per series and as the default.
    func testPageTimerBorderSyncsWithReaderSettings() {
        var source = SyncFixtures.populated()
        let p = source.activeProfile!.id
        let ref = SeriesRef(serverID: source.servers[0].id, seriesID: "1")
        source.setReaderSettings(ReaderSettings(pageTimerBorder: .green), for: ref, profile: p)
        source.setDefaultReaderSettings(ReaderSettings(pageTimerBorder: .white), profile: p)
        let records = SyncMapper.payloads(from: source).map { key, item in
            SyncRecord(key: key, kind: item.kind, payload: item.payload, modifiedAt: Date(), deviceID: "t")
        }
        var target = AppState()
        SyncMapper.apply(SyncPatch(records: records), to: &target)
        XCTAssertEqual(target.readerSettings(for: ref, profile: p).pageTimerBorder, .green)
        XCTAssertEqual(target.profileData[p.uuidString]?.defaultReaderSettings.pageTimerBorder, .white)
    }

    /// Saved data kept outside `AppState`, field by field. All of it stays
    /// on this Apple TV; each format also has an upgrade fixture in
    /// `Fixtures/SavedData` (see `SavedDataUpgradeTests`).
    static let localSavedFields: [String: Set<String>] = [
        // Shared by the Apple TV users of this device (keychain). Servers
        // reach iCloud through each user's AppState; logins never do.
        "SharedServerDirectory": ["servers", "removedServerIDs", "credentials"],
        // Logins stay in the keychain (docs/ICLOUD.md).
        "ServerCredential": ["apiKey", "username", "password", "suwayomiLogin"],
        // The iCloud offline queue itself.
        "SyncJournal": ["deviceID", "pending", "lastSuccessAt", "lastError"],
        // Tracker sign-ins stay in this device's Keychain (docs/TRACKERS.md).
        "TrackerToken": ["accessToken", "refreshToken", "expiresAt"],
        // Tracker accounts, links and queue (`TrackerStore`): device-local
        // for now, each Apple TV user signs in on their own.
        "TrackerProfileData": ["accounts", "links", "pending", "autoUpdate"],
    ]

    /// Saved outside `AppState` and should sync, but has no domain yet.
    static let otherSyncGaps: [String: Set<String>] = [
        // Place inside a book chapter (`BookPositionStore`).
        "BookPosition": ["section", "fraction", "updatedAt"],
    ]

    func testSavedDataOutsideAppStateIsClassified() throws {
        let server = UUID()
        var journal = SyncJournal(deviceID: "d")
        journal.pending["favorite/x"] = SyncRecord(key: "favorite/x", kind: .favorite, payload: nil,
                                                   modifiedAt: Date(timeIntervalSince1970: 1), deviceID: "d")
        journal.lastSuccessAt = Date(timeIntervalSince1970: 2)
        journal.lastError = "e"
        let encoded: [String: Set<String>] = try [
            "SharedServerDirectory": jsonKeys(of: SharedServerDirectory(
                servers: [ServerConfig(id: server, kind: .kavita, name: "K", baseURL: URL(string: "http://k.local")!)],
                removedServerIDs: [UUID()], credentials: [server.uuidString: ServerCredential(apiKey: "k")])),
            "ServerCredential": jsonKeys(of: ServerCredential(apiKey: "k", username: "u", password: "p", suwayomiLogin: .basic)),
            "SyncJournal": jsonKeys(of: journal),
            "BookPosition": jsonKeys(of: BookPosition(section: 1, fraction: 0.5, updatedAt: Date(timeIntervalSince1970: 3))),
            "TrackerToken": jsonKeys(of: TrackerToken(accessToken: "a", refreshToken: "r", expiresAt: Date(timeIntervalSince1970: 4))),
            "TrackerProfileData": jsonKeys(of: TrackerProfileData(autoUpdate: true)),
        ]
        for (type, keys) in encoded {
            let classified = (Self.localSavedFields[type] ?? []).union(Self.otherSyncGaps[type] ?? [])
            XCTAssertEqual(keys.subtracting(classified), [],
                           "\(type) saves fields that aren't classified in SyncCoverageTests")
        }
    }

    // MARK: Helpers

    static func fullyPopulatedProfileData() -> ProfileData {
        let server = UUID()
        let ref = SeriesRef(serverID: server, seriesID: "1")
        let series = SeriesSummary(ref: ref, title: "Star Harbor", coverURL: nil)
        var data = ProfileData(
            serverSettings: [server.uuidString: ProfileServerSettings(selectedCategoryIDs: ["1"])],
            favorites: [Favorite(series: series, addedAt: Date(timeIntervalSince1970: 1_700_000_000))],
            progress: [ref.storageKey: SeriesProgress(chapterID: "c1", page: 3,
                                                      updatedAt: Date(timeIntervalSince1970: 1_700_000_000))],
            defaultReaderSettings: .default,
            readerOverrides: [ref.storageKey: ReaderSettingsOverride(fields: ["mode": .string("webtoon")])],
            bookSettings: BookSettings(),
            bookmarks: [Bookmark(series: series, chapterID: "c1", chapterTitle: "Chapter 1", page: 2)],
            favoritesSort: FavoritesSort(key: .title, ascending: true),
            recentSeries: [ref.storageKey: series],
            browse: BrowsePreferences())
        data.webtoonAutoScrollLevel = 4
        data.pdfReaderSettings = ReaderSettings(direction: .leftToRight)
        data.downloads = DownloadPreferences(removeAfterReading: .oneWeek,
                                             removeAfterReadingOverrides: [ref.storageKey: .afterFinishing],
                                             keepNextUnread: 3, keepNextUnreadOverrides: [ref.storageKey: 5],
                                             autoDownloadNew: true, autoDownloadNewOverrides: [ref.storageKey: false],
                                             autoDownloadOffered: true)
        data.releases = ReleasePreferences(fillsGaps: false, groups: [ref.storageKey: "Fixture Scans"],
                                           fillsGapsOverrides: [ref.storageKey: true])
        data.activity = ReadingActivity(deviceID: "device-a",
                                        days: ["2026-11-30": ["device-a": ReadingDay(seconds: 600, pages: 40, chapters: 2)]],
                                        hiddenFromHistory: [ref.storageKey: Date(timeIntervalSince1970: 1_700_000_100)],
                                        historyClearedAt: Date(timeIntervalSince1970: 1_700_000_000),
                                        seriesKeys: [ref.storageKey],
                                        sessions: ["2026-11-30": ["device-a": [
                                            ReadingSession(series: 0, start: 600, end: 610, seconds: 600, pages: 40, chapters: 2,
                                                           text: BookText(words: 900, characters: 40)),
                                        ]]])
        data.readingLists = ReadingLists(
            lists: [ReadingList(name: "Fixture List",
                                items: [ReadingListItem(ref: ref, addedAt: Date(timeIntervalSince1970: 1_700_000_200))],
                                sort: .shuffled(seed: 7), createdAt: Date(timeIntervalSince1970: 1_700_000_100),
                                modifiedAt: Date(timeIntervalSince1970: 1_700_000_200), moveOnAfter: 2)],
            series: [ref.storageKey: series],
            defaultSort: ReadingListSort(key: .title, ascending: true),
            skipsFinished: false, moveOnAfter: 3, offersFavorites: false)
        data.goals = ReadingGoals(dailyMinutes: 30, yearlyChapters: 500)
        data.stats = StatsPreferences(hidesSection: true, activityHiddenSeries: [ref.storageKey])
        data.bookHighlights = [BookHighlight(series: series, chapterID: "c1", chapterTitle: "Chapter 1", section: 2,
                                             start: 10, end: 40, text: "a passage", color: .green, note: "why")]
        data.picturePresets = [PicturePreset(id: "p1", name: "Fixture", picture: PictureSettings(contrast: 1.2))]
        data.ratings = [SeriesRating(series: series, stars: 4, ratedAt: Date(timeIntervalSince1970: 1_700_000_300))]
        return data
    }

    private func jsonKeys<T: Encodable>(of value: T) throws -> Set<String> {
        let data = try JSONEncoder().encode(value)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        return Set(object.keys)
    }
}
