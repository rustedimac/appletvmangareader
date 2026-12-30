import SwiftUI
import MangaCore

/// Home rows in the profile's order (`HomeLayout`): Continue Reading,
/// At a Glance, Favorites, Pick Up Again, Recently Updated, Newly Added and
/// Up to Date by default.
/// Server feeds are merged into one row each across servers (`HomeMerge`),
/// or get one row per server if the profile picked that (Recently Updated
/// and Newly Added only: Continue Reading is always one row). Home appears
/// whole: every server is loaded (each gets a few seconds,
/// `HomeLoader.serverTimeout`) before any row shows, and the splash
/// (`LaunchSplash`) covers the first load. After a relaunch the rows saved
/// last time show at once and are replaced in place (`HomeRowsStore`). Rows can be reordered or
/// hidden in "Customize Home", and long-pressing a Continue Reading poster
/// removes it from that row. Continue Reading is a row of posters, or of
/// cards with the chapter, the pages left and Resume
/// (`ContinueReadingStyle`, Customize Home > Continue Reading). A row with
/// more series than it shows has See All, which opens the row as a
/// full-screen grid (`HomeRowGridView`): on its header on iPhone and iPad,
/// as a poster-shaped tile after the 15th poster on Apple TV
/// (`HomeRowCap`). Apple TV builds every row at once (`HomeRowStack`).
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

    #if targetEnvironment(macCatalyst)
    @State private var macSearch = MacSearch(browses: true)
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(.vertical) {
                HomeRowStack {
                    content
                    #if os(tvOS)
                    // Not while the rows load: as the only thing on Home it
                    // took focus (after switching profiles), then the rows
                    // pushed it off the screen and focus was left on
                    // nothing (John, 2026-12-08). With it gone focus stays
                    // in the tab bar, and Down reaches the first poster.
                    if !isLoading {
                        NavigationLink(value: Route.customize) {
                            Label("Customize Home", panelImage: "rectangle.grid.1x2")
                        }
                        .accessibilityIdentifier("home.customize")
                        // Down from any poster in the last row reaches it.
                        .centeredFocusRow()
                        .padding(.top, 20)
                    }
                    #endif
                }
                // The iPad menu's page-end room already holds the end clear
                // of the menu (`IPadShell.pageEndRoom`); 60 pt more left
                // 96 pt of air above it, against 24 pt on Settings.
                .padding(.bottom, menuClearance > 0 ? 0 : 60)
                // Apple TV: Back scrolls up before it goes to the tab bar.
                .backScrollsToTop()
                .readableButtons()
            }
            .screenMargins()
            .browseBar("Home", actionCount: showsProfileButton ? 2 : 1, showsMark: true) {
                // iPhone/iPad: in the bar instead of at the end of Home.
                NavigationLink(value: Route.customize) {
                    Label("Customize Home", panelImage: "rectangle.grid.1x2")
                }
                .accessibilityIdentifier("home.customize")
                if showsProfileButton {
                    Button {
                        model.openProfilePicker()
                    } label: {
                        ProfileAvatarView(profile: model.activeProfile, size: Size.barAvatar)
                    }
                    .accessibilityLabel("Switch Profile, \(model.activeProfile.name)")
                    .accessibilityIdentifier("home.switchProfile")
                }
            }
            #if targetEnvironment(macCatalyst)
            .environment(\.macSearch, macSearch)
            #endif
            .seriesNavigation(path: $path)
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .customize: BrowseSettingsView()
                case .grid(let grid):
                    HomeRowGridView(route: grid)
                        #if targetEnvironment(macCatalyst)
                        .macSeriesPage()
                        #endif
                }
            }
        }
        .readerCover(item: $reader, onDismiss: {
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

    /// The bar's Switch Profile avatar, beside Customize Home. The Mac: the
    /// sidebar's row (`MacProfileRow`).
    private var showsProfileButton: Bool {
        !Platform.isMac && model.showsProfiles && model.state.profiles.count > 1 && !model.isGuest
    }
    /// Offline mode says what's going on itself (iPhone, iPad).
    private var showsOfflineHome: Bool {
        #if os(iOS)
        model.showsOfflineHome
        #else
        false
        #endif
    }
    /// Whether `kind`'s row merges every server's series: always for
    /// Continue Reading, else Customize Home's Server Rows.
    private func mergesServers(_ kind: HomeRowKind) -> Bool { model.homeLayout.mergesServers(kind) }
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
                          message: "Add a Kavita, Komga, Suwayomi or OPDS server to start reading.",
                          systemImage: "server.rack", offersAddServer: true)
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
                    #if targetEnvironment(macCatalyst)
                    .environment(\.macHomeRow, .init(kind: kind) { path.append(Route.customize) })
                    #endif
            }
        }
        if isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(80)
        } else if !model.servers.isEmpty && !hasAnyRow && !showsOfflineHome {
            let down = model.homeLayout.visibleRows.isEmpty ? nil : model.serversWithIssues.first
            BrowseMessage(title: "Nothing here yet",
                          message: model.homeLayout.visibleRows.isEmpty
                              ? "Every Home row is hidden. Choose Customize Home to bring them back."
                              : down == nil
                                  ? "Series you read, favorite or add to your servers show up here."
                                  : "Your servers' series show up here once they load. "
                                      + (Platform.isMac ? "A “!” in the sidebar marks a server with a problem."
                                                        : "Library shows which servers have a problem."),
                          systemImage: "house",
                          link: Platform.isMac ? down.map { server in
                              AnyView(NavigationLink("Show \(server.name)", value: ServerLibraryRoute(serverID: server.id)))
                          } : nil)
        }
    }

    @ViewBuilder
    private func rows(for kind: HomeRowKind) -> some View {
        switch kind {
        case .atAGlance:
            HomeGlanceRow()
        case .favorites:
            // Only Visible favorites: the rest stay in the Favorites tab.
            // In the profile's Favorites sort, as in Collection.
            let favorites = model.sortedFavorites.map(\.series).filter { model.showsOnHome($0) }
            if !favorites.isEmpty {
                let row = HomeRowCap.shelf(favorites, hasMore: false, limit: rowLimit)
                SeriesShelf(title: kind.title, series: row.shown, identifier: "favorites", showsServer: isMultiServer,
                            showsPlace: true, caption: macCaption(in: row.shown), onSeeAll: seeAll(kind, title: kind.title, if: row.seeAll))
                    // Every poster here is a favorite: no heart.
                    .environment(\.hidesFavoriteMark, true)
            }
        case .pickUpAgain:
            let waiting = model.pickUpAgainSeries
            if !waiting.isEmpty {
                let row = HomeRowCap.shelf(waiting, hasMore: false, limit: rowLimit)
                SeriesShelf(title: kind.title, series: row.shown, identifier: "pickUpAgain", showsServer: isMultiServer,
                            showsPlace: true, onRemove: { model.removeFromContinueReading($0.ref, row: kind) },
                            removesFrom: kind, caption: macCaption(in: row.shown), onSeeAll: seeAll(kind, title: kind.title, if: row.seeAll))
            }
        case .caughtUp:
            let caughtUp = model.caughtUpSeries
            if !caughtUp.isEmpty {
                let row = HomeRowCap.shelf(caughtUp, hasMore: false, limit: rowLimit)
                SeriesShelf(title: kind.title, series: row.shown, identifier: "caughtUp", showsServer: isMultiServer,
                            showsPlace: true, caption: macCaption(in: row.shown), onSeeAll: seeAll(kind, title: kind.title, if: row.seeAll))
            }
        case .continueReading, .recentlyUpdated, .newlyAdded:
            if let feed = kind.feed, mergesServers(kind) {
                let merged = HomeMerge.merge(currentSections.map { series(feed, in: $0) })
                if !merged.isEmpty {
                    let row = HomeRowCap.shelf(merged, hasMore: currentSections.contains { hasMore(feed, in: $0) },
                                               limit: rowLimit)
                    let onSeeAll = seeAll(kind, title: kind.title, if: row.seeAll)
                    if showsCards(feed) {
                        continueCards(title: kind.title, series: row.shown, identifier: feed.rawValue, onSeeAll: onSeeAll)
                    } else if Platform.isTV, feed == .continueReading, let first = row.shown.first {
                        // Apple TV: the first entry as the wide card, the
                        // rest as posters (look job 12).
                        SeriesShelf(title: kind.title, series: Array(row.shown.dropFirst()), identifier: feed.rawValue,
                                    showsServer: isMultiServer, showsPlace: true, onRemove: removeFromContinueReading,
                                    onSeeAll: onSeeAll, lead: AnyView(leadCard(first)))
                    } else {
                        SeriesShelf(title: kind.title, series: row.shown, identifier: feed.rawValue,
                                    showsServer: isMultiServer, showsPlace: true,
                                    onRemove: feed == .continueReading ? removeFromContinueReading : nil,
                                    caption: macCaption(in: row.shown, isContinue: feed == .continueReading),
                                    onShow: feed == .continueReading ? loadPlace : nil, onSeeAll: onSeeAll)
                    }
                }
            } else if let feed = kind.feed {
                ForEach(currentSections) { section in
                    let series = self.series(feed, in: section)
                    if !series.isEmpty {
                        let title = isMultiServer ? "\(kind.title) · \(section.server.name)" : kind.title
                        let identifier = "\(section.server.name).\(feed.rawValue)"
                        let row = HomeRowCap.shelf(series, hasMore: hasMore(feed, in: section), limit: rowLimit)
                        let onSeeAll = seeAll(kind, title: title, serverID: section.server.id, if: row.seeAll)
                        if showsCards(feed) {
                            continueCards(title: title, series: row.shown, identifier: identifier, onSeeAll: onSeeAll)
                        } else {
                            SeriesShelf(title: title, series: row.shown, identifier: identifier, showsPlace: true,
                                        onRemove: feed == .continueReading ? removeFromContinueReading : nil,
                                        caption: macCaption(in: row.shown, isContinue: feed == .continueReading),
                                        onShow: feed == .continueReading ? loadPlace : nil, onSeeAll: onSeeAll)
                        }
                    }
                }
            }
        }
    }

    /// The Mac's line under a cover: where he is in Continue Reading (blank until
    /// it's known), else the author. The server only where two have the title.
    private func macCaption(in row: [SeriesSummary], isContinue: Bool = false) -> ((SeriesSummary) -> String?)? {
        guard Platform.isMac else { return nil }
        return { [model] series in
            let server = row.hasTwin(of: series) ? model.state.server(series.ref.serverID)?.name : nil
            if isContinue, !model.asksPIN(toOpen: series),
               let detail = model.continueCards.detail(for: .init(profile: model.activeProfile.id, series: series.ref)) {
                return detail.filtered(by: model.releaseChoice(for: series.ref)).placeLine(server: server)
            }
            let line = isContinue ? nil : series.authorLine
            return [line, server].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }
    }

    /// Asked for a cover that comes on screen, and again only once Home's own
    /// reload says the series was read on (`needsPlace`); between those it
    /// follows what else loads the series (`noteSeriesDetail`).
    private var loadPlace: ((SeriesSummary) -> Void)? {
        #if targetEnvironment(macCatalyst)
        return { [model] series in
            let key = ContinueCardStore.Key(profile: model.activeProfile.id, series: series.ref)
            guard !model.asksPIN(toOpen: series), model.continueCards.needsPlace(series, for: key) else { return }
            Task { await model.continueCards.refresh(key) { try await model.peek(series.ref) } }
        }
        #else
        return nil
        #endif
    }

    /// Apple TV rows stop at 15 series and end with the See All tile;
    /// iPhone and iPad rows show everything they loaded (`HomeRowCap`).
    private var rowLimit: Int? { Platform.isTV ? HomeRowCap.tvLimit : nil }

    /// Whether the server has more of `feed` than its Home row holds.
    private func hasMore(_ feed: HomeFeed, in section: HomeServerSection) -> Bool {
        section.rows.first { $0.feed == feed }?.hasMore ?? false
    }

    /// Continue Reading drawn as cards (Customize Home > Continue Reading).
    private func showsCards(_ feed: HomeFeed) -> Bool {
        feed == .continueReading && model.continueReadingStyle == .card
    }

    /// Apple TV Home's first Continue Reading entry, as a card whose cover
    /// lines up with the posters beside it.
    private func leadCard(_ series: SeriesSummary) -> some View {
        ContinueReadingCard(series: series, width: ContinueCardMetrics.tvWidth, showsServer: isMultiServer,
                            onRemove: { removeFromContinueReading(series) },
                            onOpenSeries: { path.append(series) },
                            onResume: { route in
                                lastRead = route.series.ref
                                reader = route
                            })
            .padding(.top, -ContinueCardMetrics.padding)
    }

    private func continueCards(title: String, series: [SeriesSummary], identifier: String,
                               onSeeAll: (() -> Void)?) -> some View {
        // Continue Reading is always one row for every server, so cards
        // name their server whenever there is more than one.
        ContinueReadingCards(title: title, series: series, identifier: identifier, showsServer: isMultiServer,
                             onRemove: removeFromContinueReading,
                             onOpenSeries: { path.append($0) },
                             onResume: { route in
                                 lastRead = route.series.ref
                                 reader = route
                             },
                             onSeeAll: onSeeAll)
    }

    /// A row's See All: pushes the row as a grid. Nil, so the row has no
    /// See All, when `shows` is false: the row already shows every series
    /// (John, 2026-12-08).
    private func seeAll(_ kind: HomeRowKind, title: String, serverID: UUID? = nil,
                        if shows: Bool) -> (() -> Void)? {
        #if targetEnvironment(macCatalyst)
        // Its own page has more to do with it. Not History for Continue Reading: it
        // lacks what was read elsewhere, or before it was cleared.
        if kind == .favorites {
            return {
                MacPages.shared.cameFromHome = true
                ShortcutRouter.shared.send(.open(.favorites))
            }
        }
        #endif
        guard shows else { return nil }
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
            // A line about reading, not series: "Nothing here yet" still
            // explains an empty Home.
            case .atAGlance: return false
            case .favorites: return !model.favorites.isEmpty
            case .pickUpAgain: return !model.pickUpAgainSeries.isEmpty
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

/// Home's rows, top to bottom. Apple TV builds every row at once in a
/// plain stack: after a slow first load, a lazy stack built only the rows
/// that fit on screen and never the ones below, so Down from the second
/// row reached nothing, and the rest showed up only at the next reload
/// (John, 2026-12-09). Home has about five rows, and each row's posters
/// stay lazy (`SeriesShelf`). iPhone and iPad keep the lazy stack.
private struct HomeRowStack<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: 40) { content }
        #else
        ShelfStack(spacing: Space.xl) { content }
            .padding(.top, Platform.isMac ? Space.s : 0) // as far under the title as other pages
        #endif
    }
}

#if targetEnvironment(macCatalyst)
/// Which of Home's rows a heading is for; nil on other pages.
struct MacHomeRow {
    let kind: HomeRowKind
    let customize: () -> Void
}

extension EnvironmentValues {
    @Entry var macHomeRow: MacHomeRow?
}

/// A right-click on a row's heading.
struct MacHomeRowMenu: ViewModifier {
    let seeAll: (() -> Void)?
    @Environment(\.macHomeRow) private var row
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if let row {
            content.contextMenu {
                if let seeAll { Button("See All", action: seeAll) }
                Button("Hide \(row.kind.title)") {
                    let kind = row.kind
                    model.updateBrowse { $0.home.setHidden(kind, true) }
                    model.offerUndo("Hid \(kind.title)", as: "Hide Row", while: { [model] in model.homeLayout.isHidden(kind) }) { [model] in model.updateBrowse { $0.home.setHidden(kind, false) } }
                }
                Button("Customize Home…", action: row.customize)
            }
        } else {
            content
        }
    }
}
#endif
