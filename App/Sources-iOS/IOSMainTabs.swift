import SwiftUI

/// The iPhone and iPad tabs (docs/IOS.md §2).
///
/// - iPhone, and iPad in a compact window (Split View, Slide Over): the
///   system bottom tab bar. Search uses the search role so it sits apart.
/// - iPad in a regular-width window, every size and orientation: no system
///   tab bar at all, a floating menu in the bottom trailing corner instead
///   (`IPadTabMenu`, John 2026-12-01, after the iPhone Photos app),
///   horizontal or stacked (Settings > Advanced > iPad Menu). Never a
///   sidebar or the top tab bar: the sidebar added nothing the tabs don't
///   have and broke the screens' title and margin lines, and the top tab
///   bar shared its row with the screens' own bars (Collection's sections
///   sat in a second bar under it).
///
/// Unlike tvOS, tabs keep their screens while out of sight (iOS convention),
/// so none of them opt in to `NavigationReset`.
///
/// Five tabs on every device: Home, Library, Collection, Settings and
/// Search. Collection holds Favorites and Bookmarks as sections
/// (docs/COLLECTION.md), and each series page lists its own bookmarks. The
/// iPhone tab bar holds four tabs plus Search before it folds the rest into
/// "More". Each server's library opens from the Library tab, on every
/// device.
///
/// With the menu the tab view itself is told it's compact (its bottom bar
/// is the one that can be hidden), while every screen keeps the real size
/// class (`realSizeClass`) and its regular-width layout.
struct IOSMainTabs: View {
    @Binding var tab: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppModel.self) private var model
    @AppStorage(IPadMenuLayout.storageKey) private var menuLayout: IPadMenuLayout = .horizontal
    @State private var width: CGFloat = 0

    init(tab: Binding<String>) {
        _ = IPadMenuLayout.resetForUITesting
        _tab = tab
    }

    /// iPad in a regular-width window: the floating menu instead of a tab bar.
    private var usesMenu: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular
    }

    var body: some View {
        tabs
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.usesIPadTabMenu, usesMenu)
            // Text that labels artwork and the reader's chrome goes one step
            // up on a 13-inch iPad and an iPad mini in landscape.
            .environment(\.isLargeCanvas, width >= LargeCanvas.minWidth)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .overlay {
                if usesMenu {
                    // A full-size layer that ignores the keyboard, so the
                    // menu stays at the bottom (under the keyboard) instead
                    // of riding up over Search's results; stacked, it went
                    // off the top of a short window.
                    IPadTabMenu(items: menuItems, search: searchItem, layout: menuLayout, selection: $tab)
                        .padding([.trailing, .bottom], IPadTabMenuMetrics.edge)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .ignoresSafeArea(.keyboard)
                }
            }
    }

    private var menuItems: [IPadTabItem] {
        [IPadTabItem(value: "home", title: "Home", systemImage: "house"),
         IPadTabItem(value: "library", title: "Library", systemImage: "books.vertical",
                     badged: !model.serversWithIssues.isEmpty),
         IPadTabItem(value: CollectionSection.tab, title: "Collection", systemImage: "heart.text.square"),
         IPadTabItem(value: "settings", title: "Settings", systemImage: "gearshape")]
    }

    private var searchItem: IPadTabItem {
        IPadTabItem(value: "search", title: "Search", systemImage: "magnifyingglass")
    }

    private var tabs: some View {
        TabView(selection: $tab) {
            Tab(value: "home") {
                screen { HomeView() }
            } label: {
                Label("Home", panelImage: "house")
            }
            .accessibilityIdentifier("tab.home")
            Tab(value: "library") {
                screen { LibraryView() }
            } label: {
                Label("Library", panelImage: "books.vertical")
            }
            // A server that can't load (Home leaves it out).
            .badge(model.serversWithIssues.isEmpty ? nil : Text("!"))
            .accessibilityIdentifier("tab.library")
            Tab(value: CollectionSection.tab) {
                screen { CollectionView() }
            } label: {
                Label("Collection", panelImage: "heart.text.square")
            }
            .accessibilityIdentifier("tab.collection")
            // Never a sixth tab: Bookmarks is a Collection section.
            Tab(value: "settings") {
                screen { SettingsView() }
            } label: {
                Label("Settings", panelImage: "gearshape")
            }
            .accessibilityIdentifier("tab.settings")
            Tab(value: "search", role: .search) {
                screen { SearchView() }
            } label: {
                Label("Search", panelImage: "magnifyingglass")
            }
            .accessibilityIdentifier("tab.search")
        }
        // Not `.sidebarAdaptable`: no sidebar button, no sidebar.
        .tabViewStyle(.tabBarOnly)
    }

    /// A tab's screen: the window's real size class, and with the iPad menu
    /// no system tab bar and room at the bottom to scroll clear of the menu.
    private func screen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.ipadTabMenuClearance,
                         usesMenu ? IPadTabMenuMetrics.clearance(menuLayout, count: menuItems.count) : 0)
            .toolbar(usesMenu ? .hidden : .automatic, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if usesMenu {
                    Color.clear
                        .frame(height: IPadTabMenuMetrics.clearance(menuLayout, count: menuItems.count))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}
