#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// What a row of the main window's sidebar opens (docs/MAC.md).
enum MacPlace: Hashable {
    case home
    case server(ServerConfig.ID)
    case collection(CollectionSection)
    /// Not a row: the toolbar's Search button.
    case search

    /// The place's tab in `RootView`.
    var tab: String {
        switch self {
        case .home: "home"
        case .server: "library"
        case .collection: CollectionSection.tab
        case .search: "search"
        }
    }
}

private extension ServerConfig {
    var macPlace: MacPlace { .server(id) }
}

private extension CollectionSection {
    var macPlace: MacPlace { .collection(self) }
}

/// The main window: every server and Collection section one click away in
/// the sidebar, the page beside it. `page` is how `IOSMainTabs` dresses a
/// tab's page (On Deck, Undo, the room at its end).
struct MacMainView<Page: View>: View {
    @Binding var tab: String
    @ViewBuilder let page: (MacPlace, AnyView) -> Page
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @State private var place: MacPlace? = .home
    /// The page's width, sidebar's safe area included (`pageWidth`).
    @State private var pageWidth: CGFloat = 0

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(MacWindowMetrics.sidebar)
        } detail: {
            let shown = place ?? .home
            page(shown, AnyView(view(shown)))
                .id(shown)
                .environment(\.pageWidth, pageWidth)
                .environment(\.openMacSearch, shown == .search ? nil : { place = .search })
                .onGeometryChange(for: CGFloat.self) {
                    $0.size.width + $0.safeAreaInsets.leading + $0.safeAreaInsets.trailing
                } action: { pageWidth = $0 }
        }
        .navigationSplitViewStyle(.balanced)
        .windowTitle(title)
        .focusedSceneValue(\.macTab, $tab)
        .background { MacSceneReader { MacCommands.mainScene = $0 } }
        .onAppear { follow(tab) }
        .onChange(of: place) { _, new in
            guard let new else { return }
            tab = new.tab
            // Done with: Word List shows every series again next time.
            if let request = ShortcutRouter.shared.collectionRequest, new != .collection(request.section) {
                ShortcutRouter.shared.collectionRequest = nil
            }
        }
        .onChange(of: tab) { _, new in if new != place?.tab { follow(new) } }
        // Siri's "Open Stats" and the like, also while Collection is open.
        .onChange(of: ShortcutRouter.shared.collectionRequest) { _, request in
            if let request { open(request.section) }
        }
        // A server removed, or a section turned off, while it's open.
        .onChange(of: place.map(shows) ?? true) { _, shown in
            if !shown { place = .home }
        }
    }

    /// The page's name, for the Window menu and Mission Control.
    private var title: String {
        switch place ?? .home {
        case .home: "Home"
        case .server(let id): model.servers.first { $0.id == id }?.name ?? "Library"
        case .collection(let section): section.title
        case .search: "Search"
        }
    }

    // MARK: Sidebar

    private var sections: [CollectionSection] { CollectionView.sections(model).filter { $0 != .stats } }

    private var rows: [MacPlace] {
        [.home] + model.servers.map(\.macPlace) + sections.map(\.macPlace)
    }

    /// Stats has no row, but opens unless Show Stats is off.
    private func shows(_ place: MacPlace) -> Bool {
        switch place {
        case .search: true
        case .collection(.stats): !model.statsPreferences.hidesSection
        default: rows.contains(place)
        }
    }

    /// A section asked for, or Favorites when this profile doesn't show it.
    private func open(_ section: CollectionSection) {
        place = shows(.collection(section)) ? .collection(section) : .collection(.favorites)
    }

    private var sidebar: some View {
        List(selection: $place) {
            row(.home, "Home", "house")
            Section {
                // By place: a row with a badge is picked by its id, not its tag.
                ForEach(model.servers, id: \.macPlace) { server in
                    row(.server(server.id), server.name, server.kind.symbolName)
                        .badge(badge(server))
                        .task(id: model.libraryStatsTaskID(for: server)) { model.refreshLibraryStats(for: server) }
                }
            } header: {
                Text("Library") // design-ok: the system sidebar header
            }
            Section {
                ForEach(sections, id: \.macPlace) { section in
                    row(.collection(section), section.title, section.symbolName)
                        .badge(section == .updates ? model.newChapters.chapterCount : 0)
                }
            } header: {
                Text("Collection") // design-ok: the system sidebar header
            }
        }
        .listStyle(.sidebar)
        .accessibilityIdentifier("mac.sidebar")
    }

    private func row(_ place: MacPlace, _ title: String, _ image: String) -> some View {
        Label(title, panelImage: image)
            .lineLimit(1) // full-text: tooltip
            // In a window behind another the selected row faded to 2.2:1.
            .foregroundStyle(Color(uiColor: .label))
            .help(title)
            .tag(place)
            .accessibilityIdentifier("mac.sidebar.\(title)")
    }

    /// "!" while the server can't load (Home leaves it out), else its series.
    private func badge(_ server: ServerConfig) -> Text? {
        if model.serverIssue(for: server) != nil {
            return Text("!").foregroundStyle(.red).accessibilityLabel("Needs attention")
        }
        return model.libraryStats(for: server)?.totalSeries.map { Text($0, format: .number) }
    }

    // MARK: Pages

    @ViewBuilder
    private func view(_ place: MacPlace) -> some View {
        switch place {
        case .home: HomeView()
        case .server(let id): LibraryView(serverID: id)
        case .collection(let section): CollectionView(only: section)
        case .search: SearchView()
        }
    }

    /// Another part of the app (Siri, a link, the slow-servers note) picked
    /// a tab.
    private func follow(_ tab: String) {
        switch tab {
        case "library":
            // The slow-servers note means the server that didn't answer.
            let server = model.servers.first { model.serverIssue(for: $0) != nil } ?? model.servers.first
            place = server?.macPlace ?? .home
        case CollectionSection.tab:
            open(ShortcutRouter.shared.collectionRequest?.section ?? model.collectionSection)
        case "search": place = .search
        case "settings":
            openWindow(id: MacWindow.settings, value: MacWindow.settings)
            self.tab = place?.tab ?? "home"
        default: place = .home
        }
    }
}

extension View {
    /// Names the window, also after its first page: SwiftUI does it only once.
    func windowTitle(_ title: String) -> some View { modifier(WindowTitle(title: title)) }
}

private struct WindowTitle: ViewModifier {
    let title: String
    @State private var scene: UIWindowScene?

    func body(content: Content) -> some View {
        content
            .background { MacSceneReader { found in Task { scene = found } } }
            .onChange(of: title) { scene?.title = title }
            .onChange(of: scene) { scene?.title = title }
    }
}

/// The Search button at the end of every page's bar.
struct MacSearchItem: ToolbarContent {
    let open: (() -> Void)?

    var body: some ToolbarContent {
        if let open {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: open) {
                    Label("Search", panelImage: "magnifyingglass").labelStyle(.titleAndIcon)
                }
                .tint(.primary)
                .help("Search all servers")
                .accessibilityIdentifier("mac.search")
            }
        }
    }
}

enum MacWindowMetrics {
    static let sidebar: CGFloat = 216
    static let main = CGSize(width: 1280, height: 820)
    static let mainMinimum = CGSize(width: 800, height: 600)
    static let settingsSidebar: CGFloat = 200
    static let settings = CGSize(width: 720, height: 640)
    static let shortcuts = CGSize(width: 520, height: 640)
}
#endif
