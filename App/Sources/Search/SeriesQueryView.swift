import SwiftUI
import MangaCore

/// What a tapped genre or tag on a series page opens (John, 2026-11-29),
/// and a tapped title or author's Search in App (`.search`), on top of the
/// series page so Back returns to it. Every platform: Apple TV since
/// 2026-12-01 (Back from the Search tab closed the app), iPhone and iPad
/// since 2026-12-04 (they used to switch to the Search tab, John).
enum SeriesQuery: Hashable, Identifiable {
    /// Every series with this genre or tag on one server.
    case genre(String, serverID: UUID)
    /// Every server's search for a title or an author, best match first.
    case search(String)
    /// Every server's series with this genre or tag, a shelf per server
    /// (a genre or tag picked from Search's suggestions).
    case tag(String)
    /// Every server's series with this publication status, publisher or
    /// format, a shelf per server (Browse > Status, Publishers, Format);
    /// or first released in these years, or in this language.
    case status(PublicationStatus)
    case publisher(String)
    case format(ContentFormat)
    case years(ClosedRange<Int>)
    /// Its name, and the codes the servers use for it.
    case language(String, codes: Set<String>)

    var id: Self { self }

    /// The library filter a Status, Publisher, Format, Year or Language page asks each
    /// server for, the support it needs, and what it's called in "Your
    /// servers can't filter by …". Only servers with that support are
    /// asked: one without would list everything.
    var serverFilter: (filter: LibraryFilter, needs: LibraryFilterSupport, noun: String)? {
        var filter = LibraryFilter()
        switch self {
        case .status(let status):
            filter.statuses = [status]
            return (filter, .status, "status")
        case .publisher(let name):
            filter.publishers = [name]
            return (filter, .publishers, "publisher")
        case .format(let format):
            filter.formats = [format]
            return (filter, .formats, "format")
        case .years(let years):
            filter.years = years
            return (filter, .years, "year")
        case .language(_, let codes):
            filter.languages = codes
            return (filter, .languages, "language")
        case .genre, .search, .tag:
            return nil
        }
    }

    /// A genre, tag, year or language page: it has Sort and Filter (`FacetOptionsBar`).
    var isFacet: Bool {
        switch self {
        case .genre, .tag, .years, .language: return true
        case .search, .status, .publisher, .format: return false
        }
    }

    /// Results from every server, a shelf per server like the Search tab.
    var isShelvedByServer: Bool {
        switch self {
        case .genre: return false
        case .search, .tag, .status, .publisher, .format, .years, .language: return true
        }
    }

    var title: String {
        switch self {
        case .genre(let text, _), .tag(let text): return text
        case .status(let status): return status.title
        case .publisher(let name): return name
        case .format(let format): return format.browseTitle
        case .years(let years):
            if years.count == 1 { return String(years.lowerBound) }
            return years.lowerBound > 1 ? "\(years.lowerBound)s" : "Before \(years.upperBound + 1)"
        case .language(let name, _): return name
        #if os(iOS)
        // In quotes, so a title search's bar doesn't read as the series
        // page itself (the series name alone did, 2026-12-04).
        case .search(let text): return "“\(text)”"
        #else
        case .search(let text): return text
        #endif
        }
    }
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// Pushes a `SeriesQuery` onto the enclosing NavigationStack's path,
    /// set by every tab stack (`seriesNavigation(path:)`). An item-based
    /// destination (`navigationDestination(item:)`) can't be used: a
    /// poster in the results pushes a value onto the path, and SwiftUI
    /// keeps the item page on top of it, so the series opened and the
    /// results came straight back while the pushes piled up underneath
    /// (John, 2026-12-03).
    @Entry var openSeriesQuery: ((SeriesQuery) -> Void)? = nil
    /// Pushes a server's library page the same way (the series page's
    /// location line).
    @Entry var openServerLibrary: ((ServerLibraryRoute) -> Void)? = nil
    #if targetEnvironment(macCatalyst)
    /// Pushes a series' page, from the menu of a reading list's row.
    @Entry var openSeries: ((SeriesSummary) -> Void)? = nil
    #endif
}

/// A server's library page, opened on one of its libraries (the series
/// page's location line, John 2026-12-05).
struct ServerLibraryRoute: Hashable {
    var serverID: UUID
    /// The library or category's id or name; nil or unknown opens the first.
    var category: String?
}

/// `ServerLibraryRoute`'s page: the server as it is now. Once the server is
/// removed (its library's "…" menu opens its settings) the page closes.
struct ServerLibraryRoutePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let route: ServerLibraryRoute

    var body: some View {
        if let server = model.state.server(route.serverID) {
            ServerLibraryView(server: server, initialCategory: route.category, largeTitle: Platform.isMac, isPushed: true)
        } else {
            Color.clear.onAppear { dismiss() }
        }
    }
}

extension View {
    /// Registers series detail and a series page's tag and search results
    /// as value destinations of the NavigationStack on `path`. Put it on
    /// the stack's root view.
    /// `keepsDetails`: on the Mac the details stay beside its covers with none
    /// selected too.
    func seriesNavigation(path: Binding<NavigationPath>, keepsDetails: Bool = false) -> some View {
        let open: (SeriesQuery) -> Void = { path.wrappedValue.append($0) }
        let openLibrary: (ServerLibraryRoute) -> Void = { path.wrappedValue.append($0) }
        // Set on each destination too: a pushed page doesn't always get
        // the environment of the root it was registered on.
        return navigationDestination(for: SeriesSummary.self) {
            SeriesDetailView(series: $0)
                #if targetEnvironment(macCatalyst)
                // Not the covers' page it came from.
                .environment(\.macSeriesPage, nil)
                .modifier(MacOwnSearch())
                #endif
                .environment(\.openSeriesQuery, open)
                .environment(\.openServerLibrary, openLibrary)
        }
        .navigationDestination(for: SeriesQuery.self) {
            SeriesQueryView(query: $0)
                #if targetEnvironment(macCatalyst)
                .macSeriesPage()
                #endif
                .environment(\.openSeriesQuery, open)
                .environment(\.openServerLibrary, openLibrary)
        }
        .navigationDestination(for: ServerLibraryRoute.self) {
            ServerLibraryRoutePage(route: $0)
                #if targetEnvironment(macCatalyst)
                .macSeriesPage()
                #endif
                .environment(\.openSeriesQuery, open)
                .environment(\.openServerLibrary, openLibrary)
        }
        .navigationDestination(for: BrowsePage.self) {
            BrowseListView(page: $0)
                #if targetEnvironment(macCatalyst)
                .environment(\.macSeriesPage, nil)
                .environment(\.macDetails, nil)
                #endif
                .environment(\.openSeriesQuery, open)
        }
        #if targetEnvironment(macCatalyst)
        // On every stack: the main window's first change of page keeps what the
        // one before had registered.
        .navigationDestination(for: ServerCollection.self) {
            MacServerListPage(list: $0)
                .environment(\.openSeries) { path.wrappedValue.append($0) }
                .environment(\.openSeriesQuery, open)
                .environment(\.openServerLibrary, openLibrary)
        }
        .macSeriesPage(keepsDetails: keepsDetails)
        .background { MacFirstPage().accessibilityHidden(true) }
        #endif
        .environment(\.openSeriesQuery, open)
        .environment(\.openServerLibrary, openLibrary)
        #if targetEnvironment(macCatalyst)
        .modifier(OpensAskedSeries(path: path))
        #endif
    }
}

/// Every series with a genre or tag on one server, as a grid in the
/// profile's layout; or a search's results, a shelf per server like the
/// Search tab.
struct SeriesQueryView: View {
    @Environment(AppModel.self) private var model
    let query: SeriesQuery

    @State private var results: [ServerSearchResults] = []
    @State private var loaded = false
    /// A genre or tag page's order and filter, from Library Defaults until
    /// changed here (for this page only).
    @State private var sort: LibrarySort?
    @State private var filter: LibraryFilter?
    @State private var also: Set<String> = []
    @State private var without: Set<String> = []
    @State private var genreChoices: [String] = []
    @State private var listDraft: SmartListDraft?
    @State private var listNote: String?
    @State private var narrowCache = GenreRefCache()
    /// Servers a Status, Publisher, Format, Year or Language page asked (those that can
    /// filter by it).
    @State private var filterServerCount: Int?
    #if os(tvOS)
    /// The first result takes focus once the results are in, so Back goes
    /// back a page instead of leaving the app from the tab bar (John,
    /// 2026-12-03). Only once: coming back from a series keeps focus on
    /// the poster that opened it.
    @FocusState private var focused: SeriesRef?
    @State private var focusedFirst = false
    #endif

    var body: some View {
        ScrollView(.vertical) {
            ShelfStack(spacing: platformValue(tv: 40, touch: Space.xl)) {
                #if os(tvOS)
                // tvOS pushed pages have no navigation title.
                Text(heading)
                    .font(AppFont.ui(.title3, weight: .bold))
                    .fullTextWraps(2)
                    .accessibilityIdentifier("seriesQuery.title")
                #endif
                if query.isFacet {
                    #if os(tvOS)
                    facetOptions
                    #endif
                    if results.contains(where: \.narrowedPartly) {
                        Text("Also Has and Without used the first \(GenreSearch.narrowLimit) series of each genre.")
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("facet.narrowedPartly")
                    }
                    SmartListSavedNote(note: listNote)
                }
                content
            }
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            .backScrollsToTop()
            .readableButtons()
        }
        .screenMargins()
        .browseBar(query.title, titled: true, actionCount: query.isFacet ? 2 : 0, showsActions: query.isFacet) {
            facetOptions
        }
        .accessibilityIdentifier("seriesQuery")
        .task(id: "\(model.contentKey)|\(query.title)|\(pageSort.rawValue)|\(pageFilter.key)|\(also.sorted())|\(without.sorted())") {
            await run()
        }
        .task(id: model.contentKey) {
            guard query.isFacet, query.serverFilter == nil else { return }
            let found = await model.browseFacets()
            guard !Task.isCancelled else { return }
            genreChoices = found.filter { $0.kind != .tag }.map(\.name)
        }
        .modifier(SaveSmartListPrompt(draft: $listDraft, note: $listNote))
    }

    private var facetOptions: some View {
        FacetOptionsBar(sort: Binding(get: { pageSort }, set: { sort = $0 }),
                        filter: Binding(get: { pageFilter }, set: { filter = $0 }),
                        defaults: facetDefaults, also: $also, without: $without,
                        genres: genreChoices.filter { $0 != query.title },
                        saveAsSmartList: query.serverFilter != nil ? nil : { listDraft = smartListDraft })
    }

    @ViewBuilder
    private var content: some View {
        if !loaded {
            ProgressView().frame(maxWidth: .infinity).padding(80)
                .emptyStateFocus()
        } else if results.allSatisfy({ $0.series.isEmpty && $0.errorMessage == nil }) {
            Group {
                switch query {
                case .genre:
                    BrowseMessage(title: "No series", message: "Nothing on this server has “\(query.title)”.",
                                  systemImage: "magnifyingglass")
                case .tag:
                    BrowseMessage(title: "No series", message: "Nothing on your servers has “\(query.title)”.",
                                  systemImage: "magnifyingglass")
                case .search:
                    BrowseMessage(title: "No results", message: "Nothing matched “\(query.title)” on your servers.",
                                  systemImage: "magnifyingglass")
                case .status, .publisher, .format, .years, .language:
                    BrowseMessage(title: "No series",
                                  message: filterServerCount == 0
                                      ? "Your servers can't filter by \(query.serverFilter?.noun ?? "this")."
                                      : "Nothing on your servers matches “\(query.title)”.",
                                  systemImage: "magnifyingglass")
                }
            }
            .emptyStateFocus()
        } else if query.isFacet && model.searchPreferences.mergesServers && results.count > 1 {
            // Settings > Search > Results: Merged, one grid in the page's order.
            SeriesGrid(series: pageSort.ordered(results.flatMap(\.series)), showsServer: true, focus: resultFocus)
                .accessibilityIdentifier("search.merged")
            ForEach(results.filter { $0.errorMessage != nil }) { group in
                Text("\(group.server.name): \(group.errorMessage ?? "")").font(AppFont.ui(.callout)).foregroundStyle(.secondary)
            }
        } else if query.isShelvedByServer {
            ForEach(results) { group in
                if let error = group.errorMessage {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.server.name).font(AppFont.ui(.headline)).foregroundStyle(.secondary)
                        Text(error).font(AppFont.ui(.callout)).foregroundStyle(.secondary)
                    }
                } else if !group.series.isEmpty {
                    #if targetEnvironment(macCatalyst)
                    MacServerResults(server: group.server.name, series: group.series, showsAll: true)
                    #else
                    SeriesShelf(title: "\(group.server.name) (\(group.series.count))", series: group.series,
                                identifier: "search.\(group.server.name)", focus: resultFocus)
                    #endif
                }
            }
        } else {
            ForEach(results) { group in
                if let error = group.errorMessage {
                    BrowseMessage(title: "Couldn't load \(group.server.name)", message: error,
                                  systemImage: "exclamationmark.triangle")
                } else {
                    SeriesGrid(series: group.series, focus: resultFocus)
                }
            }
        }
    }

    /// Library Defaults' sort (when a Browse page offers it) and its status
    /// and read filter: the global default for genre and tag pages.
    private var facetDefaults: (sort: LibrarySort, filter: LibraryFilter) {
        let defaults = model.libraryDefaults
        return (LibrarySort.browseFields.contains(defaults.sort.field) ? defaults.sort : .titleAscending, defaults.filter)
    }

    private var pageSort: LibrarySort { sort ?? facetDefaults.sort }

    private var smartListDraft: SmartListDraft {
        var server: String?
        if case .genre(_, let id) = query, model.servers.count > 1 { server = model.state.server(id)?.name }
        return SmartListDraft(name: query.title, rules: .browsePage(including: [query.title] + also.sorted(),
                                                                    excluding: without.sorted(), server: server))
    }
    private var pageFilter: LibraryFilter { filter ?? facetDefaults.filter }

    private var resultFocus: FocusState<SeriesRef?>.Binding? {
        #if os(tvOS)
        $focused
        #else
        nil
        #endif
    }

    #if os(tvOS)
    /// Moves focus to the first result, once, after the grid has laid out.
    private func focusFirstResult() async {
        guard !focusedFirst,
              let first = results.first(where: { $0.errorMessage == nil && !$0.series.isEmpty })?.series.first
        else { return }
        focusedFirst = true
        // tvOS drops a focus change made in the pass the posters appear.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled else { return }
        focused = first.ref
    }

    /// "Tag · Server", or "Results for “…”".
    private var heading: String {
        switch query {
        case .genre(let name, let serverID):
            let server = model.servers.first(where: { $0.id == serverID })?.name
            return server.map { "\(name) · \($0)" } ?? name
        case .search(let text):
            return "Results for “\(text)”"
        case .tag(let name):
            return name
        case .status, .publisher, .format, .years, .language:
            return query.title
        }
    }
    #endif

    private func run() async {
        switch query {
        case .genre(let name, let serverID):
            guard let server = model.servers.first(where: { $0.id == serverID }) else {
                results = []
                loaded = true
                return
            }
            let found = await GenreSearch.facet(name, on: model.client(for: server), also: also, without: without,
                                                filter: pageFilter, sort: pageSort, cache: narrowCache)
            guard !Task.isCancelled else { return }
            results = [found]
        case .search(let text):
            guard let q = CrossServerSearch.normalize(text) else {
                results = []
                loaded = true
                return
            }
            let found = await CrossServerSearch.run(q, on: model.servers.map { model.client(for: $0) })
            guard !Task.isCancelled else { return }
            results = found
        case .tag(let name):
            // Servers that can filter by genre or tag; the rest would only
            // give a text search, which isn't what a tag means.
            let clients = model.servers.map { model.client(for: $0) }
            let filtering = clients.filter { $0.libraryFilterSupport.contains(.genres) }
            let (filter, sort, also, without, cache) = (pageFilter, pageSort, also, without, narrowCache)
            let found = await withTaskGroup(of: (Int, ServerSearchResults).self) { group in
                for (index, client) in (filtering.isEmpty ? clients : filtering).enumerated() {
                    group.addTask {
                        (index, await GenreSearch.facet(name, on: client, also: also, without: without,
                                                        filter: filter, sort: sort, cache: cache))
                    }
                }
                var out: [(Int, ServerSearchResults)] = []
                for await item in group { out.append(item) }
                return out.sorted { $0.0 < $1.0 }.map(\.1)
            }
            guard !Task.isCancelled else { return }
            results = found.filter { !$0.series.isEmpty || $0.errorMessage != nil }
        case .status, .publisher, .format, .years, .language:
            guard let asked = query.serverFilter else { return }
            var wanted = asked.filter
            if query.isFacet {
                wanted.statuses = pageFilter.statuses
                wanted.readProgress = pageFilter.readProgress
            }
            let filter = wanted, sort = query.isFacet ? pageSort : .titleAscending
            let clients = model.servers.map { model.client(for: $0) }.filter { $0.libraryFilterSupport.contains(asked.needs) }
            filterServerCount = clients.count
            let found = await withTaskGroup(of: (Int, ServerSearchResults).self) { group in
                for (index, client) in clients.enumerated() {
                    group.addTask { (index, await GenreSearch.run(filter: filter, on: client, sort: sort)) }
                }
                var out: [(Int, ServerSearchResults)] = []
                for await item in group { out.append(item) }
                return out.sorted { $0.0 < $1.0 }.map(\.1)
            }
            guard !Task.isCancelled else { return }
            results = found.filter { !$0.series.isEmpty || $0.errorMessage != nil }
        }
        loaded = true
        #if os(tvOS)
        await focusFirstResult()
        #endif
    }
}
