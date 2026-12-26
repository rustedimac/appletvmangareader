import SwiftUI
import MangaCore

/// A Home row opened with its header's See All (John, 2026-12-06: "when i
/// see Newly added items, i'd like to simply tap on a button and browse
/// faster by scrolling through the grid").
struct HomeRowGridRoute: Hashable {
    var kind: HomeRowKind
    /// A per-server row's server; nil for a merged row or a row kept on
    /// the device (Favorites, Up to Date).
    var serverID: UUID?
    /// The row's title, as its header shows it.
    var title: String
}

extension AppModel {
    /// What Home's rows show for `feed`: one list per loaded server, in
    /// Home's order, Continue Reading without the series taken off it.
    func homeFeedLists(_ feed: HomeFeed) -> [(section: HomeServerSection, series: [SeriesSummary])] {
        home.sections(for: contentKey).map { section in
            let series = section.rows.first { $0.feed == feed }?.series ?? []
            return (section, feed == .continueReading ? filterContinueReading(series) : series)
        }
    }
}

/// A Home row as a full-screen poster grid in the profile's poster size
/// (Customize Home), with the server and library under each title as on
/// Home, or as a list: the switch in the top right corner picks one and
/// every See All remembers it (`HomeLayout.seeAllLayout`; John,
/// 2026-12-08: "there's enough space on the top right corner for
/// grid/list switch button"). It shows the row's series at once, then asks each
/// server for more of the same feed (`HomeRowGrid`), so the grid holds far
/// more than the row. The same content rules as Home apply: the servers'
/// feeds come through the profile's content filter, so Hidden, Not on Home
/// and blurred series stay out, and Favorites leaves out blurred ones.
struct HomeRowGridView: View {
    @Environment(AppModel.self) private var model
    let route: HomeRowGridRoute

    /// The longer list once the servers answered, for `loadedKey`.
    @State private var loaded: [SeriesSummary] = []
    @State private var loadedKey: String?
    @State private var isLoadingMore = false
    #if os(tvOS)
    /// The first poster takes focus once, so Back goes back to Home
    /// instead of leaving from the tab bar; coming back from a series
    /// keeps focus on the poster that opened it.
    @FocusState private var focused: SeriesRef?
    @State private var focusedFirst = false
    #endif

    var body: some View {
        // The proxy lets an Up or Down press keep the next rows built
        // (`GridFocusFollower`).
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.l)) {
                    #if os(tvOS)
                    // tvOS pushed pages have no navigation title: the title,
                    // with the layout switch on the right margin.
                    HStack(alignment: .center, spacing: Space.l) {
                        Text(route.title)
                            .font(AppFont.ui(.title3, weight: .bold))
                            .fullTextWraps(2)
                            .accessibilityIdentifier("homeGrid.title")
                        Spacer(minLength: 0)
                        layoutSwitch
                    }
                    // Up from any poster of the first row reaches the switch,
                    // not only from the poster under it.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tvFocusSection()
                    #endif
                    content(proxy)
                }
                .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
                .backScrollsToTop()
            }
            // On the scroll view itself: after the bar's modifiers SwiftUI
            // also gave it to a container beside the scroll view, two elements.
            .accessibilityIdentifier("homeGrid.\(route.kind.rawValue)")
        }
        .screenMargins()
        .browseBar(route.title, titled: true, actionCount: 1) { layoutSwitch }
        .task(id: model.contentKey) { await loadMore() }
    }

    @ViewBuilder
    private func content(_ proxy: ScrollViewProxy) -> some View {
        let series = self.series
        if series.isEmpty, isLoadingMore {
            ProgressView().frame(maxWidth: .infinity).padding(80)
                .emptyStateFocus()
        } else if series.isEmpty {
            BrowseMessage(title: "Nothing here", message: "This row has no series right now.", systemImage: "tray")
                .emptyStateFocus()
        } else {
            SeriesGrid(series: series, showsServer: showsServer, focus: gridFocus, showsPlace: true,
                       display: layout == .list ? .list : model.gridDensity, scrollProxy: proxy)
                // Favorites' See All: every poster is one, no heart.
                .environment(\.hidesFavoriteMark, route.kind == .favorites)
            if isLoadingMore {
                ProgressView().frame(maxWidth: .infinity).padding(Space.l)
                    .accessibilityIdentifier("homeGrid.loading")
            }
        }
    }

    private var layout: HomeGridLayout { model.homeLayout.seeAllLayout }

    /// Grid or list. The icon shows the layout a tap switches to, like
    /// Files and Photos; the value says the one on screen.
    private var layoutSwitch: some View {
        let next: HomeGridLayout = layout == .grid ? .list : .grid
        return Button {
            model.updateBrowse { $0.home.seeAllLayout = next }
        } label: {
            #if os(tvOS)
            Image(panelName: next.symbolName)
                .font(AppFont.ui(.body, weight: .semibold))
                .frame(width: LibraryLayout.optionIcon, height: LibraryLayout.optionIcon)
            #else
            Label("Show as \(next.title)", panelImage: next.symbolName)
            #endif
        }
        .accessibilityLabel("Show as \(next.title)")
        .accessibilityValue(layout.title)
        .accessibilityIdentifier("homeGrid.layout")
    }

    private var gridFocus: FocusState<SeriesRef?>.Binding? {
        #if os(tvOS)
        $focused
        #else
        nil
        #endif
    }

    /// Server names under the titles when the grid mixes servers.
    private var showsServer: Bool { model.servers.count > 1 && route.serverID == nil }

    /// The longer list when it's in, else what the Home row shows now.
    private var series: [SeriesSummary] {
        if route.kind.feed != nil, loadedKey == model.contentKey { return loaded }
        return homeSeries
    }

    /// What the Home row shows (HomeView's rows).
    private var homeSeries: [SeriesSummary] {
        switch route.kind {
        case .atAGlance:
            return []
        case .favorites:
            return model.favorites.map(\.series).filter { model.showsOnHome($0) }
        case .pickUpAgain:
            return model.pickUpAgainSeries
        case .caughtUp:
            return model.caughtUpSeries
        case .continueReading, .recentlyUpdated, .newlyAdded:
            guard let feed = route.kind.feed else { return [] }
            let lists = model.homeFeedLists(feed).filter { route.serverID == nil || $0.section.server.id == route.serverID }
            return route.serverID == nil ? HomeMerge.merge(lists.map(\.series)) : lists.first?.series ?? []
        }
    }

    /// Asks every server on the row for more of its feed. Servers Home
    /// couldn't reach are left out, so a down server doesn't hold the grid.
    private func loadMore() async {
        focusFirstSoon()
        defer { focusFirstSoon() }
        guard let feed = route.kind.feed else { return }
        let key = model.contentKey
        let lists = model.homeFeedLists(feed).filter {
            (route.serverID == nil || $0.section.server.id == route.serverID) && $0.section.issue == nil
        }
        guard !lists.isEmpty else { return }
        isLoadingMore = true
        defer { isLoadingMore = false }
        let sources = lists.map { model.homeSource(for: $0.section.server) }
        let fetched = await HomeRowGrid.load(feed, from: sources)
        guard !Task.isCancelled, key == model.contentKey else { return }
        var combined = HomeRowGrid.combine(loaded: fetched, home: lists.map(\.series))
        if feed == .continueReading { combined = combined.map { model.filterContinueReading($0) } }
        loaded = route.serverID == nil ? HomeMerge.merge(combined) : combined.first ?? []
        loadedKey = key
    }

    private func focusFirstSoon() {
        #if os(tvOS)
        guard !focusedFirst, let first = series.first else { return }
        focusedFirst = true
        Task {
            // tvOS drops a focus change made in the pass the posters appear.
            try? await Task.sleep(for: .milliseconds(150))
            if focused == nil { focused = first.ref }
        }
        #endif
    }
}

extension HomeGridLayout {
    /// The switch's icon for this layout.
    var symbolName: String {
        switch self {
        case .grid: return "square.grid.2x2"
        case .list: return "list.bullet"
        }
    }
}
