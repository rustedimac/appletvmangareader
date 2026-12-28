#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The Settings window's sidebar. Each opens the iPad's pages and rows of
/// the same subject (`IOSSettingsRoot.macPage`).
enum MacSettingsPage: String, CaseIterable, Identifiable {
    case servers, reader, display, history, content, sync, files, about

    /// The page the window shows, kept for next time.
    static let key = "mac.settingsPage"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .servers: "Servers"
        case .reader: "Reader"
        case .display: "Display"
        case .history: HistoryPrivacyPage.title
        case .content: "Content"
        case .sync: "Cloud Sync and Backup"
        case .files: "Files"
        case .about: "About"
        }
    }

    var symbolName: String {
        switch self {
        case .servers: "server.rack"
        case .reader: "book"
        case .display: "sun.max"
        case .history: "clock"
        case .content: "lock"
        case .sync: "icloud"
        case .files: "folder"
        case .about: "info.circle"
        }
    }

    /// A guest can't change servers, logins, sync or backups.
    static func available(isGuest: Bool) -> [MacSettingsPage] {
        isGuest ? [.reader, .display, .content, .about] : allCases
    }
}

/// What the Settings window's Servers page is asked to show: a server's
/// settings, or none, which closes the ones it asked for. The window takes it.
@MainActor @Observable
final class MacServerSettings {
    static let shared = MacServerSettings()
    struct Request: Equatable { let server: ServerConfig.ID? }
    var request: Request?
}

/// Settings in a window of its own (⌘,), so it stays open beside the page
/// it changes.
struct MacSettingsWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(MacSettingsPage.key) private var saved: MacSettingsPage?
    @State private var pinLocks = 0
    @State private var session: UISceneSession?
    @State private var isOnFirstPage = true
    @State private var server: ServerConfig.ID?

    private var pages: [MacSettingsPage] { MacSettingsPage.available(isGuest: model.isGuest) }
    private var page: MacSettingsPage { saved.flatMap { pages.contains($0) ? $0 : nil } ?? .reader }

    var body: some View {
        NavigationSplitView {
            List(pages, selection: Binding(get: { page }, set: { if let new = $0 { saved = new } })) { page in
                MacSidebarRow(title: page.title, image: page.symbolName, isSelected: page == self.page)
                    .tag(page)
                    .accessibilityIdentifier("mac.settings.\(page.rawValue)")
            }
            .listStyle(.sidebar)
            .environment(\.defaultMinListRowHeight, MacWindowMetrics.sidebarRow)
            // Under the window's buttons: with nothing in it, the bar takes no room.
            .contentMargins(.top, MacWindowMetrics.settingsRowsTop, for: .scrollContent)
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
                    .onAppear { isOnFirstPage = true }
                    .onDisappear { isOnFirstPage = false }
                    .navigationDestination(for: SettingsRootPage.self) { $0.view() }
                    .navigationDestination(item: shownServer) { id in
                        if let server = model.state.server(id) { ServerSettingsGate(server: server).id(id) }
                    }
            }
            // A lock also closes what the parental PIN had opened.
            .id("\(page.rawValue)|\(pinLocks)")
            .onChange(of: model.lockGeneration) { if model.hasParentalPIN { pinLocks += 1 } }
            .onChange(of: page) { if $1 != .servers { server = nil } }
            // A form keeps its own margins here, never the reading column's.
            .environment(\.pageWidth, .infinity)
        }
        .id("\(model.activeProfile.id)|\(model.isGuest)")
        .navigationSplitViewStyle(.balanced)
        .sharesTitleBar()
        .windowMinimum(CGSize(width: MacWindowMetrics.settings.width, height: 480), fixesWidth: true)
        .windowTitle((page ?? .reader).title)
        .background(SceneSessionReader(session: $session))
        .onChange(of: MacServerSettings.shared.request, initial: true) {
            guard let request = $1 else { return }
            server = request.server
            MacServerSettings.shared.request = nil
        }
        // "Who's reading?" picks whose settings these are. It's in the main
        // window, which Switch Profile here may find closed.
        .onChange(of: model.isPickingProfile && session != nil) { _, picking in
            guard picking else { return }
            if scenePhase == .active { openWindow(id: MacWindow.main, value: MacWindow.main) }
            close()
        }
    }

    /// None once it's removed, which closes its page.
    private var shownServer: Binding<ServerConfig.ID?> {
        Binding { page == .servers ? server.flatMap { model.state.server($0)?.id } : nil } set: { server = $0 }
    }

    /// Not `dismissWindow`: it does nothing while this is the only window.
    private func close() {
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
