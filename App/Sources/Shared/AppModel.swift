import Foundation
import Observation
import MangaCore

/// A reader session, as `AppModel.finishReading` closes it.
@MainActor
protocol OpenReader: AnyObject {
    func close()
}

/// The app-wide model. Owns persisted state, secrets and server clients.
/// Every screen reads it from the SwiftUI environment:
/// `@Environment(AppModel.self) private var model`.
@MainActor
@Observable
final class AppModel {
    /// Reading it makes a view follow every change except a quiet one (`update`).
    var state: AppState {
        access(keyPath: \.state)
        return storedState
    }
    @ObservationIgnored private var storedState: AppState { didSet { lookups = StateLookups() } }
    /// A quiet change waits for `showQuietChanges`.
    @ObservationIgnored private var hasQuietChanges = false

    /// Answers every poster asks for on each redraw, worked out once per
    /// value of `state`.
    private struct StateLookups {
        var filters: [UUID: ContentFilter] = [:]
        var filterKeys: [UUID: String] = [:]
        var favorites: Set<SeriesRef>?
    }
    @ObservationIgnored private var lookups = StateLookups()
    @ObservationIgnored let stateStore: StateStore
    @ObservationIgnored let secrets: SecretStore
    /// Profile PIN hashes (Keychain in the app, in memory for UI tests).
    @ObservationIgnored let pins: PINStore
    /// Which PIN-protected profiles are unlocked this session.
    private(set) var locks = ProfileLocks()
    /// The Undo notice at the bottom of the iPhone and iPad screens
    /// (`UndoCenter`, `UndoBar`).
    let undoCenter = UndoCenter()
    /// Bumped whenever a PIN is set or removed. The Keychain isn't
    /// observable, so views that read `hasPIN` depend on this instead.
    private(set) var pinRevision = 0
    /// Bumped whenever tracker accounts or links change (`AppModel+Trackers`);
    /// `TrackerStore` isn't observable.
    var trackerRevision = 0
    /// For each server, the series the active profile's content filter
    /// hides and blurs there. Used for lists built from local data
    /// (Favorites, Continue Reading kept here, Bookmarks, Top Shelf). A
    /// server missing here hides all of its series while a filter is on.
    /// Refreshed by `refreshHiddenSeries()`.
    private(set) var contentGates: [UUID: SeriesGate] = [:]
    /// What the server said when a series was last loaded, where that isn't
    /// Visible: a bookmark or a panel may hold a copy from before a lock.
    private var answeredLevels: [SeriesRef: ContentLevel] = [:]
    @ObservationIgnored let transport: HTTPTransport
    @ObservationIgnored private var clientCache: [String: MangaServer] = [:]
    /// Series whose genres Stats already asked a server for since launch.
    @ObservationIgnored var facetsAsked: Set<SeriesRef> = []
    /// When this session last reloaded a listed series (not a favorite)
    /// for a list's Last Updated or Date Added order
    /// (`refreshListDates`). Favorites keep their own time.
    @ObservationIgnored var listedSeriesRefreshedAt: [SeriesRef: Date] = [:]
    /// True while the "Who's reading?" picker is showing. Set at launch when
    /// there's more than one profile, and by "Switch Profile" in Settings.
    var isPickingProfile = false {
        didSet {
            #if targetEnvironment(macCatalyst)
            // The Dock menu names nobody's books meanwhile.
            MacRecents.fillDock(self)
            #endif
        }
    }
    /// True when the picker was opened from inside the app (Settings,
    /// Home's avatar, Siri), so Back closes it and goes back to where the
    /// person was instead of leaving the app (`openProfilePicker`).
    var canCancelProfilePicker = false
    /// True while the first-run welcome has a screen pushed (the server
    /// editor or the backup page), so it stays up until the person comes
    /// back from that screen even if a saved server or a restore means
    /// Home has something now.
    var isBusyInWelcome = false
    /// A save didn't stick (`StateStore.onSaveFailure`): RootView says so,
    /// once per launch.
    var showsSaveFailure = false
    @ObservationIgnored private var warnedSaveFailure = false
    /// Builds server clients, limited to a set of library/category ids (nil
    /// for all). UI tests swap in `SampleLibraryServer` (see
    /// `AppModel+Demo.swift`).
    /// Called after every saved change; iCloud sync listens here.
    @ObservationIgnored var onStateChange: (@MainActor () -> Void)?
    @ObservationIgnored var makeClient: (ServerConfig, ServerCredential?, Set<String>?, HTTPTransport) -> MangaServer = {
        MangaServerFactory.make(config: $0, credential: $1, categoryScope: $2, transport: $3)
    }
    /// Signs in to Kavita with a username and password and returns the
    /// login to keep (an auth key, never the password). UI tests swap in a
    /// fake (see `AppModel+Demo.swift`).
    @ObservationIgnored var kavitaSignIn: (ServerConfig, String, String, HTTPTransport) async throws -> ServerCredential = {
        // Through the failover, so sign-in works from whichever address answers.
        try await KavitaClient.signIn(baseURL: $0.baseURL, username: $1, password: $2,
                                      transport: $0.hasAlternateAddresses ? FailoverTransport(inner: $3, config: $0) : $3)
    }

    /// The app runs as the current Apple TV user, so `state` belongs to that
    /// user alone. See `AppleTVUsers/AppleTVUsers.swift`.
    @ObservationIgnored let perAppleTVUser: Bool
    /// Servers shared by every Apple TV user. Nil unless `perAppleTVUser`.
    @ObservationIgnored let sharedServers: SharedServerStore?
    /// Settings of this device only, never synced or backed up (Shared
    /// Device on iPhone, iPad and Mac).
    @ObservationIgnored let deviceSettings: KeyValueStore
    /// iPhone, iPad and Mac: Settings → Advanced → Shared Device. Off, the
    /// app is one person's and in-app profiles are hidden (`showsProfiles`).
    /// Always true on tvOS. See `SharedDevice`; change it with
    /// `setSharedDevice(_:)`, which saves it.
    var sharedDevice = true
    /// Called after every saved change (Top Shelf refresh, shared servers).
    @ObservationIgnored var stateObservers: [(_ old: AppState, _ new: AppState) -> Void] = []

    /// Set while a guest is reading (see `AppModel+Guest.swift`). `state`
    /// is then the guest's in-memory state and `ownerState` holds the
    /// saved one, untouched, until the session ends.
    private(set) var guestSession: GuestSession?
    @ObservationIgnored var ownerState: AppState?
    #if os(iOS)
    /// Offline downloads (docs/DOWNLOADS.md). Set up by `live()`; nil in
    /// previews. iPhone and iPad only.
    @ObservationIgnored var downloads: DownloadManager?
    /// A new favorite asks "Download new chapters of your favorites
    /// automatically?" (`AutoDownloadOfferSheet`).
    var offersAutoDownload = false
    #endif
    /// Series just added to a list that aren't favorites: asks "Also Add
    /// to Favorites?" while not empty (`ListFavoriteOffer`).
    var listFavoriteOffer: [SeriesSummary] = []
    /// A guest's book positions, in memory only.
    @ObservationIgnored var guestBookPositions = BookPositionStore(backing: InMemoryKeyValueStore())

    init(stateStore: StateStore, secrets: SecretStore, pins: PINStore = InMemoryPINStore(),
         transport: HTTPTransport = URLSessionTransport(),
         identity: DeviceUserIdentity = SingleUserDevice(), sharedServers: SharedServerStore? = nil,
         deviceSettings: KeyValueStore = InMemoryKeyValueStore()) {
        self.stateStore = stateStore
        self.deviceSettings = deviceSettings
        self.pins = pins
        let perAppleTVUser = identity.separatesAppDataPerUser
        self.perAppleTVUser = perAppleTVUser
        self.sharedServers = perAppleTVUser ? sharedServers : nil
        if perAppleTVUser, let sharedServers {
            self.secrets = SharedFallbackSecretStore(local: secrets, shared: sharedServers)
        } else {
            self.secrets = secrets
        }
        self.transport = transport
        self.storedState = stateStore.load()
        #if !os(tvOS)
        let saved = SharedDevice.load(from: deviceSettings)
        self.sharedDevice = SharedDevice.resolve(saved: saved, profileCount: state.profiles.count)
        // Settle the upgrade default once, so it doesn't flip later.
        if saved == nil { SharedDevice.save(sharedDevice, to: deviceSettings) }
        #endif
        let launch = ProfileLaunch.decide(state, perSystemUser: perAppleTVUser, inAppProfiles: sharedDevice)
        if let id = launch.profileID, id != state.activeProfileID { storedState.setActiveProfile(id) }
        self.isPickingProfile = launch.showsPicker
        adoptSharedServers()
        adoptLegacyPINs()
        // A profile that asks for the PIN never opens straight away.
        if needsPINToOpen(activeProfile.id) { isPickingProfile = true }
        stateStore.onSaveFailure = { [weak self] in
            Task { @MainActor in
                guard let self, !self.warnedSaveFailure else { return }
                self.warnedSaveFailure = true
                self.showsSaveFailure = true
            }
        }
    }

    /// False until the first unlock after a restart: nothing may load, or
    /// save, before then (`AppLaunch`).
    static var canReadSavedData: Bool {
        if UITestingSeed.isUITesting { return UITestingSeed.savedDataLockedUntil.map { $0 <= Date() } ?? true }
        return UserDefaultsStore().canRead(StateStore.key)
    }

    static func live() -> AppModel {
        if ProcessInfo.processInfo.arguments.contains("-uiTesting") {
            let store = StateStore(backing: InMemoryKeyValueStore())
            ServerAddressRouter.shared.reset(store: InMemoryKeyValueStore())
            let pins = InMemoryPINStore()
            if let seeded = UITestingSeed.state() { store.save(seeded) }
            UITestingSeed.seedPINs(store.load(), into: pins)
            // iPhone/iPad UI tests that use profiles opt in with -sharedDevice.
            let device = InMemoryKeyValueStore()
            if ProcessInfo.processInfo.arguments.contains("-sharedDevice") { SharedDevice.save(true, to: device) }
            let model = AppModel(stateStore: store, secrets: InMemorySecretStore(), pins: pins,
                                 identity: FixedDeviceUserIdentity(separatesAppDataPerUser: UITestingSeed.perAppleTVUser),
                                 sharedServers: InMemorySharedServerStore(UITestingSeed.sharedServers()),
                                 deviceSettings: device)
            if ProcessInfo.processInfo.arguments.contains("-demoMixedScripts") { SampleLibraryServer.mixedScriptTitles = true }
            if ProcessInfo.processInfo.arguments.contains("-demoAuthors") { SampleLibraryServer.variedAuthors = true }
            // `-demoLongSeries <count>`: every demo series has that many chapters.
            SampleLibraryServer.longSeriesChapters = UserDefaults.standard.integer(forKey: "demoLongSeries")
            // `-demoCoverTags`: "EPUB"/"PDF" on every demo cover, beside the
            // percentage read (turned on), for the cover-tag layout checks.
            if ProcessInfo.processInfo.arguments.contains("-demoCoverTags") { SampleLibraryServer.formatTags = true }
            if ProcessInfo.processInfo.arguments.contains("-demoServers") { model.installDemoServers() }
            if ProcessInfo.processInfo.arguments.contains("-mockKomga") { model.installMockKomga() }
            if ProcessInfo.processInfo.arguments.contains("-mockOPDS") { model.installMockOPDS() }
            if ProcessInfo.processInfo.arguments.contains("-demoFavorites") { model.installDemoFavoritesAndBookmarks() }
            if ProcessInfo.processInfo.arguments.contains("-demoHighlights") { model.installDemoHighlights() }
            if ProcessInfo.processInfo.arguments.contains("-demoHistory") { model.installDemoHistory() }
            if ProcessInfo.processInfo.arguments.contains("-demoGoals") {
                model.readingGoals = ReadingGoals(dailyMinutes: 30, yearlyChapters: 500)
            }
            if ProcessInfo.processInfo.arguments.contains("-demoJapaneseGoal") { model.readingGoals.japanesePages = 50 }
            if ProcessInfo.processInfo.arguments.contains("-demoPickUpAgain") { model.installDemoPickUpAgain() }
            if ProcessInfo.processInfo.arguments.contains("-demoHiddenStats") { model.installDemoHiddenStats() }
            if ProcessInfo.processInfo.arguments.contains("-demoLists") { model.installDemoLists() }
            #if os(iOS)
            if ProcessInfo.processInfo.arguments.contains("-demoWords") { model.installDemoWords() }
            #endif
            if ProcessInfo.processInfo.arguments.contains("-freeLibrary") {
                model.installFreeLibraryDemo()
            } else if ProcessInfo.processInfo.arguments.contains("-welcome") {
                model.useFreeLibraryDemoTransport()
            }
            if ProcessInfo.processInfo.arguments.contains("-liveServers") { model.installLiveServersFromEnvironment() }
            if ProcessInfo.processInfo.arguments.contains("-largePosters") { model.updateBrowse { $0.gridDensity = .large } }
            if ProcessInfo.processInfo.arguments.contains("-demoCoverTags") { model.updateBrowse { $0.showsProgressPercent = true } }
            model.applyUITestingHomeLayout()
            model.applyUITestingReaderMode()
            model.applyUITestingLibrarySort()
            #if os(iOS)
            model.installDownloads(uiTesting: true)
            #endif
            return model
        }
        URLSessionTransport.keepAnswersOffDisk()
        SavedCoverKeys.cleanFilesOnce()
        let model = AppModel(stateStore: StateStore(backing: UserDefaultsStore()), secrets: KeychainSecretStore(),
                             pins: KeychainPINStore(),
                             identity: Self.deviceIdentity,
                             sharedServers: KeychainSharedServerStore(),
                             deviceSettings: UserDefaultsStore())
        model.installFreeLibraryIfNeeded()
        // Series settings saved as full copies keep only what differs from
        // the default, so default changes reach them (overlap audit O-01).
        if model.state.hasLegacyReaderOverrides { model.update { _ = $0.adoptSparseReaderOverrides() } }
        #if os(iOS)
        model.adoptSinglePageDefault(flags: .standard)
        model.installDownloads(uiTesting: false)
        #endif
        #if DEBUG
        model.addServersFromLaunchEnvironment()
        #endif
        return model
    }

    /// tvOS: each Apple TV user can be the profile. iPhone/iPad are
    /// single-user devices, so in-app profiles are the profiles.
    private static var deviceIdentity: DeviceUserIdentity {
        #if os(tvOS)
        AppleTVUserIdentity()
        #else
        SingleUserDevice()
        #endif
    }

    // MARK: State

    /// The only way to change persisted state. Saves after every change.
    ///
    /// `quietly`: saved as usual, but the screens reading `state` don't
    /// redraw until `showQuietChanges` or the next change that isn't quiet.
    /// For the page reader's page turns, with Home, the library and the
    /// series page alive behind it (docs/PERFORMANCE.md).
    func update(quietly: Bool = false, _ change: (inout AppState) -> Void) {
        let old = storedState
        if quietly {
            change(&storedState)
        } else {
            withMutation(keyPath: \.state) { change(&storedState) }
        }
        hasQuietChanges = quietly
        // A guest's state lives in memory only: never saved, synced to
        // iCloud, shared with other Apple TV users or put on the Top Shelf.
        guard guestSession == nil else { return }
        // Off the main thread: a page turn saves the whole state.
        stateStore.saveInBackground(state)
        for observer in stateObservers { observer(old, state) }
        onStateChange?()
    }

    /// The reader closed: the screens behind it catch up with its page turns.
    func showQuietChanges() {
        guard hasQuietChanges else { return }
        hasQuietChanges = false
        withMutation(keyPath: \.state) {}
    }

    /// Drops cached server clients, e.g. after sync changed servers or logins.
    func resetClients() {
        clientCache.removeAll()
        credentialRevision += 1
    }

    /// Forgets the lists kept from one server, so the next load asks it
    /// again (Refresh in a library's "…" menu).
    func forgetLists(from server: ServerConfig) {
        let key = clientKey(for: server)
        clientCache[key] = nil
        wholeCategories = wholeCategories.filter { !$0.key.hasPrefix(key + "|") }
    }

    /// Starts or ends a guest session. Only `AppModel+Guest.swift` calls it.
    func setGuestSession(_ session: GuestSession?) {
        guestSession = session
        macLayout = Self.savedMacLayout
        #if targetEnvironment(macCatalyst)
        if session == nil { MacGuestSwitches.putBack() } else { MacGuestSwitches.keep() }
        #endif
        // The profile that started it needs its PIN to get back in.
        if let session { locks.lock(session.hostProfileID) }
        // A guest's preloaded chapters go to a temporary folder that is
        // emptied now and when the session ends (docs/PRELOADING.md).
        ImagePipeline.shared.chapterCache?.setEphemeral(session != nil)
        // Every guest session starts fresh, though they share the guest id.
        progressOverrides = progressOverrides.filter { $0.key.profile != GuestSession.profileID }
    }

    /// Whose logins the servers are read with: the active profile's, or
    /// for a guest the profile that started the session.
    var loginProfileID: UUID { guestSession?.hostProfileID ?? activeProfile.id }

    /// Bumped whenever logins change. They live in the keychain, outside
    /// `state`, so screens can't observe them any other way.
    private(set) var credentialRevision = 0

    /// Home's last rows. Kept here rather than in `HomeView`, so a rebuilt
    /// Home shows them at once (see `HomeSnapshot`). Home reloads each time
    /// it appears and every 90 s: views only redraw when what it shows
    /// changed.
    var home: HomeSnapshot {
        get {
            access(keyPath: \.home)
            return storedHome
        }
        set {
            if newValue.looksSame(as: storedHome) {
                storedHome = newValue
            } else {
                withMutation(keyPath: \.home) { storedHome = newValue }
            }
        }
    }
    @ObservationIgnored private var storedHome = HomeSnapshot()
    /// When Home last reloaded, and the reload waiting for the reader's
    /// saves (see `AppModel+HomeRefresh`).
    @ObservationIgnored var homeRefresh = HomeRefreshState()
    /// Which servers' connection failures count as real (`ServerHealth`,
    /// `AppModel+ServerIssues`). Settles from launch.
    var serverHealth: ServerHealth = {
        var health = ServerHealth()
        health.beginSettling(at: Date(), for: AppModel.serverSettleDuration)
        return health
    }()
    /// The quiet rechecks waiting or running, by server.
    @ObservationIgnored var serverRechecks: [UUID: Task<Void, Never>] = [:]

    /// Random library sort seeds by `LibraryKey.storageKey`, for this run
    /// only: the order stays put while browsing and changes on the next
    /// launch or a reshuffle (`AppModel.reshuffle`).
    var shuffleSeeds: [String: UInt64] = [:]
    /// The seed libraries use until they're reshuffled.
    @ObservationIgnored let launchShuffleSeed = RandomOrder.newSeed()
    /// Whole categories loaded for the Random and Author sorts, kept an
    /// hour (`AppModel.wholeCategory`).
    @ObservationIgnored var wholeCategories: [String: WholeCategoryList] = [:]

    /// Changes whenever what the browse screens load from servers could:
    /// the active profile, a server added, removed or edited, the
    /// libraries/categories it imports, its progress sync setting, or a
    /// login. Home, Library, Search, Favorites and Bookmarks reload on it
    /// (`.task(id: model.contentKey)`), so changes in Settings show up
    /// right away instead of after a relaunch.
    var contentKey: String {
        ([activeProfile.id.uuidString, String(credentialRevision)] + servers.map(contentKey(for:)))
            .joined(separator: ",")
    }

    /// `contentKey` for one server's screens (Library).
    func contentKey(for server: ServerConfig) -> String {
        "\(server.id)|\(server.hashValue)|\(scopeKey(for: server))|\(syncsProgress(to: server.id))|\(credentialRevision)"
    }

    var activeProfile: Profile { state.activeProfile ?? Profile(name: "Me") }
    /// The servers the active profile reads from: everyone's servers and
    /// its own, minus any it turned off. Every browse screen uses these.
    var servers: [ServerConfig] { state.servers(shownTo: activeProfile.id) }

    /// The servers Settings lists for the active profile: the ones it can
    /// use, including any it turned off (so it can turn them back on).
    var settingsServers: [ServerConfig] { state.servers(availableTo: activeProfile.id) }

    /// The reader sessions that are open, held weakly (`finishReading`,
    /// `DownloadManager.removeFinished`).
    @ObservationIgnored let openReaders = NSHashTable<AnyObject>.weakObjects()

    /// Keeps the note as typed in each open editor (`finishReading`): a
    /// highlight card's by highlight, a sheet's by an id of its own.
    @ObservationIgnored var openNotes: [UUID: () -> Void] = [:]

    /// Who was active when a cover opened, by its route (`opened(from:)`).
    @ObservationIgnored private var openers: [UUID: UUID] = [:]

    func opener(of route: UUID) -> UUID {
        if let known = openers[route] { return known }
        openers[route] = activeProfile.id
        return activeProfile.id
    }

    /// Whether whoever opened a reader is still the one reading (nil: no
    /// cover said who, as in the reader demo).
    func isReading(_ opener: UUID?) -> Bool { opener == nil || opener == activeProfile.id }

    /// Someone else is about to read: a note being typed is kept, Read
    /// Aloud stops and the open readers save and close, for the profile
    /// still active, and Undo for what they did and what the servers told
    /// them go. Anything that changes who's reading calls this first, and so
    /// does removing a server.
    func finishReading() {
        undoCenter.dismiss()
        for save in openNotes.values { save() }
        #if os(iOS)
        BookReadAloud.shared.stop()
        // Its alert is about this person's book.
        BookReadAloud.shared.couldNotLoad = false
        #endif
        for reader in openReaders.allObjects { (reader as? OpenReader)?.close() }
        // New stores, so an answer still on its way doesn't reach the next
        // person. After the readers, whose close reads the counts.
        seriesCounts = SeriesCountStore()
        libraryNames = LibraryNameStore()
        listedSeriesRefreshedAt = [:]
        facetsAsked = []
        #if os(iOS)
        // The Look-Ahead Cache starts with what the next person reads.
        downloads?.noteReading(nil)
        #endif
    }

    func switchProfile(_ id: UUID) {
        let previous = activeProfile.id
        if previous != id { finishReading() }
        update { $0.setActiveProfile(id) }
        resetClients()
        contentGates = [:]
        answeredLevels = [:]
        if previous != id { locks.lock(previous) }
    }

    @discardableResult
    func addProfile(name: String, symbol: String, colorIndex: Int) -> Profile {
        var added: Profile?
        update { added = $0.addProfile(name: name, symbol: symbol, colorIndex: colorIndex) }
        return added!
    }

    func updateProfile(_ profile: Profile) {
        update { $0.updateProfile(profile) }
    }

    /// Removes a profile, its data and its server logins. The last profile
    /// can't be removed.
    func removeProfile(_ id: UUID) {
        guard state.profiles.count > 1 else { return }
        // Servers added for this profile only go with it (`removeProfile`).
        let own = state.serversOnlyFor(id)
        if id == activeProfile.id || !own.isEmpty { finishReading() }
        for server in state.servers { secrets.setCredential(nil, profile: id, server: server.id) }
        for server in own { secrets.removeCredentials(server: server.id, profiles: state.profiles.map(\.id)) }
        update { $0.removeProfile(id) }
        forgetDeviceData(profile: id)
        for server in own { forgetDeviceData(server: server.id) }
        resetClients()
    }

    /// What a removed profile leaves outside `AppState`, removed here or
    /// through sync from another device.
    func forgetDeviceData(profile id: UUID) {
        locks.lock(id)
        // Its tracker sign-ins, links and queue go too.
        trackers.removeProfile(id)
        smartLists.forget(id)
        // Their ink goes with them (docs/ANNOTATIONS.md).
        FileAnnotationStore.defaultRoot().map(FileAnnotationStore.init(root:))?.removeProfile(id)
        // And their Word List (docs/WORD_LIST.md).
        FileWordListStore.defaultRoot().map(FileWordListStore.init(root:))?.removeProfile(id)
        FileWordListStore.recentRoot().map(FileWordListStore.init(root:))?.removeProfile(id)
        // And how fast they read each series.
        ReaderPace.store?.remove(profile: id)
        #if os(iOS)
        downloads?.removeOwner(id)
        ChapterNotifier.shared.forget(profile: id)
        GoalNotifier.shared.setTime(nil, for: id)
        #endif
        #if targetEnvironment(macCatalyst)
        MacRecents.forget(self)
        #endif
    }

    // MARK: Servers

    /// A client for a server, signed in as the active profile and limited to
    /// the libraries/categories that profile imports.
    func client(for server: ServerConfig) -> MangaServer {
        let scope = selectedCategories(for: server)
        let key = clientKey(for: server)
        if let cached = clientCache[key] { return cached }
        let filter = contentFilter(for: server.id)
        let credential = secrets.credential(profile: loginProfileID, server: server.id)
        // Every screen gets the content filter through the client: the
        // shared levels, or this profile's own on a server only for it.
        // Any answer from the server clears a "Can't connect" (`ServerHealth`).
        let id = server.id
        let reporting = AnswerReportingTransport(inner: transport) { [weak self] in
            Task { @MainActor in self?.noteServerAnswered(id) }
        }
        let client = ContentFilteredServer.wrapping(knowingSavedIDs(makeClient(server, credential, scope, reporting)), filter: filter)
        clientCache[key] = client
        return client
    }

    /// What an OPDS server lists keeps the id the active profile saved it under (`OPDSClient.savedIDs`).
    private func knowingSavedIDs(_ client: MangaServer) -> MangaServer {
        guard let opds = client as? OPDSClient else { return client }
        let server = opds.config.id, profile = activeProfile.id
        opds.savedIDs = { [weak self] in await self?.savedIDs(server: server, profile: profile, chaptersOf: $0) ?? [] }
        return client
    }

    private func savedIDs(server: UUID, profile: UUID, chaptersOf series: String?) -> [String] {
        let ref = series.map { SeriesRef(serverID: server, seriesID: $0) }
        let saved = ref.map { state.savedChapterIDs($0, profile: profile) } ?? state.savedIDs(server: server, profile: profile)
        #if os(iOS)
        // Drawn on, downloaded but not opened yet, or seen by Auto-Download New Chapters.
        let drawn = ref.map { ref in
            (ReaderAnnotations.store(for: self)?.books(profile: profile) ?? []).filter { $0.key.series == ref }.map(\.key.chapterID)
        } ?? []
        guard let downloads else { return saved + drawn }
        let kept = downloads.index.entries.values
            .filter { $0.key.serverID == server && ($0.owners.contains(profile) || $0.cachedFor.contains(profile)) }.map(\.key)
        guard let ref else { return saved + Set(kept.map(\.seriesID)).sorted() }
        return saved + drawn + kept.filter { $0.seriesRef == ref }.map(\.chapterID).sorted()
            + (downloads.store.autoDownloadLedger[profile, ref]?.known.sorted() ?? [])
        #else
        return saved
        #endif
    }

    /// Who a client reads as and what it can see: profile, server and its
    /// addresses, picked libraries and content filter. Stable across
    /// launches (no hash values), so `LibraryStatsStore` keys its saved
    /// counts with it too.
    func clientKey(for server: ServerConfig) -> String {
        "\(activeProfile.id.uuidString)|\(server.id.uuidString)|\(server.addresses.map(\.absoluteString).joined(separator: ","))|\(Self.scopeKey(selectedCategories(for: server)))|\(filterKey(for: server.id))"
    }

    /// A stable string for a selection, for cache keys and `.task(id:)`.
    static func scopeKey(_ scope: Set<String>?) -> String {
        scope.map { "only:" + $0.sorted().joined(separator: ",") } ?? "all"
    }

    /// Changes whenever the active profile's selection for `server` or its
    /// content filter does.
    func scopeKey(for server: ServerConfig) -> String {
        Self.scopeKey(selectedCategories(for: server)) + "|" + filterKey(for: server.id)
    }

    func client(for ref: SeriesRef) -> MangaServer? {
        state.server(ref.serverID).map(client(for:))
    }

    func credential(for server: ServerConfig) -> ServerCredential? {
        secrets.credential(profile: loginProfileID, server: server.id)
    }

    /// Saves a server and the active profile's login for it. Throws when
    /// the login couldn't be stored (it's read back to check), so the form
    /// stays open with the error rather than closing as if it had saved.
    func saveServer(_ server: ServerConfig, credential: ServerCredential?) throws {
        let previousLogin = secrets.credential(profile: activeProfile.id, server: server.id)
        // Store the login first: a failed write leaves the server list as it was.
        try secrets.saveCredential(credential, profile: activeProfile.id, server: server.id)
        if state.server(server.id) == nil {
            // Added from the welcome instead of pressing Start Reading:
            // the person said no to the Free Library, so it goes.
            let declinesFreeLibrary = server.kind != .freeLibrary && (isBusyInWelcome || showsWelcome)
            let profile = activeProfile.id
            update {
                if declinesFreeLibrary { $0.declineFreeLibraryFromWelcome(profile: profile) }
                $0.addServer(server)
            }
        } else {
            update { $0.updateServer(server) }
        }
        // Now that a new server is in the shared directory, offer the login
        // as the one other Apple TV users fall back to.
        if let credential, secrets is SharedFallbackSecretStore {
            secrets.setCredential(credential, profile: activeProfile.id, server: server.id)
        }
        // Another login can see other libraries: no old counts.
        if credential != previousLogin {
            libraryStats.forget(server: server.id)
            homeRows.forget(server: server.id)
            smartLists.forget(server.id)
            libraryNames.forget(server.id)
        }
        resetClients()
    }

    /// Checks a server and login without saving them.
    /// With several addresses, says which one answered.
    func testConnection(_ server: ServerConfig, credential: ServerCredential?) async throws -> String {
        let message = try await makeClient(server, credential, nil, transport).validate()
        guard server.hasAlternateAddresses else { return message }
        let used = ServerAddressRouter.shared.currentAddress(for: server)
        let which = used == server.baseURL ? "the first address" : (used.host ?? used.absoluteString)
        let lead = message.hasSuffix(".") ? String(message.dropLast()) : message
        return lead + ". Connected through \(which)."
    }

    /// Every library/category on a server, selected or not, for the picker.
    /// Works before the server is saved.
    func availableCategories(_ server: ServerConfig, credential: ServerCredential?) async throws -> [MangaCategory] {
        try await knowingSavedIDs(makeClient(server, credential, nil, transport)).categories()
    }

    /// Picked ids as `available` lists them (`OPDSClient.asListed`).
    func asListed(_ picked: Set<String>?, on server: ServerConfig, in available: [MangaCategory]) -> Set<String>? {
        guard server.kind == .opds, let picked else { return picked }
        return OPDSClient(config: server, username: nil, password: nil, transport: transport).asListed(picked, in: available)
    }

    /// The library/category ids the active profile imports (nil = all).
    func selectedCategories(for server: ServerConfig) -> Set<String>? {
        state.selectedCategories(profile: activeProfile.id, server: server.id)
    }

    func setSelectedCategories(_ ids: Set<String>?, for server: ServerConfig) {
        let profile = activeProfile.id
        update { $0.setSelectedCategories(ids, profile: profile, server: server.id) }
    }

    /// Turns the server form into the login to save: signs in to Kavita
    /// when a password was typed, names the owner of a pasted Kavita key,
    /// and works out how a Suwayomi server takes a username and password.
    func resolveCredential(_ draft: ServerDraft, for server: ServerConfig) async throws -> ServerCredential? {
        if draft.needsKavitaSignIn {
            return try await kavitaSignIn(server, draft.username, draft.password, transport)
        }
        guard var credential = draft.credential else { return nil }
        switch server.kind {
        case .kavita:
            if credential.username == nil, let kavita = makeClient(server, credential, nil, transport) as? KavitaClient {
                credential.username = try await kavita.username()
            }
        case .suwayomi:
            if credential.suwayomiLogin == nil, let user = credential.username {
                credential.suwayomiLogin = await SuwayomiClient.detectLoginMode(
                    config: server, username: user, password: credential.password ?? "", transport: transport)
            }
        case .komga, .stump, .opds, .calibre, .freeLibrary, .folder:
            break
        }
        return credential
    }

    /// The Suwayomi user a login maps to, on servers with user accounts.
    /// Nil when the server keeps one shared progress.
    func suwayomiUser(_ server: ServerConfig, credential: ServerCredential?) async -> String? {
        guard server.kind == .suwayomi, let client = makeClient(server, credential, nil, transport) as? SuwayomiClient else {
            return nil
        }
        return await client.currentUser()
    }

    /// Whether the server's own read marks and counts are someone else's
    /// reading: a guest's, or a Suwayomi server (one progress for everyone)
    /// this profile doesn't sync with. They're cleared, and the profile's
    /// own progress goes on top (`AppState.applyingLocalProgress`).
    func hidesServerProgress(_ server: UUID) -> Bool {
        isGuest || (state.server(server)?.kind == .suwayomi && !syncsProgress(to: server))
    }

    /// A series for a profile that doesn't sync with its server. What the server
    /// says is the owner's reading (a guest, or a Suwayomi profile that doesn't
    /// sync), not this profile's.
    func withLocalProgress(_ detail: SeriesDetail, profile: UUID) -> SeriesDetail {
        let base = hidesServerProgress(detail.summary.ref.serverID) ? GuestSession.withoutServerProgress(detail) : detail
        return state.applyingLocalProgress(to: base, profile: profile)
    }

    func serverSettings(for server: ServerConfig) -> ProfileServerSettings {
        state.serverSettings(profile: activeProfile.id, server: server.id)
    }

    func setServerSettings(_ settings: ProfileServerSettings, for server: ServerConfig) {
        let profile = activeProfile.id
        update { $0.setServerSettings(settings, profile: profile, server: server.id) }
    }

    /// Turns a server off or on for the active profile only.
    func setServerTurnedOff(_ off: Bool, _ server: ServerConfig) {
        let profile = activeProfile.id
        update { $0.setServerTurnedOff(off, profile: profile, server: server.id) }
        resetClients()
    }

    func isServerTurnedOff(_ server: ServerConfig) -> Bool {
        state.serverSettings(profile: activeProfile.id, server: server.id).isTurnedOff
    }

    /// The name on a server's "Only …" badge, or nil for a server every
    /// user has (or one whose profile is gone, which counts as everyone's).
    func onlyForName(_ server: ServerConfig) -> String? {
        guard let owner = server.onlyForProfileID else { return nil }
        return state.profiles.first { $0.id == owner }?.name
    }

    func removeServer(_ server: ServerConfig) {
        // Read Aloud and Undo would save something of it again.
        finishReading()
        secrets.removeCredentials(server: server.id, profiles: state.profiles.map(\.id))
        if server.kind == .freeLibrary {
            update { $0.removeFreeLibrary() }
        } else {
            update { $0.removeServer(server.id) }
        }
        // Books' books are the app's own copies: they go with it, as its
        // Remove confirmation says. The next book opened adds it back.
        if BooksLibrary.isBooks(server) { try? BooksStore().removeAll() }
        forgetDeviceData(server: server.id)
        resetClients()
    }

    /// What a removed server leaves outside `AppState`, removed here or
    /// through sync from another device. The one list: whatever keeps
    /// something per server or series is cleared here (docs/SERVERS.md).
    func forgetDeviceData(server id: UUID) {
        // Ink and links can't come back: never for a server that is still here.
        guard state.server(id) == nil else { return }
        ServerAddressRouter.shared.forget(id)
        #if os(iOS)
        downloads?.removeServer(id)
        forgetAutoDownload(server: id)
        FolderBookmarks.remove(id)
        WordListModel.shared.removeServer(id, model: self)
        ChapterNotifier.shared.forget(server: id)
        #endif
        #if targetEnvironment(macCatalyst)
        MacRecents.forget(self)
        #endif
        libraryStats.forget(server: id)
        homeRows.forget(server: id)
        smartLists.forget(id)
        Self.bookPositions.removeServer(id)
        onDeck.removeServer(id)
        ReaderPace.store?.removeServer(id, profiles: state.profiles.map(\.id))
        trackers.store.removeServer(id)
        trackerRevision += 1
        FileAnnotationStore.defaultRoot().map(FileAnnotationStore.init(root:))?.removeServer(id)
        // Named by hashes, so one server's can't be told from another's: they
        // all go, and load again when they're needed. Unpacked books first,
        // before another one opens.
        Task.detached(priority: .utility) {
            #if os(iOS)
            await self.emptyArchiveCache()
            #else
            await LocalArchiveCache.shared.removeAll()
            #endif
            ImagePipeline.shared.clearAll()
            BookCoverStore.shared.removeAll()
            await PDFOutlineLoader.shared.removeAll()
            await PDFTextLoader.shared.removeAll()
            await FolderMetadataStore.shared.forget(id)
            #if os(iOS)
            try? FileManager.default.removeItem(at: LookupModel.pageTextFolder)
            #endif
        }
    }

    // MARK: Favorites

    func isFavorite(_ ref: SeriesRef) -> Bool {
        access(keyPath: \.state)
        if let favorites = lookups.favorites { return favorites.contains(ref) }
        let favorites = Set(state.favorites(profile: activeProfile.id).map(\.series.ref))
        lookups.favorites = favorites
        return favorites.contains(ref)
    }

    func toggleFavorite(_ series: SeriesSummary) {
        let profile = activeProfile.id
        let favorite = !state.isFavorite(series.ref, profile: profile)
        let old = state.favorites(profile: profile).first { $0.series.ref == series.ref }
        update { $0.setFavorite(series, favorite, profile: profile) }
        Haptics.stateChanged()
        if let old, !favorite {
            offerUndo("Removed from Favorites", as: "Remove from Favorites",
                      while: { [weak self] in self?.state.isFavorite(old.series.ref, profile: profile) },
                      redo: { [weak self] _ in self?.toggleFavorite(series) }) { [weak self] in
                self?.update { $0.restoreFavorite(old, profile: profile) }
                #if os(iOS)
                if let self { Task { await self.checkFavoritesForNewChapters() } }
                #endif
            }
        }
        #if os(iOS)
        // A new favorite records its chapters now (when it auto-downloads),
        // so the next ones download; an old one forgets them.
        if favorite {
            saveSeriesPage(series.ref)
            offerAutoDownloadIfDue()
            Task { await checkFavoritesForNewChapters() }
        } else {
            forgetAutoDownload(series.ref)
        }
        NewChaptersRefresh.schedule(model: self)
        #endif
    }

    // MARK: Progress

    func syncsProgress(to serverID: UUID) -> Bool {
        // The Free Library has no server progress; it's always kept here.
        if serverID == FreeLibrary.serverID { return false }
        // A guest never writes to a server.
        if guestSession != nil { return false }
        return state.serverSettings(profile: activeProfile.id, server: serverID).syncProgressToServer
    }

    /// Writes the reader's position to this profile's saved state only. The
    /// reader calls it on every page change so a crash or a force quit
    /// never loses the page; `startRecordingProgress` pushes to the server.
    /// It also feeds the reading log (Collection > Stats): time on the
    /// page that was showing, a page read, and a chapter when this save
    /// finishes it, a reread too, once per `visit` (`ReadingVisit`).
    ///
    /// A Not Tracked series (`isUntracked`) keeps only the page: no
    /// reading time, and reaching the last page doesn't mark it read.
    func recordLocalProgress(chapter: Chapter, series: SeriesSummary, page: Int, completed: Bool, visit: ReadingVisit) {
        clockFollows(chapter.seriesRef)
        let profile = activeProfile.id
        let now = Date()
        let untracked = isUntracked(series)
        let completed = completed && !untracked
        // Pages shown while the strip moved (`notePageShown`) count too.
        var reading = pendingReading + readingClock.pageShown(chapterID: chapter.id, page: page, at: now)
        pendingReading = .zero
        let metres = pendingMetres
        pendingMetres = 0
        if visit.finishes(chapter.seriesRef, chapterID: chapter.id, completed: completed,
                          alreadyRead: state.hasRead(chapter.seriesRef, chapterID: chapter.id, profile: profile)) {
            reading.chapters += 1
        }
        update(quietly: !completed) {
            $0.recordProgress(chapter.seriesRef, chapterID: chapter.id, page: page, completed: completed,
                              profile: profile, now: now, series: series)
            if !untracked {
                $0.recordReading(reading, series: chapter.seriesRef, profile: profile, at: now, metres: metres)
            }
        }
        readingClockSeries = chapter.seriesRef
        readingClockUntracked = untracked
    }

    /// Whether reading `series` goes untracked: its server, library or
    /// category is set to Not Tracked in Content & PIN (`ContentRules`),
    /// or the series has Hide Activity on.
    func isUntracked(_ series: SeriesSummary) -> Bool {
        state.isUntracked(series) || hidesActivity(of: series.ref)
    }

    /// A page came on screen while the vertical strip moved: times it for
    /// stats without touching `state` (which would update every screen in
    /// the middle of the scroll). `recordLocalProgress` or
    /// `stopReadingClock` saves what's collected.
    func notePageShown(chapter: Chapter, series: SeriesSummary, page: Int) {
        clockFollows(chapter.seriesRef)
        let shown = readingClock.pageShown(chapterID: chapter.id, page: page)
        readingClockSeries = chapter.seriesRef
        readingClockUntracked = isUntracked(series)
        // Not Tracked: the clock runs (so the next page is timed from
        // here) but nothing is kept.
        if !readingClockUntracked { pendingReading = pendingReading + shown }
        if shown.pages > 0 { finishScreenText(after: shown.seconds) }
    }

    /// Two series can be open on the Mac: what the clock has goes to the
    /// one it was timing.
    private func clockFollows(_ series: SeriesRef) {
        if readingClock.isRunning, readingClockSeries != series { stopReadingClock() }
    }

    /// The text on the book screen the clock is timing. It counts once the
    /// screen is read past (`BookText.read(in:)`).
    func noteScreenText(_ text: BookText) {
        guard readingClock.isRunning else { return }
        screenText = text
        readingClock.showing(text)
    }

    private func finishScreenText(after seconds: Double) {
        if !readingClockUntracked { pendingText = pendingText + screenText.read(in: seconds) }
        screenText = .zero
    }

    /// A reader closed; on the Mac another may still be timed.
    func stopReadingClock(for series: SeriesRef) {
        if readingClockSeries == series { stopReadingClock() }
    }

    /// The reader closed or the app left the foreground: counts the page
    /// that was showing and stops the clock until the next page change.
    func stopReadingClock() {
        let shown = readingClock.stop()
        finishScreenText(after: shown.seconds)
        let reading = pendingReading + shown
        let text = pendingText
        pendingReading = .zero
        pendingText = .zero
        let metres = pendingMetres
        pendingMetres = 0
        guard !reading.isEmpty || metres > 0, !readingClockUntracked else { return }
        let profile = activeProfile.id
        let series = readingClockSeries
        update { $0.recordReading(reading, series: series, profile: profile, metres: metres, text: text) }
    }

    /// The vertical strip moved by `metres` (Webtoon Distance). Kept with
    /// the next save of the reading log, and dropped there for a Not
    /// Tracked series.
    func noteScrolled(metres: Double) {
        pendingMetres += metres
    }

    /// The page to open `chapter` at when none was asked for.
    func resumePage(for chapter: Chapter, sessionPage: Int?) -> Int {
        ResumePosition.startPage(for: chapter, sessionPage: sessionPage,
                                 local: state.progress(chapter.seriesRef, profile: activeProfile.id),
                                 serverReadAt: chapter.lastReadAt)
    }

    /// The page a chapter opens at after the one before it.
    func pageGoingOn(to chapter: Chapter, sessionPage: Int?) -> Int {
        ResumePosition.pageGoingOn(to: chapter, sessionPage: sessionPage,
                                   local: state.progress(chapter.seriesRef, profile: activeProfile.id),
                                   serverReadAt: chapter.lastReadAt)
    }

    /// Records progress locally, and on the server if this profile syncs
    /// there. A change the server doesn't confirm stays queued on the
    /// series and is retried by `seriesDetail` / `syncPendingProgress`.
    /// Returns at once with the save running. The save is registered before
    /// this returns, so a later `refreshSeriesProgress` waits for it (the
    /// reader closing calls both back to back).
    ///
    /// `quietly`: see `update`; only the page reader, which calls
    /// `showQuietChanges` as it closes.
    @discardableResult
    func startRecordingProgress(chapter: Chapter, series: SeriesSummary, page: Int, completed: Bool,
                                visit: ReadingVisit, quietly: Bool = false) -> Task<Void, Never> {
        let profile = activeProfile.id
        let ref = chapter.seriesRef
        let now = Date()
        // Not Tracked: the page is kept here and nothing else happens (no
        // server push, no reading log, never marked read by finishing).
        let untracked = isUntracked(series)
        let completed = completed && !untracked
        let syncs = syncsProgress(to: ref.serverID) && !untracked
        // The page reader already counted it in `recordLocalProgress` (same
        // `visit`); the book reader saves only here.
        let finishes = visit.finishes(ref, chapterID: chapter.id, completed: completed,
                                      alreadyRead: state.hasRead(ref, chapterID: chapter.id, profile: profile))
        // A chapter finished before stays read when it's re-read and left
        // early: the save (local, queued and pushed) says finished, with
        // the page kept for where it was left.
        let saved = state.keepsFinished(ref, chapterID: chapter.id, completed: completed,
                                        serverSaysRead: chapter.isRead, profile: profile)
        #if os(iOS)
        if completed {
            downloads?.chapterFinished(chapter)
            lookAheadCacheAfterFinishing(ref)
        }
        #endif
        update(quietly: quietly) {
            $0.recordProgress(ref, chapterID: chapter.id, page: page, completed: saved, profile: profile,
                              now: now, series: series)
            if finishes { $0.recordReading(ReadingDay(chapters: 1), series: ref, profile: profile, at: now) }
            if syncs {
                $0.queuePending(PendingProgress(chapterID: chapter.id, page: page, completed: saved, at: now),
                                for: ref, profile: profile)
            }
        }
        let previous = progressSaves[ref]
        let client = syncs ? client(for: ref) : nil
        let task = Task { [weak self] in
            // Saves for one series go out in order.
            await previous?.value
            guard let client else { return }
            do {
                try await client.saveProgress(chapter: chapter, libraryID: series.libraryID, page: page, completed: saved)
                // No screen shows the queue.
                self?.update(quietly: true) { $0.clearPending(ref, chapterIDs: [chapter.id], through: now, profile: profile) }
                self?.pushSucceeded()
            } catch {
                // Stays queued; retried with backoff.
                self?.schedulePendingRetry()
            }
        }
        progressSaves[ref] = task
        if completed { trackFinished([chapter], in: ref) }
        return task
    }

    /// The book reader's place inside a section, for servers that keep one
    /// (Kavita's `bookScrollId`). Sent once as the book closes, after this
    /// series' other saves; it waits in the queue until the server has it.
    /// `path` is still being looked up on the page: the login and profile
    /// are the ones active now, not when it's found.
    func saveBookPlace(chapter: Chapter, series: SeriesSummary, section: Int, path: Task<String?, Never>) {
        let ref = chapter.seriesRef
        guard syncsProgress(to: ref.serverID), !isUntracked(series),
              // The place goes out as an unfinished chapter's.
              !state.keepsFinished(ref, chapterID: chapter.id, completed: false, serverSaysRead: chapter.isRead,
                                   profile: activeProfile.id),
              let client = client(for: ref)?.unfiltered as? BookScrollSaving else { return }
        let previous = progressSaves[ref]
        let profile = activeProfile.id
        let places = bookPositionStore
        let now = Date()
        progressSaves[ref] = Task { [weak self] in
            // Read on or marked while the path was looked up: that's newer.
            guard let path = await path.value,
                  self?.state.progress(ref, profile: profile).map({ $0.updatedAt <= now }) ?? true
            else { await previous?.value; return }
            places.noteSent(path, section: section, profile: profile, chapter: chapter)
            self?.update(quietly: true) {
                $0.queuePending(PendingProgress(chapterID: chapter.id, page: section, completed: false, at: now, path: path),
                                for: ref, profile: profile)
            }
            await previous?.value
            do {
                try await client.saveBookPlace(chapter: chapter, libraryID: series.libraryID, section: section, path: path)
                self?.update(quietly: true) { $0.clearPending(ref, chapterIDs: [chapter.id], through: now, profile: profile) }
                self?.pushSucceeded()
            } catch {
                self?.schedulePendingRetry()
            }
        }
    }

    // MARK: Retrying queued pushes

    /// Times the open page reader for the reading log (`ReadingClock`).
    @ObservationIgnored var readingClock = ReadingClock()
    /// The series the clock is timing, so the page still on screen when
    /// the reader closes goes to the same series' sitting.
    @ObservationIgnored var readingClockSeries: SeriesRef?
    /// That series is Not Tracked: the page on screen when the reader
    /// closes isn't logged either.
    @ObservationIgnored var readingClockUntracked = false
    /// Reading timed by `notePageShown`, not saved yet.
    @ObservationIgnored var pendingReading = ReadingDay.zero
    /// Metres scrolled in the vertical strip, not saved yet.
    @ObservationIgnored var pendingMetres = 0.0
    /// Text read in a book, not saved yet, and the text on screen now.
    @ObservationIgnored var pendingText = BookText.zero
    @ObservationIgnored private var screenText = BookText.zero

    /// Consecutive failed attempts to push queued progress.
    @ObservationIgnored private var pushFailures = 0
    @ObservationIgnored private var retryTask: Task<Void, Never>?
    @ObservationIgnored var retryBackoff = RetryBackoff()

    private var syncingServerIDs: [UUID] { servers.map(\.id).filter { syncsProgress(to: $0) } }

    var hasPendingProgress: Bool {
        state.hasPending(servers: syncingServerIDs, profile: activeProfile.id)
    }

    /// Stats' footnote while progress is stuck here.
    var unsentProgressLine: String? {
        state.unsentProgressLine(servers: servers.filter { syncsProgress(to: $0.id) }, profile: activeProfile.id)
    }

    private func pushSucceeded() {
        if !hasPendingProgress {
            pushFailures = 0
            retryTask?.cancel()
            retryTask = nil
        }
    }

    /// After a failed push, tries the queue again in 5 s, then 10 s, 20 s,
    /// ... up to every 5 minutes, until the server answers. One retry is
    /// scheduled at a time; nothing runs once the queue is empty.
    func schedulePendingRetry() {
        guard retryTask == nil, hasPendingProgress else { return }
        pushFailures += 1
        let seconds = retryBackoff.delay(afterFailures: pushFailures)
        retryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            self.retryTask = nil
            // Reschedules itself (with a longer wait) if the server still can't be reached.
            await self.syncPendingProgress()
        }
    }

    /// Back in the foreground (or the network is back): push now instead
    /// of waiting out the backoff.
    func retryPendingProgressNow() async {
        retryTask?.cancel()
        retryTask = nil
        pushFailures = 0
        // On its own: a tracker's pause mustn't hold the servers' progress.
        Task { await pushTrackerProgress() }
        guard hasPendingProgress else { return }
        await syncPendingProgress()
    }


    /// The last progress save started for each series (each waits for the
    /// one before it).
    @ObservationIgnored private var progressSaves: [SeriesRef: Task<Void, Never>] = [:]

    /// Waits until every progress save started so far for `ref` is done.
    func waitForProgressSaves(_ ref: SeriesRef) async {
        await progressSaves[ref]?.value
    }

    /// After reading: waits for the saves, then reloads the series so every
    /// poster of it (Home, Library, Favorites, Search) shows the new badge,
    /// bar and percentage.
    func refreshSeriesProgress(_ ref: SeriesRef) {
        #if os(iOS)
        // The reader closed: Remove After Reading may delete what was finished.
        downloads?.removeFinished()
        #endif
        Task { await refreshProgressOverride(ref) }
        refreshHomeAfterReading(ref)
    }

    /// Read progress changed since the feeds loaded (reading, "Mark as
    /// Unread"), so posters update without reloading every row.
    /// Keyed by profile too, since each profile has its own progress.
    private var progressOverrides: [ProfileSeriesKey: SeriesProgressOverride] = [:]

    struct ProfileSeriesKey: Hashable {
        let profile: UUID
        let series: SeriesRef
    }
    /// Chapter counts for poster captions (see `SeriesCountStore`).
    private(set) var seriesCounts = SeriesCountStore()
    /// The reader shrunk to a bar above the tab bar (iPhone and iPad, see
    /// `OnDeckController`). UI tests start with none on deck.
    let onDeck = OnDeckController(saved: OnDeckStore(
        backing: UITestingSeed.isUITesting ? InMemoryKeyValueStore() : UserDefaultsStore()))
    /// Series counts under server names and on category buttons, kept
    /// between launches (UI tests start with none).
    let libraryStats = LibraryStatsStore(fileURL: UITestingSeed.isUITesting ? nil : LibraryStatsCache.defaultURL)
    /// Home's last rows, kept between launches so a cold launch shows them
    /// at once (UI tests start with none).
    @ObservationIgnored let homeRows = HomeRowsStore(fileURL: UITestingSeed.isUITesting ? nil : HomeRowsCache.defaultURL)
    /// What smart lists from the whole library last matched.
    @ObservationIgnored let smartLists = SmartListStore(onDisk: !UITestingSeed.isUITesting)
    /// Library names for the line under Home posters.
    private(set) var libraryNames = LibraryNameStore()
    /// Chapter and page for Home's Continue Reading cards.
    let continueCards = ContinueCardStore()

    /// `series` with any progress changed since it loaded.
    func withCurrentProgress(_ series: SeriesSummary) -> SeriesSummary {
        progressOverrides[ProfileSeriesKey(profile: activeProfile.id, series: series.ref)]?.applied(to: series) ?? series
    }

    /// Its cover shows what its chapters say.
    func knowsProgress(of ref: SeriesRef) -> Bool { progressOverrides[ProfileSeriesKey(profile: activeProfile.id, series: ref)] != nil }

    /// Marks chapters of one series unread for this profile, and on the
    /// server when this profile syncs there.
    func markUnread(_ chapters: [Chapter], in ref: SeriesRef) async throws {
        guard !chapters.isEmpty else { return }
        let profile = activeProfile.id
        let ids = Set(chapters.map(\.id))
        #if os(iOS)
        downloads?.chaptersUnread(chapters)
        #endif
        update {
            $0.markUnread(ref, chapterIDs: ids, profile: profile)
            // A queued push would mark them read again.
            $0.clearPending(ref, chapterIDs: ids, through: .distantFuture, profile: profile)
        }
        try await sendUnread(ids, in: ref) { try await $0.markUnread(chapters: chapters) }
        await refreshUnreadCount(ref)
    }

    /// Queues Mark as Unread (an empty id: the whole series) and sends it.
    /// When the server doesn't answer it stays queued for the next sync;
    /// the error is for a server that refused, which isn't asked again.
    private func sendUnread(_ chapterIDs: Set<String>, in ref: SeriesRef, send: (MangaServer) async throws -> Void) async throws {
        guard syncsProgress(to: ref.serverID), let client = client(for: ref) else { return }
        let profile = activeProfile.id
        let now = Date()
        update {
            for id in chapterIDs { $0.queuePending(.unread(id, at: now), for: ref, profile: profile) }
        }
        do {
            try await send(client)
        } catch where ProgressSync.waits(after: error) {
            schedulePendingRetry()
            return
        } catch {
            update { $0.clearPending(ref, chapterIDs: chapterIDs, through: now, profile: profile) }
            throw error
        }
        update { $0.clearPending(ref, chapterIDs: chapterIDs, through: now, profile: profile) }
        pushSucceeded()
    }

    /// Marks chapters of one series read for this profile, and on the
    /// server when this profile syncs there. Where Continue resumes stays
    /// the same; it skips read chapters on its own.
    func markRead(_ chapters: [Chapter], in ref: SeriesRef, libraryID: String?) async throws {
        guard !chapters.isEmpty else { return }
        let profile = activeProfile.id
        let ids = Set(chapters.map(\.id))
        #if os(iOS)
        // Marked read counts as finished for Remove After Reading.
        for chapter in chapters { downloads?.chapterFinished(chapter) }
        downloads?.removeFinished()
        #endif
        let syncs = syncsProgress(to: ref.serverID)
        update {
            $0.markRead(ref, chapterIDs: ids, profile: profile)
            // A queued partial-page push would undo the read mark.
            $0.clearPending(ref, chapterIDs: ids, through: .distantFuture, profile: profile)
        }
        trackFinished(chapters, in: ref)
        if syncs, let client = client(for: ref) {
            do {
                try await client.markRead(chapters: chapters, libraryID: libraryID)
            } catch {
                // The server didn't get it (offline): queue the marks like a
                // chapter finished in the reader, so the server's older copy
                // doesn't bring them back unread and the retry pushes them.
                // Finished marks don't count toward the queue's cap. Only
                // chapters still read here: an Undo tapped while the server
                // call waited has put the others back, and queuing them
                // would push them read anyway.
                let now = Date()
                update {
                    for chapter in chapters where $0.hasRead(ref, chapterID: chapter.id, profile: profile) {
                        $0.queuePending(PendingProgress(chapterID: chapter.id, page: max(chapter.pageCount - 1, 0),
                                                        completed: true, at: now), for: ref, profile: profile)
                    }
                }
                schedulePendingRetry()
                if !ProgressSync.waits(after: error) {
                    await refreshUnreadCount(ref)
                    throw error
                }
            }
        }
        await refreshUnreadCount(ref)
    }

    /// Marks every chapter of a series unread for this profile, and on the
    /// server when this profile syncs there.
    func markSeriesUnread(_ ref: SeriesRef) async throws {
        let profile = activeProfile.id
        // Also drops any queued pushes for the series.
        update { $0.markSeriesUnread(ref, profile: profile) }
        try await sendUnread([""], in: ref) { try await $0.markSeriesUnread(ref.seriesID) }
        await refreshUnreadCount(ref)
    }

    func refreshUnreadCount(_ ref: SeriesRef) async {
        await refreshProgressOverride(ref)
        await smartLists.progressChanged(on: ref.serverID)
        refreshHomeAfterReading(ref)
    }

    /// Reloads `ref` (with this profile's progress resolved) once its
    /// pending saves are done and records it for posters.
    func refreshProgressOverride(_ ref: SeriesRef) async {
        let profile = activeProfile.id
        await waitForProgressSaves(ref)
        guard let detail = try? await seriesDetail(ref), profile == activeProfile.id else { return }
        // A series finished without its page opening joins Up to Date too.
        noteSeriesDetail(detail, summary: state.progress(ref, profile: profile)?.series ?? detail.summary)
        // What's still new after reading or marking.
        if isFavorite(ref) { update { $0.updateFavorite(from: detail, profile: profile) } }
    }

    /// Records fresh progress from a series detail resolved for the active
    /// profile, for its posters and for the listing saved with its progress
    /// (Pick Up Again, Stats). A cover that says the same as it's `shown` stays
    /// as it is: a click that selects it changes nothing on it.
    func noteProgress(of detail: SeriesDetail, for ref: SeriesRef, shown: SeriesSummary? = nil) {
        let key = ProfileSeriesKey(profile: activeProfile.id, series: ref)
        let override = SeriesProgressOverride(detail: detail)
        if progressOverrides[key] != override, progressOverrides[key] != nil || shown.map(override.isNews) != false {
            progressOverrides[key] = override
        }
        var next = state
        if next.noteOwnCounts(of: detail, profile: activeProfile.id) { update { $0 = next } }
    }

    /// Series detail with progress resolved for this profile: local
    /// progress on top when it doesn't sync to the server; otherwise the
    /// server's, merged with any queued local changes (furthest wins), which
    /// are pushed.
    func seriesDetail(_ ref: SeriesRef) async throws -> SeriesDetail {
        let profile = activeProfile.id
        let detail = try await resolvedSeriesDetail(ref)
        // Someone else is reading now: this is the last person's copy, so
        // neither the downloads below nor the caller may use it.
        guard activeProfile.id == profile else { throw CancellationError() }
        #if os(iOS)
        // From the server (not the saved copy): Keep Next Chapters Downloaded tops up.
        if downloads?.isShowingSavedCopy(ref) == false {
            keepNextUnread(in: detail)
            // And favorites download chapters added since the last check.
            autoDownloadNew(in: detail)
            // And the Look-Ahead Cache holds the next chapters of what's being read.
            lookAheadCache(in: detail)
        }
        #endif
        return detail
    }

    /// Keeps the genres, tags, language and release of a series someone has
    /// read, for Stats (`AppState.noteFacets`, `noteLanguage`,
    /// `noteRelease`). Saves only when they changed.
    func noteFacets(of detail: SeriesDetail, for ref: SeriesRef) {
        guard guestSession == nil else { return }
        var next = state
        let facets = next.noteFacets(detail.genres, for: ref)
        let language = next.noteLanguage(detail.language, for: ref)
        let release = next.noteRelease(status: detail.status, year: detail.releaseYear, for: ref)
        guard facets || language || release else { return }
        update { $0 = next }
    }

    private func resolvedSeriesDetail(_ ref: SeriesRef) async throws -> SeriesDetail {
        guard let client = client(for: ref) else { throw MangaError.notFound }
        // Whose login `client` is: another profile may be active once it
        // answers, and only this one's queue goes out with it.
        let profile = activeProfile.id
        let syncs = syncsProgress(to: ref.serverID)
        let filterKey = contentFilterKey
        let detail: SeriesDetail
        do {
            detail = try await client.seriesDetail(ref.seriesID)
            // Every poster reads these: only a change is written.
            let level = detail.summary.filterLevel
            if level != answeredLevels[ref] ?? .visible, activeProfile.id == profile, contentFilterKey == filterKey {
                answeredLevels[ref] = level == .visible ? nil : level
            }
        } catch {
            #if os(iOS)
            // Can't reach the server: the copy saved with its downloads.
            if let saved = savedSeriesDetail(ref, after: error) { return saved }
            #endif
            throw error
        }
        #if os(iOS)
        // Saved for whoever is active, so only while that's who asked.
        if activeProfile.id == profile { noteServerSeriesDetail(detail) }
        #endif
        noteFacets(of: detail, for: ref)
        guard syncs else { return withLocalProgress(detail, profile: profile) }
        let pending = state.pending(ref, profile: profile)
        guard !pending.isEmpty else { return detail }
        let resolution = ProgressSync.reconcile(detail, pending: pending)
        if !resolution.dropped.isEmpty {
            update { $0.acceptServerProgress(resolution, for: ref, profile: profile) }
        }
        let answered = await ProgressSync.push(resolution.push, unread: resolution.unread, of: resolution.detail, to: client, isQueued: {
            state.pending(ref, profile: profile).contains($0)
        }, sent: { p in
            update { $0.clearPending(ref, chapterIDs: [p.chapterID], through: p.at, profile: profile) }
        })
        if !answered { schedulePendingRetry() } // Still offline; retried with backoff.
        return resolution.detail
    }

    /// Pushes queued progress for every series on servers this profile
    /// syncs to. Home calls it before loading its rows.
    func syncPendingProgress() async {
        let profile = activeProfile.id
        var answered = true
        for server in servers where syncsProgress(to: server.id) {
            let finished = await ProgressSync.run(state.seriesWithPending(server: server.id, profile: profile), loginWorks: {
                (try? await client(for: server).validate()) != nil
            }, send: { ref in
                guard activeProfile.id == profile else { return false }
                _ = try await seriesDetail(ref)
                #if os(iOS)
                // The copy saved with its downloads stood in: the server can't be reached.
                return downloads?.isShowingSavedCopy(ref) != true
                #else
                return true
                #endif
            })
            guard activeProfile.id == profile else { return }
            if !finished { answered = false }
        }
        // What a server refused waits for the next load, not for a timer.
        if answered { pushSucceeded() } else { schedulePendingRetry() }
    }

    /// This profile's own Continue Reading for a server it doesn't sync to.
    func localContinueReading(for server: ServerConfig) -> [SeriesSummary] {
        // Local like Favorites, so the content filter applies here too.
        visibleSeries(state.localContinueReading(server: server.id, profile: activeProfile.id))
    }

    // MARK: Reader settings

    /// Manga's page layout on this Mac: kept here, never in the profile. One
    /// page suits a phone held upright and says nothing about a wide window.
    /// nil on the other devices, whose layout is the profile's.
    private(set) var macLayout = savedMacLayout {
        // A guest's choice goes with the guest (`setGuestSession`).
        didSet { if guestSession == nil, let macLayout { UserDefaults.standard.set(macLayout.rawValue, forKey: "mac.pageLayout") } }
    }

    private static var savedMacLayout: PageLayout? {
        guard Platform.isMac else { return nil }
        return UserDefaults.standard.string(forKey: "mac.pageLayout").flatMap(PageLayout.init) ?? .automatic
    }

    func readerSettings(for ref: SeriesRef) -> ReaderSettings {
        let settings = state.readerSettings(for: ref, profile: activeProfile.id)
        if ref.serverID == FreeLibrary.serverID, !state.hasReaderOverride(for: ref, profile: activeProfile.id) {
            return FreeLibrary.readerSettings(from: settings)
        }
        return settings
    }

    func setReaderSettings(_ settings: ReaderSettings, for ref: SeriesRef) {
        let profile = activeProfile.id
        update { $0.setReaderSettings(settings, for: ref, profile: profile) }
    }

    /// The active profile's reader settings for series without an override.
    var defaultReaderSettings: ReaderSettings { readerDefaults.main }

    func setDefaultReaderSettings(_ settings: ReaderSettings) {
        let profile = activeProfile.id, keepsLayout = keepsLayout(of: settings)
        update { $0.setDefaultReaderSettings(settings, profile: profile, keepsLayout: keepsLayout) }
    }

    /// On the Mac: keeps the layout here, not in the profile. False elsewhere.
    private func keepsLayout(of settings: ReaderSettings) -> Bool {
        guard macLayout != nil else { return false }
        macLayout = settings.layout
        return true
    }

    /// The active profile's default for PDFs.
    var pdfReaderSettings: ReaderSettings { state.pdfReaderSettings(profile: activeProfile.id) }

    func setPDFReaderSettings(_ settings: ReaderSettings) {
        let profile = activeProfile.id
        update { $0.setPDFReaderSettings(settings, profile: profile) }
    }

    /// Both defaults together, for Reset and Undo.
    var readerDefaults: ReaderDefaults {
        get {
            var defaults = state.readerDefaults(profile: activeProfile.id)
            if let macLayout { defaults.main.layout = macLayout }
            return defaults
        }
        set {
            let profile = activeProfile.id, keepsLayout = keepsLayout(of: newValue.main)
            update { $0.setReaderDefaults(newValue, profile: profile, keepsLayout: keepsLayout) }
        }
    }

    /// Set as Default while reading `series`.
    func setDefaultReaderSettings(_ settings: ReaderSettings, from series: SeriesSummary) {
        let profile = activeProfile.id, keepsLayout = series.format != .pdf && keepsLayout(of: settings)
        update { $0.setDefaultReaderSettings(settings, from: series, profile: profile, keepsLayout: keepsLayout) }
    }

    // MARK: Content filter

    /// What the active profile may see on a server (`AppState.contentFilter(profile:server:)`):
    /// the levels every profile shares, or on a server added for this
    /// profile only, its own; plus that server's library levels.
    func contentFilter(for server: UUID) -> ContentFilter {
        access(keyPath: \.state)
        if let known = lookups.filters[server] { return known }
        let filter = state.contentFilter(profile: activeProfile.id, server: server)
        lookups.filters[server] = filter
        return filter
    }

    /// `contentFilter(for:).cacheKey`.
    private func filterKey(for server: UUID) -> String {
        access(keyPath: \.state)
        if let known = lookups.filterKeys[server] { return known }
        let key = contentFilter(for: server).cacheKey
        lookups.filterKeys[server] = key
        return key
    }

    /// The levels every profile on this Apple TV shares.
    var contentRules: ContentRules { state.rules }

    func setContentRules(_ rules: ContentRules) {
        update { $0.setContentRules(rules) }
        contentChanged()
    }

    /// The active profile's own genre, tag and age-limit levels, for the
    /// servers added for it only.
    var ownContentFilter: ContentFilter { state.contentFilter(profile: activeProfile.id) }

    func setOwnContentFilter(_ filter: ContentFilter) {
        let profile = activeProfile.id
        update { $0.setContentFilter(filter, profile: profile) }
        contentChanged()
    }

    private func contentChanged() {
        clientCache.removeAll()
        contentGates = [:]
        answeredLevels = [:]
    }

    /// Servers added for the active profile only, which follow its own
    /// genre, tag and age-limit levels.
    var ownServers: [ServerConfig] { servers.filter { state.isPrivate($0.id, to: activeProfile.id) } }

    /// Changes whenever any level that applies to the active profile does,
    /// for `.task(id:)`.
    var contentFilterKey: String {
        servers.map { "\($0.id.uuidString)=\(filterKey(for: $0.id))" }.joined(separator: ";")
    }

    /// Whether anything is hidden or blurred for the active profile.
    var hasContentFilter: Bool { servers.contains { contentFilter(for: $0.id).isActive } }

    /// Genres and tags for Content & PIN, from `servers` only (the shared
    /// ones, or this profile's own), from the libraries and categories this
    /// profile imports that aren't Hidden. Servers that can't be reached
    /// are skipped. `filter` is the set being edited: its hidden names stay
    /// listed while a server is unreachable.
    func contentFacets(of servers: [ServerConfig], keeping filter: ContentFilter) async -> ContentFacets {
        var sources: [MangaServer] = []
        for server in servers { sources.append(await facetClient(for: server)) }
        let all = await withTaskGroup(of: ContentFacets?.self) { group in
            for c in sources { group.addTask { try? await c.contentFacets() } }
            var out: [ContentFacets?] = []
            for await f in group { out.append(f) }
            return out
        }
        return ContentFacets.merged(loaded: all, filter: filter)
    }

    /// The client to list a server's genres with: its libraries set to
    /// Hidden left out of the scope, so their genres aren't offered.
    private func facetClient(for server: ServerConfig) async -> MangaServer {
        let filtered = client(for: server)
        let hidden = contentFilter(for: server.id).hiddenCategoryIDs
        guard !hidden.isEmpty, let visible = try? await filtered.categories() else { return filtered.unfiltered }
        var scope = Set(visible.map(\.id))
        if let ticked = asListed(selectedCategories(for: server), on: server, in: visible) { scope.formIntersection(ticked) }
        let credential = secrets.credential(profile: loginProfileID, server: server.id)
        return knowingSavedIDs(makeClient(server, credential, scope, transport))
    }

    /// Loads which series each server hides and blurs for the active
    /// profile, for lists built from local data and Top Shelf. Servers that
    /// haven't answered yet stay missing, so their series stay hidden.
    func refreshHiddenSeries() async {
        let profile = activeProfile.id
        let key = contentFilterKey
        let targets = servers.map { (client(for: $0), contentFilter(for: $0.id)) }.filter { $0.1.needsGate }
        // Every poster reads the gates, and each Home reload comes through
        // here: only a change is written. A server that needs none any more
        // drops its own.
        let needing = Set(targets.map(\.0.config.id))
        if !needing.isSuperset(of: contentGates.keys) { contentGates = contentGates.filter { needing.contains($0.key) } }
        await withTaskGroup(of: (UUID, SeriesGate?).self) { group in
            for (c, filter) in targets {
                group.addTask { (c.config.id, try? await c.seriesGate(for: filter)) }
            }
            // As each answers: a long first scan of a folder server doesn't
            // hold up the others.
            for await (id, gate) in group
            where profile == activeProfile.id && key == contentFilterKey && contentGates[id] != gate {
                contentGates[id] = gate
            }
        }
    }

    /// Series from local data that may show on Home (Continue Reading
    /// kept here, Up to Date): only Visible ones.
    func visibleSeries(_ series: [SeriesSummary]) -> [SeriesSummary] {
        visibleSeries(series, upTo: .visible)
    }

    /// Series from local data the active profile may see, up to `level`:
    /// `.blurred` for Library-style lists (Favorites), which show Blurred
    /// series blurred.
    func visibleSeries(_ series: [SeriesSummary], upTo level: ContentLevel) -> [SeriesSummary] {
        // Nothing from a server that isn't this profile's, or that it turned off.
        let profile = activeProfile.id
        let shown = series.filter { !state.hidesServer($0.ref.serverID, from: profile) }
        return ContentVisibility.visible(shown, filter: { self.contentFilter(for: $0) }, gates: contentGates,
                                         upTo: level)
    }

    /// The series' level for the active profile. A series a filtered
    /// client marked (`filterLevel`) is at least that; otherwise the loaded
    /// gates decide (a server not loaded yet counts as Hidden, so callers
    /// treat anything but `.visible` as gated).
    func contentLevel(of series: SeriesSummary) -> ContentLevel {
        let filter = contentFilter(for: series.ref.serverID)
        guard filter.isActive else { return .visible }
        let local = ContentVisibility.level(of: series, filter: filter, gates: contentGates)
        return max(local, series.filterLevel)
    }

    /// The level of a series that's already listed, for how to show it.
    /// Server lists mark their series themselves (`filterLevel`); series
    /// from local data are only listed once their server's gate has
    /// loaded, so a missing gate counts as Visible here (it doesn't blur a
    /// whole server's posters).
    func listedLevel(of series: SeriesSummary) -> ContentLevel {
        let filter = contentFilter(for: series.ref.serverID)
        guard filter.keepsAnythingOffHome else { return .visible }
        let gate = contentGates[series.ref.serverID]?.level(of: series.ref.seriesID) ?? .visible
        return max(series.filterLevel, filter.categoryLevel(of: series), gate, answeredLevels[series.ref] ?? .visible)
    }

    /// Whether a poster or page preview of this series is blurred
    /// (Blurred, or Blurred and Locked).
    func isBlurred(_ series: SeriesSummary) -> Bool { listedLevel(of: series).blursCover }

    /// Whether opening this series asks for the parental PIN first:
    /// Blurred and Locked, with a PIN set (without one there's nothing to
    /// ask for, so it opens).
    func asksPIN(toOpen series: SeriesSummary) -> Bool {
        hasParentalPIN && listedLevel(of: series).asksPIN
    }

    /// Whether a listed series may show on Home: only Visible ones.
    func showsOnHome(_ series: SeriesSummary) -> Bool { listedLevel(of: series) == .visible }

    /// What VoiceOver says about a listed series' cover, or "".
    func blurNote(_ series: SeriesSummary) -> String {
        let level = listedLevel(of: series)
        guard level.blursCover else { return "" }
        return level.asksPIN && hasParentalPIN ? "blurred, needs the parental PIN" : "blurred"
    }

    /// The active profile's bookmarks, leaving out series its content
    /// filter hides or locks (a bookmark opens the reader directly).
    var visibleBookmarks: [Bookmark] {
        let allowed = Set(visibleSeries(bookmarks.map(\.series), upTo: .strictestOpen).map(\.ref))
        return bookmarks.filter { allowed.contains($0.series.ref) }
    }

    /// The active profile's book highlights, newest first, filtered like
    /// `visibleBookmarks`.
    var visibleBookHighlights: [BookHighlight] {
        let all = state.bookHighlights(profile: activeProfile.id)
        let allowed = Set(visibleSeries(all.map(\.series), upTo: .strictestOpen).map(\.ref))
        return all.filter { allowed.contains($0.series.ref) }
    }

    // MARK: Parental PIN

    /// The one parental PIN for every profile on this Apple TV (`ParentalPIN`).
    var hasParentalPIN: Bool {
        _ = pinRevision
        return pins.hasParentalPIN
    }

    /// True when there's a parental PIN and the profile wasn't opened with it
    /// this session.
    func isLocked(_ profile: UUID) -> Bool { !locks.isUnlocked(profile, store: pins) }

    /// The open PIN screens with a page on top, held weakly: one that was
    /// left for good is gone from here.
    @ObservationIgnored let coveredGates = NSHashTable<CoveredPINGate>.weakObjects()

    /// Changes whenever profiles lock again; `PINVisit` compares against it.
    var lockGeneration: Int { locks.generation }

    func requiresPINToOpen(_ profile: UUID) -> Bool { state.requiresPINToOpen(profile: profile) }

    /// Opening this profile asks for the parental PIN first.
    func needsPINToOpen(_ profile: UUID) -> Bool {
        requiresPINToOpen(profile) && isLocked(profile)
    }

    func setRequiresPINToOpen(_ on: Bool, profile: UUID) {
        update { $0.setRequiresPINToOpen(on, profile: profile) }
    }

    /// Sets a new parental PIN (the active profile stays open) or removes it
    /// with nil, which also turns "Ask for PIN to Open" off everywhere.
    /// `kind` is how it will be entered from now on: the number pad, or a
    /// blind sequence of remote presses (`PINKind.buttons`).
    /// False when the Keychain refused it: nothing else changes then.
    @discardableResult
    func setParentalPIN(_ pin: String?, kind: PINKind = .digits) -> Bool {
        guard pins.setParentalPIN(pin, kind: kind) else { return false }
        pinRevision += 1
        if pin == nil {
            update { s in for p in s.profiles { s.setRequiresPINToOpen(false, profile: p.id) } }
            locks.lockAll()
        } else {
            locks.markUnlocked(activeProfile.id)
        }
        return true
    }

    /// Checks an administrator login for a forgotten-PIN reset. UI tests
    /// accept "admin"/"admin" without a server (`-uiTesting`).
    func verifyPINResetLogin(server: ServerConfig, username: String, password: String) async throws {
        if UITestingSeed.isUITesting {
            guard username == "admin" else { throw ParentalPINReset.Failure.notAdmin }
            guard password == "admin" else { throw ParentalPINReset.Failure.wrongLogin }
            return
        }
        try await ParentalPINReset.verifyAdmin(server: server, username: username, password: password,
                                               transport: transport)
    }

    /// Which entry screen the parental PIN uses (`PINEntryView`).
    var parentalPINKind: PINKind {
        _ = pinRevision
        return pins.parentalPINKind
    }

    /// Digits or presses in the parental PIN.
    var parentalPINLength: Int {
        _ = pinRevision
        return pins.parentalPINLength
    }

    /// Checks a PIN against the parental PIN; on a match `profile` (if
    /// given) counts as opened for this session.
    func attemptPIN(_ pin: String, opening profile: UUID? = nil) -> ProfileLocks.Result {
        locks.attempt(pin, opening: profile, store: pins)
    }

    /// Older builds had one PIN per profile: the first one (a profile that
    /// asks for it to open first) becomes the parental PIN.
    func adoptLegacyPINs() {
        let profiles = state.profiles.map(\.id)
        let preferred = profiles.filter { state.requiresPINToOpen(profile: $0) }
        if ParentalPIN.adoptLegacyPINs(profiles: profiles, preferred: preferred, store: pins) != nil {
            pinRevision += 1
        }
    }

    /// iPhone and iPad, once: Two Pages saved by a build where it was the
    /// default (and drew one page upright) becomes Single Page, the default
    /// now that Two Pages really shows two. Later choices are left alone.
    func adoptSinglePageDefault(flags: UserDefaults) {
        let key = "mangareader.layout.singlePageDefaultAdopted"
        guard !flags.bool(forKey: key) else { return }
        if state.profileData.values.contains(where: { data in
            data.defaultReaderSettings.layout == .double || data.readerOverrides.values.contains { $0.layout == .double }
        }) {
            update { $0.replaceTwoPageLayouts(with: .single) }
        }
        flags.set(true, forKey: key)
    }

    /// Locks every profile again (the app went to the background). Shows
    /// the picker if the active profile needs its PIN to open.
    func lockAll() {
        locks.lockAll()
        if hasParentalPIN {
            for gate in coveredGates.allObjects { gate.close() }
            coveredGates.removeAllObjects()
        }
        if needsPINToOpen(activeProfile.id) {
            isPickingProfile = true
            canCancelProfilePicker = false
        }
    }
}
