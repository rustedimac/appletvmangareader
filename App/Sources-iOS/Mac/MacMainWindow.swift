#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// What a row of the main window's sidebar opens (docs/MAC.md).
enum MacPlace: Hashable {
    case home
    case server(ServerConfig.ID)
    case library(ServerConfig.ID, MangaCategory.ID)
    /// A server's reading lists, collections or smart filters.
    case serverLists(ServerConfig.ID, ServerCollectionKind)
    case collection(CollectionSection)
    case list(UUID)
    /// Not a row: Go > Search.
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
        case .server, .library, .serverLists: "library"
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
    @Environment(\.scenePhase) private var scenePhase
    @State private var place: MacPlace?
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
            // Under each other: an inset lets the rows show through behind it.
            VStack(spacing: 0) {
                MacSidebar(place: $place)
                MacProfileRow()
            }
                .background { SidebarBarLift() }
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { if MacWindowMetrics.sidebarWidths.contains($0) { sidebarWidth = $0 } }
                .navigationSplitViewColumnWidth(min: MacWindowMetrics.sidebarWidths.lowerBound, ideal: openedAt,
                                                max: MacWindowMetrics.sidebarWidths.upperBound)
        } detail: {
            let shown = place ?? .home
            page(shown, AnyView(view(shown)))
                .id(shown.page)
        }
        .navigationSplitViewStyle(.balanced)
        .sharesTitleBar(sidebarShown: columns != .detailOnly)
        // On the split view: a page pushed in the detail's stack gets its environment, not the detail's.
        .environment(\.pageWidth, 0)
        .windowTitle(title)
        .macFront(.main($tab))
        .environment(\.macNamesListsInSidebar, true)
        .onChange(of: MacLists.shared.naming) { _, list in if list != nil { columns = .all } }
        .onChange(of: MacLists.shared.asksSmartList) { _, asks in if asks { columns = .all } } // it asks for the name
        .background { MacSceneReader { MacCommands.mainScene = $0 } }
        // Not on the sidebar, which may be hidden.
        .background {
            Color.clear.accessibilityHidden(true)
                .confirmGuestEnd(isPresented: Binding(get: { MacProfiles.shared.asks }, set: { MacProfiles.shared.asks = $0 })) { MacProfiles.shared.end() }
        }
        // Read on, or another reader or filter: the Dock menu says it as he looks there.
        .onChange(of: [model.activeProfile.id.uuidString, model.contentFilterKey], initial: true) { MacRecents.fillDock(model) }
        .onReceive(NotificationCenter.default.publisher(for: Notification.Name("NSApplicationDidResignActiveNotification"))) { _ in MacRecents.fillDock(model) }
        // As in Safari and Finder, beside Go > Back's ⌘←. Here only: in a
        // reading window ⌘[ is Previous Chapter.
        .background {
            Button("Back") { MacCommands.goBack(isLineKey: false) }
                .macKey(.backBracket)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .onAppear {
            MacRecents.openWindow = openWindow
            MacBarPlace.inset = 0 // a new window view starts with its sidebar
            MacSeriesRequest.shared.library = nil // the closed one's
            // Made again after a lock or a profile: `tab` alone doesn't say which server.
            // A section asked for from a reading window comes first.
            if let asked = MacSeriesRequest.shared.place {
                MacSeriesRequest.shared.place = nil
                place = asked
            } else if let request = ShortcutRouter.shared.collectionRequest {
                open(request.section)
            } else if let last = MacPlace.last, last.tab == tab, shows(last) {
                place = last
            } else {
                follow(tab)
            }
        }
        .onChange(of: place) { old, new in
            guard let new else { return }
            if old != .home { MacPages.shared.cameFromHome = false }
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
            guard let request else { return }
            // Its own first page, unless a page on it is asked for.
            let before = place
            open(request.section)
            if place == before, request.recap == nil, request.wordTag == nil { MacCommands.goToFirstPage() }
        }
        // Not a closed window's: it still listens, and took what was for a new one.
        .onChange(of: scenePhase == .background ? nil : MacSeriesRequest.shared.place) { _, asked in
            guard let asked else { return }
            MacSeriesRequest.shared.place = nil
            if place == asked { MacCommands.goToFirstPage() } else { place = asked }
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
            case .library(let server, _), .serverLists(let server, _):
                place = model.servers.contains { $0.id == server } ? .server(server) : .home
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
        case .serverLists(_, let kind): kind.title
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
        case .serverLists(let id, let kind): model.servers.first { $0.id == id }.map { model.client(for: $0).collectionSupport.contains(kind) } ?? false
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
        guard let above = ServerRows.above(at, rows: model.servers.map(model.macRows)) else { return .home }
        return above.row ?? model.servers[above.server].macPlace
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
        case .serverLists(let id, let kind): if let server = model.servers.first(where: { $0.id == id }) { MacServerListsPage(server: server, kind: kind) }
        case .collection(let section): CollectionView(only: section)
        case .list(let id): MacListPage(id: id)
        case .search: MacSearchPage()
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

/// A page asked for from outside the main window's page (On Deck's Go to Series,
/// a link, a search over the page). The page shown pushes it, so Back returns to it.
@MainActor @Observable
final class MacSeriesRequest {
    static let shared = MacSeriesRequest()
    private(set) var asked: Asked?
    /// A page is open over a server's covers.
    var isOverLibrary = false
    /// A row of the sidebar, asked for in Settings.
    var place: MacPlace?
    /// The library shown over another page, opened from a series.
    var library: MacPlace?

    /// For the profile it was asked in: never on another's page.
    struct Asked: Equatable {
        let id = UUID()
        let push: (inout NavigationPath) -> Void
        let profile: Profile.ID

        static func == (a: Asked, b: Asked) -> Bool { a.id == b.id }
    }

    /// A series, or any other value the page's stack has a page for.
    func open<Page: Hashable>(_ page: Page, profile: Profile.ID) { asked = Asked(push: { $0.append(page) }, profile: profile) }

    /// From a reading window: the main one comes to the front, or opens.
    func open(_ series: SeriesSummary, profile: Profile.ID, _ openWindow: OpenWindowAction) {
        openWindow(id: MacWindow.main, value: MacWindow.main)
        open(series, profile: profile)
    }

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
            if asked.profile == model.activeProfile.id { asked.push(&path) }
        }
    }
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
    /// Its page is there, under a library opened from it.
    var isUnder = false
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
    /// A click on the row that's open already.
    var again: () -> Void = {
        if let library = MacSeriesRequest.shared.library { MacSeriesRequest.shared.place = library } else { MacCommands.goToFirstPage() }
    }

    var body: some View {
        HStack(spacing: Space.s) {
            Image(panelName: image).foregroundStyle(color).frame(width: Size.icon)
            if let naming {
                MacNameField(name: title, done: naming)
            } else {
                // Without room the number goes first, then the name's middle.
                ViewThatFits(in: .horizontal) {
                    words(showsCount: true)
                    words(showsCount: false)
                }
            }
        }
        .foregroundStyle(color)
        .padding(.leading, Space.xs + (isInside ? Space.xl : 0)) // room for the arrow
        .padding(.horizontal, Space.s)
        .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow)
        .background(isLit ? AppColor.tintFill : isSelected ? AppColor.tintSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
        .hoverFill()
        .contentShape(Rectangle())
        .gesture(MacPress(isShared: true) { _, keys in
            guard naming == nil, !keys.contains(.control) else { return }
            if isUnder { MacCommands.goToFirstPage() } else if isSelected { again() }
        } released: {
            if isSelected { MacPageKeys.KeyView.takeKeysAgain() } // the list took them, and nothing new appears
        })
        .background { MacRowDeselected(isOn: isUnder).accessibilityHidden(true) }
        .overlay(alignment: .leading) { if let isOpen { arrow(isOpen) } }
        .listRowInsets(EdgeInsets())
        .accessibilityElement(children: naming == nil ? .ignore : .contain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityRemoveTraits(isUnder && !isSelected ? .isSelected : [])
        .accessibilityValue(issue != nil ? "Needs attention" : count.map { $0.formatted() } ?? "")
        .accessibilityActions { if let isOpen { Button(isOpen ? "Hide Libraries" : "Show Libraries", action: toggle) } }
    }

    private func words(showsCount: Bool) -> some View {
        HStack(spacing: 0) {
            Text(title).lineLimit(1).truncationMode(.middle) // full-text: tooltip
            Spacer(minLength: issue != nil || showsCount && count != nil ? Space.xs : 0)
            Group {
                if let issue {
                    Image(panelName: issue.systemImage).foregroundStyle(isLit ? color : issue.tint)
                } else if showsCount, let count {
                    Text(count, format: .number)
                        .foregroundStyle(isSelected || isLit ? color : Color(uiColor: .supportingLabel))
                }
            }
            .font(TextStyle.badge)
        }
    }

    /// In the row's margin, so every icon keeps its place.
    private func arrow(_ isOpen: Bool) -> some View {
        Button(action: toggle) {
            Image(panelName: "chevron.right") // row-ok: opens the rows inside
                .font(AppFont.ui(.caption2, weight: .bold))
                .foregroundStyle(isSelected ? color : Color(uiColor: .supportingLabel))
                .rotationEffect(.degrees(isOpen ? 90 : 0))
                .frame(width: Space.m, height: MacWindowMetrics.sidebarRow)
                .contentShape(Rectangle())
                .hoverFill(edge: EdgeInsets(top: 6, leading: -Space.xxs, bottom: 6, trailing: -Space.xxs))
        }
        .buttonStyle(.plain)
        .help(isOpen ? "Hide Libraries" : "Show Libraries")
    }

    private var color: Color { isLit ? AppColor.onTintFill : isSelected ? AppColor.onTintSoft : Color(uiColor: .label) }
}

/// Takes the system's own fill off a row that stays the list's selection. Told of
/// another selection, the split view would empty the stack that row is for.
private struct MacRowDeselected: UIViewRepresentable {
    let isOn: Bool

    final class Probe: UIView {
        var isOn = false

        func apply() {
            var up: UIView? = superview
            while let view = up, !(view is UICollectionViewCell) { up = view.superview }
            guard let cell = up as? UICollectionViewCell else { return }
            cell.configurationUpdateHandler = isOn ? { cell, _ in cell.backgroundConfiguration = .clear() } : nil
            cell.setNeedsUpdateConfiguration()
        }
    }

    func makeUIView(context: Context) -> Probe {
        let probe = Probe()
        probe.isUserInteractionEnabled = false
        return probe
    }

    func updateUIView(_ view: Probe, context: Context) {
        guard isOn || view.isOn else { return }
        view.isOn = isOn
        // Once the list has drawn what changed.
        DispatchQueue.main.async { view.apply() }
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

/// The end of every page's title row: covers or a table, the details, the field.
struct MacSearchItem: ToolbarContent {
    let search: MacSearch?
    let width: CGFloat?
    var details: MacDetailsButton?
    var layout: MacLayoutButton?

    var body: some ToolbarContent {
        // Over the page they're for what's over it.
        let isAll = search?.showsAll == true
        let cover = isAll || search?.isNarrowed == true ? search?.cover : nil
        // An opened field needs the room.
        let isAlone = width == nil && (search?.isOpen == true || search?.text.isEmpty == false)
        if let layout = isAll ? layout : cover.map(\.layout) ?? layout, !isAlone {
            MacBarItem(isOff: isAll) {
                layoutButton("As Covers", "square.grid.2x2", isOn: !layout.isTable && !isAll) { layout.show(false) }
                layoutButton("As a Table", "list.bullet", isOn: layout.isTable && !isAll) { layout.show(true) }
            }
        }
        if let details = cover?.details ?? details, !isAlone {
            // Grey while there's nothing to show, as on Home.
            MacBarItem(isOff: !details.isEnabled) {
                Button(action: details.toggle) {
                    Image(systemName: "sidebar.right") // system-symbol: the pair of the sidebar's own button
                        .foregroundStyle(details.isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                }
                .help(details.isOn ? "Hide Details" : "Show Details")
                .accessibilityLabel(details.isOn ? "Hide Details" : "Show Details")
                .accessibilityIdentifier("mac.details")
            }
        }
        if let search { MacBarItem { MacSearchField(search: search, width: width) } }
    }

    private func layoutButton(_ title: String, _ image: String, isOn: Bool, show: @escaping () -> Void) -> some View {
        Button(action: show) { Image(panelName: image).foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary)) }
            .help(title)
            .accessibilityLabel(title)
            .accessibilityAddTraits(isOn ? .isSelected : [])
            .accessibilityIdentifier("mac.layout.\(title)")
    }
}

enum MacWindowMetrics {
    static let titleBar: CGFloat = 32
    /// The middle of the row shared with the window's buttons.
    static let barMiddle: CGFloat = 26
    /// Their room at the start of the row, with the sidebar hidden.
    static let windowButtons: CGFloat = 76
    static let sidebar: CGFloat = 216
    /// At least what "Reading Lists" needs under its server.
    static let sidebarWidths: ClosedRange<CGFloat> = 180...300
    static let sidebarRow: CGFloat = 28
    static let sidebarSections: CGFloat = 10
    static let settingsRow: CGFloat = 32
    /// Between groups; with the heading's own room it stands 24 pt under what's above.
    static let settingsGroups: CGFloat = Space.l
    static let main = CGSize(width: 1280, height: 820)
    static let mainMinimum = CGSize(width: 800, height: 600)
    static let settingsSidebar: CGFloat = 216
    /// The line under the covers.
    static let countLine: CGFloat = 28
    static let settingsFieldTop: CGFloat = Space.l
    /// A page this wide splits the series page.
    static let widePage: CGFloat = 900
    static let settings = CGSize(width: 720, height: 640)
    static let shortcuts = CGSize(width: 520, height: 640)
}
#endif
