import SwiftUI

/// The iPhone and iPad tabs (docs/IOS.md §2).
///
/// - iPhone, and iPad in a compact window (Split View, Slide Over): the
///   system bottom tab bar. Search uses the search role so it sits apart.
/// - iPad in a regular-width window, every size and orientation: no system
///   tab bar at all, a floating menu in the bottom trailing corner instead
///   (`IPadTabMenu`, John 2026-12-01, after the iPhone Photos app), in
///   one row (a stacked column was tried and dropped, 2026-12-03). Never a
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
    @State private var width: CGFloat = 0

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
                    // of riding up over Search's results.
                    IPadTabMenu(items: menuItems, search: searchItem, selection: $tab)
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
            Tab("Home", systemImage: "house", value: "home") {
                screen { HomeView() }
                    // After the launch splash: the servers Home stopped
                    // waiting for, just above the tab bar or the iPad menu,
                    // clear of the title and the first rows.
                    .overlay(alignment: usesMenu ? .bottomTrailing : .bottom) { slowServersNote }
            }
            .accessibilityIdentifier("tab.home")
            Tab("Library", systemImage: "books.vertical", value: "library") {
                screen { LibraryView() }
            }
            // A server that can't load (Home leaves it out).
            .badge(model.serversWithIssues.isEmpty ? nil : Text("!"))
            .accessibilityIdentifier("tab.library")
            Tab("Collection", systemImage: "heart.text.square", value: CollectionSection.tab) {
                screen { CollectionView() }
            }
            .accessibilityIdentifier("tab.collection")
            // Never a sixth tab: Bookmarks is a Collection section.
            Tab("Settings", systemImage: "gearshape", value: "settings") {
                screen { SettingsView() }
            }
            .accessibilityIdentifier("tab.settings")
            Tab("Search", systemImage: "magnifyingglass", value: "search", role: .search) {
                screen { SearchView() }
            }
            .accessibilityIdentifier("tab.search")
        }
        // Not `.sidebarAdaptable`: no sidebar button, no sidebar.
        .tabViewStyle(.tabBarOnly)
    }

    @ViewBuilder
    private var slowServersNote: some View {
        let note = SlowServersNote.shared
        SlowServersBanner(names: note.names) {
            tab = "library"
            note.names = []
        } dismiss: {
            note.names = []
        }
        // iPad: stacked on the menu, its trailing edge on the menu's, the
        // menu's own gap between them. iPhone: centred over the tab bar.
        .padding(.bottom, usesMenu ? IPadTabMenuMetrics.searchSize + IPadTabMenuMetrics.edge + IPadTabMenuMetrics.groupGap : Space.s)
        .padding(.horizontal, usesMenu ? IPadTabMenuMetrics.edge : Space.l) // margin-ok: floating note lines up with the menu or the tab bar
        .animation(.easeOut(duration: 0.3), value: note.names)
    }

    /// A tab's screen: the window's real size class, and with the iPad menu
    /// no system tab bar and the room every page leaves at its end
    /// (`ipadTabMenuClearance`, applied by the screen margin rules inside
    /// each scroll view) to scroll clear of the menu.
    private func screen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            // Inside the tab's safe area, so it sits above the tab bar and
            // the iPad menu's clearance below.
            .undoBar()
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.ipadTabMenuClearance,
                         usesMenu ? IPadTabMenuMetrics.clearance : 0)
            .toolbar(usesMenu ? .hidden : .automatic, for: .tabBar)
    }
}
