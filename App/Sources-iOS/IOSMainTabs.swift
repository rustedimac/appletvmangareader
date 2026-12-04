import SwiftUI

/// The iPhone and iPad tabs (docs/IOS.md §2): a bottom tab bar on iPhone and
/// in compact iPad windows, a top tab bar that turns into a sidebar on iPad.
/// Search uses the search role so it sits apart from the other tabs.
///
/// Unlike tvOS, tabs keep their screens while out of sight (iOS convention),
/// so none of them opt in to `NavigationReset`.
///
/// Five tabs on every device: Home, Library, Collection, Settings and
/// Search. Collection holds Favorites and Bookmarks as sections
/// (docs/COLLECTION.md), and each series page lists its own bookmarks. The
/// iPhone tab bar holds four tabs
/// plus Search before it folds the rest into "More"; as a sixth tab on iPad,
/// iOS 27 hid Settings behind the top bar's overflow arrow at 1,032-1,133 pt.
///
/// iPad sidebar: a Servers section under the tabs opens each server's
/// library directly (sidebar only).
///
/// The top tab bar needs a window about 1,000 pt wide; in a narrower
/// regular-width window (iPad mini and 11-inch iPads in portrait) it folded
/// tabs behind a "Next Page" arrow. There the tab view is told it's compact,
/// so iPadOS shows the bottom tab bar as in Split View, while every screen
/// keeps the real size class (`realSizeClass`) and its regular-width layout.
struct IOSMainTabs: View {
    @Binding var tab: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppModel.self) private var model
    @State private var width: CGFloat = 0
    /// Without a customization iOS 27 ignored `defaultVisibility` and put
    /// the sidebar-only Servers section in the top tab bar too, where it
    /// took the room the server's title needs.
    @State private var customization = TabViewCustomization()

    /// The window is wide enough for the top tab bar with all its tabs.
    private var topBarFits: Bool {
        sizeClass != .compact && width >= IOSTabMetrics.topBarMinWidth
    }

    var body: some View {
        tabs
            .environment(\.horizontalSizeClass, topBarFits ? sizeClass : .compact)
            // The top tab bar highlights the screen's name: tab roots drop
            // their own title there (John 2026-11-29).
            .environment(\.tabBarNamesScreen, topBarFits)
            // Text that labels artwork and the reader's chrome goes one step
            // up on a 13-inch iPad and an iPad mini in landscape.
            .environment(\.isLargeCanvas, width >= LargeCanvas.minWidth)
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
            .customizationID("tab.home")
            Tab("Library", systemImage: "books.vertical", value: "library") {
                LibraryView().realSizeClass(sizeClass)
            }
            // A server that can't load (Home leaves it out).
            .badge(model.serversWithIssues.isEmpty ? nil : Text("!"))
            .accessibilityIdentifier("tab.library")
            .customizationID("tab.library")
            Tab("Collection", systemImage: "heart.text.square", value: CollectionSection.tab) {
                CollectionView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.collection")
            .customizationID("tab.collection")
            // Never a sixth tab: as one, iOS 27 hid Settings behind the iPad
            // top bar's overflow arrow at 1,032-1,133 pt (and
            // `.defaultVisibility(.hidden, for: .tabBar)` doesn't keep a
            // plain tab out of that bar). Bookmarks is a Collection section.
            Tab("Settings", systemImage: "gearshape", value: "settings") {
                SettingsView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.settings")
            .customizationID("tab.settings")
            Tab("Search", systemImage: "magnifyingglass", value: "search", role: .search) {
                SearchView().realSizeClass(sizeClass)
            }
            .accessibilityIdentifier("tab.search")
            .customizationID("tab.search")
            if topBarFits, !model.servers.isEmpty {
                TabSection("Servers") {
                    ForEach(model.servers) { server in
                        // A server for this profile only says so in the sidebar.
                        Tab((model.showsProfiles ? model.onlyForName(server) : nil).map { "\(server.name) · \(ServerScopeBadge.text($0))" } ?? server.name,
                            systemImage: server.kind.symbolName, value: "server.\(server.id)") {
                            NavigationStack {
                                ServerLibraryView(server: server)
                                    .seriesNavigation()
                            }
                            .realSizeClass(sizeClass)
                        }
                        // Didn't load on Home: the same "!" as the Library tab.
                        .badge(model.serverIssue(for: server) == nil ? nil : Text("!"))
                        .accessibilityIdentifier("tab.server.\(server.id)")
                        .customizationID("tab.server.\(server.id)")
                    }
                }
                .customizationID("tab.servers")
                .defaultVisibility(.hidden, for: .tabBar)
            }
        }
        .tabViewStyle(.sidebarAdaptable)
        .tabViewCustomization($customization)
    }
}

enum IOSTabMetrics {
    /// Narrowest window whose top tab bar shows all five tabs: iOS 27 fits
    /// four plus Search at 1,032 pt (iPad Pro 13-inch portrait) and
    /// 1,133 pt (iPad mini landscape); an iPad mini in portrait, 744 pt,
    /// showed three.
    static let topBarMinWidth: CGFloat = 1000
}

private extension View {
    /// The window's own size class for a tab's screens, under a tab view
    /// that may have been told it's compact.
    func realSizeClass(_ sizeClass: UserInterfaceSizeClass?) -> some View {
        environment(\.horizontalSizeClass, sizeClass)
    }
}
