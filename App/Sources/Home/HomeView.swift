import SwiftUI
import MangaCore

/// Home rows in the profile's order (`HomeLayout`): Continue Reading,
/// Favorites, Recently Updated, Newly Added and Up to Date by default.
/// Server feeds are merged into one row each across servers (`HomeMerge`),
/// or get one row per server if the profile picked that. Home appears
/// whole: every server is loaded (each gets a few seconds,
/// `HomeLoader.serverTimeout`) before any row shows, and the splash
/// (`LaunchSplash`) covers the first load. Rows can be reordered or
/// hidden in "Customize Home", and long-pressing a Continue Reading poster
/// removes it from that row. Continue Reading is a row of posters, or of
/// cards with the chapter, the pages left and Resume
/// (`ContinueReadingStyle`, Customize Home > Continue Reading). Every
/// row's header has See All, which opens the row as a full-screen grid
/// (`HomeRowGridView`).
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    /// The iPad menu's page-end room (0 without the menu).
    @Environment(\.ipadTabMenuClearance) private var menuClearance
    @State private var path = NavigationPath()
    /// The reader a Continue Reading card's Resume opened.
    @State private var reader: ReaderRoute?
    /// The series that reader was opened for (`reader` is already nil when
    /// the cover's dismissal is reported).
    @State private var lastRead: SeriesRef?

    enum Route: Hashable {
        case customize
        /// A row opened as a grid (See All).
        case grid(HomeRowGridRoute)
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                    content
                    #if os(tvOS)
                    NavigationLink(value: Route.customize) {
                        Label("Customize Home", systemImage: "rectangle.grid.1x2")
                    }
                    .accessibilityIdentifier("home.customize")
                    // Down from any poster in the last row reaches it.
                    .centeredFocusRow()
                    .padding(.top, 20)
                    #endif
                }
                // The iPad menu's page-end room already holds the end clear
                // of the menu (`IPadShell.pageEndRoom`); 60 pt more left
                // 96 pt of air above it, against 24 pt on Settings.
                .padding(.bottom, menuClearance > 0 ? 0 : 60)
                // Apple TV: Back scrolls up before it goes to the tab bar.
                .backScrollsToTop()
            }
            .screenMargins()
            .browseBar("Home", actionCount: showsProfileButton ? 2 : 1) {
                // iPhone/iPad: in the bar instead of at the end of Home.
                NavigationLink(value: Route.customize) {
                    Label("Customize Home", systemImage: "rectangle.grid.1x2")
                }
                .accessibilityIdentifier("home.customize")
                if showsProfileButton {
                    Button {
                        model.isPickingProfile = true
                    } label: {
                        ProfileAvatarView(profile: model.activeProfile, size: Size.barAvatar)
                    }
                    .accessibilityLabel("Switch Profile, \(model.activeProfile.name)")
                    .accessibilityIdentifier("home.switchProfile")
                }
            }
            .seriesNavigation(path: $path)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .customize: BrowseSettingsView()
                case .grid(let grid): HomeRowGridView(route: grid)
                }
            }
        }
        .fullScreenCover(item: $reader, onDismiss: {
            // After the reader's last save lands, or the server answers
            // with the old page (as the series page does).
            let ref = lastRead
            Task {
                if let ref { await model.waitForProgressSaves(ref) }
                await reload()
            }
        }) { route in
            ReaderHost(route: route)
        }
        .resetsNavigationWhenLeft(path: $path)
        // Runs on every appear too, so coming back from another tab (after
        // reading from Library, or changing servers in Settings) reloads.
        .task(id: model.contentKey) { await reload() }
        // Stops when Home leaves the screen (another tab, a pushed series,
        // the app in the background).
        .task(id: HomePollKey(contentKey: model.contentKey, isActive: scenePhase == .active, isAtRoot: path.isEmpty)) {
            if scenePhase == .active, path.isEmpty { await poll() }
        }
        .onChange(of: path.isEmpty) { _, isEmpty in
            // Back on Home after reading: progress and rows may have changed.
            if isEmpty { Task { await reload() } }
        }
    }

    private var isMultiServer: Bool { model.servers.count > 1 }

    /// The bar's Switch Profile avatar, beside Customize Home.
    private var showsProfileButton: Bool {
        model.showsProfiles && model.state.profiles.count > 1 && !model.isGuest
    }
    /// Offline mode says what's going on itself (iPhone, iPad).
    private var showsOfflineHome: Bool {
        #if os(iOS)
        model.showsOfflineHome
        #else
        false
        #endif
    }
    private var mergesServers: Bool { model.homeServerRows == .merged }
    /// Rows loaded for the current servers, libraries and profile. Rows
    /// from before a change in Settings aren't shown while the new ones
    /// load, so Home never mixes in a removed server or unticked library.
    /// They live in the model (`AppModel.home`), so a rebuilt Home shows
    /// them at once instead of starting empty.
    private var currentSections: [HomeServerSection] {
        model.home.sections(for: model.contentKey)
    }
    private var isLoading: Bool {
        !model.servers.isEmpty && currentSections.isEmpty && !model.home.isLoaded(model.contentKey)
    }

    @ViewBuilder
    private var content: some View {
        if model.servers.isEmpty {
            BrowseMessage(title: "No servers yet",
                          message: "Add a Kavita or Suwayomi server in Settings to start reading.",
                          systemImage: "server.rack")
        }
        #if os(iOS)
        // Offline: the downloaded series first, and what can't be reached.
        // With no network it shows at once, without waiting for servers.
        OfflineHomeSection()
        #endif
        // A server that can't load (or doesn't answer in time) shows nothing
        // here: the Library tab gets a "!" badge and its rows say what's
        // wrong (`ServerIssue`). While the servers load, the local rows
        // (Favorites, Up to Date) wait too, so Home appears whole.
        if !isLoading {
            ForEach(model.homeLayout.visibleRows) { kind in
                rows(for: kind)
            }
        }
        if isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(80)
        } else if !model.servers.isEmpty && !hasAnyRow && !showsOfflineHome {
            BrowseMessage(title: "Nothing here yet",
                          message: model.homeLayout.visibleRows.isEmpty
                              ? "Every Home row is hidden. Choose Customize Home to bring them back."
                              : model.serversWithIssues.isEmpty
                                  ? "Series you read, favorite or add to your servers show up here."
                                  : "Your servers' series show up here once they load. Library shows which servers have a problem.",
                          systemImage: "house")
        }
    }

    @ViewBuilder
    private func rows(for kind: HomeRowKind) -> some View {
        switch kind {
        case .favorites:
            // Blurred favorites stay in the Favorites tab, not on Home.
            let favorites = model.favorites.map(\.series).filter { !model.isBlurred($0) }
            if !favorites.isEmpty {
                SeriesShelf(title: kind.title, series: favorites, identifier: "favorites", showsServer: isMultiServer,
                            showsPlace: true, onSeeAll: seeAll(kind, title: kind.title))
            }
        case .caughtUp:
            let caughtUp = model.caughtUpSeries
            if !caughtUp.isEmpty {
                SeriesShelf(title: kind.title, series: caughtUp, identifier: "caughtUp", showsServer: isMultiServer,
                            showsPlace: true, onSeeAll: seeAll(kind, title: kind.title))
            }
        case .continueReading, .recentlyUpdated, .newlyAdded:
            if let feed = kind.feed, mergesServers {
                let merged = HomeMerge.merge(currentSections.map { series(feed, in: $0) })
                if !merged.isEmpty {
                    let onSeeAll = seeAll(kind, title: kind.title)
                    if showsCards(feed) {
                        continueCards(title: kind.title, series: merged, identifier: feed.rawValue, onSeeAll: onSeeAll)
                    } else {
                        SeriesShelf(title: kind.title, series: merged, identifier: feed.rawValue,
                                    showsServer: isMultiServer, showsPlace: true,
                                    onRemove: feed == .continueReading ? removeFromContinueReading : nil,
                                    onSeeAll: onSeeAll)
                    }
                }
            } else if let feed = kind.feed {
                ForEach(currentSections) { section in
                    let series = self.series(feed, in: section)
                    if !series.isEmpty {
                        let title = isMultiServer ? "\(kind.title) · \(section.server.name)" : kind.title
                        let identifier = "\(section.server.name).\(feed.rawValue)"
                        let onSeeAll = seeAll(kind, title: title, serverID: section.server.id)
                        if showsCards(feed) {
                            continueCards(title: title, series: series, identifier: identifier, onSeeAll: onSeeAll)
                        } else {
                            SeriesShelf(title: title, series: series, identifier: identifier, showsPlace: true,
                                        onRemove: feed == .continueReading ? removeFromContinueReading : nil,
                                        onSeeAll: onSeeAll)
                        }
                    }
                }
            }
        }
    }

    /// Continue Reading drawn as cards (Customize Home > Continue Reading).
    private func showsCards(_ feed: HomeFeed) -> Bool {
        feed == .continueReading && model.continueReadingStyle == .card
    }

    private func continueCards(title: String, series: [SeriesSummary], identifier: String,
                               onSeeAll: @escaping () -> Void) -> some View {
        ContinueReadingCards(title: title, series: series, identifier: identifier, showsServer: isMultiServer && mergesServers,
                             onRemove: removeFromContinueReading,
                             onOpenSeries: { path.append($0) },
                             onResume: { route in
                                 lastRead = route.series.ref
                                 reader = route
                             },
                             onSeeAll: onSeeAll)
    }

    /// See All on a row's header: pushes the row as a grid.
    private func seeAll(_ kind: HomeRowKind, title: String, serverID: UUID? = nil) -> () -> Void {
        let route = Route.grid(HomeRowGridRoute(kind: kind, serverID: serverID, title: title))
        return { path.append(route) }
    }

    private var removeFromContinueReading: (SeriesSummary) -> Void {
        let model = self.model
        return { model.removeFromContinueReading($0.ref) }
    }

    private func series(_ feed: HomeFeed, in section: HomeServerSection) -> [SeriesSummary] {
        let series = section.rows.first { $0.feed == feed }?.series ?? []
        return feed == .continueReading ? model.filterContinueReading(series) : series
    }

    /// Whether any visible row has something in it.
    private var hasAnyRow: Bool {
        model.homeLayout.visibleRows.contains { kind in
            switch kind {
            case .favorites: return !model.favorites.isEmpty
            case .caughtUp: return !model.caughtUpSeries.isEmpty
            case .continueReading, .recentlyUpdated, .newlyAdded:
                guard let feed = kind.feed else { return false }
                return currentSections.contains { !series(feed, in: $0).isEmpty }
            }
        }
    }

    private func reload() async { await model.reloadHome() }

    /// While Home is on screen: reloads every so often, so reading on
    /// another device (or on the server itself) shows up here too. Slower
    /// while a server can't be reached.
    private func poll() async {
        let base = model.homePollInterval
        var interval = base
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(interval))
            guard !Task.isCancelled else { return }
            // Not right after a reload something else just did.
            let failed = await model.reloadHomeIfDue(minimumAge: base / 2) ?? false
            interval = HomeRefreshPolicy.nextPollInterval(after: interval, failed: failed, base: base)
        }
    }
}

/// When Home polls: only in the foreground, at its root, for the rows on
/// screen. Any change restarts the wait.
private struct HomePollKey: Hashable {
    var contentKey: String
    var isActive: Bool
    var isAtRoot: Bool
}
