#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The Settings window's sidebar. Each opens the iPad's pages and rows of
/// the same subject (`IOSSettingsRoot.macPage`).
enum MacSettingsPage: String, CaseIterable, Identifiable {
    case servers, reader, display, history, content, sync, files, about

    var id: String { rawValue }

    var title: String {
        switch self {
        case .servers: "Servers"
        case .reader: "Reader"
        case .display: "Display"
        case .history: "History and Stats"
        case .content: "Content"
        case .sync: "Sync and Backup"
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
        case .sync: "arrow.triangle.2.circlepath"
        case .files: "folder"
        case .about: "info.circle"
        }
    }

    /// A guest can't change servers, logins, sync or backups.
    static func available(isGuest: Bool) -> [MacSettingsPage] {
        isGuest ? [.reader, .display, .content, .about] : allCases
    }
}

/// Settings in a window of its own (⌘,), so it stays open beside the page
/// it changes.
struct MacSettingsWindow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismissWindow) private var dismissWindow
    @State private var page: MacSettingsPage? = .reader
    @State private var pinLocks = 0

    var body: some View {
        NavigationSplitView {
            List(MacSettingsPage.available(isGuest: model.isGuest), selection: $page) { page in
                Label(page.title, panelImage: page.symbolName)
                    .tag(page)
                    .accessibilityIdentifier("mac.settings.\(page.rawValue)")
            }
            .listStyle(.sidebar)
            .navigationSplitViewColumnWidth(MacWindowMetrics.settingsSidebar)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            NavigationStack {
                IOSSettingsRoot(macPage: page ?? .reader)
                    .navigationDestination(for: SettingsRootPage.self) { $0.view() }
            }
            // A lock also closes what the parental PIN had opened.
            .id("\(page?.rawValue ?? "")|\(pinLocks)")
            .onChange(of: model.lockGeneration) { if model.hasParentalPIN { pinLocks += 1 } }
            // A form keeps its own margins here, never the reading column's.
            .environment(\.pageWidth, .infinity)
        }
        .id("\(model.activeProfile.id)|\(model.isGuest)")
        .frame(minWidth: MacWindowMetrics.settings.width, minHeight: 480)
        .closesOnEscape { dismissWindow(id: MacWindow.settings) }
        // "Who's reading?" picks whose settings these are.
        .onChange(of: model.isPickingProfile, initial: true) { _, picking in
            if picking { dismissWindow(id: MacWindow.settings) }
        }
    }
}
#endif
