import SwiftUI
import MangaCore

/// Launch arguments that set up state for XCUITests (only read with
/// `-uiTesting`, which also makes all storage in-memory).
///
/// - `-uiTestingSeed profiles`: two profiles, so the picker shows at launch.
/// - `-uiTestingSeed servers`: one profile with a Kavita and a Suwayomi server.
/// - `-uiTestingSeed pins`: parental PIN 1111; "Me" asks for it on open,
///   "Kid" doesn't; Horror is hidden (for every profile).
/// - `-uiTestingSeed blurred`: parental PIN 1111, the Horror genre Blurred
///   and Locked (every fifth demo series) for every profile
/// - `-uiTestingSeed coverBlurred`: parental PIN 1111, the Horror genre
///   Blurred (cover only, opens without the PIN) for every profile
/// - `-uiTestingSeed filtered`: the Horror genre hidden for every profile
///   (use with `-demoServers`; Horror is every fifth demo series).
/// - `-uiTestingSeed searchMergedList`: Search merges servers and the
///   profile shows libraries as a List (SearchFlowUITests).
/// - `-uiTestingSeed multiAddress`: a Kavita server with a home and a remote address.
/// - `-uiTestingSeed onlyMe`: "Test Kavita" for "Me" only, and "Test Suwayomi"
///   for all users, turned off for "Me".
/// - `-uiTestingSeed sync`: sync is on, with a cloud held in memory, and 40
///   favorites, so removing their server stops sync with its question.
/// - `-uiTestingLosesFirstBackup`: the backup from before the first sync is
///   gone when it's restored.
/// - `-uiTestingTab settings`: start on the Settings tab.
/// - `-uiTestingAutoDownloadOffer`: favoriting asks to auto-download new
///   chapters, as outside tests (`AutoDownloadOfferSheet`).
/// - `-uiTestingListFavoriteOffer`: adding a series that isn't a favorite
///   to a list asks "Also Add to Favorites?", as outside tests.
/// - `-uiTestingNavigationResetDelay 2`: tabs return to their top screen
///   after 2 s out of sight instead of 10 (`NavigationReset`).
/// - `-homePerServer`: Home rows per server instead of merged (the default).
/// - `-posterServerLabel off`: posters don't name their server (Under
///   Title is the default; the old `onCover` reads as Under Title).
/// - `-continueReadingStyle card`: Home's Continue Reading row as cards.
/// - `-demoGoals`: a daily goal of 30 minutes and a yearly goal of 500
///   chapters for the active profile.
/// - `-demoHiddenStats`: with `-demoHistory`, one sitting over two hours
///   45 days ago, so Marathon is unlocked under Hidden Stats.
/// - `-demoRatings`: with `-demoHistory`, stars on eleven demo series.
/// - `-demoPickUpAgain`: two demo series left 70 and 100 days ago, for
///   Home's Pick Up Again row (`AppModel.installDemoPickUpAgain`).
/// - `-uiTestingReaderMode webtoon`: every profile's default reading mode
///   (series open in the vertical reader).
/// - `-uiTestingLibrarySort recentlyAdded`: the libraries' default sort
///   (a `LibrarySort` raw value).
/// - `-serverEditorPrefill <kind>|<address>[|<api key>]`: Add Server opens
///   with these fields filled in, as if pasted (the tvOS simulator can't
///   paste from the Mac). Works in Debug builds even without `-uiTesting`,
///   e.g. `-serverEditorPrefill "kavita|http://kavita.local:5000/api/opds/fake-key"`.
/// - `-welcome`: let the first-run welcome show (it never does in UI tests
///   otherwise). Without `-freeLibrary` it starts from an empty install with
///   the offline Free Library client ready for "Start Reading".
/// - `-chaptersNewestFirst`: series pages open newest first, the app's
///   default. Without it UI tests open them oldest first (they look for a
///   series' first chapters near the top); Chapter Order set to Oldest
///   First, or the sort arrow, still works either way.
/// - `-uiTestingSavedDataLocked 15`: saved data can't be read for the first
///   15 s, as before the first unlock after a restart (`AppLaunch`).
enum UITestingSeed {
    static var arguments: [String] { ProcessInfo.processInfo.arguments }

    /// UI tests open series pages oldest first unless they pass
    /// `-chaptersNewestFirst` (above).
    static let chaptersStartOldestFirst: Bool = {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-uiTesting") && !args.contains("-chaptersNewestFirst")
    }()

    static func value(after flag: String) -> String? {
        guard let i = arguments.firstIndex(of: flag), i + 1 < arguments.count else { return nil }
        return arguments[i + 1]
    }

    static var isUITesting: Bool { arguments.contains("-uiTesting") }

    static let savedDataLockedUntil: Date? = value(after: "-uiTestingSavedDataLocked").flatMap(Double.init)
        .map { Date(timeIntervalSinceNow: $0) }

    static var initialTab: String? {
        guard isUITesting, let tab = value(after: "-uiTestingTab") else { return nil }
        // Favorites and Bookmarks are sections of Collection now; tests
        // still name them as before.
        return CollectionSection(rawValue: tab) != nil ? CollectionSection.tab : tab
    }

    /// The Collection section a test opens on (`-uiTestingTab favorites`,
    /// `bookmarks`, ...).
    static var initialCollectionSection: CollectionSection? {
        guard isUITesting else { return nil }
        return value(after: "-uiTestingTab").flatMap(CollectionSection.init(rawValue:))
    }

    /// Camera Look Up opens on the demo's code-drawn Japanese page in place
    /// of a photo (`-cameraLookUpSample`): the simulator has no camera.
    static var cameraLookUpSample: Bool { isUITesting && arguments.contains("-cameraLookUpSample") }

    static var navigationResetDelay: Duration? {
        guard isUITesting, let raw = value(after: "-uiTestingNavigationResetDelay"),
              let seconds = Double(raw) else { return nil }
        return .seconds(seconds)
    }

    /// Paged reader (iOS): holds the spread this many points to the side,
    /// as a finger mid-swipe would, so a test can measure the gap between
    /// it and the neighbor (`-uiTestingSwipeHold -150`).
    static var swipeHold: Double? {
        guard isUITesting, let raw = value(after: "-uiTestingSwipeHold") else { return nil }
        return Double(raw)
    }

    /// Gives any window the fold an open iPhone Duo has (`FoldLine`), flat
    /// or bent (`-uiTestingFold flat`, `-uiTestingFold bent`), so its
    /// layouts can be checked on other simulators.
    static let foldIsBent: Bool? = {
        guard isUITesting else { return nil }
        return value(after: "-uiTestingFold").map { $0 == "bent" }
    }()

    struct ServerPrefill {
        var kind: ServerKind
        var address: String
        var apiKey: String
    }

    static var serverEditorPrefill: ServerPrefill? {
        #if !DEBUG
        guard isUITesting else { return nil }
        #endif
        guard let raw = value(after: "-serverEditorPrefill") else { return nil }
        let parts = raw.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 2, let kind = ServerKind(rawValue: parts[0]) else { return nil }
        return ServerPrefill(kind: kind, address: parts[1], apiKey: parts.count > 2 ? parts[2] : "")
    }

    static var syncs: Bool { isUITesting && value(after: "-uiTestingSeed") == "sync" }
    /// The service sync starts with: `-uiTestingSync off`, or a service's name.
    static var syncService: SyncService? {
        value(after: "-uiTestingSync").map(SyncService.init(rawValue:)) ?? (syncs ? .iCloud : nil)
    }
    /// The backup from before the first sync is gone, as when Apple TV emptied Caches.
    static var losesFirstBackup: Bool { isUITesting && ProcessInfo.processInfo.arguments.contains("-uiTestingLosesFirstBackup") }

    static func state() -> AppState? {
        guard isUITesting, let seed = value(after: "-uiTestingSeed") else { return nil }
        var s = AppState.initial()
        switch seed {
        case "profiles":
            s.addProfile(name: "Kid", symbol: "star.fill", colorIndex: 3)
        case "servers":
            s.addServer(ServerConfig(kind: .kavita, name: "Test Kavita", baseURL: URL(string: "http://kavita.test")!))
            s.addServer(ServerConfig(kind: .suwayomi, name: "Test Suwayomi", baseURL: URL(string: "http://suwayomi.test")!))
        case "pins", "buttonPIN":
            s.addProfile(name: "Kid", symbol: "star.fill", colorIndex: 3)
            // One set of levels for every profile on this Apple TV.
            s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
            if let me = s.profiles.first { s.setRequiresPINToOpen(true, profile: me.id) }
        case "blurred":
            s.setContentRules(ContentRules(filter: ContentFilter(blurredGenres: ["Horror"])))
        case "coverBlurred":
            s.setContentRules(ContentRules(filter: ContentFilter(mildGenres: ["Horror": .coverBlurred])))
        case "filtered":
            s.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        case "onlyMe":
            guard let me = s.profiles.first?.id else { return nil }
            s.addServer(ServerConfig(kind: .kavita, name: "Test Kavita", baseURL: URL(string: "http://kavita.test")!,
                                     onlyForProfileID: me))
            let suwayomi = ServerConfig(kind: .suwayomi, name: "Test Suwayomi", baseURL: URL(string: "http://suwayomi.test")!)
            s.addServer(suwayomi)
            s.setServerTurnedOff(true, profile: me, server: suwayomi.id)
            let both = ServerConfig(kind: .komga, name: "Test Komga at Home", baseURL: URL(string: "http://komga.test")!, onlyForProfileID: me)
            s.addServer(both)
            s.setServerTurnedOff(true, profile: me, server: both.id)
        case "searchRecents":
            // Search's recent list (SearchFlowUITests): newest first.
            guard let me = s.activeProfileID else { return nil }
            s.updateSearchPreferences(profile: me) {
                $0.record(RecentSearch(kind: .tag, text: "Romance"))
                $0.record(RecentSearch(kind: .query, text: "Lantern"))
            }
        case "sync":
            guard let me = s.activeProfileID else { return nil }
            let server = ServerConfig(kind: .kavita, name: "Test Kavita", baseURL: URL(string: "http://kavita.test")!)
            s.addServer(server)
            for n in 1...40 {
                s.setFavorite(SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: "\(n)"), title: "Star Harbor \(n)", coverURL: nil),
                              true, profile: me)
            }
        case "searchMergedList":
            guard let me = s.activeProfileID else { return nil }
            s.updateSearchPreferences(profile: me) { $0.mergesServers = true }
            s.updateBrowse(profile: me) { $0.gridDensity = .list }
        case "multiAddress":
            s.addServer(ServerConfig(kind: .kavita, name: "Home Kavita", baseURL: URL(string: "http://kavita.test")!,
                                     alternateURLs: [URL(string: "https://kavita-remote.test")!]))
        case "heavyReader":
            // A heavy reader's saved state (about 170 KB of JSON): 200 series
            // with 60 read chapters each (PageTurnSpeedUITests).
            guard let me = s.activeProfileID else { return nil }
            let server = UUID(uuidString: "00000000-0000-0000-0000-00000000AB01")!
            let start = Date(timeIntervalSince1970: 1_780_000_000)
            for n in 0..<200 {
                let ref = SeriesRef(serverID: server, seriesID: "\(1000 + n)")
                let series = SeriesSummary(ref: ref, title: "Series number \(n) with a longer title",
                                           coverURL: URL(string: "http://kavita.test/api/image/series-cover?seriesId=\(1000 + n)"))
                for c in 0..<60 {
                    s.recordProgress(ref, chapterID: "\(n * 1000 + c)", page: 0, completed: true, profile: me,
                                     now: start.addingTimeInterval(Double(n * 60 + c)), series: series)
                }
            }
        default:
            return nil
        }
        applyAppleTVUserSeed(&s)
        return s
    }

    /// The parental PIN for the "pins" seed (1111 on the number pad) and the
    /// "buttonPIN" seed (the remote presses `buttonPIN`). Only the hash goes
    /// in the store.
    static func seedPINs(_ state: AppState, into pins: PINStore) {
        guard isUITesting else { return }
        switch value(after: "-uiTestingSeed") {
        case "pins", "blurred", "coverBlurred": pins.setParentalPIN("1111")
        case "buttonPIN": pins.setParentalPIN(buttonPIN, kind: .buttons)
        default: break
        }
    }

    /// Up, Left, Down, Right, center, center.
    static let buttonPIN = "ULDRSS"
}

extension AppModel {
    /// `-uiTesting -liveServers`: adds real servers from environment
    /// variables, so live checks need no typing on the simulator keyboard
    /// and no secret ever lands in the repo.
    ///
    /// - `MR_KAVITA_OPDS`: a Kavita OPDS URL (`http://host/api/opds/<key>`).
    /// - `MR_SUWAYOMI_URL`: a Suwayomi base URL.
    /// - `MR_SUWAYOMI_USER` / `MR_SUWAYOMI_PASS`: optional basic auth.
    func installLiveServersFromEnvironment() {
        let env = ProcessInfo.processInfo.environment
        if let opds = env["MR_KAVITA_OPDS"], let parsed = KavitaOPDS.parse(opds) {
            try? saveServer(ServerConfig(kind: .kavita, name: "Kavita", baseURL: parsed.baseURL),
                       credential: ServerCredential(apiKey: parsed.apiKey))
        }
        if let raw = env["MR_SUWAYOMI_URL"], let url = URL(string: raw) {
            let user = env["MR_SUWAYOMI_USER"]
            let credential = user.map { ServerCredential(username: $0, password: env["MR_SUWAYOMI_PASS"]) }
            try? saveServer(ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: url), credential: credential)
        }
    }
}

extension AppModel {
    /// `-uiTestingReaderMode <mode>` (see `UITestingSeed`).
    func applyUITestingReaderMode() {
        guard let mode = UITestingSeed.value(after: "-uiTestingReaderMode").flatMap(ReadingMode.init(rawValue:)) else { return }
        update { state in
            for profile in state.profiles.map(\.id) {
                var settings = state.profileData[profile.uuidString]?.defaultReaderSettings ?? .default
                settings.mode = mode
                state.setDefaultReaderSettings(settings, profile: profile)
            }
        }
    }

    /// `-uiTestingLibrarySort <sort>` (see `UITestingSeed`).
    func applyUITestingLibrarySort() {
        guard let sort = UITestingSeed.value(after: "-uiTestingLibrarySort").flatMap(LibrarySort.init(rawValue:)) else { return }
        updateLibraryDefaults { $0.sort = sort }
    }

    /// `-homePerServer`, `-posterServerLabel <value>` and
    /// `-continueReadingStyle <value>` (see `UITestingSeed`).
    func applyUITestingHomeLayout() {
        let perServer = UITestingSeed.arguments.contains("-homePerServer")
        let label = UITestingSeed.value(after: "-posterServerLabel").flatMap(PosterServerLabel.init(rawValue:))
        let style = UITestingSeed.value(after: "-continueReadingStyle").flatMap(ContinueReadingStyle.init(rawValue:))
        guard perServer || label != nil || style != nil else { return }
        // Every profile, so seeds with a profile picker get it too.
        update { state in
            for profile in state.profiles.map(\.id) {
                state.updateBrowse(profile: profile) { prefs in
                    if perServer { prefs.home.serverRows = .perServer }
                    if let label { prefs.home.serverLabel = label }
                    if let style { prefs.home.continueReadingStyle = style }
                }
            }
        }
    }
}

extension View {
    /// A value only UI tests read (an id, a sort key). VoiceOver would say
    /// it after the button's name.
    func uiTestValue(_ value: String) -> some View {
        accessibilityValue(UITestingSeed.isUITesting ? value : "")
    }
}
