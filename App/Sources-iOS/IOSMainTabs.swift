import SwiftUI

/// The iPhone and iPad tabs (docs/IOS.md §2): a bottom tab bar on iPhone and
/// in compact iPad windows, a top tab bar that turns into a sidebar on iPad.
/// Search uses the search role so it sits apart from the other tabs.
///
/// Unlike tvOS, tabs keep their screens while out of sight (iOS convention),
/// so none of them opt in to `NavigationReset`.
///
/// The iPhone tab bar holds four tabs plus Search before it folds the rest
/// into "More", so in compact width Bookmarks leaves the bar (it stays in the
/// iPad bar and sidebar, and each series page lists its own bookmarks).
/// TODO(PR 3): a Bookmarks entry in Favorites for compact width.
///
/// iPad sidebar: a Servers section under the tabs opens each server's
/// library directly (sidebar only; the tab bar keeps the six tabs).
///
/// The iPad top tab bar holds the six tabs only in a window about 1,000 pt
/// wide; in a narrower regular-width window (iPad mini and 11-inch iPads in
/// portrait) it hid Bookmarks and Settings behind a "Next Page" arrow. There
/// the tab view is told it's compact, so iPadOS shows the bottom tab bar as
/// in Split View, while every screen keeps the real size class
/// (`realSizeClass`) and its regular-width layout.
struct IOSMainTabs: View {
    @Binding var tab: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 0

    /// The window is wide enough for the top tab bar with all six tabs.
    private var topBarFits: Bool {
        sizeClass != .compact && width >= IOSTabMetrics.topBarMinWidth
    }

    var body: some View {
        tabs
            .environment(\.horizontalSizeClass, topBarFits ? sizeClass : .compact)
            .environment(\.bookmarksInTabBar, topBarFits)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab("Home", systemImage: "house", value: "home") {
                HomeView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.home")
            Tab("Library", systemImage: "books.vertical", value: "library") {
                LibraryView().realSizeClass(sizeClass)
            }
            // A server that can't load (Home leaves it out).
            .badge(model.serversWithIssues.isEmpty ? nil : Text("!"))
            .accessibilityIdentifier("tab.library")
            Tab("Favorites", systemImage: "heart", value: "favorites") {
                FavoritesView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.favorites")
            if topBarFits {
                Tab("Bookmarks", systemImage: "bookmark", value: "bookmarks") {
                    BookmarksView().realSizeClass(sizeClass)
                }
                .accessibilityIdentifier("tab.bookmarks")
            }
            Tab("Settings", systemImage: "gearshape", value: "settings") {
                SettingsView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.settings")
            Tab("Search", systemImage: "magnifyingglass", value: "search", role: .search) {
                SearchView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.search")
            if topBarFits, !model.servers.isEmpty {
                TabSection("Servers") {
                    ForEach(model.servers) { server in
                        // A server for this profile only says so in the sidebar.
                        Tab(model.onlyForName(server).map { "\(server.name) · \(ServerScopeBadge.text($0))" } ?? server.name,
                            systemImage: server.kind.symbolName, value: "server.\(server.id)") {
                            NavigationStack {
                                ServerLibraryView(server: server)
                                    .seriesNavigation()
                            }
                            .realSizeClass(sizeClass)
                        }
                        .accessibilityIdentifier("tab.server.\(server.id)")
                    }
                }
                .defaultVisibility(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
    }
}

enum IOSTabMetrics {
    /// Narrowest window whose top tab bar shows all six tabs (measured on
    /// an iPad Pro 13-inch in portrait, 1,032 pt; an iPad mini in portrait,
    /// 744 pt, showed three).
    static let topBarMinWidth: CGFloat = 1000
}

private extension View {
    /// The window's own size class for a tab's screens, under a tab view
    /// that may have been told it's compact.
    func realSizeClass(_ sizeClass: UserInterfaceSizeClass?) -> some View {
        environment(\.horizontalSizeClass, sizeClass)
    }
}
