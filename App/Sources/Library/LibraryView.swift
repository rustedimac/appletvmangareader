import SwiftUI
import MangaCore

/// Server → categories (Kavita libraries, Suwayomi categories) → poster
/// grid. With one server the server list is skipped. Servers with reading
/// lists, collections or smart filters get a button for each in the
/// category bar (`ServerCollectionsView`).
struct LibraryView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            Group {
                if model.servers.isEmpty {
                    BrowseMessage(title: "No servers yet",
                                  message: "Add a Kavita or Suwayomi server in Settings to browse its library.",
                                  systemImage: "server.rack")
                        .screenMargins()
                } else if model.servers.count == 1, let server = model.servers.first {
                    // Has its own margins (it's also pushed on its own).
                    ServerLibraryView(server: server)
                } else {
                    // Margins from its readable column.
                    ServerListView(servers: model.servers)
                }
            }
            // The pushed value is a snapshot; show the server as it is now,
            // so an edit in Settings (address, login) applies right away.
            .navigationDestination(for: ServerConfig.self) { ServerLibraryView(server: model.state.server($0.id) ?? $0) }
            .browseBar("Library")
            .seriesNavigation()
        }
        .resetsNavigationWhenLeft()
    }
}

private struct ServerListView: View {
    @Environment(AppModel.self) private var model
    let servers: [ServerConfig]

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 20, touch: Space.s)) {
                RowCardHeader("Servers")
                RowCard(tvSpacing: 20, separatorLeading: Size.icon + Space.m) {
                    ForEach(servers) { server in
                        NavigationLink(value: server) {
                            row(server)
                        }
                        .listRowButtonStyle()
                        .accessibilityIdentifier("library.server.\(server.name)")
                        .accessibilityValue([model.serverIssue(for: server)?.title, model.serverCaption(server)]
                            .compactMap { $0 }.joined(separator: ", "))
                        // Counts load behind the list (`LibraryStatsStore`).
                        .task(id: model.libraryStatsKey(for: server)) { model.refreshLibraryStats(for: server) }
                    }
                }
            }
            .tvPadding(.all, 40)
            #if os(iOS)
            .padding(.vertical, Space.l)
            #endif
            .frame(maxWidth: .infinity)
        }
        .readableScrollColumn()
        .groupedPageBackground()
    }

    private func row(_ server: ServerConfig) -> some View {
        #if os(tvOS)
        HStack(spacing: 24) {
            Image(systemName: server.kind.symbolName)
                .frame(width: 50)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: Space.s) {
                    Text(server.name).lineLimit(1)
                    ServerScopeBadge(server: server)
                }
                Text(model.serverCaption(server))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let issue = model.serverIssue(for: server) { ServerIssueLabel(issue: issue) }
            }
            Spacer()
            Image(systemName: "chevron.right").foregroundStyle(.secondary) // row-ok: the TV layout
        }
        .frame(maxWidth: 1000)
        #else
        // Like a Settings row: tinted icon, primary title, secondary
        // subtitle, chevron.
        HStack(spacing: Space.m) {
            Image(systemName: server.kind.symbolName)
                .foregroundStyle(Color.accentColor)
                .frame(width: Size.icon)
            VStack(alignment: .leading, spacing: Space.xxs) {
                HStack(spacing: Space.s) {
                    Text(server.name).lineLimit(1)
                    ServerScopeBadge(server: server)
                }
                Text(model.serverCaption(server))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let issue = model.serverIssue(for: server) { ServerIssueLabel(issue: issue) }
            }
            .padding(.vertical, Space.s)
        }
        .rowChevron()
        #endif
    }
}

/// One server: a row of category buttons above the selected category's
/// grid, with an A–Z jump bar beside title-sorted grids.
struct ServerLibraryView: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig

    @State private var categories: [MangaCategory] = []
    @State private var selected: MangaCategory?
    @State private var errorMessage: String?
    @State private var loaded = false
    /// `model.contentKey(for:)` the categories were loaded for.
    @State private var loadedKey: String?
    @State private var jump: LetterJump?
    /// iPhone/iPad: the bottom of the category strip in the page, so the
    /// A–Z index starts below it instead of over its trailing chips.
    @State private var stripBottom: CGFloat = 0
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.tabBarNamesScreen) private var tabBarNamesScreen
    /// The Sort & View sheet (Filter, Sort, Display).
    @State private var showsOptions = false
    /// A page opened from the bar's "…" menu.
    @State private var menuRoute: LibraryMenuRoute?
    #endif

    var body: some View {
        ScrollViewReader { proxy in
            #if os(tvOS)
            HStack(alignment: .center, spacing: 10) {
                scrollContent(proxy)
                if showsJumpBar {
                    AlphabetJumpBar { jump = LetterJump(letter: $0) }
                }
            }
            #else
            // iPhone/iPad: like the system section index, the letters hug
            // the screen's trailing edge over the margin, so the grid keeps
            // equal margins on both sides; the scroll indicator is hidden
            // while the index shows (it ran through the category tabs, John
            // 2026-11-28).
            scrollContent(proxy)
                .scrollIndicators(showsJumpBar ? .hidden : .automatic)
                .screenMargins()
                .coordinateSpace(.named(LibraryLayout.page))
                .overlay(alignment: .trailing) {
                    if showsJumpBar {
                        // Centered in the space below the category strip
                        // (all of it once the strip scrolls away), so the
                        // letters never sit on top of a chip.
                        GeometryReader { space in
                            AlphabetJumpBar(available: space.size.height) { jump = LetterJump(letter: $0) }
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                        }
                        .padding(.top, max(0, stripBottom))
                    }
                }
            #endif
        }
        .task(id: model.contentKey(for: server)) {
            // After a change in Settings, show loading rather than the
            // libraries from before it.
            if loadedKey != model.contentKey(for: server) {
                loaded = false
                errorMessage = nil
            }
            await load()
        }
        #if os(iOS)
        .browseBar(server.name, titled: true) { barActions }
        .sheet(isPresented: $showsOptions) {
            if let selected {
                LibraryOptionsSheet(server: server, category: selected)
            }
        }
        .navigationDestination(item: $menuRoute) { route in
            switch route {
            case .collections(let kind):
                ServerCollectionsView(server: server, kind: kind)
            case .chooseCategories:
                PINGate(reason: "Enter the parental PIN to change what this profile imports.") {
                    CategorySelectionView(server: server)
                }
            }
        }
        #else
        .browseBar(server.name, titled: true)
        #endif
    }

    #if os(iOS)
    /// Every library option as an icon in the bar, beside the title (John
    /// 2026-11-29): Random and Sort & View always; on a regular-width
    /// window (iPad) the server's lists and Choose Libraries too, and in a
    /// compact one (iPhone, Split View) those go into a "…" menu, so a long
    /// server name truncates instead of pushing icons out of the bar.
    @ViewBuilder
    private var barActions: some View {
        if loaded, errorMessage == nil, let selected {
            let options = model.resolvedLibraryOptions(server, selected)
            let filters = options.activeFilter.limited(to: model.client(for: server).libraryFilterSupport).activeCount
            Button {
                model.reshuffle(server, selected)
            } label: {
                Label(options.sort == .random ? "Shuffle Again" : "Random Order", systemImage: "shuffle")
            }
            .help(options.sort == .random ? "Shuffle Again" : "Random Order")
            .accessibilityIdentifier("library.random")
            .accessibilityValue(options.sort == .random ? "on" : "")
            Button {
                showsOptions = true
            } label: {
                Label(filters == 0 ? "Sort & View" : "Sort & View, \(filters == 1 ? "1 filter" : "\(filters) filters")",
                      systemImage: filters == 0 ? "line.3.horizontal.decrease"
                                                : "line.3.horizontal.decrease.circle.fill")
            }
            .help("Sort & View")
            .accessibilityIdentifier("library.options")
            .accessibilityValue(filters == 0 ? "" : filters == 1 ? "1 filter" : "\(filters) filters")
        }
        // The iPad top tab bar shares this row with the title and icons
        // (the title truncated to "D…" on an iPad Pro in portrait with six
        // icons): there the extras go into "…" too.
        if sizeClass == .regular && !tabBarNamesScreen {
            listButtons
        } else {
            Menu {
                listButtons
            } label: {
                Label("More", systemImage: "ellipsis")
            }
            .accessibilityIdentifier("library.more")
        }
    }

    /// The server's reading lists, collections and smart filters, and the
    /// library picker: icons in the bar, or the "…" menu's items.
    @ViewBuilder
    private var listButtons: some View {
        ForEach(model.client(for: server).collectionSupport.kinds, id: \.self) { kind in
            Button {
                menuRoute = .collections(kind)
            } label: {
                Label(kind.title, systemImage: kind.symbolName)
            }
            .help(kind.title)
            .accessibilityIdentifier("library.collections.\(kind.rawValue)")
        }
        Button {
            menuRoute = .chooseCategories
        } label: {
            Label("Choose \(server.kind.categoryNoun)", systemImage: "checklist")
        }
        .help("Choose \(server.kind.categoryNoun)")
        .accessibilityIdentifier("library.chooseCategories")
    }
    #endif

    private func scrollContent(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 20, touch: Space.m)) {
                #if os(tvOS)
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(server.name)
                        .font(.title3.bold())
                    ServerStatsLine(server: server)
                }
                #endif
                // Why Home left this server out (the "!" on the Library tab).
                if errorMessage == nil, let issue = model.serverIssue(for: server) {
                    ServerIssueNotice(issue: issue) {
                        Task {
                            await model.reloadHome()
                            await load()
                        }
                    }
                }
                if let errorMessage {
                    BrowseMessage(title: "Couldn't reach \(server.name)", message: errorMessage,
                                  systemImage: "wifi.exclamationmark") { Task { await load() } }
                } else if !loaded {
                    ProgressView().frame(maxWidth: .infinity).padding(80)
                } else if categories.isEmpty {
                    BrowseMessage(title: "Nothing to browse",
                                  message: model.selectedCategories(for: server) == nil
                                      ? "This server has no libraries or categories that your account can see."
                                      : "None of the \(server.kind.categoryNoun.lowercased()) you picked are on this server anymore.")
                    chooseLink.centeredFocusRow()
                } else {
                    categoryBar
                    if let selected {
                        let options = model.resolvedLibraryOptions(server, selected)
                        let filter = options.activeFilter.limited(to: model.client(for: server).libraryFilterSupport)
                        let sort = options.sort ?? .default
                        let seed = sort == .random ? model.shuffleSeed(server, selected) : 0
                        CategoryGridView(server: server, category: selected, options: options, filter: filter,
                                         display: model.libraryDisplay(server, selected), seed: seed,
                                         jump: jump, proxy: proxy)
                            // A new login, selection, sort, filter or shuffle
                            // reloads the grid from page 1.
                            .id("\(selected.id)|\(sort.rawValue)|\(seed)|\(filter.key)|\(loadedKey ?? "")")
                    }
                }
            }
            .padding(.bottom, 60)
        }
    }

    /// The A–Z bar only makes sense when the grid is sorted by title.
    private var showsJumpBar: Bool {
        guard loaded, errorMessage == nil, let selected else { return false }
        return (model.resolvedLibraryOptions(server, selected).sort ?? .default).isTitleOrder
    }

    /// Opens the picker for which libraries/categories this profile imports.
    private var chooseLink: some View {
        NavigationLink {
            PINGate(reason: "Enter the parental PIN to change what this profile imports.") {
                CategorySelectionView(server: server)
            }
        } label: {
            Label("Choose \(server.kind.categoryNoun)", systemImage: "checklist")
        }
        .accessibilityIdentifier("library.chooseCategories")
    }

    private var categoryBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: platformValue(tv: 24, touch: Space.s)) {
                ForEach(categories) { category in
                    let isSelected = category.id == selected?.id
                    Button {
                        selected = category
                    } label: {
                        CategoryButtonLabel(name: category.name,
                                            count: model.libraryStats(for: server)?.seriesCount(in: category.id),
                                            isSelected: isSelected)
                    }
                    .controlSelected(isSelected)
                    .chipStyle(selected: isSelected)
                    .accessibilityIdentifier("category.\(category.id)")
                    .accessibilityValue(isSelected ? "selected" : "")
                }
                #if os(tvOS)
                if let selected {
                    let filters = model.resolvedLibraryOptions(server, selected).activeFilter
                        .limited(to: model.client(for: server).libraryFilterSupport).activeCount
                    NavigationLink {
                        LibraryOptionsView(server: server, category: selected)
                    } label: {
                        Label(filters == 0 ? "Sort & View" : "Sort & View (\(filters == 1 ? "1 filter" : "\(filters) filters"))",
                              systemImage: filters == 0 ? "slider.horizontal.3" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .chipStyle()
                    .accessibilityIdentifier("library.options")
                    .accessibilityValue(filters == 0 ? "" : filters == 1 ? "1 filter" : "\(filters) filters")
                }
                // Reading lists, collections and smart filters (Kavita).
                ServerCollectionLinks(server: server)
                    .chipStyle()
                chooseLink
                    .chipStyle()
                #endif
            }
            .padding(.vertical, platformValue(tv: 20, touch: 0))
        }
        .scrollClipDisabled()
        .edgeToEdgeStrip()
        #if os(iOS)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.frame(in: .named(LibraryLayout.page)).maxY
        } action: { bottom in
            stripBottom = bottom
        }
        #endif
        .tvFocusSection()
    }

    private func load() async {
        let key = model.contentKey(for: server)
        do {
            let list = try await model.client(for: server).categories().sorted { ($0.order, $0.name) < ($1.order, $1.name) }
            guard !Task.isCancelled else { return }
            categories = list
            loadedKey = key
            model.refreshLibraryStats(for: server, categories: list)
            if selected == nil || !list.contains(where: { $0.id == selected?.id }) { selected = list.first }
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            loadedKey = key
        }
        loaded = true
    }
}

/// A press on the A–Z bar. Each press is new, so the same letter twice
/// jumps twice.
struct LetterJump: Equatable {
    let letter: String
    let id = UUID()
}

/// A category's series in the library's sort order, loaded a page at a
/// time as the user scrolls. Fills right to left for right-to-left
/// libraries.
private struct CategoryGridView: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory
    /// Resolved (`AppModel.resolvedLibraryOptions`).
    let options: LibraryOptions
    /// Limited to what the server supports.
    let filter: LibraryFilter
    /// List or grid size (`AppModel.libraryDisplay`).
    let display: GridDensity
    /// The Random order's seed (`AppModel.shuffleSeed`); unused otherwise.
    let seed: UInt64
    let jump: LetterJump?
    let proxy: ScrollViewProxy

    @State private var pager = LibraryPager<SeriesSummary>()
    /// Random order: the whole category, shuffled, paged locally.
    @State private var shuffled: [SeriesSummary]?
    @State private var isJumping = false
    @FocusState private var focused: SeriesRef?

    private var sort: LibrarySort { options.sort ?? .default }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if pager.isEmpty, !filter.isEmpty {
                BrowseMessage(title: "Nothing matches your filters",
                              message: "No series in \(category.name) match the filters in Sort & View.",
                              systemImage: "line.3.horizontal.decrease.circle")
                Button {
                    var own = model.libraryOptions(server, category)
                    own.filter = .empty
                    model.setLibraryOptions(own, server, category)
                } label: {
                    Label("Show Everything", systemImage: "xmark.circle")
                }
                .accessibilityIdentifier("library.clearFilters")
                .centeredFocusRow()
            } else if pager.isEmpty {
                BrowseMessage(title: "\(category.name) is empty", systemImage: "tray")
            } else {
                SeriesGrid(series: pager.items, rightToLeft: options.gridIsRightToLeft, focus: $focused,
                           display: display) { index in
                    if pager.shouldLoadMore(afterShowing: index) { Task { await loadMore() } }
                }
            }
            if let error = pager.errorMessage {
                BrowseMessage(title: "Couldn't load more", message: error, systemImage: "exclamationmark.triangle") {
                    pager.retry()
                    Task { await loadMore() }
                }
            } else if pager.isLoading || isJumping {
                ProgressView().frame(maxWidth: .infinity).padding(40)
            }
        }
        .task { await loadMore() }
        .onChange(of: jump) { _, request in
            guard let request else { return }
            Task { await perform(request) }
        }
    }

    private func loadMore() async {
        guard let ticket = pager.beginLoad() else { return }
        do {
            let client = model.client(for: server)
            let page: Paged<SeriesSummary>
            if sort == .random {
                // No server shuffles with a seed: load the category in
                // title order once, shuffle it, page through it here.
                if shuffled == nil {
                    shuffled = try await RandomOrder.load(seed: seed) { page, size in
                        try await client.series(in: category, page: page, pageSize: size,
                                                sort: .titleAscending, filter: filter)
                    }.series
                }
                page = RandomOrder.page(ticket.page, of: shuffled ?? [], pageSize: pager.pageSize)
            } else {
                page = try await client.series(in: category, page: ticket.page,
                                               pageSize: pager.pageSize, sort: sort, filter: filter)
            }
            pager.finish(ticket, page)
        } catch {
            pager.fail(ticket, error)
        }
    }

    /// Loads pages until the letter is reached, then scrolls there and
    /// focuses the first poster at or after it.
    private func perform(_ request: LetterJump) async {
        guard sort.isTitleOrder else { return }
        isJumping = true
        defer { isJumping = false }
        var target: Int?
        var attempts = 0
        while target == nil, attempts < 500 {
            attempts += 1
            switch AlphabetIndex.jump(to: request.letter, in: pager.items.map(\.title),
                                      descending: sort == .titleDescending, hasMore: pager.hasMore) {
            case .index(let i):
                target = i
            case .none:
                return
            case .needsMore:
                if pager.errorMessage != nil { return }
                if pager.isLoading {
                    try? await Task.sleep(for: .milliseconds(100))
                } else {
                    await loadMore()
                }
            }
        }
        guard let target, pager.items.indices.contains(target) else { return }
        let ref = pager.items[target].ref
        // Posters from a page that just arrived aren't laid out yet; give
        // the grid a moment, then scroll again once they are.
        try? await Task.sleep(for: .milliseconds(150))
        withAnimation { proxy.scrollTo(ref, anchor: .top) }
        try? await Task.sleep(for: .milliseconds(350))
        proxy.scrollTo(ref, anchor: .top)
        try? await Task.sleep(for: .milliseconds(150))
        focused = ref
    }
}

#if os(iOS)
/// Pages the server library's "…" menu opens.
enum LibraryMenuRoute: Hashable, Identifiable {
    case collections(ServerCollectionKind)
    case chooseCategories

    var id: Self { self }
}
#endif

enum LibraryLayout {
    /// The coordinate space of a server's library page (iPhone/iPad).
    static let page = "library.page"
}
