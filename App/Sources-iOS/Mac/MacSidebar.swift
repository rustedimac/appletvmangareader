#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// What the sidebar does for the rest of the main window: a new list's name, or
/// another one for a list, is typed in its row.
@MainActor @Observable
final class MacLists {
    static let shared = MacLists()
    /// The list whose name is being typed.
    var naming: UUID?
    /// New Smart List…: its name, then its rules.
    var asksSmartList = false
    /// One of a list's own pages to open on it (Edit Rules, Reorder).
    var asked: (list: UUID, page: any Hashable)?
    /// In a list just made: "Also Add to Favorites?" waits for its name.
    @ObservationIgnored private var added: [SeriesSummary] = []

    /// "New List", with `series` in it. `offersUndo`: they were dropped.
    func make(with series: [SeriesSummary] = [], offersUndo: Bool = false, _ model: AppModel) {
        guard let list = model.createList(named: "New List") else { return }
        if !series.isEmpty { model.addSeries(series, toList: list.id, offersFavorites: false) }
        added = series
        if offersUndo {
            model.offerUndo("Made a list", as: "New List",
                            while: { [weak model] in model?.readingList(list.id)?.items.map(\.ref) }) { [weak model] in model?.deleteList(list.id) }
        }
        naming = list.id
    }

    /// `name`: nil when it stays.
    func named(_ list: UUID, _ name: String?, _ model: AppModel) {
        if let name { model.renameList(list, to: name) }
        guard naming == list else { return } // another one's turn already
        naming = nil
        if model.readingList(list)?.items.isEmpty == false { model.offerFavoritesIfDue(added) }
        added = []
    }
}

extension EnvironmentValues {
    /// In the main window: its sidebar takes a list's name.
    @Entry var macNamesListsInSidebar = false
}

/// The main window's sidebar: Home, the servers with their libraries, what's
/// collected, and every list (docs/MAC.md, "Sidebar").
struct MacSidebar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.featureAccess) private var featureAccess
    @Environment(\.openWindow) private var openWindow
    @Binding var place: MacPlace?
    /// The servers whose libraries show, by id with a comma between them.
    @AppStorage(String.openServersKey) private var openServers = ""
    @State private var deleting: ReadingList?
    @State private var removing: ServerConfig?
    /// Downloads what's dropped on Downloads, with a page's own question.
    @State private var downloading = MacSeriesPage()

    var body: some View {
        ScrollViewReader { rows in
            List(selection: $place) {
                row(.home, "Home", "house")
                Section {
                    // By place: a row with a badge is picked by its id, not its tag.
                    ForEach(model.servers, id: \.macPlace, content: serverRows)
                } header: {
                    header("Servers", adds: "Add Server", id: "addServer", items: model.isGuest ? [] : [("Add Server…", addServer)])
                }
                Section {
                    ForEach(CollectionView.sections(model), id: \.macPlace) { section in
                        row(.collection(section), section.title, section.symbolName,
                            count: section == .updates && model.newChapters.chapterCount > 0
                                ? model.newChapters.chapterCount : nil,
                            takes: section == .favorites ? .favorites : section == .downloads ? .downloads : .other) { series in
                            if section == .downloads {
                                downloading.download(.unread, of: series, model)
                            } else {
                                model.dropCovers(series, on: .collection(section))
                            }
                        }
                        .contextMenu { collectionMenu(section) }
                    }
                } header: {
                    header("Collection", more: [("Check for New Chapters", { Task { await model.refreshStaleFavorites(maxAge: 0) } })])
                }
                Section {
                    ForEach(model.readingLists, id: \.macPlace) { list in
                        MacListRow(list: list, isSelected: marked == .list(list.id), isUnder: isUnder(.list(list.id))) { deleting = list } open: { place = .list(list.id) }
                            .tag(MacPlace.list(list.id))
                    }
                } header: {
                    header("Lists", adds: "New List", id: "newList", takes: .newList, drop: {
                        MacLists.shared.make(with: $0, offersUndo: true, model)
                    }, items: newLists)
                }
            }
            .background { MacHeaderMenu(items: (model.isGuest ? [] : [("Add Server…", addServer)]) + newLists) }
            // A new list's row is the last one, maybe out of sight.
            .onChange(of: MacLists.shared.naming) { _, list in
                if let list { rows.scrollTo(MacPlace.list(list)) }
            }
        }
        .listStyle(.sidebar)
        .environment(\.defaultMinListRowHeight, MacWindowMetrics.sidebarRow)
        // A header as far from its first row as the rows from each other.
        .environment(\.defaultMinListHeaderHeight, MacWindowMetrics.sidebarRow)
        .listSectionSpacing(MacWindowMetrics.sidebarSections)
        .accessibilityIdentifier("mac.sidebar")
        // Return on a list's row, as in Finder.
        .onKeyPress(.return) {
            guard case .list(let id) = place, MacLists.shared.naming == nil else { return .ignored }
            MacLists.shared.naming = id
            return .handled
        }
        .deleteListAlert($deleting)
        .background { Color.clear.accessibilityHidden(true).modifier(MacPageAlerts(page: downloading)) }
        .background {
            Color.clear.accessibilityHidden(true)
                .confirmRemoval(of: removing, isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }))
        }
        .background {
            // Apart from the delete question: of two on one view only one shows.
            Color.clear.accessibilityHidden(true)
                .listNamePrompt(Binding(get: { MacLists.shared.asksSmartList ? .newSmart : nil }, set: { MacLists.shared.asksSmartList = $0 != nil })) { list in
                    place = .list(list.id)
                    MacLists.shared.asked = (list.id, SmartListEditorRoute(id: list.id))
                }
        }
        // The click that opens the rows is the one that opens the page; only
        // the arrow closes them.
        .onChange(of: place) { _, new in
            switch new {
            case .server(let id), .library(let id, _), .serverLists(let id, _): openServers.setOpen(id, true)
            default: break
            }
            UIResponder.endTyping() // a name being typed is done
        }
        .onChange(of: MacSeriesRequest.shared.library) { _, shown in
            if case .library(let id, _) = shown { openServers.setOpen(id, true) }
        }
        // The number beside Updates, or a series' page would be the first to
        // find its new chapters. After a pause, so the last check is an hour old.
        .task(id: model.contentKey) {
            while !Task.isCancelled {
                await model.refreshStaleFavorites()
                try? await Task.sleep(for: .seconds(3700))
            }
        }
        // The counts of the smart lists.
        .task(id: model.readingLists.map { model.smartListTaskID($0.id) }) {
            for list in model.readingLists { await model.loadSmartList(list.id, after: .milliseconds(600), recounts: false) }
        }
    }

    /// The row of what is shown: a library opened from a series' page has its own.
    /// Drawn only (`MacRowDeselected`).
    private var marked: MacPlace? { MacSeriesRequest.shared.library ?? place }

    /// The page that library was opened over.
    private func isUnder(_ row: MacPlace) -> Bool { row == place && row != marked }

    // MARK: Servers

    @ViewBuilder
    private func serverRows(_ server: ServerConfig) -> some View {
        let rows = model.macRows(server)
        let isOpen = openServers.hasOpen(server.id)
        // One Home stopped waiting for at launch too, until it answers.
        let slow = SlowServersNote.shared.names.contains(server.name) ? model.home.sections(for: model.contentKey).first { $0.id == server.id } : nil
        let issue = model.serverIssue(for: server) ?? model.serverHealth.visibleIssue(model.libraryNames.issue(of: server.id), for: server.id) ?? slow?.issue
            ?? (server.kind.requiresLogin && model.credential(for: server) == nil ? ServerIssue(error: MangaError.missingCredential) : nil)
        MacSidebarRow(title: server.name, image: "server.rack", isSelected: isSelected(server, isOpen ? rows : []), isUnder: isUnder(server.macPlace),
                      count: model.libraryStats(for: server)?.totalSeries, issue: issue,
                      isOpen: rows.isEmpty ? nil : isOpen, toggle: {
            openServers.setOpen(server.id, !isOpen)
        })
        .help(issue.map { "\($0.title). \($0.message)" } ?? server.name)
        .tag(server.macPlace)
        .contextMenu { MacServerMenuItems(server: server, removing: $removing) }
        .accessibilityIdentifier("mac.sidebar.\(server.name)")
        .onChange(of: slow.map { $0.issue == nil }) { _, answered in
            if answered == true { SlowServersNote.shared.names.removeAll { $0 == server.name } }
        }
        // Again when it's back.
        .task(id: "\(model.libraryStatsTaskID(for: server))#\(model.serverHealth.isConfirmedDown(server.id))") { await model.loadMacLibraries(server) }
        if isOpen {
            ForEach(rows, id: \.self) { row in
                switch row {
                case .library(_, let id):
                    let name = model.macLibraries(server).first { $0.id == id }?.name ?? ""
                    inside(server, row, name, "books.vertical", count: model.libraryStats(for: server)?.seriesCount(in: id))
                case .serverLists(_, let kind): inside(server, row, kind.title, kind.symbolName, count: nil)
                default: EmptyView()
                }
            }
        }
    }

    private func inside(_ server: ServerConfig, _ own: MacPlace, _ title: String, _ image: String, count: Int?) -> some View {
        MacSidebarRow(title: title, image: image, isSelected: marked == own, isUnder: isUnder(own), count: count, isInside: true)
            .help(title)
            .tag(own)
            .contextMenu {
                Button("Open") { place = own }
                Button("Refresh") { model.refreshMacServer(server) }
            }
            .accessibilityIdentifier("mac.sidebar.\(server.name).\(title)")
    }

    /// It stands for what's open of it and has no row of its own: its one
    /// library, or any with its rows closed.
    private func isSelected(_ server: ServerConfig, _ rows: [MacPlace]) -> Bool {
        switch marked {
        case .library(server.id, _)?, .serverLists(server.id, _)?: !rows.contains(marked!)
        default: marked == server.macPlace
        }
    }

    private var newLists: [MacHeaderMenu.Item] {
        [("New List", { MacLists.shared.make(model) })]
            + (featureAccess.isUnlocked(.smartLists) ? [("New Smart List…", { MacLists.shared.asksSmartList = true })] : [])
    }

    /// Add Server…, open in Settings.
    private func addServer() {
        MacServerSettings.shared.request = .init(addsServer: true)
        openWindow(id: MacWindow.settings, value: MacWindow.settings)
    }

    // MARK: Rows

    /// Open, and what the page's own menu offers without the page.
    @ViewBuilder
    private func collectionMenu(_ section: CollectionSection) -> some View {
        Button("Open") { place = .collection(section) }
        switch section {
        case .updates:
            Divider()
            UpdatesMenuItems(updates: model.newChapters, run: { action in
                Task {
                    do { try await action() } catch {
                        downloading.failure = SelectionFailure(title: "Something went wrong", message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                    }
                }
            }) { Task { await model.refreshStaleFavorites(maxAge: 0) } }
        case .favorites: Button("Refresh") { Task { await model.refreshStaleFavorites(maxAge: 0) } }
        case .downloads: DownloadsMenuItems()
        default: EmptyView()
        }
    }

    private func row(_ place: MacPlace, _ title: String, _ image: String, count: Int? = nil, takes: CoverDrop = .other,
                     drop: @escaping ([SeriesSummary]) -> Void = { _ in }) -> some View {
        MacDropRow(takes: takes, drop: drop) {
            MacSidebarRow(title: title, image: image, isSelected: place == marked, isUnder: isUnder(place), count: count, isLit: $0)
        }
            .help(title)
            .tag(place)
            .accessibilityIdentifier("mac.sidebar.\(title)")
    }

    private func header(_ title: String, adds: String = "", id: String = "", takes: CoverDrop = .other,
                        drop: @escaping ([SeriesSummary]) -> Void = { _ in }, items: [MacHeaderMenu.Item] = [],
                        more: [MacHeaderMenu.Item] = []) -> some View {
        MacDropRow(takes: takes, drop: drop) { MacSidebarHeader(title: title, adds: adds, isLit: $0, items: items) }
            .background { MacHeaderMenu(items: items + more) }
            .accessibilityIdentifier("mac.sidebar.\(id)")
    }
}

/// The servers whose libraries show in the sidebar.
private extension String {
    static let openServersKey = "mac.openServers"

    func hasOpen(_ id: UUID) -> Bool { contains(id.uuidString) }

    mutating func setOpen(_ id: UUID, _ isOpen: Bool) {
        guard hasOpen(id) != isOpen else { return }
        let others = split(separator: ",").map(String.init).filter { $0 != id.uuidString }
        self = (isOpen ? others + [id.uuidString] : others).joined(separator: ",")
    }
}

/// A server's menu, in the sidebar and on its row in Settings.
struct MacServerMenuItems: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @AppStorage(String.openServersKey) private var openServers = ""
    let server: ServerConfig
    /// Asks first (`confirmRemoval`).
    @Binding var removing: ServerConfig?

    var body: some View {
        let isOpen = openServers.hasOpen(server.id)
        Button("Open") {
            MacSeriesRequest.shared.place = server.macPlace
            openWindow(id: MacWindow.main, value: MacWindow.main)
        }
        // Settings lists the ones turned off for this profile too.
        .disabled(!model.servers.contains { $0.id == server.id })
        if !model.macRows(server).isEmpty { Button("\(isOpen ? "Hide" : "Show") \(server.kind.categoryNoun)") { openServers.setOpen(server.id, !isOpen) } }
        Button("Refresh") { model.refreshMacServer(server) }
        if !model.isGuest {
            let kind = server.kind == .folder ? "Folder" : "Server"
            let isBuiltIn = server.kind == .freeLibrary || BooksLibrary.isBooks(server)
            Divider()
            Button("\(kind) Settings…", action: openSettings)
            // Behind the parental PIN the server's settings ask for it first.
            Button("Remove \(isBuiltIn ? server.name : kind)…", role: .destructive) {
                if model.hasParentalPIN { openSettings() } else { removing = server }
            }
        }
    }

    private func openSettings() { MacServerSettings.shared.open(server.id, openWindow) }
}

/// Where there are no servers: as "+" beside Servers, and the free one.
struct MacAddServerButtons: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        if !model.isGuest {
            HStack(spacing: Space.s) {
                Button("Add Server…") {
                    MacServerSettings.shared.request = .init(addsServer: true)
                    openWindow(id: MacWindow.settings, value: MacWindow.settings)
                }
                .accessibilityIdentifier("browse.addServer")
                if !model.state.hasFreeLibrary {
                    Button("Add the Free Library") { model.restoreFreeLibrary() }.accessibilityIdentifier("browse.addFreeLibrary")
                }
            }
        }
    }
}

/// A right-click menu for a section's header, where the list shows no
/// `contextMenu`: on its whole row, word and all. Behind the list itself: for a
/// click on none of its rows.
private struct MacHeaderMenu: UIViewRepresentable {
    typealias Item = (title: String, run: () -> Void)
    let items: [Item]

    final class Mark: UIView {
        var menu: UIContextMenuInteraction?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let menu, window != nil else { return }
            if let row = sequence(first: self, next: \.superview).first(where: { $0 is UICollectionReusableView }) { return row.addInteraction(menu) }
            // The list is made a moment after its background, beside it.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                let list = sequence(first: self, next: \.superview).lazy.compactMap { Self.list(in: $0) }.first
                if let list, menu.view !== list { list.addInteraction(menu) }
            }
        }

        private static func list(in view: UIView) -> UICollectionView? {
            view as? UICollectionView ?? view.subviews.lazy.compactMap { list(in: $0) }.first
        }
    }

    func makeUIView(context: Context) -> Mark {
        let mark = Mark()
        mark.isUserInteractionEnabled = false
        mark.menu = UIContextMenuInteraction(delegate: context.coordinator)
        return mark
    }

    func updateUIView(_ mark: Mark, context: Context) { context.coordinator.items = items }

    static func dismantleUIView(_ mark: Mark, coordinator: Coordinator) {
        if let menu = mark.menu { menu.view?.removeInteraction(menu) }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIContextMenuInteractionDelegate {
        var items: [Item] = []

        func contextMenuInteraction(_ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint) -> UIContextMenuConfiguration? {
            guard !items.isEmpty else { return nil }
            // Over the list: only beside its rows.
            if let list = interaction.view as? UICollectionView,
               sequence(first: list.hitTest(location, with: nil) ?? list, next: \.superview).contains(where: { $0 is UICollectionReusableView }) { return nil }
            let actions = items.map { item in UIAction(title: item.title) { _ in item.run() } }
            return UIContextMenuConfiguration(actionProvider: { _ in UIMenu(children: actions) })
        }
    }
}

/// Smaller and heavier than the rows, as in the Mac's own sidebars.
private struct MacSidebarHeader: View {
    let title: String
    let adds: String
    let isLit: Bool
    /// One is the plus itself, several are its menu.
    let items: [MacHeaderMenu.Item]
    private static let add: CGFloat = 20

    var body: some View {
        HStack(spacing: 0) {
            Text(title).font(AppFont.ui(.caption2, weight: .semibold)) // design-ok: a Mac sidebar's header
            Spacer(minLength: 0)
            if !items.isEmpty {
                Group {
                    if items.count == 1 {
                        Button(action: items[0].run) { plus }
                    } else {
                        Menu {
                            ForEach(items, id: \.title) { item in Button(item.title, action: item.run) }
                        } label: { plus }
                            .menuIndicator(.hidden)
                    }
                }
                .buttonStyle(.plain)
                .help(adds)
                .accessibilityLabel(adds)
                .padding(.trailing, -Space.s) // over the rows' counts
            }
        }
        .foregroundStyle(isLit ? AppColor.onTintFill : Color.secondary)
        .background {
            if isLit { RoundedRectangle(cornerRadius: Radius.small).fill(AppColor.tintFill)
                // As wide as the rows; the system ends a header sooner.
                .padding(.leading, -Space.s).padding(.trailing, -Space.l) }
        }
    }

    private var plus: some View {
        Image(panelName: "plus").imageScale(.small)
            .frame(width: Self.add, height: Self.add)
            .hoverFill()
            .padding(.trailing, -Space.xs) // the glyph over the rows' counts
            .frame(width: MacWindowMetrics.sidebarRow, height: MacWindowMetrics.sidebarRow, alignment: .trailing)
            .contentShape(Rectangle())
    }
}

/// A row that lights up while covers it takes are over it.
private struct MacDropRow<Row: View>: View {
    let takes: CoverDrop
    let drop: ([SeriesSummary]) -> Void
    @ViewBuilder let row: (Bool) -> Row
    @State private var isLit = false

    var body: some View { row(isLit).takesCovers(takes, lit: $isLit, drop: drop) }
}

/// A list's row. Its name is typed here too.
private struct MacListRow: View {
    @Environment(AppModel.self) private var model
    let list: ReadingList
    let isSelected: Bool
    let isUnder: Bool
    let delete: () -> Void
    let open: () -> Void

    var body: some View {
        let isNaming = MacLists.shared.naming == list.id
        let count = model.listCount(list.id)
        MacDropRow(takes: .list(isSmart: list.isSmart), drop: { model.dropCovers($0, on: list.macPlace) }) {
            MacSidebarRow(title: list.name, image: list.isSmart ? "line.3.horizontal.decrease.circle" : "checklist",
                          isSelected: isSelected, isUnder: isUnder, count: count == 0 && model.smartListIsCounting(list.id) ? nil : count, isLit: $0,
                          naming: isNaming ? { MacLists.shared.named(list.id, $0, model) } : nil)
        }
            .help(list.name)
            .simultaneousGesture(TapGesture(count: 2).onEnded { MacLists.shared.naming = list.id })
            .contextMenu {
                Button("Open", action: open)
                ListMenuItems(id: list.id, rename: { MacLists.shared.naming = list.id }, open: { page in
                    open()
                    MacLists.shared.asked = (list.id, page)
                }, delete: delete).menuInk()
            }
            .accessibilityIdentifier("mac.sidebar.list.\(list.name)")
    }
}

/// The field for a list's name, all of it selected.
struct MacNameField: View {
    let name: String
    /// Nil: Escape, the name stays.
    let done: (String?) -> Void
    @State private var text = ""
    @State private var isDone = false
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField("List name", text: $text)
            .textFieldStyle(.plain)
            .font(SettingsFieldFont.text)
            .focused($isFocused)
            .padding(.horizontal, Space.xs)
            .padding(.vertical, 1)
            .background(Color(uiColor: .systemBackground), in: RoundedRectangle(cornerRadius: Space.xs))
            .overlay { RoundedRectangle(cornerRadius: Space.xs).strokeBorder(AppColor.tintFill, lineWidth: 2) } // chrome-ok: a text field's focus ring
            .foregroundStyle(Color(uiColor: .label))
            .onAppear {
                text = name
                isFocused = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidBeginEditingNotification)) {
                ($0.object as? UITextField)?.selectAll(nil)
            }
            .onKeyPress(.escape) {
                finish(nil)
                return .handled
            }
            .onSubmit { finish(text) }
            .onChange(of: isFocused) { _, now in if !now { finish(text) } }
            .onDisappear { finish(text) } // another list's name is typed now
            .accessibilityIdentifier("mac.sidebar.name")
    }

    private func finish(_ name: String?) {
        guard !isDone else { return }
        isDone = true
        done(name == self.name ? nil : name)
    }
}

/// A list as the main window's page.
struct MacListPage: View {
    let id: UUID
    @State private var path = NavigationPath()
    @State private var starting: PlayRequest?
    @State private var search = MacSearch(here: "This List")

    var body: some View {
        NavigationStack(path: $path) {
            ListPage(id: id, path: $path, starting: $starting)
                .environment(\.macSearch, search)
                .seriesNavigation(path: $path, keepsDetails: true)
                .listNavigation(path: $path)
        }
        .listReader($starting)
        .onChange(of: MacLists.shared.asked?.list, initial: true) {
            guard let asked = MacLists.shared.asked, asked.list == id else { return }
            MacLists.shared.asked = nil
            path = NavigationPath()
            path.append(asked.page)
        }
    }
}

/// A server's reading lists, collections or smart filters as the main window's page.
struct MacServerListsPage: View {
    let server: ServerConfig
    let kind: ServerCollectionKind
    @State private var path = NavigationPath()

    var body: some View {
        // Read here: else a page opened from the menu of a list's row came only
        // with the next event.
        let _ = path.count
        NavigationStack(path: $path) {
            ServerCollectionsView(server: server, kind: kind)
                .browseBar(kind.title, titled: true, showsActions: false, largeTitle: true) { EmptyView() }
                .seriesNavigation(path: $path)
        }
    }
}

/// One of them.
struct MacServerListPage: View {
    @Environment(AppModel.self) private var model
    let list: ServerCollection

    var body: some View {
        if let server = model.servers.first(where: { $0.id == list.serverID }) {
            Group {
                if list.kind.holdsChapters { ReadingListView(server: server, list: list) } else { CollectionSeriesView(server: server, collection: list) }
            }
            .browseBar(list.title, titled: true)
            .macSeriesPage(keepsDetails: !list.kind.holdsChapters)
        }
    }
}

/// Its own view: the queue changes with every page that comes in.
private struct DownloadsMenuItems: View {
    @Environment(AppModel.self) private var model
    var body: some View { MacQueueButton(queue: model.downloads?.queue ?? []) }
}

extension AppModel {
    /// Its libraries, lists and counts again. With its page open, as Refresh there does.
    func refreshMacServer(_ server: ServerConfig) {
        switch MacPlace.last {
        case .server(server.id), .library(server.id, _):
            if let page = MacPages.shared.front(MacAction.self) { return page.run() }
        default: break
        }
        forgetLists(from: server)
        Task { await loadMacLibraries(server, recounts: true) }
    }

    /// What a server has under its row: its libraries, when there are several,
    /// then the kinds of lists it has any of.
    func macRows(_ server: ServerConfig) -> [MacPlace] {
        let libraries = macLibraries(server)
        return (libraries.count > 1 ? libraries.map { .library(server.id, $0.id) } : [])
            + (libraryNames.lists(of: server.id, key: clientKey(for: server)) ?? []).map { .serverLists(server.id, $0) }
    }

    /// The server's libraries this profile may see, in the server's order;
    /// none until they're loaded.
    func macLibraries(_ server: ServerConfig) -> [MangaCategory] {
        libraryNames.libraries(of: server.id, key: clientKey(for: server))
    }

    /// Which kinds of lists the server has any of. One it couldn't say keeps its
    /// row, or gets one: there is no other way to it.
    func loadMacLists(_ server: ServerConfig) async {
        let key = clientKey(for: server), client = client(for: server), known = libraryNames.lists(of: server.id, key: key)
        var kinds: [ServerCollectionKind] = []
        for kind in client.collectionSupport.kinds {
            do {
                if try await !client.collections(kind).isEmpty { kinds.append(kind) }
            } catch {
                if known?.contains(kind) ?? true { kinds.append(kind) }
            }
        }
        guard !Task.isCancelled else { return }
        libraryNames.keep(kinds, of: server.id, key: key)
    }

    func loadMacLibraries(_ server: ServerConfig, recounts: Bool = false) async {
        let key = clientKey(for: server)
        // Home's checks decide whether it's down (`ServerHealth`): two in a row,
        // so they're asked for here too. Then the row's task runs again.
        for _ in 0..<5 {
            do {
                let list = try await client(for: server).categories().sorted { ($0.order, $0.name) < ($1.order, $1.name) }
                guard !Task.isCancelled else { return }
                libraryNames.keep(list, of: server.id, key: key)
                refreshLibraryStats(for: server, categories: list, force: recounts)
                return await loadMacLists(server)
            } catch {
                guard !Task.isCancelled else { return }
                let issue = ServerIssue(error: error)
                libraryNames.failed(server.id, issue)
                guard issue.kind == .connection, !serverHealth.isConfirmedDown(server.id) else { return }
                scheduleServerRecheck(server.id, after: 0)
                try? await Task.sleep(for: .seconds(ServerHealth.recheckDelay))
            }
        }
    }
}
#endif
