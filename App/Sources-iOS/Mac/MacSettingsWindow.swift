#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The Settings window's sidebar. Each opens the iPad's pages and rows of
/// the same subject (`IOSSettingsRoot.macPage`).
enum MacSettingsPage: String, CaseIterable, Identifiable {
    case servers, reader, display
    /// Saved under the part's first name.
    case profile = "content"
    case history, sync, files, about
    /// Not in the sidebar: opened from Help, with Option held.
    case diagnostics

    /// The page the window shows, kept for next time.
    static let key = "mac.settingsPage"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .servers: "Servers"
        case .reader: "Reader"
        case .display: "Display"
        case .history: HistoryPrivacyPage.title
        case .profile: "Profile"
        case .sync: "Cloud Sync and Backup"
        case .files: "Files"
        case .about: "About"
        case .diagnostics: "Diagnostics"
        }
    }

    var symbolName: String {
        switch self {
        case .servers: "server.rack"
        case .reader: "book"
        case .display: "sun.max"
        case .history: "clock"
        case .profile: "person"
        case .sync: "icloud"
        case .files: "folder"
        case .about: "info.circle"
        case .diagnostics: "gauge.with.dots.needle.50percent"
        }
    }

    /// A guest can't change servers, logins, sync or backups.
    static func available(isGuest: Bool) -> [MacSettingsPage] {
        isGuest ? [.reader, .display, .profile, .about] : allCases.filter { $0 != .diagnostics }
    }
}

extension EnvironmentValues {
    /// In the Settings window. Dialogs of the main window share its page style
    /// (`settingsPage`), not its title or its search.
    @Entry var isMacSettings = false
}

/// What the Settings window is asked to show: a part, and of Servers a server's
/// settings, or none, which closes the ones it asked for. The window takes it,
/// after a question if something there isn't saved.
@MainActor @Observable
final class MacServerSettings {
    static let shared = MacServerSettings()
    struct Request: Equatable {
        var page = MacSettingsPage.servers
        var server: ServerConfig.ID?
        /// A new one's page, open.
        var addsServer = false
    }
    var request: Request?
    /// Help > Diagnostics…: shown now, never where the window opens next time.
    var asksDiagnostics = false
    /// A server's page has something not saved: it asks, then goes on.
    fileprivate(set) var asksToSave: ((_ then: @escaping () -> Void) -> Void)?

    func open(_ server: ServerConfig.ID, _ openWindow: OpenWindowAction) {
        request = .init(server: server)
        openWindow(id: MacWindow.settings, value: MacWindow.settings)
    }

    func leave(_ go: @escaping () -> Void) {
        if let asksToSave { asksToSave(go) } else { go() }
    }
}

/// On a server's page in the Settings window: leaving it, by Back, to another part or with the window,
/// asks while something isn't saved.
struct MacAsksToSave: ViewModifier {
    let isChanged: Bool
    let isNew: Bool
    let canSave: Bool
    let save: (_ done: @escaping () -> Void) -> Void
    @Environment(\.isMacSettings) private var isMacSettings
    @State private var asks = false
    @State private var goOn: () -> Void = {}

    func body(content: Content) -> some View {
        content
            .onChange(of: isChanged) { watch() }
            .onAppear(perform: watch) // back from a page over it
            .onDisappear { if isMacSettings { MacServerSettings.shared.asksToSave = nil } }
            .alert(isNew ? "Add this server?" : "Save changes to this server?", isPresented: $asks) {
                if canSave { Button(isNew ? "Add Server" : "Save") { save(leave) } } // save-button-ok: the server form's question
                Button(isNew ? "Don\u{2019}t Add" : "Don\u{2019}t Save", role: .destructive, action: leave)
                Button("Cancel", role: .cancel) {}
            }
            .returnPresses(.default, asks)
    }

    private func watch() {
        guard isMacSettings else { return }
        MacServerSettings.shared.asksToSave = !isChanged ? nil : {
            goOn = $0
            asks = true
        }
    }

    private func leave() {
        MacServerSettings.shared.asksToSave = nil
        goOn()
    }
}

/// What's typed in the Settings window's search.
@MainActor @Observable
final class MacSettingsFinder {
    var text = ""
    /// Command-F: each ask gives the field the keys.
    var asks = 0
}

/// Settings in a window of its own (⌘,), so it stays open beside the page
/// it changes.
struct MacSettingsWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(MacSettingsPage.key) private var saved: MacSettingsPage?
    @State private var pinLocks = 0
    /// Counts the searches that led from a page inside back to its part.
    @State private var returns = 0
    @State private var keyTurns = 0
    @State private var session: UISceneSession?
    /// The first page that's on screen. By its stack: another part's comes before
    /// the last one's goes.
    @State private var firstPage: String?
    private var isOnFirstPage: Bool { firstPage != nil }
    private var stack: String { "\(reader)|\(page.rawValue)|\(pinLocks)|\(returns)" }
    private var reader: String { "\(model.activeProfile.id)|\(model.isGuest)" }
    @State private var server: ServerConfig.ID?
    @State private var addsServer = false
    @State private var finder = MacSettingsFinder()
    /// The result that was opened, until the text changes.
    @State private var openedResult: MacSettingsEntry.ID?
    @State private var showsDiagnostics = false
    @AppStorage(MacReaderPartPicker.key) private var readerPart = ReaderPart.allReaders

    private var pages: [MacSettingsPage] { MacSettingsPage.available(isGuest: model.isGuest) }
    private var page: MacSettingsPage {
        let settings = MacServerSettings.shared
        // The part asked for from the start, not the last one first.
        let asked = settings.asksToSave == nil ? settings.request?.page : nil
        return showsDiagnostics ? .diagnostics : (asked ?? saved).flatMap { pages.contains($0) ? $0 : nil } ?? .reader
    }

    private func show(_ page: MacSettingsPage) {
        showsDiagnostics = false
        saved = page
    }

    private func leave(_ go: @escaping () -> Void) { MacServerSettings.shared.leave(go) }

    var body: some View {
        NavigationSplitView {
            List(selection: Binding(get: { page }, set: { new in if let new, new != page { leave { show(new) } } })) {
                if finder.text.isEmpty {
                    ForEach(pages) { page in
                        MacSidebarRow(title: page.title, image: page.symbolName, isSelected: page == self.page,
                                      // A new server's page may be half filled in: Back leaves it.
                                      again: { if !addsServer { leave { MacCommands.goToFirstPage(in: session?.scene as? UIWindowScene) } } })
                            .tag(page)
                            .accessibilityIdentifier("mac.settings.\(page.rawValue)")
                    }
                } else {
                    results
                }
            }
            .listStyle(.sidebar)
            // Up and down go through the parts, from a part's first page.
            .background {
                MacPageKeys(step: { input, _, _ in
                    let at = pages.firstIndex(of: page).map { $0 + (input == UIKeyCommand.inputDownArrow ? 1 : input == UIKeyCommand.inputUpArrow ? -1 : 0) }
                    if isOnFirstPage, let at, pages.indices.contains(at) { show(pages[at]) }
                }, read: {}, clear: { if isOnFirstPage { close() } }, selectAll: {}, delete: {}, type: { _, _ in }, secondary: { _, _ in },
                            hasCovers: { finder.text.isEmpty }, turns: keyTurns)
                    .accessibilityHidden(true)
            }
            .safeAreaInset(edge: .top, spacing: 0) {
                MacSettingsField(text: $finder.text, submit: { if let first = found.first { leave { open(first) } } }, asks: finder.asks)
                    .padding(.horizontal, Space.l)
                    .padding(.top, MacWindowMetrics.settingsFieldTop) // under the window's buttons
                    .padding(.bottom, Space.s)
            }
            .environment(\.defaultMinListRowHeight, MacWindowMetrics.sidebarRow)
            .toolbar(removing: .sidebarToggle)
            // Last: with a modifier after it, the system's own width came back.
            .navigationSplitViewColumnWidth(MacWindowMetrics.settingsSidebar)
        } detail: {
            NavigationStack {
                IOSSettingsRoot(macPage: page)
                    // The main window's title: serif, over the first card.
                    .environment(\.isTabRoot, true)
                    // Not over a page opened here: Add Server may be half
                    // filled in. The first page keeps its shortcut under it.
                    .closesOnEscape { if isOnFirstPage { close() } }
                    .onAppear { [stack] in firstPage = stack }
                    .onDisappear { [stack] in if firstPage == stack { firstPage = nil } }
                    .navigationDestination(for: SettingsRootPage.self) { $0.view() }
                    .navigationDestination(item: shownServer) { id in
                        if let server = model.state.server(id) { ServerSettingsGate(server: server).id(id) }
                    }
                    .navigationDestination(isPresented: $addsServer) { AddServerPage() }
            }
            // A lock also closes what the parental PIN had opened.
            .id(stack)
            .onChange(of: model.lockGeneration) { if model.hasParentalPIN { pinLocks += 1 } }
            .onChange(of: page) {
                keyTurns += 1 // the row that was clicked has the keys
                if $1 != .servers { (server, addsServer) = (nil, false) }
            }
            // A form keeps its own margins here, never the reading column's.
            .environment(\.pageWidth, .infinity)
            .modifier(MacPageNotice())
        }
        .id(reader)
        // A page inside isn't for the next one who reads.
        .onChange(of: reader) { (server, addsServer) = (nil, false) }
        .navigationSplitViewStyle(.balanced)
        // Here, not on the detail: pages opened in it get the split view's values.
        .environment(\.isMacSettings, true)
        .sharesTitleBar()
        .windowMinimum(CGSize(width: MacWindowMetrics.settings.width, height: 480), fixesWidth: true)
        .windowTitle((page ?? .reader).title)
        .macFront(.settings(finder))
        .onChange(of: finder.text) { openedResult = nil }
        .onChange(of: scenePhase != .background && MacServerSettings.shared.asksDiagnostics, initial: true) {
            guard $1 else { return }
            MacServerSettings.shared.asksDiagnostics = false
            leave { showsDiagnostics = true }
        }
        .background(SceneSessionReader(session: $session))
        .onChange(of: MacServerSettings.shared.asksToSave != nil) { _, asks in
            guard let scene = session?.scene as? UIWindowScene else { return }
            Task {
                guard let window = await MacBridge.window(of: scene) else { return }
                MacBridge.shared?.askBeforeClosing(window, !asks ? nil : {
                    leave {
                        MacBridge.shared?.askBeforeClosing(window, nil)
                        close()
                    }
                })
            }
        }
        // Not a closed window's: it still listens, and took what was for this one.
        .onChange(of: scenePhase == .background ? nil : MacServerSettings.shared.request, initial: true) {
            guard let request = $1 else { return }
            MacServerSettings.shared.request = nil
            // One half filled in stays.
            if request.addsServer, addsServer { return showsDiagnostics = false }
            // Nor is the page left that's open already.
            if page == .servers, let asked = request.server, asked == server { return }
            leave { take(request) }
        }
        // "Who's reading?" picks whose settings these are. It's in the main
        // window, which Switch Profile here may find closed.
        .onChange(of: model.isPickingProfile && session != nil) { _, picking in
            guard picking else { return }
            if scenePhase == .active { openWindow(id: MacWindow.main, value: MacWindow.main) }
            close()
        }
    }

    private func take(_ request: MacServerSettings.Request) {
        show(request.page)
        if request.addsServer, !isOnFirstPage {
            server = nil
            returns += 1
            // On the first page once that's there.
            Task { addsServer = true }
        } else {
            (server, addsServer) = (request.server, request.addsServer)
        }
    }

    private var found: [MacSettingsEntry] { MacSettingsEntry.found(finder.text, isGuest: model.isGuest) }

    /// Under the name of their part, the best fit's part first.
    @ViewBuilder private var results: some View {
        let found = found
        let places = found.map(\.place).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        if found.isEmpty {
            resultHeading("No settings found")
        }
        ForEach(places, id: \.self) { place in
            Group {
                resultHeading(place).accessibilityAddTraits(.isHeader)
                ForEach(found.filter { $0.place == place }) { entry in
                    let isOpened = entry.id == openedResult
                    Button { leave { open(entry) } } label: {
                        Text(entry.title)
                            .lineLimit(1) // full-text: tooltip
                            .padding(.horizontal, Space.m)
                            .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow, alignment: .leading)
                            .foregroundStyle(isOpened ? AppColor.onTintSoft : Color(uiColor: .label))
                            .background(isOpened ? AppColor.tintSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
                            .hoverFill(RoundedRectangle(cornerRadius: Radius.small))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(entry.title)
                    .accessibilityAddTraits(isOpened ? .isSelected : [])
                    .accessibilityIdentifier("mac.settings.found.\(entry.id)")
                }
            }
            .listRowInsets(EdgeInsets())
        }
    }

    private func resultHeading(_ text: String) -> some View {
        Text(text)
            .font(TextStyle.detail)
            .foregroundStyle(Color(uiColor: .supportingLabel))
            .padding(.horizontal, Space.m)
            .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.sidebarRow, alignment: .bottomLeading)
            .listRowInsets(EdgeInsets())
    }

    private func open(_ entry: MacSettingsEntry) {
        if let part = entry.reader { readerPart = part }
        if entry.part == .servers { (server, addsServer) = (nil, false) }
        show(entry.part)
        if !isOnFirstPage { returns += 1 } // the rows are the first page's
        openedResult = entry.id
        MacSettingsReveal.shared.show(entry)
    }

    /// None once it's removed, which closes its page.
    private var shownServer: Binding<ServerConfig.ID?> {
        Binding { page == .servers ? server.flatMap { model.state.server($0)?.id } : nil } set: { server = $0 }
    }

    /// Not `dismissWindow`: it does nothing while this is the only window.
    private func close() {
        MacServerSettings.shared.asksToSave = nil // its page may not hear of it
        if let session { UIApplication.shared.requestSceneSessionDestruction(session, options: nil) }
    }
}

/// The session of the window it's in.
private struct SceneSessionReader: UIViewRepresentable {
    @Binding var session: UISceneSession?

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.found = { session = $0 }
    }

    final class Probe: UIView {
        var found: ((UISceneSession?) -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            // Not while the view updates.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                found?(window?.windowScene?.session)
            }
        }
    }
}
#endif
