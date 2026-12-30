import SwiftUI
import MangaCore

/// Server → categories (Kavita libraries, Suwayomi categories) → poster
/// grid. With one server the server list is skipped. Servers with reading
/// lists, collections or smart filters get a button for each in the
/// category bar (`ServerCollectionsView`).
struct LibraryView: View {
    /// Only this server's library, for the Mac sidebar.
    var serverID: ServerConfig.ID? = nil
    /// The library the sidebar picked.
    var category: MangaCategory.ID? = nil
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if model.servers.isEmpty {
                    BrowseMessage(title: "No servers yet",
                                  message: "Add a Kavita, Komga, Suwayomi or OPDS server to browse its library.",
                                  systemImage: "server.rack", offersAddServer: true)
                        .screenMargins()
                        .modifier(LibraryRootBar())
                } else if let server = model.servers.first(where: { $0.id == serverID }) ?? (model.servers.count == 1 ? model.servers.first : nil) {
                    // Has its own margins and its own bar, titled with the
                    // server's name (it's also pushed on its own).
                    ServerLibraryView(server: server, category: category, largeTitle: Platform.isMac)
                } else {
                    // Has its own margins.
                    ServerCardsView(servers: model.servers)
                        .modifier(LibraryRootBar())
                }
            }
            // The pushed value is a snapshot; show the server as it is now,
            // so an edit in Settings (address, login) applies right away.
            .navigationDestination(for: ServerConfig.self) { ServerLibraryRoutePage(route: ServerLibraryRoute(serverID: $0.id)) }
            .seriesNavigation(path: $path, keepsDetails: !model.servers.isEmpty)
        }
        .onChange(of: category) { path = NavigationPath() }
        #if targetEnvironment(macCatalyst)
        .onChange(of: path.isEmpty, initial: true) { _, isEmpty in MacSeriesRequest.shared.isOverLibrary = !isEmpty }
        #endif
        .resetsNavigationWhenLeft(path: $path)
    }
}

/// The Library tab's own bar, on the server list and the empty page (one
/// server is its own library page, titled with its name and with its own
/// icons). Add or remove a server without going to Settings (John,
/// 2026-12-01).
private struct LibraryRootBar: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .browseBar("Library", showsActions: !model.isGuest) {
                NavigationLink {
                    #if os(iOS)
                    IOSServersPage()
                    #else
                    ServersPage()
                    #endif
                } label: {
                    Label("Add or Remove Servers", panelImage: "server.rack")
                }
                .accessibilityIdentifier("library.servers")
            }
    }
}

/// One server: a row of category buttons above the selected category's
/// grid or list, with an A–Z jump bar beside title-sorted ones.
struct ServerLibraryView: View {
    @Environment(AppModel.self) private var model
    #if targetEnvironment(macCatalyst)
    @State private var macRefresh = MacAction()
    #endif
    let server: ServerConfig
    /// The library or category to open on, by name (the series page's
    /// location line); nil or unknown opens the first.
    var initialCategory: String? = nil
    /// The one the Mac's sidebar picked: the page has no chips there.
    var category: MangaCategory.ID? = nil
    var largeTitle = false
    /// Over another page, with Back.
    var isPushed = false
    /// The Mac's sidebar has the server's libraries as rows.
    private var hasSidebar: Bool { Platform.isMac && largeTitle }
    #if targetEnvironment(macCatalyst)
    @State private var search = MacSearch(here: "This Library", isLibrary: true)
    @Environment(\.macDetails) private var macDetails
    @Environment(\.macLayout) private var macLayout
    @Environment(\.openWindow) private var openWindow
    #endif

    @State private var categories: [MangaCategory] = []
    @State private var selected: MangaCategory?
    @State private var errorMessage: String?
    /// The server wants a login: trying again can't help.
    @State private var signInIssue: ServerIssue?
    @State private var loaded = false
    /// `model.contentKey(for:)` the categories were loaded for.
    @State private var loadedKey: String?
    @State private var jump: LetterJump?
    #if os(iOS)
    /// The letter under the finger on the A–Z index, shown large in the
    /// middle of the page.
    @State private var touchedLetter: String?
    #endif
    /// The grid on screen. After a new sort, filter or shuffle it stays there
    /// until the one for `gridLoad` is ready (`grids(for:)`).
    @State private var shownGrid: GridLoad?
    /// The next grid has loaded unseen for a second: its spinner shows, over
    /// the old one dimmed.
    @State private var nextIsSlow = false
    /// The index's letters for the selected category: only those its
    /// titles start with where that's known; nil until its grid knows.
    @State private var indexLetters: [String]?
    /// iPhone/iPad: the bottom of the category strip in the page, so the
    /// A–Z index starts below it instead of over its trailing chips.
    @State private var stripBottom: CGFloat = 0
    #if os(tvOS)
    /// Sort & View is open: a drawer over the right of the library, so
    /// the grid changes live beside it (`LibraryOptionsDrawer`).
    @State private var showsOptions = false
    /// Which icon button on the server's row has focus (its name shows
    /// beside the icons).
    @FocusState private var focusedOption: LibraryOption?
    /// The library chip with focus; Back from down the grid puts it on
    /// the first one.
    @FocusState private var focusedCategory: MangaCategory.ID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.tabBarNamesScreen) private var tabBarNamesScreen
    @Environment(\.ipadTabMenuClearance) private var menuClearance
    /// The Filter & Display sheet.
    @State private var showsOptions = false
    /// A page opened from the bar's "…" menu.
    @State private var menuRoute: LibraryMenuRoute?
    /// The screen's width, which the bar spans.
    @State private var barWidth: CGFloat = 0
    /// The series picked after Select in a poster's menu (docs/IOS.md,
    /// "Selecting several").
    @State private var selection = SelectionSession<SeriesSummary>()
    /// The list row a short swipe left open (`rowSwipe`); a scroll closes it.
    @State private var openSwipeRow: String?
    #endif
    /// Goes up with each Refresh (iPhone and iPad), which loads the open
    /// library's grid again.
    @State private var refreshes = 0

    /// Room under the grid's last row. Under the On Deck bar or the iPad
    /// menu, their own room (with its air) already clears the page's end,
    /// so only a little more: the two together left a third of an iPhone
    /// landscape screen empty (PR #493 check, 2026-12-13).
    private var endRoom: CGFloat {
        #if os(iOS)
        menuClearance > 0 ? Space.s : Space.xl
        #else
        Space.xl
        #endif
    }

    var body: some View {
        ScrollViewReader { proxy in
            #if os(tvOS)
            // The A–Z bar sits in the trailing screen margin, over nothing,
            // so the grid keeps the full width with equal margins on both
            // sides (John, 2026-11-29: it pushed the posters left). Layout,
            // not an offset, so focus finds it where it's drawn.
            scrollContent(proxy)
                .overlay(alignment: .trailing) {
                    if showsJumpBar {
                        AlphabetJumpBar(letters: indexLetters ?? AlphabetIndex.letters) { jump = LetterJump(letter: $0) }
                            // Centred in a margin-wide box that starts at
                            // the grid's edge: padding by the box's whole
                            // width leaves a 0 pt view, so the box lies
                            // entirely in the margin (measured, 2026-11-29).
                            .frame(width: LibraryLayout.jumpBarBox)
                            .padding(.trailing, -LibraryLayout.jumpBarBox)
                    }
                }
            #else
            // iPhone/iPad: like the system section index, the letters hug
            // the screen's trailing edge over the margin, so the grid keeps
            // equal margins on both sides. `screenMargins()` hides the
            // scroll indicator (it ran through the category tabs, John
            // 2026-11-28, and over the posters).
            scrollContent(proxy)
                #if targetEnvironment(macCatalyst)
                .safeAreaBar(edge: .top, spacing: 0) { filterLine }
                .macPage(macRefresh)
                // Again after an edit: Settings is a window beside this one.
                .onChange(of: server, initial: true) { macRefresh.run = { Task { await refresh() } } }
                #endif
                // The Mac's covers are selected without a mode (`macSeriesPage`).
                .environment(\.seriesSelection, Platform.isMac ? nil : selection)
                .environment(\.openSeriesSwipe, Platform.isMac ? nil : $openSwipeRow)
                .onScrollPhaseChange { _, phase in if phase == .interacting { openSwipeRow = nil } }
                // While selecting, a sideways slide that starts on a series
                // picks the series it passes; list rows may also start on
                // their checkbox and go up or down. (A pan on the window,
                // `SlideSelectRecognizer`.)
                .slideToSelect(selection, checkboxColumn: showsList ? Size.minTarget : 0)
                .screenMargins()
                .coordinateSpace(.named(LibraryLayout.page))
                .overlay(alignment: .trailing) {
                    if showsJumpBar {
                        // Centered in the space below the category strip
                        // (all of it once the strip scrolls away), so the
                        // letters never sit on top of a chip.
                        // With the iPad tab menu the layer reaches the
                        // window's bottom and stops above the menu.
                        GeometryReader { space in
                            let bottom: CGFloat = menuClearance > 0 ? space.safeAreaInsets.bottom + menuClearance : 0
                            // Beside an iPhone Duo's side bar: in the middle
                            // of the strip on the other side.
                            let strip = Layout.mirroredInset(leading: space.safeAreaInsets.leading,
                                                             trailing: space.safeAreaInsets.trailing, sizeClass: sizeClass)
                            AlphabetJumpBar(letters: indexLetters ?? AlphabetIndex.letters,
                                            available: space.size.height - bottom,
                                            isInStrip: strip > 0,
                                            onTouch: { touchedLetter = $0 }) { jump = LetterJump(letter: $0) }
                                // The default size at most, like the system
                                // section index: larger letters fill the
                                // margin and touch the posters. VoiceOver
                                // reads each letter instead.
                                .dynamicTypeSize(...DynamicTypeSize.large)
                                .padding(.bottom, bottom)
                                .frame(width: strip > 0 ? strip + Layout.contentMargin(width: space.size.width, sizeClass: sizeClass) : nil)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: strip > 0 ? .leading : .trailing)
                        }
                        .ignoresSafeArea(.container, edges: menuClearance > 0 ? .bottom : [])
                        .padding(.top, max(0, stripBottom))
                    }
                }
                // The letter under the finger, centered on the page.
                .overlay {
                    if let touchedLetter {
                        AlphabetJumpBubble(letter: touchedLetter)
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: touchedLetter == nil)
                #if targetEnvironment(macCatalyst)
                .modifier(SearchedLibrary(server: server, category: errorMessage == nil ? selected : nil, search: search, refreshes: refreshes,
                                          table: selected.map { table($0, model.resolvedLibraryOptions(server, $0).sort ?? .default) }))
                #endif
            #endif
        }
        #if os(tvOS)
        // The library stays in view, but locked, while Sort & View is open.
        .disabled(showsOptions)
        .overlay {
            if showsOptions, let selected {
                LibraryOptionsDrawer(server: server, category: selected) { closeOptions() }
                    .transition(.panelSlide(from: .trailing, reduceMotion: reduceMotion))
            }
        }
        .animation(ChoicePanelMetrics.slide, value: showsOptions)
        // The floating tab bar would sit over the drawer's top edge.
        .toolbar(showsOptions ? .hidden : .automatic, for: .tabBar)
        .onChange(of: selected?.id) { _, _ in showsOptions = false }
        #endif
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
        // While selecting: Select All, how many are picked and Done in place
        // of the title and the library's icons, and the actions at the bottom.
        .browseBar(title, titled: true, actionCount: barActionCount,
                   showsTitle: !selection.isActive, showsActions: !selection.isActive,
                   largeTitle: largeTitle && !isPushed) {
            #if targetEnvironment(macCatalyst)
            macBarActions.environment(\.macBarWords, barHasWords)
            #else
            barActions
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .environment(\.macSearch, search)
        .onChange(of: category) { search.end() }
        // The sidebar marks it while it's the page on screen.
        .onChange(of: selected?.id) { markInSidebar(selected?.id) }
        .onAppear { markInSidebar(selected?.id) }
        .onDisappear { markInSidebar(nil) }
        #endif
        .selectionTopBar(selection)
        .modifier(LibrarySelectionBar(session: selection))
        // Asked for before the page had its list, or after.
        .onChange(of: [category] + categories.map { $0.id }) {
            if let picked = categories.first(where: { $0.id == category }) { selected = picked }
        }
        // Another library's series aren't the ones picked.
        .onChange(of: selected?.id) { selection.end() }
        .onGeometryChange(for: CGFloat.self) { BrowseBarMetrics.barWidth($0) } action: { barWidth = $0 }
        .sheet(isPresented: $showsOptions) {
            if let selected {
                LibraryOptionsSheet(server: server, category: selected, isRegularWidth: sizeClass == .regular)
                    .outsideTabMenu()
            }
        }
        // Leaving the page (Back, a tab switch) takes Filter & Display with it
        // at once, with no slide-down: it lingered over the server list
        // after Back (John, 2026-11-30). The outside tap that closes the
        // sheet (`slideUpSheet()`) normally gets there first.
        .onDisappear {
            guard showsOptions else { return }
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { showsOptions = false }
        }
        .navigationDestination(item: $menuRoute) { route in
            switch route {
            case .collections(let kind):
                ServerCollectionsView(server: server, kind: kind)
            case .chooseCategories:
                PINGate(reason: "Enter the parental PIN to change libraries and filters.") {
                    CategorySelectionView(server: server)
                }
            case .settings:
                ServerSettingsGate(server: server)
            }
        }
        #else
        .browseBar(server.name, titled: true)
        #endif
    }

    #if os(iOS)
    /// Every library option as an icon in the bar, beside the title (John
    /// 2026-11-29): Sort and Filter & Display always; the server's lists and
    /// Choose Libraries too where they fit beside the whole name
    /// (`showsListButtons`), otherwise in the "…" menu, after Select. A name
    /// too long even beside three icons truncates (a tap shows it whole)
    /// instead of pushing icons out of the bar.
    @ViewBuilder
    private var barActions: some View {
        if loaded, errorMessage == nil, let selected {
            let options = model.resolvedLibraryOptions(server, selected)
            let filters = options.activeFilter.limited(to: model.client(for: server).libraryFilterSupport).activeCount
            sortControl(selected)
            Button {
                showsOptions = true
            } label: {
                Label(filters == 0 ? "Filter & Display" : "Filter & Display, \(filters == 1 ? "1 filter" : "\(filters) filters")",
                      panelImage: filters == 0 ? "line.3.horizontal.decrease"
                                                : "line.3.horizontal.decrease.circle.fill")
            }
            .help("Filter & Display")
            .accessibilityIdentifier("library.options")
            .accessibilityValue(filters == 0 ? "" : filters == 1 ? "1 filter" : "\(filters) filters")
        }
        if showsListButtons { listButtons }
        Menu {
            Button { selection.begin() } label: { Label("Select", panelImage: "checkmark.square") }
                .disabled(selection.items.isEmpty)
                .accessibilityIdentifier("library.select")
            Button { Task { await refresh() } } label: { Label("Refresh", panelImage: "arrow.clockwise") }
                .accessibilityIdentifier("library.refresh")
            Divider()
            if !showsListButtons { listButtons }
            if !model.isGuest {
                Button { menuRoute = .settings } label: {
                    Label(server.kind == .folder ? "Folder Settings" : "Server Settings", panelImage: "gearshape")
                }
                .accessibilityIdentifier("library.serverSettings")
            }
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .accessibilityIdentifier("library.more")
    }

    /// `category`: nil while the Mac's title row waits for the libraries.
    private func sortControl(_ category: MangaCategory?) -> some View {
        let sort = category.map { model.resolvedLibraryOptions(server, $0).sort ?? .default } ?? .default
        func set(_ sort: LibrarySort?) { if let category { model.updateLibraryOptions(server, category) { $0.sort = sort } } }
        return SortControl(identifier: "library.sort", fields: LibrarySort.fields, title: \.title, selected: sort.field,
                           order: sort.directionLabel, ascending: sort.ascending, random: .random,
                           own: category.flatMap { model.libraryOptions(server, $0).sort } == nil ? nil : (page: "library", useDefault: { set(nil) }),
                           pick: { field in
                               if field != .random { set(sort.selecting(field)) } else if let category { model.reshuffle(server, category) }
                           },
                           flip: { set(sort.reversed) })
    }

    private var title: String {
        hasSidebar && categories.count > 1 ? selected?.name ?? server.name : server.name
    }

    /// The open library shows rows, not covers.
    private var showsList: Bool {
        guard let selected else { return false }
        let isList = model.libraryDisplay(server, selected).isList
        #if targetEnvironment(macCatalyst)
        return MacTables.shared.isTable(tablePlace(selected), otherwise: isList)
        #else
        return isList
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private func tablePlace(_ category: MangaCategory) -> String { "\(server.id.uuidString)|\(category.id)" }

    /// No server sorts by author or unread; Author is in the Sort menu, which
    /// loads the whole library for it.
    private func table(_ category: MangaCategory, _ sort: LibrarySort) -> MacTablePlace {
        let fields: [MacColumn: LibrarySort] = [.title: .titleAscending, .author: .authorAscending, .lastRead: .recentlyRead, .added: .recentlyAdded]
        let sortable = MacColumn.sortable(on: server.kind)
        let sorted = fields.first { $0.value == sort.field && ($0.key == .author || sortable.contains($0.key)) }?.key
        return MacTablePlace(id: tablePlace(category), sorted: sorted, ascending: sort.ascending,
                             sortable: sortable) { [model, server] column in
            guard let field = fields[column] else { return }
            model.updateLibraryOptions(server, category) { $0.sort = column == sorted ? sort.reversed : field }
        }
    }
    #endif

    /// How many list buttons (`listButtons`) there are.
    private var listButtonCount: Int { model.client(for: server).collectionSupport.kinds.count + 1 }

    /// The list buttons are icons in the bar on a regular-width window
    /// whose row fits them beside the whole server name (13-inch iPad,
    /// iPad mini landscape); otherwise they're in "…". The iPad top tab bar
    /// shares the row, so beside it they're always in "…" (the title
    /// truncated to "D…" on an iPad Pro in portrait with six icons).
    private var showsListButtons: Bool {
        guard sizeClass == .regular, !tabBarNamesScreen else { return false }
        let room = BrowseBarMetrics.titleRoom(barWidth: barWidth, sizeClass: sizeClass,
                                              actionCount: 3 + listButtonCount)
        return room >= BrowseBarMetrics.textWidth(title, large: largeTitle)
    }

    /// The icons `barActions` puts in the bar.
    private var barActionCount: Int {
        #if targetEnvironment(macCatalyst)
        return 2 + (canFilter ? 1 : 0) + (barHasWords ? 2 : 0)
        #else
        let shared = loaded && errorMessage == nil && selected != nil ? 2 : 0
        return shared + 1 + (showsListButtons ? listButtonCount : 0)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    private func markInSidebar(_ library: MangaCategory.ID?) {
        if isPushed { MacSeriesRequest.shared.library = library.map { .library(server.id, $0) } }
    }

    // MARK: The Mac's title row

    /// Calibre, folders and OPDS can't: there's no button then.
    private var canFilter: Bool { !model.client(for: server).libraryFilterSupport.isEmpty }

    /// Sort and Filter with their words, where the whole title still fits.
    private var barHasWords: Bool {
        let room = BrowseBarMetrics.titleRoom(barWidth: BrowseBarMetrics.macTitleBar(barWidth, field: MacSearchField.leastWidth, layout: macLayout, details: macDetails),
                                              sizeClass: sizeClass, actionCount: canFilter ? 3 : 2, hasBack: isPushed)
        return room - MacBarLabel.wordWidth("Sort") - (canFilter ? MacBarLabel.wordWidth("Filter") : 0) >= BrowseBarMetrics.textWidth(title, large: largeTitle)
    }

    /// There at once, greyed until the libraries are: icons don't come one
    /// after another.
    @ViewBuilder private var macBarActions: some View {
        let category = errorMessage == nil ? selected : nil
        let isEmpty = category.map { model.libraryStats(for: server)?.seriesCount(in: $0.id) == 0 } ?? true
        Group {
            sortControl(category)
            if canFilter { MacFilterMenu(server: server, category: category, refreshes: refreshes) }
        }
        .disabled(isEmpty)
        .opacity(isEmpty ? 0.4 : 1) // the bar draws a disabled one as any other
        Menu {
            Button("Refresh") { Task { await refresh() } }
                .accessibilityIdentifier("library.refresh")
            if let category {
                Divider()
                let own = model.libraryOptions(server, category)
                Menu("Shelf Direction") {
                    direction(own.gridOrder ?? model.libraryDefaults.gridOrder, GridOrder.allCases, \.title, isOwn: own.gridOrder != nil, category) { $0.gridOrder = $1 }
                }
                Menu("Reading Direction") {
                    direction(own.readingStyle, LibraryReadingStyle.allCases, \.title, isOwn: own.readingStyle != nil, category) { $0.readingStyle = $1 }
                }
            }
            Divider()
            Button("Choose \(server.kind.categoryNoun)…") { menuRoute = .chooseCategories }
                .accessibilityIdentifier("library.chooseCategories")
            if !model.isGuest {
                Button(server.kind == .folder ? "Folder Settings…" : "Server Settings…") { MacServerSettings.shared.open(server.id, openWindow) }
                    .accessibilityIdentifier("library.serverSettings")
            }
            Button("Library Defaults…") {
                MacServerSettings.shared.request = .init(page: .display)
                openWindow(id: MacWindow.settings, value: MacWindow.settings)
            }
        } label: {
            Label("More", panelImage: "ellipsis")
        }
        .help("More")
        .accessibilityIdentifier("library.more")
    }

    /// The choices for this library, and back to the defaults when it has its own.
    @ViewBuilder
    private func direction<Value: Hashable>(_ picked: Value?, _ all: [Value], _ title: @escaping (Value) -> String, isOwn: Bool, _ category: MangaCategory,
                                            _ set: @escaping (inout LibraryOptions, Value?) -> Void) -> some View {
        ForEach(all, id: \.self) { value in
            let isOn = picked == value
            Toggle(title(value), isOn: Binding(get: { isOn }, set: { _ in model.updateLibraryOptions(server, category) { set(&$0, value) } }))
        }
        if isOwn {
            Divider()
            Button("Use Library Defaults") { model.updateLibraryOptions(server, category) { set(&$0, nil) } }
        }
    }

    @ViewBuilder private var filterLine: some View {
        if let selected, errorMessage == nil {
            LibraryLine(server: server, category: selected, search: search)
        }
    }
    #endif

    /// The server's reading lists, collections and smart filters, and the
    /// library picker: icons in the bar, or the "…" menu's items.
    @ViewBuilder
    private var listButtons: some View {
        ForEach(model.client(for: server).collectionSupport.kinds, id: \.self) { kind in
            Button {
                menuRoute = .collections(kind)
            } label: {
                Label(kind.title, panelImage: kind.symbolName)
            }
            .help(kind.title)
            .accessibilityIdentifier("library.collections.\(kind.rawValue)")
        }
        Button {
            menuRoute = .chooseCategories
        } label: {
            Label("Choose \(server.kind.categoryNoun)", panelImage: "checklist")
        }
        .help("Choose \(server.kind.categoryNoun)")
        .accessibilityIdentifier("library.chooseCategories")
    }
    #endif

    /// From the message that a sign-in is missing; none for a guest.
    private var settingsLink: AnyView? {
        guard !model.isGuest else { return nil }
        #if targetEnvironment(macCatalyst)
        return AnyView(Button("Server Settings") { MacServerSettings.shared.open(server.id, openWindow) })
        #else
        return AnyView(NavigationLink("Server Settings") { ServerSettingsGate(server: server) })
        #endif
    }

    private func scrollContent(_ proxy: ScrollViewProxy) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: platformValue(tv: 20, touch: Space.m)) {
                #if os(tvOS)
                // The server's options are icons on its name's row, at the
                // trailing side, a row above the libraries, which get their
                // row to themselves (John, 2026-11-29). A long name shortens
                // with "…" before the icons move.
                HStack(alignment: .center, spacing: Space.l) {
                    serverHeading
                    Spacer(minLength: 0)
                    optionButtons
                }
                .tvFocusSection()
                #endif
                // Why Home left this server out (the "!" on the Library tab).
                if errorMessage == nil, let issue = model.serverIssue(for: server) {
                    // Try Again checks this server now and clears the note
                    // when it answers (John 2026-12-01: it used to stay).
                    ServerIssueNotice(issue: issue) {
                        await model.retryServer(server)
                        await load()
                    }
                }
                if let signInIssue, errorMessage != nil {
                    BrowseMessage(title: signInIssue.title, message: signInIssue.message,
                                  systemImage: signInIssue.systemImage,
                                  link: settingsLink)
                } else if let errorMessage {
                    BrowseMessage(title: "Couldn't reach \(server.name)", message: errorMessage,
                                  systemImage: "wifi.exclamationmark") { Task { await load() } }
                } else if !loaded {
                    ProgressView().showsLateOnMac().frame(maxWidth: .infinity).padding(80)
                } else if categories.isEmpty {
                    BrowseMessage(title: "Nothing to browse",
                                  message: model.selectedCategories(for: server) == nil
                                      ? "This server has no libraries or categories that your account can see."
                                      : "None of the \(server.kind.categoryNoun.lowercased()) you picked are on this server anymore.")
                    chooseLink.centeredFocusRow()
                } else {
                    if !hasSidebar { categoryBar }
                    if let selected {
                        let options = model.resolvedLibraryOptions(server, selected)
                        let loads = grids(for: gridLoad(selected, options))
                        ZStack(alignment: .topLeading) {
                            ForEach(loads) { load in
                                let waits = load.id != loads[0].id
                                CategoryGridView(server: server, category: selected, options: load.applied(to: options),
                                                 filter: load.filter, display: model.libraryDisplay(server, selected),
                                                 seed: load.seed, jump: waits ? nil : jump, indexLetters: $indexLetters,
                                                 proxy: proxy, waits: waits) { show(load, proxy) }
                                    .opacity(waits ? (nextIsSlow ? 1 : 0) : (nextIsSlow && loads.count > 1 ? 0.2 : 1))
                                    .task(id: waits) {
                                        guard waits else { return }
                                        try? await Task.sleep(for: .seconds(1))
                                        guard !Task.isCancelled else { return }
                                        withAnimation(.easeOut(duration: 0.2)) { nextIsSlow = true }
                                    }
                            }
                        }
                        .onChange(of: loads.count) { nextIsSlow = false }
                        #if targetEnvironment(macCatalyst)
                        .environment(\.macLibraryServer, server.name)
                        .environment(\.macTable, table(selected, options.sort ?? .default))
                        #endif
                        // While two are here neither is the library to tap
                        // or read out.
                        .allowsHitTesting(loads.count == 1)
                        .accessibilityHidden(loads.count > 1)
                        #if os(iOS)
                        // List rows reach the margin, where the A–Z
                        // letters sit: the trailing counts keep clear.
                        .padding(.trailing, showsList && (showsJumpBar || Platform.isMac) && FoldLine.current?.isVertical != true ? Space.l : 0) // margin-ok: room for the A–Z index over the margin
                        #endif
                        // Apple TV: Back from anywhere in the grid goes to
                        // the open library's chip first (John, 2026-12-07).
                        .backFocusesSectionRow(focusSelectedCategory)
                    }
                }
            }
            .padding(.bottom, endRoom)
            .id(LibraryLayout.page)
            // Apple TV: Back scrolls up before it goes to the tab bar or
            // back to the server list, onto the open library's chip.
            .backScrollsToTop(focusTop: focusSelectedCategory)
            .readableButtons()
            // Apple TV's own quick-scroll index (dots and a marker) would
            // draw over the A–Z bar; the bar is the index here (John
            // 2026-12-09: "it's all jumbled").
            .hidesSystemScrollIndex(showsJumpBar)
        }
    }

    /// What the open library's grid is loaded for. A new login, library,
    /// sort, filter or shuffle loads a new grid from page 1.
    private func gridLoad(_ category: MangaCategory, _ options: LibraryOptions) -> GridLoad {
        let sort = options.sort ?? .default
        return GridLoad(place: "\(category.id)|\(loadedKey ?? "")", sort: sort,
                        filter: options.activeFilter.limited(to: model.client(for: server).libraryFilterSupport),
                        seed: sort == .random ? model.shuffleSeed(server, category) : 0,
                        refreshes: refreshes)
    }

    /// The grid to show, then the one loading unseen behind it. iPhone and
    /// iPad: after a new sort or filter the old grid stays until the new one
    /// has its first page, so the library doesn't blink to a spinner at each
    /// pick (John, 2026-12-24). Another library starts empty.
    private func grids(for load: GridLoad) -> [GridLoad] {
        guard let shownGrid, shownGrid.place == load.place, shownGrid.id != load.id else { return [load] }
        return [shownGrid, load]
    }

    /// `load` has its first page: it fades in over the grid before it, from
    /// the top. Without the fade from further down, where the old grid's top
    /// would flash by.
    private func show(_ load: GridLoad, _ proxy: ScrollViewProxy) {
        guard !Platform.isTV, shownGrid?.id != load.id else { return }
        guard shownGrid?.place == load.place else { shownGrid = load; return }
        jump = nil
        proxy.scrollTo(LibraryLayout.page, anchor: .top)
        withAnimation(stripBottom > 0 ? .easeOut(duration: 0.2) : nil) { shownGrid = load }
    }

    /// The A–Z bar only makes sense when the grid is sorted by title.
    private var showsJumpBar: Bool {
        guard !Platform.isMac, loaded, errorMessage == nil, let selected, indexLetters?.isEmpty == false else { return false }
        return (model.resolvedLibraryOptions(server, selected).sort ?? .default).isTitleOrder
    }

    /// Opens the picker for which libraries/categories this profile imports.
    private var chooseLink: some View {
        NavigationLink {
            PINGate(reason: "Enter the parental PIN to change libraries and filters.") {
                CategorySelectionView(server: server)
            }
        } label: {
            Label("Choose \(server.kind.categoryNoun)", panelImage: "checklist")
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
                    #if os(tvOS)
                    // Back from the grid lands on the open one.
                    .focused($focusedCategory, equals: category.id)
                    #endif
                    .accessibilityIdentifier("category.\(category.id)")
                    .accessibilityValue(isSelected ? "selected" : "")
                }
            }
            .padding(.vertical, platformValue(tv: 20, touch: 0))
        }
        .scrollClipDisabled()
        .edgeToEdgeStrip()
        #if os(iOS)
        .onGeometryChange(for: CGFloat.self) { proxy in
            // Clamped and whole points: once the strip scrolls away this
            // stops changing, so scrolling the grid doesn't redo the whole
            // screen every frame (docs/MEASURING.md, GRID-SPEED).
            max(0, proxy.frame(in: .named(LibraryLayout.page)).maxY).rounded()
        } action: { bottom in
            stripBottom = bottom
        }
        #endif
        .tvFocusSection()
    }

    #if os(tvOS)
    private var serverHeading: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            Text(server.name)
                .font(AppFont.ui(.title3, weight: .bold))
                .fullTextWraps(1)
            ServerStatsLine(server: server)
        }
        // The focused icon's name gives way first.
        .layoutPriority(1)
    }

    /// Icon-only buttons (John, 2026-11-29: "use icon only to save
    /// space"), with the focused one's name beside them so it's clear what
    /// a click does. Shown once the libraries have loaded.
    @ViewBuilder
    private var optionButtons: some View {
        if loaded, errorMessage == nil, !categories.isEmpty, let selected {
            let options = model.resolvedLibraryOptions(server, selected)
            let filters = options.activeFilter
                .limited(to: model.client(for: server).libraryFilterSupport).activeCount
            let kinds = model.client(for: server).collectionSupport.kinds
            let isRandom = options.sort == .random
            HStack(spacing: Space.l) {
                FocusReader($focusedOption) { option in
                    Text(option.map { optionTitle($0, filters: filters, isRandom: isRandom) } ?? "")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: fixed label
                        .accessibilityIdentifier("library.optionName")
                }
                HStack(spacing: Space.l) {
                    // Its own button, first like on iPhone and iPad (John,
                    // 2026-11-29): a click sorts the library in Random
                    // order, another reshuffles. Focus stays here while the
                    // grid reloads below.
                    Button { model.reshuffle(server, selected) } label: {
                        optionIcon("shuffle")
                    }
                    .focused($focusedOption, equals: .random)
                    .accessibilityLabel(optionTitle(.random, filters: filters, isRandom: isRandom))
                    .accessibilityIdentifier("library.random")
                    .accessibilityValue(isRandom ? "on" : "")
                    Button { showsOptions = true } label: {
                        optionIcon(filters == 0 ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill")
                    }
                    .focused($focusedOption, equals: .sortAndView)
                    .accessibilityLabel(optionTitle(.sortAndView, filters: filters, isRandom: isRandom))
                    .accessibilityIdentifier("library.options")
                    .accessibilityValue(filters == 0 ? "" : filters == 1 ? "1 filter" : "\(filters) filters")
                    ForEach(kinds, id: \.self) { kind in
                        NavigationLink {
                            ServerCollectionsView(server: server, kind: kind)
                        } label: {
                            optionIcon(kind.symbolName)
                        }
                        .focused($focusedOption, equals: .collections(kind))
                        .accessibilityLabel(kind.title)
                        .accessibilityIdentifier("library.collections.\(kind.rawValue)")
                    }
                    NavigationLink {
                        PINGate(reason: "Enter the parental PIN to change libraries and filters.") {
                            CategorySelectionView(server: server)
                        }
                    } label: {
                        optionIcon("checklist")
                    }
                    .focused($focusedOption, equals: .chooseLibraries)
                    .accessibilityLabel(optionTitle(.chooseLibraries, filters: filters, isRandom: isRandom))
                    .accessibilityIdentifier("library.chooseCategories")
                }
                .fixedSize()
            }
        }
    }

    /// Every icon in the same box, so the buttons share one size whatever
    /// the symbol's own proportions (Collections' symbol is taller).
    private func optionIcon(_ systemName: String) -> some View {
        Image(panelName: systemName)
            .font(AppFont.ui(.body, weight: .semibold))
            // Not growing: the box is small, and the focused
            // button's name shows beside them at the full text size.
            .tvLargestText(.large)
            .frame(width: LibraryLayout.optionIcon, height: LibraryLayout.optionIcon)
    }

    private func optionTitle(_ option: LibraryOption, filters: Int, isRandom: Bool) -> String {
        switch option {
        case .random:
            return isRandom ? "Shuffle Again" : "Random Order"
        case .sortAndView:
            return filters == 0 ? "Sort & View" : "Sort & View (\(filters == 1 ? "1 filter" : "\(filters) filters"))"
        case .collections(let kind):
            return kind.title
        case .chooseLibraries:
            return "Choose \(server.kind.categoryNoun)"
        }
    }
    #endif

    /// Back from the grid: focus on the open library's chip.
    private var focusSelectedCategory: (() -> Void)? {
        #if os(tvOS)
        guard let open = (selected ?? categories.first)?.id else { return nil }
        return { focusedCategory = open }
        #else
        return nil
        #endif
    }

    #if os(tvOS)
    /// Closes Sort & View and puts focus back on its button.
    private func closeOptions() {
        showsOptions = false
        DispatchQueue.main.async { focusedOption = .sortAndView }
    }
    #endif

    #if os(iOS)
    /// Asks the server again for its libraries, counts and series. The grid
    /// stays until the new one has its first page (`grids(for:)`).
    private func refresh() async {
        model.forgetLists(from: server)
        refreshes += 1
        await load(recounts: true)
        #if targetEnvironment(macCatalyst)
        await model.loadMacLists(server)
        #endif
    }
    #endif

    private func load(recounts: Bool = false) async {
        let key = model.contentKey(for: server), names = model.clientKey(for: server)
        do {
            let list = try await model.client(for: server).categories().sorted { ($0.order, $0.name) < ($1.order, $1.name) }
            guard !Task.isCancelled else { return }
            categories = list
            loadedKey = key
            model.libraryNames.keep(list, of: server.id, key: names)
            model.refreshLibraryStats(for: server, categories: list, force: recounts)
            if selected == nil || !list.contains(where: { $0.id == selected?.id }) {
                selected = list.first { $0.id == category || $0.id == initialCategory || $0.name == initialCategory } ?? list.first
            }
            errorMessage = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorMessage = ConnectionErrorText.message(for: error)
            let issue = ServerIssue(error: error)
            model.libraryNames.failed(server.id, issue)
            signInIssue = issue.kind == .signIn ? issue : nil
            loadedKey = key
        }
        loaded = true
    }
}

#if targetEnvironment(macCatalyst)
/// Under the title row while something is typed or a filter is on.
private struct LibraryLine: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory
    let search: MacSearch
    @Environment(\.macSeriesPage) private var page

    var body: some View {
        let filter = model.resolvedLibraryOptions(server, category).activeFilter.limited(to: model.client(for: server).libraryFilterSupport)
        let isShown = !filter.isEmpty || !search.words.isEmpty
        ZStack {
            if isShown {
                MacScopeLine(search: search, tokens: filter.tokens) { token in model.changeFilter(server, category) { $0.toggle(token) } }
                    .transition(.opacity)
            }
        }
        .animation(UIAccessibility.isReduceMotionEnabled ? nil : .easeOut(duration: 0.15), value: isShown)
        // The line under the page: "7 of 60".
        .onChange(of: isShown ? MacSeriesPage.Whole(total: model.libraryStats(for: server)?.seriesCount(in: category.id), server: server.name) : nil,
                  initial: true) { page?.whole = $1 }
    }
}

/// A library with the titles found over it: the library itself keeps its place
/// and what's selected (docs/MAC.md, "Search").
private struct SearchedLibrary: ViewModifier {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory?
    let search: MacSearch
    let refreshes: Int
    let table: MacTablePlace?

    func body(content: Content) -> some View {
        // Nothing is over the library before that: the menus are the front page's.
        let isSearched = !search.narrows.isEmpty && (search.isWord || model.client(for: server).filtersTitles)
        ZStack {
            content
                .opacity(search.isNarrowed ? 0 : 1)
                .allowsHitTesting(!search.isNarrowed)
                .accessibilityHidden(search.isNarrowed)
            if isSearched, let category {
                FoundInLibrary(server: server, category: category, search: search, refreshes: refreshes)
                    .safeAreaBar(edge: .top, spacing: 0) { LibraryLine(server: server, category: category, search: search) }
                    .screenMargins()
                    .environment(\.macTable, table)
                    .macSeriesPage(keepsDetails: true)
                    .environment(\.macIsCover, true)
                    .opacity(search.isNarrowed ? 1 : 0)
                    .allowsHitTesting(search.isNarrowed)
            }
        }
        // Not as the found titles leave the screen: under a series' page they stay.
        .onChange(of: isSearched && category != nil) { if !$1 { search.isNarrowed = false } }
        .transformPreference(MacPageCovered.self) { $0 = $0 || search.isNarrowed }
    }
}

/// The titles of one library with the words typed. The ones for the words
/// before stay until the new ones are there; an answer for older words is dropped
/// with its grid.
private struct FoundInLibrary: View {
    @Environment(AppModel.self) private var model
    @Environment(\.macSeriesPage) private var page
    let server: ServerConfig
    let category: MangaCategory
    let search: MacSearch
    let refreshes: Int
    /// `search`'s words once typing paused.
    @State private var words = ""
    @State private var shown: GridLoad?
    /// A server that can't look for titles in one section (OPDS): all of it, read
    /// once and looked through here.
    @State private var all: [SeriesSummary]?
    @State private var loaded = 0
    @State private var failure: String?
    @State private var tries = 0
    @State private var letters: [String]?
    private static let top = "found.top"

    var body: some View {
        let options = model.resolvedLibraryOptions(server, category)
        ScrollViewReader { proxy in
            ScrollView {
                if model.client(for: server).filtersTitles {
                    let loads = loads(options)
                    ZStack(alignment: .topLeading) {
                        ForEach(loads) { load in
                            let waits = load.id != loads[0].id
                            CategoryGridView(server: server, category: category, options: options, filter: load.filter,
                                             display: model.libraryDisplay(server, category), seed: load.seed, jump: nil,
                                             indexLetters: $letters, proxy: proxy, waits: waits) {
                                shown = load
                                search.isNarrowed = true
                            }
                            .opacity(waits ? 0 : 1)
                        }
                    }
                    .id(Self.top)
                } else {
                    readThrough
                }
            }
            .onChange(of: shown?.id) { proxy.scrollTo(Self.top, anchor: .top) }
        }
        .environment(\.macLibraryServer, server.name)
        .task(id: search.words) {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            words = search.words
        }
        .onChange(of: source) { all = nil }
        .task(id: "\(search.isNarrowed)\(tries)|\(source)") {
            guard search.isNarrowed, all == nil, !model.client(for: server).filtersTitles else { return }
            failure = nil
            do {
                let sort = sort
                let whole = try await model.wholeCategory(server, category, filter: .empty, authors: sort.field == .authorAscending) { loaded = $0 ?? 0 }.series
                all = sort.isLocalOrder ? whole.inLocalOrder(sort, seed: model.shuffleSeed(server, category)) : whole
            } catch {
                if !Task.isCancelled { failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
            }
        }
        // Return may have been pressed before they came; a field still typed in
        // keeps the keys.
        .onChange(of: search.isNarrowed) { if $1 { page?.selection.tookKeys() } }
        .onChange(of: words.isEmpty) { if !$1, !model.client(for: server).filtersTitles { search.isNarrowed = true } }
    }

    private var sort: LibrarySort { model.resolvedLibraryOptions(server, category).sort ?? .default }
    /// Another login or content filter, or Refresh: nothing found before stays.
    private var source: String { "\(model.contentKey(for: server))|\(refreshes)|\(sort.rawValue)|\(sort == .random ? model.shuffleSeed(server, category) : 0)" }

    @ViewBuilder private var readThrough: some View {
        if let failure {
            BrowseMessage(title: "Couldn't search \(category.name)", message: failure, systemImage: "exclamationmark.triangle") { tries += 1 }
        } else if let all {
            let found = all.filter { ListSearch.matches(words, in: [$0.title]) }
            if found.isEmpty { MacNoMatch(place: category.name, isLibrary: true) } else {
                SeriesGrid(series: found, display: model.libraryDisplay(server, category))
            }
        } else {
            VStack(spacing: Space.m) {
                ProgressView()
                Text(loaded == 0 ? "Reading \(category.name)…" : "Reading \(category.name): \(loaded.formatted()) series so far…")
                    .font(TextStyle.detail)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("search.reading")
            }
            .frame(maxWidth: .infinity)
            .padding(Space.xxl)
        }
    }

    private func loads(_ options: LibraryOptions) -> [GridLoad] {
        guard !words.isEmpty else { return [] }
        let sort = options.sort ?? .default
        var filter = options.activeFilter.limited(to: model.client(for: server).libraryFilterSupport)
        filter.title = words
        let load = GridLoad(place: "\(category.id)|\(model.contentKey(for: server))", sort: sort, filter: filter, seed: sort == .random ? model.shuffleSeed(server, category) : 0, refreshes: refreshes)
        guard let shown, shown.id != load.id, shown.place == load.place else { return [load] }
        return [shown, load]
    }
}
#endif

#if targetEnvironment(macCatalyst)
/// Letters typed on the page go to `find` while it's on screen.
private struct FindsTitles: ViewModifier {
    let isOn: Bool
    let find: (_ word: String, _ isNew: Bool, UIView) -> Void
    @Environment(\.macSeriesPage) private var page
    @State private var finder = MacTitleFinder()

    func body(content: Content) -> some View {
        content
            .onAppear { finder.find = find }
            .onDisappear { finder.find = { _, _, _ in } }
            // Only its own: the next grid loads behind the one on screen.
            .onChange(of: isOn, initial: true) {
                if $1 { page?.finder = finder } else if page?.finder === finder { page?.finder = nil }
            }
    }
}
#endif

/// A press on the A–Z bar. Each press is new, so the same letter twice
/// jumps twice.
struct LetterJump: Equatable {
    let letter: String
    let id = UUID()
}

private extension [SeriesSummary] {
    /// Random or by author (`LibrarySort.isLocalOrder`).
    func inLocalOrder(_ sort: LibrarySort, seed: UInt64) -> [SeriesSummary] {
        sort == .random ? RandomOrder.shuffled(self, seed: seed) : AuthorOrder.sorted(self, ascending: sort.ascending)
    }
}

/// What a library's grid is loaded for (`ServerLibraryView.gridLoad`).
private struct GridLoad: Identifiable {
    /// The library and the login.
    let place: String
    let sort: LibrarySort
    /// Limited to what the server supports.
    let filter: LibraryFilter
    /// The Random order's seed; 0 otherwise.
    let seed: UInt64
    let refreshes: Int

    var id: String { "\(place)|\(sort.rawValue)|\(seed)|\(filter.key)|\(refreshes)" }

    /// The library's options now, in this grid's order.
    func applied(to options: LibraryOptions) -> LibraryOptions {
        var options = options
        options.sort = sort
        return options
    }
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
    /// The index's letters: exactly those the category's titles start
    /// with when the server tells, else every
    /// letter of the scripts at both ends of the list and in the loaded
    /// pages.
    @Binding var indexLetters: [String]?
    /// `indexLetters` came from every title, not from scripts seen so far.
    @State private var exactLetters = false
    /// Fallback: the scripts seen so far.
    @State private var seenGroups: Set<AlphabetIndex.Group> = []
    let proxy: ScrollViewProxy
    /// Loading unseen behind the grid it replaces (`grids(for:)`).
    let waits: Bool
    /// The first page came, or failed.
    let onReady: () -> Void

    @State private var pager = LibraryPager<SeriesSummary>()
    /// iPhone and iPad: the page's selection, which picks from these series.
    @Environment(\.seriesSelection) private var selection
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSeriesPage) private var macSeriesPage
    #endif
    /// Random and Author order: the whole category, shuffled or sorted
    /// by author, paged locally.
    @State private var shuffled: [SeriesSummary]?
    /// Random and Author order: series loaded so far while the whole
    /// category loads; nil while finding authors (`AppModel.wholeCategory`).
    @State private var wholeLoaded: Int? = 0
    /// The category had more than `WholeCategory.maxItems` series.
    @State private var truncated = false
    /// Books the server left out of this list (a Calibre library past
    /// 20,000 books, John 2026-12-13: say so).
    @State private var leftOut = 0
    /// The whole category has taken over a second: say how far it got,
    /// rather than flash the line for a load that's done at once.
    @State private var showsWholeProgress = false
    @State private var isJumping = false
    /// The furthest blank poster shown so far (`fillReservedSlots`).
    @State private var wantedPlace = 0
    @State private var isFillingSlots = false
    #if os(iOS)
    /// Where and when the index last scrolled.
    @State private var lastJump: (ref: SeriesRef, at: Date)?
    /// Series this close to the end of a loaded list are reached by
    /// showing the end (two rows of an iPhone grid, so they're on screen).
    private static let endRun = 6
    #endif
    /// The jump in progress; a newer letter (sliding along the index)
    /// cancels it.
    @State private var jumpTask: Task<Void, Never>?
    @FocusState private var focused: SeriesRef?

    private var sort: LibrarySort { options.sort ?? .default }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if pager.isEmpty, !filter.title.isEmpty {
                #if targetEnvironment(macCatalyst)
                MacNoMatch(place: category.name, isLibrary: true,
                           clearFilters: filter.tokens.isEmpty ? nil : { model.changeFilter(server, category) { $0 = .empty } })
                #endif
            } else if pager.isEmpty, !filter.isEmpty {
                BrowseMessage(title: "Nothing matches your filters",
                              message: "No series in \(category.name) match its filters.",
                              systemImage: "line.3.horizontal.decrease.circle")
                Button {
                    var own = model.libraryOptions(server, category)
                    own.filter = .empty
                    model.setLibraryOptions(own, server, category)
                } label: {
                    Label("Show Everything", panelImage: "xmark.circle")
                }
                .accessibilityIdentifier("library.clearFilters")
                .centeredFocusRow()
            } else if pager.isEmpty {
                #if targetEnvironment(macCatalyst)
                BrowseMessage(title: "\(category.name) is empty", systemImage: "tray",
                              link: AnyView(Button("Refresh") { MacPages.shared.front(MacAction.self)?.run() }))
                #else
                BrowseMessage(title: "\(category.name) is empty", systemImage: "tray")
                #endif
            } else {
                if truncated {
                    Text("Only the first \(WholeCategory.maxItems.formatted()) series are in this order.")
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("library.sortStoppedEarly")
                }
                if leftOut > 0 {
                    Text("\(leftOut.formatted()) older books aren't shown: the app reads the newest \(CalibreClient.maxBooks.formatted()) of a Calibre library.")
                        .font(TextStyle.detail)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("library.booksLeftOut")
                }
                SeriesGrid(series: pager.items, rightToLeft: options.gridIsRightToLeft(defaultDirection: model.defaultReaderSettings.direction), focus: $focused,
                           display: display, reservedSlots: reservedSlots, total: total, hasMore: total == nil && pager.hasMore) { index in
                    if index >= pager.items.count {
                        // A blank poster came on screen: load pages until
                        // they reach it (a fast scroll can go far ahead).
                        wantedPlace = max(wantedPlace, index)
                        Task { await fillReservedSlots() }
                    } else if pager.shouldLoadMore(afterShowing: index) {
                        Task { await loadMore() }
                    }
                }
            }
            if let error = pager.errorMessage {
                BrowseMessage(title: "Couldn't load more", message: error, systemImage: "exclamationmark.triangle") {
                    pager.retry()
                    Task { await loadMore() }
                }
            } else if reservedSlots == 0, pager.isLoading || (isJumping && pager.hasMore) {
                // A jump within the loaded series is instant: no spinner,
                // which grew the grid's end each time a finger slid over
                // the index and made it spring back (John 2026-12-03).
                VStack(spacing: 16) {
                    ProgressView().showsLateOnMac()
                    if let wholeProgress {
                        Text(wholeProgress)
                            .font(TextStyle.detail)
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("library.wholeProgress")
                    }
                }
                .frame(maxWidth: .infinity).padding(40)
            }
        }
        .task {
            // The letters stay with the grid on screen.
            if !waits { indexLetters = nil }
            // Back before the page stopped by leaving has ended: after it.
            while pager.isLoading, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(50)) }
            await loadMore()
            await findIndexLetters()
        }
        .onChange(of: pager.isInitialLoad) { _, loading in
            if !loading { onReady() }
        }
        #if targetEnvironment(macCatalyst)
        .macLoadsRest(isOn: !waits, of: $pager, loadMore: loadMore)
        .modifier(FindsTitles(isOn: !waits && sort.isTitleOrder) { word, isNew, view in
            jumpTask?.cancel()
            let selected = pager.items.firstIndex { $0.ref == macSeriesPage?.selection.rules.lead?.ref }
            jumpTask = Task { await find(word, from: selected.map { $0 + (isNew ? 1 : 0) } ?? 0, in: view) }
        })
        #endif
        // The series a slide or Select All can pick, in the grid's order.
        .onChange(of: waits ? nil : pager.items.map(\.id), initial: true) {
            guard !waits else { return }
            selection?.items = pager.items
            selection?.keepOnly(pager.items)
        }
        .onChange(of: pager.items.count) { _, _ in
            guard indexLetters != nil, !exactLetters else { return }
            let loaded = AlphabetIndex.groups(in: pager.items.lazy.map(\.title))
            if !loaded.isSubset(of: seenGroups) {
                seenGroups.formUnion(loaded)
                indexLetters = AlphabetIndex.letters(for: seenGroups)
            }
        }
        .onChange(of: jump) { _, request in
            guard let request else { return }
            #if os(iOS)
            jumpTask?.cancel()
            jumpTask = Task { await perform(request) }
            #else
            Task { await perform(request) }
            #endif
        }
    }

    /// The library's own count, while the grid shows all of it.
    private var total: Int? {
        guard filter.isEmpty, pager.hasMore else { return nil }
        return model.libraryStats(for: server)?.seriesCount(in: category.id).map { max($0, pager.items.count) }
    }

    /// Apple TV: blank posters after the loaded ones, up to the library's
    /// count (Library > the library's number), so the grid is its full
    /// length from the start (John 2026-12-09: the scroll bar jumped back
    /// up each time a page arrived, and a fast scroll stopped at the last
    /// loaded poster). Only without filters, which the count doesn't
    /// reflect, and with a known count; none once every page is in.
    private var reservedSlots: Int {
        #if os(tvOS)
        guard filter.isEmpty else { return 0 }
        return pager.reservedSlots(expected: model.libraryStats(for: server)?.seriesCount(in: category.id))
        #else
        return 0
        #endif
    }

    /// Loads pages, one after another, until they reach the furthest blank
    /// poster that has come on screen (`wantedPlace`).
    private func fillReservedSlots() async {
        guard !isFillingSlots else { return }
        isFillingSlots = true
        defer { isFillingSlots = false }
        while !Task.isCancelled, pager.needsPages(toReach: wantedPlace) {
            if pager.isLoading {
                try? await Task.sleep(for: .milliseconds(100))
                continue
            }
            let before = pager.items.count
            await loadMore()
            // A page with nothing new (or a failure): stop rather than spin.
            if pager.items.count == before { break }
        }
    }

    private func loadMore() async {
        guard let ticket = pager.beginLoad() else { return }
        do {
            let client = model.client(for: server)
            let page: Paged<SeriesSummary>
            if sort.isLocalOrder {
                // No server shuffles with a seed or sorts by author: load
                // the category in title order once, shuffle or sort it,
                // page through it here.
                if shuffled == nil {
                    let reveal = Task {
                        try? await Task.sleep(nanoseconds: 1_000_000_000)
                        if !Task.isCancelled { showsWholeProgress = true }
                    }
                    defer { reveal.cancel() }
                    let whole = try await model.wholeCategory(server, category, filter: filter,
                                                              authors: sort.field == .authorAscending) { wholeLoaded = $0 }
                    truncated = whole.truncated
                    shuffled = whole.series.inLocalOrder(sort, seed: seed)
                }
                page = RandomOrder.page(ticket.page, of: shuffled ?? [], pageSize: pager.pageSize)
            } else {
                page = try await client.series(in: category, page: ticket.page,
                                               pageSize: pager.pageSize, sort: sort, filter: filter)
            }
            if page.leftOut > 0 { leftOut = page.leftOut }
            pager.finish(ticket, page)
        } catch {
            pager.fail(ticket, error)
        }
    }

    /// "Loading 4,200 of 10,000 series…" while Random or Author order loads
    /// the whole category: the total only without a filter, as the
    /// library's count counts everything; nil before the first page and
    /// in the first second.
    private var wholeProgress: String? {
        guard showsWholeProgress, shuffled == nil, sort.isLocalOrder else { return nil }
        guard let loaded = wholeLoaded else { return "Finding authors…" }
        guard loaded > 0 else { return nil }
        if filter.isEmpty, let total = model.libraryStats(for: server)?.seriesCount(in: category.id), total >= loaded {
            return "Loading \(loaded.formatted()) of \(total.formatted()) series…"
        }
        return "Loading \(loaded.formatted()) series…"
    }

    /// Which letters the index shows. Servers that hold the whole
    /// category (Suwayomi) name exactly the letters its titles start with.
    /// Others (Kavita pages on the server) show every letter of the scripts
    /// in the first page and the first page in the opposite title order
    /// (Korean and Japanese sort after Latin), growing as pages load.
    private func findIndexLetters() async {
        // The Mac has no index: letters are typed.
        guard !Platform.isMac else { return }
        let titles = pager.items.map(\.title)
        let client = model.client(for: server)
        // Exact letters stay put as pages load, so the column never shifts
        // under a finger.
        if sort.isTitleOrder, let exact = try? await client.titleIndexLetters(in: category, filter: filter) {
            guard !Task.isCancelled else { return }
            exactLetters = true
            indexLetters = AlphabetIndex.letters(present: exact)
            return
        }
        var groups = AlphabetIndex.groups(in: titles)
        if sort.isTitleOrder, pager.hasMore {
            if let page = try? await client.series(in: category, page: 1, pageSize: pager.pageSize,
                                                   sort: sort.reversed, filter: filter) {
                groups.formUnion(AlphabetIndex.groups(in: page.items.map(\.title)))
            }
        }
        guard !Task.isCancelled else { return }
        seenGroups = groups.union(AlphabetIndex.groups(in: pager.items.map(\.title)))
        indexLetters = AlphabetIndex.letters(for: seenGroups)
    }

    #if targetEnvironment(macCatalyst)
    /// Typed letters: the next title from `start` on that starts with them. Loads
    /// pages while one can still come, then goes round to the first.
    private func find(_ word: String, from start: Int, in view: UIView) async {
        while !Task.isCancelled {
            let found = AlphabetIndex.title(startingWith: word, in: pager.items.map(\.title), from: start)
            let canCome = pager.hasMore && pager.errorMessage == nil
                && AlphabetIndex.canFollow(pager.items.suffix(10).map(\.title), word, descending: sort == .titleDescending)
            if let found, found >= start || !canCome { return await macSeriesPage?.pick(pager.items[found].ref, in: view) ?? () }
            guard canCome else { return }
            // In a task of its own: the next letter stops this search, not the page
            // on its way.
            if pager.isLoading { try? await Task.sleep(for: .milliseconds(50)) } else { await Task { await loadMore() }.value }
        }
    }
    #endif

    /// Loads pages until the letter is reached, then scrolls there and
    /// focuses the first poster at or after it.
    private func perform(_ request: LetterJump) async {
        guard sort.isTitleOrder else { return }
        isJumping = true
        defer { isJumping = false }
        var target: Int?
        var attempts = 0
        var loadedMore = false
        while target == nil, attempts < 500 {
            if Task.isCancelled { return }
            attempts += 1
            switch AlphabetIndex.jump(to: request.letter, in: pager.items.map(\.title),
                                      descending: sort == .titleDescending, hasMore: pager.hasMore) {
            case .index(let i):
                target = i
            case .none:
                return
            case .needsMore:
                if pager.errorMessage != nil { return }
                loadedMore = true
                if pager.isLoading {
                    try? await Task.sleep(for: .milliseconds(100))
                } else {
                    // In a task of its own: the next letter under the finger
                    // stops this jump, not the page on its way.
                    await Task { await loadMore() }.value
                }
            }
        }
        guard !Task.isCancelled, let target, pager.items.indices.contains(target) else { return }
        let ref = pager.items[target].ref
        #if os(iOS)
        // Sliding over letters that all land on the same series: stay put.
        // Scrolling there again each time bounced the grid, past its end
        // near the bottom (John 2026-12-03).
        // (A press after a pause always scrolls, in case the grid moved.)
        if ref == lastJump?.ref, !loadedMore, Date().timeIntervalSince(lastJump?.at ?? .distantPast) < 0.6 {
            lastJump = (ref, Date())
            return
        }
        lastJump = (ref, Date())
        // Near the end of a fully loaded list, a series can't reach the
        // top: pin the last series to the bottom instead of asking for a
        // spot past the end, which overshot and sprang back.
        let nearEnd = !pager.hasMore && target >= pager.items.count - Self.endRun
        let (scrollRef, anchor): (SeriesRef, UnitPoint) = nearEnd ? (pager.items[pager.items.count - 1].ref, .bottom)
                                                                  : (ref, .top)
        // Like the system section index: straight there, no animation, as
        // the finger slides. Items from a page that just arrived aren't
        // laid out yet, so scroll again once they are.
        proxy.scrollTo(scrollRef, anchor: anchor)
        try? await Task.sleep(for: .milliseconds(loadedMore ? 300 : 80))
        guard !Task.isCancelled else { return }
        proxy.scrollTo(scrollRef, anchor: anchor)
        #else
        _ = loadedMore
        // Posters from a page that just arrived aren't laid out yet; give
        // the grid a moment, then scroll again once they are.
        try? await Task.sleep(for: .milliseconds(150))
        withMotion { proxy.scrollTo(ref, anchor: .top) }
        try? await Task.sleep(for: .milliseconds(350))
        proxy.scrollTo(ref, anchor: .top)
        try? await Task.sleep(for: .milliseconds(150))
        focused = ref
        #endif
    }
}

#if os(tvOS)
/// The icon buttons on a server's library row (tvOS).
enum LibraryOption: Hashable {
    case random
    case sortAndView
    case collections(ServerCollectionKind)
    case chooseLibraries
}
#endif

#if os(iOS)
/// Pages the server library's "…" menu opens.
enum LibraryMenuRoute: Hashable, Identifiable {
    case collections(ServerCollectionKind)
    case chooseCategories
    case settings

    var id: Self { self }
}
#endif

enum LibraryLayout {
    /// The coordinate space of a server's library page (iPhone/iPad).
    static let page = "library.page"
    #if os(tvOS)
    /// The box every option icon on the server's row is drawn in.
    static let optionIcon: CGFloat = 36
    /// The box the A–Z bar is centred in, from the grid's trailing edge
    /// (x 1840) to past the screen's: 36 pt letters plus the bar's own
    /// 10 pt trailing padding centred in 90 pt puts the letters' centre at
    /// x 1880, the middle of the 80 pt margin, so a focused letter keeps
    /// about 17 pt from the last poster column and from the screen edge.
    static let jumpBarBox: CGFloat = Layout.safeSide + 10
    #endif
}
