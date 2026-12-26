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

    /// The one open last, for a window made again.
    @MainActor static var last: MacPlace?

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
    @State private var place: MacPlace?
    @State private var isWide = false
    @State private var columns = NavigationSplitViewVisibility.all
    @State private var listPrompt: ListNamePrompt?

    init(tab: Binding<String>, @ViewBuilder page: @escaping (MacPlace, AnyView) -> Page) {
        _tab = tab
        self.page = page
        // The page open last from the first frame: Home would take a series
        // that was asked for (`MacSeriesRequest`) and be replaced with it.
        let last = MacPlace.last
        _place = State(initialValue: last?.tab == tab.wrappedValue ? last : .home)
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
                .background { SidebarBarLift() }
                .navigationSplitViewColumnWidth(MacWindowMetrics.sidebar)
        } detail: {
            let shown = place ?? .home
            page(shown, AnyView(view(shown)))
                .id(shown)
                .onGeometryChange(for: Bool.self) { $0.size.width >= MacWindowMetrics.widePage } action: { isWide = $0 }
        }
        .navigationSplitViewStyle(.balanced)
        .sharesTitleBar(sidebarShown: columns != .detailOnly)
        // On the split view: a page pushed in the detail's stack gets its environment, not the detail's.
        .environment(\.pageWidth, 0)
        .environment(\.macSearch, place == .search ? nil : MacSearch(isField: isWide) { place = .search })
        .windowTitle(title)
        .focusedSceneValue(\.macTab, $tab)
        .focusedSceneValue(\.macListPrompt, $listPrompt)
        .listNamePrompt($listPrompt) { _ in place = .collection(.lists) }
        .background { MacSceneReader { MacCommands.mainScene = $0 } }
        // As in Safari and Finder, beside Go > Back's ⌘←. Here only: in a
        // reading window ⌘[ is Previous Chapter.
        .background {
            Button("Back") { MacCommands.goBack(key: false) }
                .macKey(.backBracket)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear {
            // Made again after a lock or a profile: `tab` alone doesn't say which server.
            // A section asked for from a reading window comes first.
            if let request = ShortcutRouter.shared.collectionRequest {
                open(request.section)
            } else if let last = MacPlace.last, last.tab == tab, shows(last) {
                place = last
            } else {
                follow(tab)
            }
        }
        .onChange(of: place) { _, new in
            guard let new else { return }
            // The page changes at once; its bar blurred the title away and back.
            UIView.setAnimationsEnabled(false)
            Task {
                try? await Task.sleep(for: .milliseconds(100))
                UIView.setAnimationsEnabled(true)
            }
            MacPlace.last = new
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
            guard !shown else { return }
            if case .collection = place { place = .collection(.favorites) } else { place = .home }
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

    private var sections: [CollectionSection] { CollectionView.sections(model) }

    private var rows: [MacPlace] {
        [.home] + model.servers.map(\.macPlace) + sections.map(\.macPlace)
    }

    private func shows(_ place: MacPlace) -> Bool { place == .search || rows.contains(place) }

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
                    row(.server(server.id), server.name, server.kind.symbolName,
                        count: model.libraryStats(for: server)?.totalSeries,
                        needsAttention: model.serverIssue(for: server) != nil)
                        .task(id: model.libraryStatsTaskID(for: server)) { model.refreshLibraryStats(for: server) }
                }
            } header: {
                sidebarHeader("Library")
            }
            Section {
                ForEach(sections, id: \.macPlace) { section in
                    row(.collection(section), section.title, section.symbolName,
                        count: section == .updates && model.newChapters.chapterCount > 0
                            ? model.newChapters.chapterCount : nil)
                }
            } header: {
                sidebarHeader("Collection")
            }
        }
        .listStyle(.sidebar)
        .environment(\.defaultMinListRowHeight, MacWindowMetrics.sidebarRow)
        .accessibilityIdentifier("mac.sidebar")
    }

    /// Smaller and heavier than the rows, as in the Mac's own sidebars.
    private func sidebarHeader(_ title: String) -> some View {
        Text(title).font(AppFont.ui(.caption2, weight: .semibold)) // design-ok: a Mac sidebar's header
    }

    /// `needsAttention`: the server can't load (Home leaves it out).
    private func row(_ place: MacPlace, _ title: String, _ image: String, count: Int? = nil,
                     needsAttention: Bool = false) -> some View {
        MacSidebarRow(title: title, image: image, isSelected: place == self.place, count: count,
                      needsAttention: needsAttention)
            .help(title)
            .tag(place)
            .accessibilityIdentifier("mac.sidebar.\(title)")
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

/// A series page asked for from outside the main window's page (On Deck's Go to
/// Series, a link). The page shown pushes it, so Back returns to it.
@MainActor @Observable
final class MacSeriesRequest {
    static let shared = MacSeriesRequest()
    private(set) var asked: Asked?

    /// For the profile it was asked in: never on another's page.
    struct Asked: Equatable {
        let series: SeriesSummary
        let profile: Profile.ID
    }

    func open(_ series: SeriesSummary, profile: Profile.ID) { asked = Asked(series: series, profile: profile) }

    /// Taken by the page that opens it, or let go.
    func clear() { asked = nil }
}

struct OpensAskedSeries: ViewModifier {
    @Binding var path: NavigationPath
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content.onChange(of: MacSeriesRequest.shared.asked, initial: true) { _, asked in
            guard let asked else { return }
            MacSeriesRequest.shared.clear()
            if asked.profile == model.activeProfile.id { path.append(asked.series) }
        }
    }
}

/// What a page's Search button does and how much room it has.
struct MacSearch {
    /// Shaped like the field it opens; on a narrow page only its icon.
    let isField: Bool
    let open: () -> Void

    var width: CGFloat { isField ? 180 : Size.minTarget }

    /// What it takes from the bar's row, its glass and the gap before it included.
    var barRoom: CGFloat { width + 2 * BrowseBarMetrics.groupInset + Space.s }
}

/// A row of the main window's or Settings' sidebar. It draws its own fill
/// while selected, over the system's: that one is the accent in the window in
/// front and grey behind or under a cover, so it flipped, and no one text
/// colour is readable on both. In the row itself, not a `listRowBackground`,
/// which the system's fill replaces once a row is picked; so the count is
/// drawn here too, not as a `badge`.
struct MacSidebarRow: View {
    let title: String
    let image: String
    let isSelected: Bool
    var count: Int?
    var needsAttention = false

    var body: some View {
        HStack(spacing: Space.s) {
            Label { Text(title) } icon: { Image(panelName: image).foregroundStyle(color) }
                .foregroundStyle(color)
                .lineLimit(1) // full-text: tooltip
            Spacer(minLength: 0)
            Group {
                if needsAttention {
                    Text("!").foregroundStyle(isSelected ? color : AppColor.errorText)
                } else if let count {
                    Text(count, format: .number)
                        .foregroundStyle(isSelected ? color : Color(uiColor: .secondaryLabel))
                }
            }
            .font(TextStyle.badge)
        }
        .padding(.horizontal, Space.s)
        .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow)
        .background(isSelected ? AppColor.tintSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
        .hoverFill()
        .listRowInsets(EdgeInsets())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(needsAttention ? "Needs attention" : count.map { $0.formatted() } ?? "")
    }

    private var color: Color { isSelected ? AppColor.onTintSoft : Color(uiColor: .label) }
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
    let search: MacSearch?
    var details: MacDetailsButton?

    var body: some ToolbarContent {
        if let details {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: details.toggle) { Image(systemName: "sidebar.right") } // system-symbol: the pair of the sidebar's own button
                    .tint(details.isOn ? .accentColor : .primary)
                    .disabled(!details.isEnabled)
                    .help(details.isOn ? "Hide Details" : "Show Details")
                    .accessibilityLabel(details.isOn ? "Hide Details" : "Show Details")
                    .accessibilityIdentifier("mac.details")
            }
        }
        if let search {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) {
                Button(action: search.open) {
                    if search.isField {
                        HStack(spacing: Space.s) {
                            Image(panelName: "magnifyingglass")
                            Text("Search")
                        }
                        .font(AppFont.ui(.body))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, Space.s)
                        .frame(width: search.width, height: Size.minTarget, alignment: .leading)
                        .contentShape(Rectangle())
                    } else {
                        // The bar makes it as round as its other icons.
                        Image(panelName: "magnifyingglass")
                    }
                }
                .tint(.primary)
                .help("Search all servers")
                .accessibilityLabel("Search")
                .accessibilityIdentifier("mac.search")
            }
        }
    }
}

enum MacWindowMetrics {
    static let titleBar: CGFloat = 32
    /// The middle of the row shared with the window's buttons.
    static let barMiddle: CGFloat = 26
    static let sidebar: CGFloat = 216
    static let sidebarRow: CGFloat = 30
    static let settingsRow: CGFloat = 38
    static let main = CGSize(width: 1280, height: 820)
    static let mainMinimum = CGSize(width: 800, height: 600)
    static let settingsSidebar: CGFloat = 208
    /// The line under the covers.
    static let countLine: CGFloat = 28
    static let settingsRowsTop: CGFloat = 36
    /// A page this wide splits the series page and has the Search field.
    static let widePage: CGFloat = 900
    static let settings = CGSize(width: 720, height: 640)
    static let shortcuts = CGSize(width: 520, height: 640)
}
#endif
