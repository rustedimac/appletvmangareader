import SwiftUI
import MangaCore

/// Top-level tabs. Each tab's folder under App/Sources is owned by one
/// workstream; replace the placeholder views there.
struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.featureAccess) private var featureAccess
    @State private var tab = UITestingSeed.initialTab ?? "home"
    /// A Top Shelf item the user opened.
    @State private var link: DeepLinkRoute?
    /// Sends a tab back to its top screen after it's been out of sight.
    @State private var navigationReset = NavigationReset()
    /// The splash is up until Home has loaded (`LaunchSplash`): from
    /// launch, and again after a profile is picked.
    @State private var splashPending = LaunchSplashPolicy.isEnabled
    /// Restarts the splash's time limit.
    @State private var splashRound = 0
    #if os(iOS)
    /// iPhone and iPad: the launch motion (`LaunchMotionSplash`) is up from
    /// launch until it has played once. Never again in this run, so a
    /// return from the background doesn't replay it.
    @State private var launchMotionPending = LaunchSplashPolicy.isEnabled
    #endif
    /// At launch, when "Who's reading?" comes first: the splash stays up
    /// while every server is reached, whichever profile is picked next
    /// (John 2026-12-08: splash first, then the picker). Then the picked
    /// profile's Home loads behind the splash as usual.
    @State private var launchConnecting = LaunchSplashPolicy.isEnabled
    #if os(iOS)
    /// What became of a book another app opened here, when the reader
    /// can't show it: why it wasn't added, or where it went.
    @State private var bookNotice: BookNotice?
    #endif
    private var shortcuts: ShortcutRouter { .shared }
    #if os(iOS)
    private static let historyPath = "\(HistoryPrivacyPage.title) > "
    #else
    private static let historyPath = ""
    #endif

    var body: some View {
        content
            .overlay {
                #if os(tvOS)
                // Plays on every cold launch once Home is ready, then
                // names any server that didn't answer.
                TVLaunchSplashOverlay(waiting: showsSplash, unreachableServers: { unreachableServerNames })
                #elseif os(iOS)
                if launchMotionPending {
                    // Holds the launch screen's picture while Home loads
                    // (or gives up), then plays.
                    LaunchMotionSplash(ready: !showsSplash) { finishLaunchMotion() }
                        .transition(.opacity)
                } else if showsSplash {
                    // After a profile is picked: the finished lockup, still.
                    LaunchMotionSplash(mode: .mask)
                        .transition(.opacity)
                }
                #else
                if showsSplash {
                    LaunchSplash()
                        .transition(.opacity)
                }
                #endif
            }
            .animation(.easeOut(duration: 0.3), value: showsSplash)
            #if os(iOS)
            .animation(.easeOut(duration: 0.3), value: launchMotionPending)
            #endif
            .onChange(of: homeReady, initial: true) { _, ready in
                if ready { splashPending = false }
            }
            // Another profile's Home loads from scratch (and the first one
            // only loads once the picker or the welcome is done): mask it too.
            .onChange(of: model.activeProfile.id) { _, id in
                armSplash()
                // What the last person opened from a link closes, as their
                // tabs do.
                if let link, link.profile != id { self.link = nil }
                // Their Word List isn't narrowed to the last person's series.
                if shortcuts.collectionRequest?.wordTag != nil { shortcuts.collectionRequest = nil }
            }
            .onChange(of: showsMainTabs) { _, shown in
                if shown { armSplash() }
                runShortcut()
            }
            // Siri and Shortcuts (docs/SHORTCUTS.md).
            .onChange(of: shortcuts.pending, initial: true) { _, _ in runShortcut() }
            .task(id: splashRound) {
                // Never stuck: at most every server's timeout and a moment.
                try? await Task.sleep(for: LaunchSplashPolicy.limit(serverTimeout: model.homeServerTimeout))
                if !Task.isCancelled { splashPending = false }
            }
            // Saved data too big for the device (or unencodable): say so
            // and how to make room, once per launch.
            .alert("Couldn't Save Your Changes", isPresented: Binding(get: { model.showsSaveFailure },
                                                                    set: { model.showsSaveFailure = $0 })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(DeviceName.words("This device didn't keep your latest changes, most likely because the app's saved data has grown too big. To make room, back up in Settings > Cloud Sync and Backup, then clear old reading in Settings > \(Self.historyPath)\(Platform.isMac ? "Clear History and Stats" : "Clear History & Stats")."))
            }
            .listFavoriteOffer(model)
            .readerCover(item: $link) { route in
                DeepLinkHost(route: route)
                    .environment(\.openedBy, route.profile)
                    // The root's alert can't show over this cover.
                    .listFavoriteOffer(model)
                    #if os(iOS)
                    // The tabs' Undo notice sits under this cover: a linked
                    // series page (a link, Siri) needs its own to undo Mark
                    // Series or Volume as Unread.
                    .undoBar()
                    #endif
                    #if os(tvOS)
                    // tvOS gives a full-screen cover no background of its
                    // own, so the screen that was open (a series page, the
                    // tab bar) showed through the linked series page
                    // (John, 2026-12-06). It draws the app's own ground, so
                    // Light keeps dark text on a light page. iPhone and iPad
                    // covers already draw their background.
                    .tvCoverGround()
                    #endif
            }
            .onOpenURL { url in
                #if os(iOS)
                // An EPUB, PDF or comic archive from another app (Open in,
                // the share sheet, Files): copied into Books, then read.
                if url.isFileURL {
                    Task { await openBook(url) }
                    return
                }
                // The Home Screen widget.
                if url == StatsWidgetSnapshot.link {
                    shortcuts.send(.open(.stats))
                    return
                }
                #endif
                if let parsed = DeepLink(url: url) { open(parsed) }
            }
            #if os(iOS)
            .alert(bookNotice?.title ?? "", isPresented: Binding(get: { bookNotice != nil }, set: { if !$0 { bookNotice = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(bookNotice?.message ?? "")
            }
            #endif
            .task {
                #if os(tvOS)
                TabBarScrollReset.install()
                model.startTopShelf()
                #endif
                if let test = UITestingSeed.openLink(in: model) { open(test) }
                await UITestingSeed.waitForReading()
                if let test = UITestingSeed.shortcut(in: model) { shortcuts.send(test) }
            }
            .task {
                if launchConnecting, model.isPickingProfile {
                    await model.connectAllServers()
                }
                launchConnecting = false
            }
            #if targetEnvironment(macCatalyst)
            // Locked, or Switch Profile in the Settings window: a linked
            // page would hide "Who's reading?".
            .onChange(of: model.isPickingProfile) { _, picking in
                guard picking else { return }
                link = nil
                #if targetEnvironment(macCatalyst)
                MacSeriesRequest.shared.clear()
                #endif
            }
            #endif
            .onChange(of: scenePhase) { _, phase in
                // PINs are asked for again after the app has been away. The
                // Mac waits until every window is away (`MangaReaderApp`).
                if phase == .background, !Platform.isMac {
                    // Time away isn't reading time.
                    model.stopReadingClock()
                    #if os(iOS)
                    model.publishStatsWidget(includesGoal: featureAccess.isUnlocked(.statsGoals))
                    GoalNotifier.shared.update(from: model, isUnlocked: featureAccess.isUnlocked(.statsGoals))
                    #endif
                    model.lockAll()
                    // The Top Shelf cover sits above "Who's reading?": when
                    // the profile it shows now needs the PIN again, close it
                    // too, or coming back would show that profile's series
                    // without the PIN.
                    if model.isPickingProfile { link = nil }
                }
                if phase == .active {
                    // Back from another app the network may still be
                    // waking up: failures don't count for a moment.
                    model.settleServerHealth()
                    Task { await model.refreshStaleFavorites() }
                    Task { await model.retryPendingProgressNow() }
                    // Reading may have happened elsewhere while the app was away.
                    Task { await model.reloadHomeIfDue(minimumAge: HomeRefreshPolicy.foregroundMinimumAge) }
                }
            }
    }

    /// Whether the main tabs are what's on screen (not the profile picker
    /// or the welcome).
    private var showsMainTabs: Bool {
        !model.isPickingProfile && !(model.showsWelcome || model.isBusyInWelcome)
    }

    /// Nothing for the splash to wait for: Home has loaded for what's on
    /// screen, there are no servers to load, another tab is open, or the
    /// device is offline (Home then shows its downloads at once).
    private var homeReady: Bool {
        if model.servers.isEmpty || model.home.isLoaded(model.contentKey) || tab != "home" { return true }
        #if os(iOS)
        // No network at all: Home's offline rows are ready right away.
        if model.hasNoNetwork { return true }
        #endif
        return false
    }

    private func open(_ asked: DeepLink) {
        let route = model.route(for: asked)
        #if targetEnvironment(macCatalyst)
        // A series this profile knows is the main window's next page, with Back.
        if case .series(let ref, _)? = route?.link, route?.unlocking == nil, route?.confirming == nil,
           let series = model.state.knownSummary(ref, profile: model.activeProfile.id) {
            link = nil // a cover still up (a PIN, another link) would hide it
            MacSeriesRequest.shared.open(series, profile: model.activeProfile.id)
            return
        }
        #endif
        link = route
    }

    /// Carries out a Siri or Shortcuts command. A screen waits until the
    /// main tabs show (after "Who's reading?" and the welcome); a series or
    /// chapter goes through the Top Shelf route, which closes the picker and
    /// asks for a PIN where the profile needs one.
    private func runShortcut() {
        guard let command = shortcuts.pending else { return }
        switch command.action {
        case .open(let screen):
            guard showsMainTabs else { return }
            shortcuts.pending = nil
            if let raw = screen.collectionSection, let section = CollectionSection(rawValue: raw) {
                model.setCollectionSection(section)
                shortcuts.collectionRequest = CollectionRequest(section: section)
            }
            tab = screen.tab
        case .link(let deepLink):
            guard !(model.showsWelcome || model.isBusyInWelcome) else { return }
            shortcuts.pending = nil
            open(deepLink)
        case .pickProfile:
            shortcuts.pending = nil
            // It would cover "Who's reading?".
            link = nil
            model.openProfilePicker()
        case .recap(let route):
            guard showsMainTabs else { return }
            shortcuts.pending = nil
            model.setCollectionSection(.stats)
            shortcuts.collectionRequest = CollectionRequest(section: .stats, recap: route)
            tab = ShortcutScreen.stats.tab
        #if os(iOS)
        case .words(let tag):
            guard showsMainTabs else { return }
            shortcuts.pending = nil
            // A linked series page would cover the tabs.
            link = nil
            model.setCollectionSection(.wordList)
            shortcuts.collectionRequest = CollectionRequest(section: .wordList, wordTag: tag)
            tab = CollectionSection.tab
        #endif
        }
    }

    #if os(iOS)
    /// Copies a file another app opened here into Books and opens it in the
    /// reader, or says why it couldn't (`AppModel.openBook(from:)`).
    private func openBook(_ url: URL) async {
        switch await model.openBook(from: url) {
        case .added(_, let route?):
            link = route
        case .added(let book, nil):
            bookNotice = BookNotice(title: "Added to Books", message: "Books is turned off for this profile, so \u{201C}\(book.title)\u{201D} can't open here.")
        case .refused(let reason):
            bookNotice = BookNotice(title: "Couldn't Add the Book", message: reason)
        }
    }

    struct BookNotice {
        var title: String
        var message: String
    }
    #endif

    /// Puts the splash back up for a Home that has yet to load, with a
    /// fresh time limit.
    private func armSplash() {
        guard LaunchSplashPolicy.isEnabled else { return }
        splashRound += 1
        splashPending = !homeReady
    }

    private var showsSplash: Bool {
        (splashPending && showsMainTabs && !homeReady) || (launchConnecting && model.isPickingProfile)
    }

    #if os(tvOS)
    /// The servers whose Home load didn't answer (a connection problem or
    /// past `HomeLoader.serverTimeout`), for the notice after the splash.
    /// A cut-off request says nothing about the server, so it isn't named.
    private var unreachableServerNames: [String] {
        guard showsMainTabs, tab == "home" else { return [] }
        let key = model.contentKey
        let sections = model.home.sections(for: key)
        let loaded = model.home.isLoaded(key)
        return model.servers.filter { server in
            guard let issue = sections.first(where: { $0.id == server.id })?.issue else {
                // Still nothing at the time limit: it didn't answer.
                return !loaded
            }
            return issue.kind == .connection && !issue.interrupted
        }
        .map(\.name)
    }
    #endif

    #if os(iOS)
    /// The launch motion has played: the app comes in, with a note naming
    /// any server Home stopped waiting for (John 2026-12-07).
    private func finishLaunchMotion() {
        launchMotionPending = false
        guard showsMainTabs else { return }
        // Shown above Home's tab bar (`IOSMainTabs`).
        SlowServersNote.shared.names = SlowServersNotice.servers(in: model.home.sections(for: model.contentKey)).map(\.name)
    }
    #endif

    @ViewBuilder
    private var content: some View {
        if model.isPickingProfile {
            ProfilePickerView()
                #if targetEnvironment(macCatalyst)
                // Not the last page's, which may be a list's name.
                .windowTitle(AppName.written)
                #endif
        } else if model.showsWelcome || model.isBusyInWelcome {
            // Nothing to read yet: pick Free Library collections, add a
            // server or restore a backup (see `Welcome`).
            WelcomeView()
                .id(model.activeProfile.id)
        } else {
            mainTabs
                .environment(navigationReset)
                .onChange(of: tab) { old, new in navigationReset.tabChanged(from: old, to: new) }
                // Apple TV: Play/Pause on a poster opens the reader over
                // the screen it's on (docs/CONTROLS.md).
                .playSeriesHost()
                // Rebuild every tab for the newly picked profile.
                .id(model.activeProfile.id)
                // Which series the filter hides and blurs, for lists built
                // from local data (Favorites, Home's local rows, Bookmarks).
                .task(id: "\(model.activeProfile.id)|\(model.contentFilterKey)") {
                    await model.refreshHiddenSeries()
                }
        }
    }

    #if os(iOS)
    /// iPhone and iPad tab bar, never a sidebar (App/Sources-iOS).
    private var mainTabs: some View { IOSMainTabs(tab: $tab) }
    #else
    @ViewBuilder
    private var mainTabs: some View {
            // Titles only, like Apple's own tvOS apps: with a symbol next to
            // every title the tabs no longer fit the bar and it scrolls
            // sideways (Settings ends up cut off). TabBarVisibilityUITests
            // checks that all five fit. Favorites and Bookmarks are sections
            // of Collection (docs/COLLECTION.md).
            TabView(selection: $tab) {
                HomeView()
                    .tabItem { Text("Home") }
                    .tag("home")
                    .navigationResetTab("home")
                LibraryView()
                    // A server that can't load (Home leaves it out) badges the
                    // tab, as on iOS (`TVTabBadge`).
                    .tabItem {
                        Text(TVTabBadge.title("Library", badged: !model.serversWithIssues.isEmpty))
                            .accessibilityLabel("Library")
                    }
                    .tag("library")
                    .navigationResetTab("library")
                CollectionView()
                    .tabItem { Text("Collection") }
                    .tag(CollectionSection.tab)
                    .navigationResetTab(CollectionSection.tab)
                SearchView()
                    .tabItem { Text("Search") }
                    .tag("search")
                    .navigationResetTab("search")
                SettingsView()
                    .tabItem { Text("Settings") }
                    .tag("settings")
                    .navigationResetTab("settings")
            }
            // Library is the second tab.
            .background(TVTabBadge(index: 1, value: model.serversWithIssues.isEmpty ? nil : "!"))
            // The ato。 mark beside the tab bar, on Home only.
            .background(TVTabMark(shown: tab == "home"))
            // Menu leaves the app only from Home in the tab bar; anywhere
            // else that would leave, it goes to Home (`ExitOnlyFromHome`).
            .background(ExitOnlyFromHome(isHome: tab == "home", goHome: { tab = "home" }))
    }
    #endif
}
