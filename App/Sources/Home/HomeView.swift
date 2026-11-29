import SwiftUI
import MangaCore

/// Home rows in the profile's order (`HomeLayout`): Continue Reading,
/// Favorites, Recently Updated, Newly Added and Caught Up by default.
/// Server feeds are merged into one row each across servers (`HomeMerge`),
/// or get one row per server if the profile picked that. Each server's
/// rows show as soon as that server answers. Rows can be reordered or
/// hidden in "Customize Home", and long-pressing a Continue Reading poster
/// removes it from that row.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()

    enum Route: Hashable { case customize }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView(.vertical) {
                LazyVStack(alignment: .leading, spacing: platformValue(tv: 40, touch: Space.xl)) {
                    content
                    #if os(tvOS)
                    NavigationLink(value: Route.customize) {
                        Label("Customize Home", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("home.customize")
                    // Down from any poster in the last row reaches it.
                    .centeredFocusRow()
                    .padding(.top, 20)
                    #endif
                }
                .padding(.bottom, 60)
            }
            .screenMargins()
            .browseBar("Home") {
                // iPhone/iPad: in the bar instead of at the end of Home.
                NavigationLink(value: Route.customize) {
                    Label("Customize Home", systemImage: "slider.horizontal.3")
                }
                .accessibilityIdentifier("home.customize")
                if model.state.profiles.count > 1 && !model.isGuest {
                    Button {
                        model.isPickingProfile = true
                    } label: {
                        ProfileAvatarView(profile: model.activeProfile, size: Size.barAvatar)
                    }
                    .accessibilityLabel("Switch Profile, \(model.activeProfile.name)")
                    .accessibilityIdentifier("home.switchProfile")
                }
            }
            .seriesNavigation()
            .navigationDestination(for: Route.self) { _ in BrowseSettingsView() }
        }
        .resetsNavigationWhenLeft(path: $path)
        // Runs on every appear too, so coming back from another tab (after
        // reading from Library, or changing servers in Settings) reloads.
        .task(id: model.contentKey) { await reload() }
        .onChange(of: path.isEmpty) { _, isEmpty in
            // Back on Home after reading: progress and rows may have changed.
            if isEmpty { Task { await reload() } }
        }
    }

    private var isMultiServer: Bool { model.servers.count > 1 }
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
        ForEach(currentSections.filter { $0.errorMessage != nil }) { section in
            if section.errorMessage == MangaError.missingCredential.errorDescription {
                // Not a network problem: this profile hasn't signed in here yet.
                BrowseMessage(title: "\(model.activeProfile.name) isn't signed in to \(section.server.name)",
                              message: "Add a login for this profile in Settings → Servers → \(section.server.name).",
                              systemImage: "person.crop.circle.badge.exclamationmark")
            } else {
                BrowseMessage(title: "Couldn't reach \(section.server.name)", message: section.errorMessage ?? "",
                              systemImage: "wifi.exclamationmark") { Task { await reload() } }
            }
        }
        ForEach(model.homeLayout.visibleRows) { kind in
            rows(for: kind)
        }
        if isLoading {
            ProgressView().frame(maxWidth: .infinity).padding(80)
        } else if !model.servers.isEmpty && !hasAnyRow {
            BrowseMessage(title: "Nothing here yet",
                          message: model.homeLayout.visibleRows.isEmpty
                              ? "Every Home row is hidden. Choose Customize Home to bring them back."
                              : "Series you read, favorite or add to your servers show up here.",
                          systemImage: "house")
        }
    }

    @ViewBuilder
    private func rows(for kind: HomeRowKind) -> some View {
        switch kind {
        case .favorites:
            let favorites = model.favorites.map(\.series)
            if !favorites.isEmpty {
                SeriesShelf(title: kind.title, series: favorites, identifier: "favorites", showsServer: isMultiServer)
            }
        case .caughtUp:
            let caughtUp = model.caughtUpSeries
            if !caughtUp.isEmpty {
                SeriesShelf(title: kind.title, series: caughtUp, identifier: "caughtUp", showsServer: isMultiServer)
            }
        case .continueReading, .recentlyUpdated, .newlyAdded:
            if let feed = kind.feed, mergesServers {
                let merged = HomeMerge.merge(currentSections.map { series(feed, in: $0) })
                if !merged.isEmpty {
                    SeriesShelf(title: kind.title, series: merged, identifier: feed.rawValue,
                                showsServer: isMultiServer,
                                onRemove: feed == .continueReading ? removeFromContinueReading : nil)
                }
            } else if let feed = kind.feed {
                ForEach(currentSections) { section in
                    let series = self.series(feed, in: section)
                    if !series.isEmpty {
                        SeriesShelf(title: isMultiServer ? "\(kind.title) · \(section.server.name)" : kind.title,
                                    series: series,
                                    identifier: "\(section.server.name).\(feed.rawValue)",
                                    onRemove: feed == .continueReading ? removeFromContinueReading : nil)
                    }
                }
            }
        }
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

    /// Loads every server in parallel and shows each one's rows as soon
    /// as they arrive, so a slow or offline server doesn't hold up the
    /// others. Until a server answers, its rows from the last load stay
    /// (same servers, libraries and logins only).
    private func reload() async {
        let key = model.contentKey
        let servers = model.servers
        var reload = model.home.beginReload(key: key, order: servers.map(\.id))
        // Queued progress goes up first so Continue Reading is current.
        await model.syncPendingProgress()
        guard !Task.isCancelled, model.home.isCurrent(reload) else { return }
        // Filtered clients cache the hidden ids, so the feeds reuse them.
        await model.refreshHiddenSeries()
        guard !Task.isCancelled, model.home.isCurrent(reload) else { return }
        let sources = servers.map { server in
            let syncs = model.syncsProgress(to: server.id)
            return HomeSource(server: model.client(for: server), includeContinueReading: syncs,
                              localContinueReading: syncs ? [] : model.localContinueReading(for: server))
        }
        for await (_, section) in HomeLoader.each(sources) {
            guard !Task.isCancelled, model.home.isCurrent(reload) else { return }
            model.home.receive(section, in: &reload)
        }
        guard !Task.isCancelled, model.home.isCurrent(reload) else { return }
        model.home.finish(reload)
        // The Top Shelf's Continue Reading includes the servers' rows.
        model.scheduleTopShelf()
        // A Caught Up series that shows up with unread chapters isn't anymore.
        model.pruneCaughtUp(seenIn: model.home.sections.flatMap { $0.rows.flatMap(\.series) })
    }
}
