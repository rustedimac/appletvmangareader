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
    /// One of a list's own pages to open on it (Edit Rules, Reorder).
    var asked: (list: UUID, page: any Hashable)?
    /// In a list just made: "Also Add to Favorites?" waits for its name.
    @ObservationIgnored private var added: [SeriesSummary] = []

    /// "New List", with `series` in it. `offersUndo`: they were dropped.
    func make(with series: [SeriesSummary] = [], offersUndo: Bool = false, _ model: AppModel) {
        guard let list = model.createList(named: "New List") else { return }
        if !series.isEmpty { model.addSeries(series, toList: list.id, offersFavorites: false) }
        added = series
        if offersUndo { model.offerUndo("Made a list") { [weak model] in model?.deleteList(list.id) } }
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
    @AppStorage(MacSettingsPage.key) private var settingsPage: MacSettingsPage?
    @Binding var place: MacPlace?
    /// The servers whose libraries show, by id with a comma between them.
    @AppStorage("mac.openServers") private var openServers = ""
    @State private var deleting: ReadingList?
    @State private var listPrompt: ListNamePrompt?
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
                    header("Servers", adds: "Add Server", id: "addServer", model.isGuest ? nil : {
                        settingsPage = .servers
                        openWindow(id: MacWindow.settings, value: MacWindow.settings)
                    })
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
                    }
                } header: {
                    header("Collection")
                }
                Section {
                    ForEach(model.readingLists, id: \.macPlace) { list in
                        MacListRow(list: list, isSelected: place == .list(list.id)) { deleting = list } open: { place = .list(list.id) }
                            .tag(MacPlace.list(list.id))
                    }
                } header: {
                    header("Lists", adds: "New List", id: "newList", takes: .newList, drop: {
                        MacLists.shared.make(with: $0, offersUndo: true, model)
                    }) { MacLists.shared.make(model) }
                        .contextMenu {
                            Button("New List") { MacLists.shared.make(model) }
                            if featureAccess.isUnlocked(.smartLists) {
                                Button("New Smart List…") { listPrompt = .newSmart }
                            }
                        }
                }
            }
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
            // Apart from the delete question: of two on one view only one shows.
            Color.clear.accessibilityHidden(true)
                .listNamePrompt($listPrompt) { list in
                    place = .list(list.id)
                    MacLists.shared.asked = (list.id, SmartListEditorRoute(id: list.id))
                }
        }
        // The click that opens the rows is the one that opens the page; only
        // the arrow closes them.
        .onChange(of: place) { _, new in
            switch new {
            case .server(let id), .library(let id, _), .serverLists(let id, _): open(id)
            default: break
            }
            UIResponder.endTyping() // a name being typed is done
        }
        // The counts of the smart lists.
        .task(id: model.readingLists.map { model.smartListTaskID($0.id) }) {
            for list in model.readingLists { await model.loadSmartList(list.id, after: .milliseconds(600), recounts: false) }
        }
    }

    // MARK: Servers

    @ViewBuilder
    private func serverRows(_ server: ServerConfig) -> some View {
        let rows = model.macRows(server)
        let isOpen = opened.contains(server.id)
        let issue = model.serverIssue(for: server) ?? model.serverHealth.visibleIssue(model.libraryNames.issue(of: server.id), for: server.id)
        MacSidebarRow(title: server.name, image: "server.rack", isSelected: isSelected(server, isOpen ? rows : []),
                      count: model.libraryStats(for: server)?.totalSeries, issue: issue,
                      isOpen: rows.isEmpty ? nil : isOpen) {
            if isOpen { openServers = opened.filter { $0 != server.id }.map(\.uuidString).joined(separator: ",") } else { open(server.id) }
        }
        .help(issue.map { "\($0.title). \($0.message)" } ?? server.name)
        .tag(server.macPlace)
        .accessibilityIdentifier("mac.sidebar.\(server.name)")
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
        MacSidebarRow(title: title, image: image, isSelected: place == own, count: count, isInside: true)
            .help(title)
            .tag(own)
            .accessibilityIdentifier("mac.sidebar.\(server.name).\(title)")
    }

    /// It stands for what's open of it and has no row of its own: its one
    /// library, or any with its rows closed.
    private func isSelected(_ server: ServerConfig, _ rows: [MacPlace]) -> Bool {
        switch place {
        case .library(server.id, _), .serverLists(server.id, _): !rows.contains(place!)
        default: place == server.macPlace
        }
    }

    private var opened: [UUID] { openServers.split(separator: ",").compactMap { UUID(uuidString: String($0)) } }

    private func open(_ id: UUID) {
        if !opened.contains(id) { openServers = (opened + [id]).map(\.uuidString).joined(separator: ",") }
    }

    // MARK: Rows

    private func row(_ place: MacPlace, _ title: String, _ image: String, count: Int? = nil, takes: CoverDrop = .other,
                     drop: @escaping ([SeriesSummary]) -> Void = { _ in }) -> some View {
        MacDropRow(takes: takes, drop: drop) {
            MacSidebarRow(title: title, image: image, isSelected: place == self.place, count: count, isLit: $0)
        }
            .help(title)
            .tag(place)
            .accessibilityIdentifier("mac.sidebar.\(title)")
    }

    private func header(_ title: String, adds: String = "", id: String = "", takes: CoverDrop = .other,
                        drop: @escaping ([SeriesSummary]) -> Void = { _ in }, _ add: (() -> Void)? = nil) -> some View {
        MacDropRow(takes: takes, drop: drop) { MacSidebarHeader(title: title, adds: adds, isLit: $0, add: add) }
            .accessibilityIdentifier("mac.sidebar.\(id)")
    }
}

/// Smaller and heavier than the rows, as in the Mac's own sidebars.
private struct MacSidebarHeader: View {
    let title: String
    let adds: String
    let isLit: Bool
    let add: (() -> Void)?

    var body: some View {
        HStack(spacing: 0) {
            Text(title).font(AppFont.ui(.caption2, weight: .semibold)) // design-ok: a Mac sidebar's header
            Spacer(minLength: 0)
            if let add {
                Button(action: add) {
                    Image(panelName: "plus").imageScale(.small)
                        .frame(width: MacWindowMetrics.sidebarRow, height: MacWindowMetrics.sidebarRow, alignment: .trailing)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(adds)
                .accessibilityLabel(adds)
                .padding(.trailing, -Space.s) // over the rows' counts
            }
        }
        .foregroundStyle(isLit ? AnyShapeStyle(AppColor.onTintFill) : AnyShapeStyle(.secondary))
        .background {
            if isLit { RoundedRectangle(cornerRadius: Radius.small).fill(AppColor.tintFill)
                // As wide as the rows; the system ends a header sooner.
                .padding(.leading, -Space.s).padding(.trailing, -Space.l) }
        }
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
    let delete: () -> Void
    let open: () -> Void

    var body: some View {
        let isNaming = MacLists.shared.naming == list.id
        let count = model.listCount(list.id)
        MacDropRow(takes: .list(isSmart: list.isSmart), drop: { model.dropCovers($0, on: list.macPlace) }) {
            MacSidebarRow(title: list.name, image: list.isSmart ? "line.3.horizontal.decrease.circle" : "checklist",
                          isSelected: isSelected, count: count == 0 && model.smartListIsCounting(list.id) ? nil : count, isLit: $0,
                          naming: isNaming ? { MacLists.shared.named(list.id, $0, model) } : nil)
        }
            .help(list.name)
            .simultaneousGesture(TapGesture(count: 2).onEnded { MacLists.shared.naming = list.id })
            .contextMenu {
                Button("Open", action: open)
                ListMenuItems(id: list.id, rename: { MacLists.shared.naming = list.id }, open: { page in
                    open()
                    MacLists.shared.asked = (list.id, page)
                }, delete: delete)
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
            .modifier(MacFieldBar()).modifier(MacOwnSearch())
            .macSeriesPage(keepsDetails: !list.kind.holdsChapters)
        }
    }
}

extension AppModel {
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

    func loadMacLibraries(_ server: ServerConfig) async {
        let key = clientKey(for: server)
        // Home's checks decide whether it's down (`ServerHealth`): two in a row,
        // so they're asked for here too. Then the row's task runs again.
        for _ in 0..<5 {
            do {
                let list = try await client(for: server).categories().sorted { ($0.order, $0.name) < ($1.order, $1.name) }
                guard !Task.isCancelled else { return }
                libraryNames.keep(list, of: server.id, key: key)
                refreshLibraryStats(for: server, categories: list)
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
