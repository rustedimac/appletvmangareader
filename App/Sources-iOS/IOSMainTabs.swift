import SwiftUI
import MangaCore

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
/// On Deck (`OnDeckBar`): the reader, closed before the end, waits as a
/// bar above the tab bar (iPhone) or on the menu's row (iPad), and every
/// tab keeps that much room at its end. A tap opens the reader again.
///
/// With the menu the tab view itself is told it's compact (its bottom bar
/// is the one that can be hidden), while every screen keeps the real size
/// class (`realSizeClass`) and its regular-width layout.
struct IOSMainTabs: View {
    @Binding var tab: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppModel.self) private var model
    @AppStorage(IPadMenuLayout.storageKey) private var menuLayout: IPadMenuLayout = .horizontal
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onDeckRoute: DeepLinkRoute?
    @State private var windowWidth: CGFloat = 0
    @State private var keyboardShown = false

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
            .overlay {
                if usesMenu, let entry = onDeckShown {
                    padOnDeck(entry)
                }
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                keyboardShown = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                keyboardShown = false
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.35), value: onDeckShown?.series)
            .task { DemoReadAloudPlayer.installIfAsked() }
            .fullScreenCover(item: $onDeckRoute) { route in
                // Opens the chapter at its saved page; a Blurred series asks
                // for the PIN first, as from its page.
                DeepLinkView(link: route.link)
            }
    }

    // MARK: On Deck

    /// The entry the bar shows, or nil: none on deck, or the keyboard is up
    /// (the bar goes with the tab bar, as in Apple Music).
    private var onDeckShown: OnDeckEntry? {
        keyboardShown ? nil : model.onDeckEntry
    }

    private func openOnDeck(_ entry: OnDeckEntry) {
        onDeckRoute = DeepLinkRoute(link: .read(entry.series, chapterID: entry.chapterID, page: nil, profile: nil))
    }

    private func onDeckBar(_ entry: OnDeckEntry, height: CGFloat) -> some View {
        OnDeckBar(entry: entry, height: height, onOpen: { openOnDeck(entry) },
                  onDismiss: { withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { model.dismissOnDeck() } })
            .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    /// iPhone (and iPad in a compact window): above the tab bar, lined up
    /// with its ends. It's a bottom safe-area inset of each tab, so every
    /// page scrolls its end clear of it.
    @ViewBuilder
    private func phoneOnDeck() -> some View {
        if !usesMenu, let entry = onDeckShown {
            onDeckBar(entry, height: OnDeckMetrics.phoneHeight)
                .frame(maxWidth: OnDeckMetrics.phoneMaximumWidth)
                .padding(.horizontal, OnDeckMetrics.phoneSideInset)
                .padding(.bottom, OnDeckMetrics.phoneGapAboveTabBar)
        }
    }

    /// iPad: on the menu's row, from the leading edge to the menu, as tall
    /// as the menu. Where that leaves too little room (iPad mini portrait
    /// with the horizontal menu) it sits right above the menu instead, as
    /// wide as the menu, and pages get that much more room at the end.
    private func padOnDeck(_ entry: OnDeckEntry) -> some View {
        let placement = padPlacement
        return onDeckBar(entry, height: OnDeckMetrics.padHeight)
            .frame(width: placement.width)
            .padding(placement.aboveMenu ? .trailing : .leading, IPadTabMenuMetrics.edge)
            .padding(.bottom, IPadTabMenuMetrics.edge + (placement.aboveMenu ? menuHeight + IPadTabMenuMetrics.groupGap : 0))
            .frame(maxWidth: .infinity, maxHeight: .infinity,
                   alignment: placement.aboveMenu ? .bottomTrailing : .bottomLeading)
            .ignoresSafeArea(.keyboard)
    }

    private var menuHeight: CGFloat { IPadTabMenuMetrics.height(menuLayout, count: menuItems.count) }

    private var padPlacement: (width: CGFloat, aboveMenu: Bool) {
        let menuWidth = IPadTabMenuMetrics.width(menuLayout, count: menuItems.count)
        let beside = windowWidth - 2 * IPadTabMenuMetrics.edge - menuWidth - IPadTabMenuMetrics.groupGap
        if beside >= OnDeckMetrics.padMinimumBesideMenu {
            return (min(beside, OnDeckMetrics.padMaximumWidth), false)
        }
        return (menuWidth, true)
    }

    /// The bottom room each tab keeps clear on iPad: the menu's, plus the bar
    /// when it sits above the menu.
    private var menuClearance: CGFloat {
        let base = IPadTabMenuMetrics.clearance(menuLayout, count: menuItems.count)
        guard onDeckShown != nil, padPlacement.aboveMenu else { return base }
        return base + OnDeckMetrics.padHeight + IPadTabMenuMetrics.groupGap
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

    /// A tab's screen: the window's real size class, and with the iPad menu
    /// no system tab bar and room at the bottom to scroll clear of the menu.
    private func screen<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        content()
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.ipadTabMenuClearance, usesMenu ? menuClearance : 0)
            .toolbar(usesMenu ? .hidden : .automatic, for: .tabBar)
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if usesMenu {
                    Color.clear
                        .frame(height: menuClearance)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                } else {
                    phoneOnDeck()
                }
            }
    }
}
