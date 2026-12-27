#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// What a row of the main window's sidebar opens (docs/MAC.md).
enum MacPlace: Hashable {
    case home
    case server(ServerConfig.ID)
    case library(ServerConfig.ID, MangaCategory.ID)
    case collection(CollectionSection)
    case list(UUID)
    /// Not a row: the toolbar's Search button.
    case search

    /// The one open last, for a window made again.
    @MainActor static var last: MacPlace?

    /// A server's libraries share its page.
    var page: MacPlace {
        if case .library(let server, _) = self { .server(server) } else { self }
    }

    var library: MangaCategory.ID? {
        if case .library(_, let id) = self { id } else { nil }
    }

    /// The place's tab in `RootView`.
    var tab: String {
        switch self {
        case .home: "home"
        case .server, .library: "library"
        case .collection, .list: CollectionSection.tab
        case .search: "search"
        }
    }
}

extension ServerConfig {
    var macPlace: MacPlace { .server(id) }
}

extension CollectionSection {
    var macPlace: MacPlace { .collection(self) }
}

extension ReadingList {
    var macPlace: MacPlace { .list(id) }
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
    /// As it was dragged last; the split view takes it only as it opens.
    @AppStorage("mac.sidebarWidth") private var sidebarWidth = MacWindowMetrics.sidebar
    @State private var openedAt = UserDefaults.standard.object(forKey: "mac.sidebarWidth") as? CGFloat ?? MacWindowMetrics.sidebar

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
            MacSidebar(place: $place)
                .background { SidebarBarLift() }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if MacWindowMetrics.sidebarWidths.contains($0) { sidebarWidth = $0 } }
                .navigationSplitViewColumnWidth(min: MacWindowMetrics.sidebarWidths.lowerBound, ideal: openedAt,
                                                max: MacWindowMetrics.sidebarWidths.upperBound)
        } detail: {
            let shown = place ?? .home
            page(shown, AnyView(view(shown)))
                .id(shown.page)
                .onGeometryChange(for: Bool.self) { $0.size.width >= MacWindowMetrics.widePage } action: { isWide = $0 }
        }
        .navigationSplitViewStyle(.balanced)
        .sharesTitleBar(sidebarShown: columns != .detailOnly)
        // On the split view: a page pushed in the detail's stack gets its environment, not the detail's.
        .environment(\.pageWidth, 0)
        .environment(\.macSearch, place == .search ? nil : MacSearch(isField: isWide) { place = .search })
        .windowTitle(title)
        .focusedSceneValue(\.macTab, $tab)
        .environment(\.macNamesListsInSidebar, true)
        .onChange(of: MacLists.shared.naming) { _, list in if list != nil { columns = .all } }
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
            MacBarPlace.inset = 0 // a new window view starts with its sidebar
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
            if case .library(let server, let library) = new { UserDefaults.standard.set(library, forKey: Self.lastLibrary(server)) }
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
        // A server with several libraries opens on one of them. Both: a click
        // on the open library's server changes only the first.
        .onChange(of: [place, settled], initial: true) { old, now in
            let next = above(now[0], from: old[0]) ?? now[1]
            if next != now[0] { place = next }
        }
        // The list open was deleted: on to the next one.
        .onChange(of: model.readingLists.map(\.id)) { old, new in
            guard case .list(let id) = place, !new.contains(id) else { return }
            place = ReadingList.next(after: id, of: old, left: new).map(MacPlace.list) ?? .collection(.favorites)
        }
        // A server removed, or a section turned off, while it's open.
        .onChange(of: place.map(shows) ?? true) { _, shown in
            guard !shown else { return }
            switch place {
            case .list: break // above
            case .collection: place = .collection(.favorites)
            case .library(let server, _) where model.servers.contains { $0.id == server }: place = .server(server)
            default: place = .home
            }
        }
    }

    /// The page's name, for the Window menu and Mission Control.
    private var title: String {
        switch place ?? .home {
        case .home: "Home"
        case .server(let id): model.servers.first { $0.id == id }?.name ?? "Library"
        case .library(let id, let library):
            model.servers.first { $0.id == id }.flatMap { model.macLibraries($0).first { $0.id == library }?.name ?? $0.name } ?? "Library"
        case .collection(let section): section.title
        case .list(let id): model.readingList(id)?.name ?? "List"
        case .search: "Search"
        }
    }

    // MARK: Places

    private func shows(_ place: MacPlace) -> Bool {
        switch place {
        case .home, .search: true
        case .server(let id): model.servers.contains { $0.id == id }
        case .library(let id, let library):
            // Not loaded yet: it may well be there.
            model.servers.first { $0.id == id }.map {
                let libraries = model.macLibraries($0)
                return libraries.isEmpty || libraries.contains { $0.id == library }
            } ?? false
        case .collection(let section): CollectionView.sections(model).contains(section)
        case .list(let id): model.readingList(id) != nil
        }
    }

    private static func lastLibrary(_ server: ServerConfig.ID) -> String { "mac.library.\(server.uuidString)" }

    /// Where `place` leads: a server to one of its libraries.
    private var settled: MacPlace? {
        guard case .server(let id) = place, let server = model.servers.first(where: { $0.id == id }) else { return place }
        return ServerRows.opened(model.macLibraries(server).map(\.id), last: UserDefaults.standard.string(forKey: Self.lastLibrary(id)),
                                 isPageOpen: MacSeriesRequest.shared.isOverLibrary).map { .library(id, $0) } ?? place
    }

    /// Up arrow from a server's first library: past the server's own row, which
    /// would lead back down.
    private func above(_ place: MacPlace?, from old: MacPlace?) -> MacPlace? {
        guard case .server(let id) = place, let at = model.servers.firstIndex(where: { $0.id == id }),
              let first = model.macLibraries(model.servers[at]).first, old == .library(id, first.id),
              MacBridge.shared?.cameByUpArrow == true else { return nil }
        let libraries = model.servers.map { model.macLibraries($0).map(\.id) }
        guard let row = ServerRows.above(at, libraries: libraries) else { return .home }
        let server = model.servers[row.server]
        return row.library.map { .library(server.id, $0) } ?? server.macPlace
    }

    /// A section asked for, or Favorites when this profile doesn't show it.
    /// Lists has no page here: the first one.
    private func open(_ section: CollectionSection) {
        if section == .lists, let list = model.readingLists.first {
            place = list.macPlace
        } else {
            place = shows(.collection(section)) ? .collection(section) : .collection(.favorites)
        }
    }

    // MARK: Pages

    @ViewBuilder
    private func view(_ place: MacPlace) -> some View {
        switch place {
        case .home: HomeView()
        // One case, so one page: a click on the open library's server keeps it.
        case .server(let id), .library(let id, _): LibraryView(serverID: id, category: place.library)
        case .collection(let section): CollectionView(only: section)
        case .list(let id): MacListPage(id: id)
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
    /// What Search opens with, asked for under a page's own search.
    @ObservationIgnored var words: String?
    /// A page is open over a server's covers.
    var isOverLibrary = false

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

    static let fieldWidth: CGFloat = 180
    var width: CGFloat { isField ? Self.fieldWidth : Size.minTarget }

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
    /// The server can't load (Home leaves it out).
    var issue: ServerIssue?
    /// Has rows inside, open or closed; nil: none.
    var isOpen: Bool?
    var toggle: () -> Void = {}
    /// One of those.
    var isInside = false
    /// Covers are over it, to be dropped.
    var isLit = false
    /// The name is being typed; nil leaves it.
    var naming: ((String?) -> Void)?

    var body: some View {
        HStack(spacing: Space.s) {
            Image(panelName: image).foregroundStyle(color).frame(width: Size.icon)
            if let naming {
                MacNameField(name: title, done: naming)
            } else {
                Text(title).lineLimit(1) // full-text: tooltip
                Spacer(minLength: 0)
                Group {
                    if let issue {
                        Image(panelName: issue.systemImage).foregroundStyle(isLit ? color : issue.tint)
                    } else if let count {
                        Text(count, format: .number)
                            .foregroundStyle(isSelected || isLit ? color : Color(uiColor: .secondaryLabel))
                    }
                }
                .font(TextStyle.badge)
            }
        }
        .foregroundStyle(color)
        .padding(.leading, Space.xs + (isInside ? Space.xl : 0)) // room for the arrow
        .padding(.horizontal, Space.s)
        .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow)
        .background(isLit ? AppColor.tintFill : isSelected ? AppColor.tintSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
        .hoverFill()
        .overlay(alignment: .leading) { if let isOpen { arrow(isOpen) } }
        .listRowInsets(EdgeInsets())
        .accessibilityElement(children: naming == nil ? .ignore : .contain)
        .accessibilityLabel(title)
        .accessibilityValue(issue != nil ? "Needs attention" : count.map { $0.formatted() } ?? "")
        .accessibilityActions { if let isOpen { Button(isOpen ? "Hide Libraries" : "Show Libraries", action: toggle) } }
    }

    /// In the row's margin, so every icon keeps its place.
    private func arrow(_ isOpen: Bool) -> some View {
        Button(action: toggle) {
            Image(panelName: "chevron.right") // row-ok: opens the rows inside
                .font(AppFont.ui(.caption2, weight: .bold))
                .foregroundStyle(isSelected ? color : Color(uiColor: .secondaryLabel))
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .frame(width: Space.m, height: MacWindowMetrics.sidebarRow)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Hide Libraries" : "Show Libraries")
    }

    private var color: Color { isLit ? AppColor.onTintFill : isSelected ? AppColor.onTintSoft : Color(uiColor: .label) }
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
    var layout: MacLayoutButton?
    /// The page searches itself in the field's place.
    var own: MacPageSearch?

    var body: some ToolbarContent {
        if let layout {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItemGroup(placement: .topBarTrailing) {
                layoutButton("As Covers", "square.grid.2x2", isOn: !layout.isTable) { layout.show(false) }
                layoutButton("As a Table", "list.bullet", isOn: layout.isTable) { layout.show(true) }
            }
        }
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
        if let own {
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { MacPageSearchField(search: own) }
        } else if let search {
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

    private func layoutButton(_ title: String, _ image: String, isOn: Bool, show: @escaping () -> Void) -> some View {
        Button(action: show) { Image(panelName: image) }
            .tint(isOn ? .accentColor : .primary)
            .help(title)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("mac.layout.\(title)")
    }
}

private struct MacPageSearchField: View {
    let search: MacPageSearch

    var body: some View {
        HStack(spacing: Space.s) {
            Image(panelName: "magnifyingglass").foregroundStyle(.secondary)
            // As grey as Search on the other pages: `.secondary` is a part of
            // the example text's own light grey here.
            TextField(search.prompt, text: search.text,
                      prompt: Text(search.prompt).foregroundStyle(Color(uiColor: .secondaryLabel)))
                .textFieldStyle(.plain)
                .font(SettingsFieldFont.text)
                .characterLimit(.search, text: search.text)
                .autocorrectionDisabled()
                // Empties it first, then the rows have the keys again.
                .onKeyPress(.escape) {
                    if search.text.wrappedValue.isEmpty { UIResponder.endTyping() } else { search.text.wrappedValue = "" }
                    return .handled
                }
                .accessibilityIdentifier("mac.pageSearch")
            if !search.text.wrappedValue.isEmpty {
                Button { search.text.wrappedValue = "" } label: { Image(panelName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear Search")
            }
        }
        .padding(.horizontal, Space.s)
        .frame(width: MacSearch.fieldWidth, height: Size.minTarget)
    }
}

enum MacWindowMetrics {
    static let titleBar: CGFloat = 32
    /// The middle of the row shared with the window's buttons.
    static let barMiddle: CGFloat = 26
    /// Their room at the start of the row, with the sidebar hidden.
    static let windowButtons: CGFloat = 76
    static let sidebar: CGFloat = 216
    static let sidebarWidths: ClosedRange<CGFloat> = 170...300
    static let sidebarRow: CGFloat = 28
    static let sidebarSections: CGFloat = 10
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
