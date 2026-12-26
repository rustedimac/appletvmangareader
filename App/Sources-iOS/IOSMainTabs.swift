import SwiftUI
import MangaCore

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
/// Unlike tvOS, tabs keep their screens while out of sight (iOS convention):
/// `NavigationReset` never resets them on a timer. Each tab is still named
/// for it (`navigationResetTab`), so the iPad menu's tap on the selected
/// tab pops it to its first screen or scrolls it to the top
/// (`NavigationReset.reselect`), as the iPhone's tab bar does on its own.
///
/// Five tabs on every device: Home, Library, Collection, Settings and
/// Search. Collection holds Favorites and Bookmarks as sections
/// (docs/COLLECTION.md), and each series page lists its own bookmarks. The
/// iPhone tab bar holds four tabs plus Search before it folds the rest into
/// "More". Each server's library opens from the Library tab, on every
/// device.
///
/// On Deck (`OnDeckBar`): the reader, closed before the end, waits as a
/// bar above the tab bar (iPhone: the tab bar's own accessory) or on the
/// menu's row (iPad). A tap opens the reader again. On iPhone the tab bar
/// folds while a page scrolls down, and On Deck drops into its line: iOS
/// moves the two together (docs/ON_DECK.md).
///
/// With the menu the tab view itself is told it's compact (its bottom bar
/// is the one that can be hidden), while every screen keeps the real size
/// class (`realSizeClass`) and its regular-width layout.
struct IOSMainTabs: View {
    @Binding var tab: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(AppModel.self) private var model
    @Environment(NavigationReset.self) private var navigationReset: NavigationReset?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onDeckRoute: DeepLinkRoute?
    /// Go to Series zooms out of the bar and back into it, so the system's
    /// swipe down (and edge swipe) closes it, not only its ✕.
    @Namespace private var seriesZoom
    /// The On Deck bar's Add to List > New List… prompt. Kept here, outside
    /// the bar: its keyboard hides the bar.
    @State private var onDeckListPrompt: ListNamePrompt?
    /// Where the iPad menu is, measured, for the On Deck bar beside it, and
    /// whether the keyboard is up.
    @State private var bottom = BottomChrome()
    @State private var isLargeCanvas = false
    /// A page is selecting: the iPad menu and On Deck step aside for its
    /// actions, as the tab bar does (`SelectionChrome`).
    @State private var selectionChrome = SelectionChrome()

    /// iPad in a regular-width window: the floating menu instead of a tab bar.
    private var usesMenu: Bool {
        Platform.isPad && sizeClass == .regular
    }

    var body: some View {
        tabs
            // One presenter for the whole tab view, not one per tab.
            .autoDownloadOffer(model)
            .alert("Couldn't Load This Part of the Book",
                   isPresented: Binding(get: { BookReadAloud.shared.couldNotLoad },
                                        set: { BookReadAloud.shared.couldNotLoad = $0 })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Read Aloud stopped here and kept your place. Press Play to try again.")
            }
            .environment(\.horizontalSizeClass, .compact)
            .environment(\.usesIPadTabMenu, usesMenu)
            .environment(\.selectionChrome, selectionChrome)
            // Text that labels artwork and the reader's chrome goes one step
            // up on a 13-inch iPad and an iPad mini in landscape.
            // Not on the Mac: its windows come in every size.
            .environment(\.isLargeCanvas, isLargeCanvas && !Platform.isMac)
            .onGeometryChange(for: Bool.self) { $0.size.width >= LargeCanvas.minWidth } action: { isLargeCanvas = $0 }
            .overlay {
                // Not while a page selects: its actions take the bottom.
                if usesMenu, !selectionChrome.isSelecting {
                    // A full-size layer that ignores the keyboard, so the
                    // menu stays at the bottom (under the keyboard) instead
                    // of riding up over Search's results.
                    IPadTabMenu(items: menuItems, search: searchItem, selection: $tab,
                                onReselect: { navigationReset?.reselect($0) })
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bottom.menuFrame = $0 }
                        .padding([.trailing, .bottom], IPadTabMenuMetrics.edge)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .ignoresSafeArea(.keyboard)
                }
            }
            .overlay {
                if usesMenu { floatingOnDeck }
            }
            #if !targetEnvironment(macCatalyst)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bottom.window = $0 }
            #endif
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { note in
                // Turning an open iPhone Duo, iOS announces one that never comes.
                let frame = note.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect ?? .zero
                bottom.keyboardShown = (note.object as? UIScreen)?.bounds.intersects(frame) ?? true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
                bottom.keyboardShown = false
            }
            .animation(reduceMotion ? nil : .spring(duration: 0.35), value: onDeckShown?.series)
            .task {
                DemoReadAloudPlayer.installIfAsked()
                BookReadAloud.install(model: model)
            }
            .listNamePrompt($onDeckListPrompt)
            .readerCover(item: $onDeckRoute) { route in
                // Opens the chapter at its saved page; a Blurred series asks
                // for the PIN first, as from its page.
                Group {
                    if let source = route.seriesZoomSource {
                        DeepLinkView(link: route.link)
                            .navigationTransition(.zoom(sourceID: source, in: seriesZoom))
                    } else {
                        DeepLinkView(link: route.link)
                            .modifier(OpensUnderReaderCard())
                    }
                }
                .opened(from: route.id)
            }
            // "Words from This Series" on a series page opened from the bar.
            .onChange(of: ShortcutRouter.shared.collectionRequest) { _, request in
                if request?.wordTag != nil { onDeckRoute = nil }
            }
            .background { OnDeckPlace(bottom: usesMenu || Platform.isMac ? bottom : nil) }
    }

    // MARK: On Deck

    /// The entry the bar shows, or nil: none on deck, or the keyboard is up
    /// (the bar goes with the tab bar, as in Apple Music).
    private var onDeckShown: OnDeckEntry? {
        bottom.keyboardShown ? nil : model.onDeckEntry
    }

    /// The entry the tab bar's accessory shows. Not while a page selects: its
    /// actions take the tab bar's place, and hiding the tab bar leaves its
    /// accessory.
    private var phoneOnDeckEntry: OnDeckEntry? {
        usesMenu || Platform.isMac || selectionChrome.isSelecting ? nil : onDeckShown
    }

    /// Opens the reader at the bar's chapter: it grows out of the bar as
    /// Music's player does (`OnDeckZoom`).
    private func openOnDeck(_ entry: OnDeckEntry) {
        let route = DeepLinkRoute(link: .read(entry.series, chapterID: entry.chapterID, page: nil, profile: nil), continues: true)
        // A series that asks for the PIN opens as before (the PIN screen
        // isn't the reader), and so does Reduce Motion. The Mac opens a window.
        if Platform.isMac || reduceMotion || model.asksPIN(toOpen: model.onDeckSummary(entry)) {
            onDeckRoute = route
        } else {
            OnDeckZoom.open(entry, model: model) { onDeckRoute = route }
        }
    }

    /// The hold menu's Go to Series: the series page over the tabs, with
    /// a ✕, as from Siri or a link. On the Mac it's the window's next page.
    private func openOnDeckSeries(_ entry: OnDeckEntry) {
        #if targetEnvironment(macCatalyst)
        MacSeriesRequest.shared.open(model.onDeckSummary(entry), profile: model.activeProfile.id)
        #else
        var route = DeepLinkRoute(link: .series(entry.series, profile: nil))
        route.seriesZoomSource = OnDeckZoom.source
        onDeckRoute = route
        #endif
    }

    @ViewBuilder private var floatingOnDeck: some View {
        if !selectionChrome.isSelecting, let entry = onDeckShown { padOnDeck(entry) }
    }

    /// iPad: on the menu's row at the leading edge, as tall as the menu,
    /// as wide as the room up to the menu allows (never over it).
    @ViewBuilder
    private func padOnDeck(_ entry: OnDeckEntry) -> some View {
        if bottom.hasPadRoom {
            OnDeckBar(entry: entry, height: OnDeckMetrics.padHeight, onOpen: { openOnDeck(entry) },
                      onOpenSeries: { openOnDeckSeries(entry) }, onDismiss: { dismissOnDeck() },
                      listPrompt: $onDeckListPrompt)
                .modifier(OnDeckWidth(bottom: bottom))
                .matchedTransitionSource(id: OnDeckZoom.source, in: seriesZoom)
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .padding([.leading, .bottom], IPadTabMenuMetrics.edge)
                #if targetEnvironment(macCatalyst)
                // Above the line that counts the covers.
                .padding(.bottom, MacWindowMetrics.countLine)
                #endif
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .ignoresSafeArea(.keyboard)
        }
    }

    /// iPhone (and iPad in a compact window): the tab bar's accessory, on
    /// iOS's own glass, above the tabs or between them while they're folded.
    private func phoneOnDeck(_ entry: OnDeckEntry) -> some View {
        PhoneOnDeck { height in
            OnDeckBar(entry: entry, height: height, onOpen: { openOnDeck(entry) },
                      onOpenSeries: { openOnDeckSeries(entry) }, onDismiss: { dismissOnDeck() },
                      hasGlass: false, listPrompt: $onDeckListPrompt)
        }
        .matchedTransitionSource(id: OnDeckZoom.source, in: seriesZoom)
    }

    private func dismissOnDeck() {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { model.dismissOnDeck() }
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

    #if targetEnvironment(macCatalyst)
    /// The sidebar and the page beside it, On Deck at the page's bottom
    /// leading corner.
    private var tabs: some View {
        MacMainView(tab: $tab) { place, view in
            screen(place.tab) { view.overlay(alignment: .bottom) { if place == .home { slowServersNote } } }
                .overlay { floatingOnDeck }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bottom.fill($0) }
        }
        // `body` tells a tab view it's compact.
        .environment(\.horizontalSizeClass, .regular)
    }
    #else
    private var tabs: some View {
        // A tap on Collection's own button while it's open goes back to
        // Favorites; other tabs leave the reselect to the system's own pop
        // and scroll to the top.
        TabView(selection: Binding(get: { tab }, set: { new in
            if new == tab, new == CollectionSection.tab { navigationReset?.reselect(new) }
            tab = new
        })) {
            Tab(value: "home") {
                screen("home") { HomeView() }
                    // After the launch splash: the servers Home stopped
                    // waiting for, just above the tab bar or the iPad menu,
                    // clear of the title and the first rows.
                    .overlay(alignment: usesMenu ? .bottomTrailing : .bottom) { slowServersNote }
            } label: {
                Label("Home", panelImage: "house")
            }
            .accessibilityIdentifier("tab.home")
            Tab(value: "library") {
                screen("library") { LibraryView() }
            } label: {
                Label("Library", panelImage: "books.vertical")
            }
            // A server that can't load (Home leaves it out).
            .badge(model.serversWithIssues.isEmpty ? nil : Text("!"))
            .accessibilityIdentifier("tab.library")
            Tab(value: CollectionSection.tab) {
                screen(CollectionSection.tab) { CollectionView() }
            } label: {
                Label("Collection", panelImage: "heart.text.square")
            }
            .accessibilityIdentifier("tab.collection")
            // Never a sixth tab: Bookmarks is a Collection section.
            Tab(value: "settings") {
                screen("settings") { SettingsView() }
            } label: {
                Label("Settings", panelImage: "gearshape")
            }
            .accessibilityIdentifier("tab.settings")
            Tab(value: "search", role: .search) {
                screen("search") { SearchView() }
            } label: {
                Label("Search", panelImage: "magnifyingglass")
            }
            .accessibilityIdentifier("tab.search")
        }
        // Not `.sidebarAdaptable`: no sidebar button, no sidebar.
        .tabViewStyle(.tabBarOnly)
        .tabBarMinimizeBehavior(usesMenu ? .never : .onScrollDown)
        .bottomAccessory(isShown: phoneOnDeckEntry != nil) {
            if let entry = phoneOnDeckEntry { phoneOnDeck(entry) }
        }
    }
    #endif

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
        // Mac: over On Deck.
        .padding(.bottom, usesMenu || (Platform.isMac && onDeckShown != nil) ? IPadTabMenuMetrics.searchSize + IPadTabMenuMetrics.edge + IPadTabMenuMetrics.groupGap : Space.s)
        .padding(.horizontal, usesMenu ? IPadTabMenuMetrics.edge : Space.l) // margin-ok: floating note lines up with the menu or the tab bar
        .animation(.easeOut(duration: 0.3), value: note.names)
        .onTabsHalf()
    }

    /// The room at each page's end: the iPad menu's, or the iPhone On Deck
    /// bar's, which its safe area leaves out while the tabs are folded.
    private var clearance: CGFloat {
        if usesMenu { return IPadTabMenuMetrics.clearance }
        if Platform.isMac { return onDeckShown == nil ? 0 : IPadTabMenuMetrics.clearance }
        return phoneOnDeckEntry == nil ? 0 : OnDeckMetrics.phoneHeight + OnDeckMetrics.phoneGapAboveTabBar
    }

    /// A tab's screen: the window's real size class, and with the iPad menu
    /// no system tab bar and the room every page leaves at its end
    /// (`ipadTabMenuClearance`, applied by the screen margin rules inside
    /// each scroll view) to scroll clear of the menu.
    private func screen<Content: View>(_ value: String, @ViewBuilder _ content: () -> Content) -> some View {
        content()
            .navigationResetTab(value)
            .environment(\.horizontalSizeClass, Platform.isMac ? .regular : sizeClass)
            .environment(\.ipadTabMenuClearance, clearance)
            // No system tab bar with the iPad menu, nor while a page
            // selects: its action bar takes the bar's place (iPhone). Said
            // here, at the tab's root: the pushed page's own `.hidden`
            // (`SelectionChromeLink`) lost to this modifier on iPhone.
            .toolbar(usesMenu || selectionChrome.isSelecting ? .hidden : .automatic, for: .tabBar)
            // Stacked above On Deck (John, 2026-12-07: Undo on top for its
            // 6 s). On iPad the menu row (and On Deck beside it) floats over
            // the safe area, so the notice stacks above it with the menu's
            // own gap, like the slow-servers note.
            .undoBar(clearance: usesMenu || (Platform.isMac && onDeckShown != nil) ? IPadTabMenuMetrics.searchSize + IPadTabMenuMetrics.groupGap : 0)
    }
}

/// Where the bottom chrome sits, measured in window (global) coordinates:
/// the window and the iPad menu.
@MainActor
@Observable
final class BottomChrome {
    var window: CGRect = .zero
    var menuFrame: CGRect = .zero {
        didSet { if hasPadRoom != (padWidth > 0) { hasPadRoom = padWidth > 0 } }
    }
    /// `padWidth` isn't 0: apart, so resizing a window doesn't redraw the tabs.
    private(set) var hasPadRoom = false
    var keyboardShown = false

    /// Mac: no menu, so the On Deck bar has the whole row of the page.
    func fill(_ page: CGRect) {
        window = page
        menuFrame = CGRect(x: page.maxX - IPadTabMenuMetrics.edge + IPadTabMenuMetrics.groupGap,
                           y: page.maxY - IPadTabMenuMetrics.edge - IPadTabMenuMetrics.searchSize,
                           width: 1, height: IPadTabMenuMetrics.searchSize)
    }

    /// iPad: the bar's width, on the menu's row from the leading edge up to
    /// the menu (John, 2026-12-05: always the left of the bottom row, sized
    /// to fit either orientation), at most `padMaximumWidth`.
    var padWidth: CGFloat {
        guard menuFrame.width > 0 else { return 0 }
        let beside = menuFrame.minX - window.minX - IPadTabMenuMetrics.edge - IPadTabMenuMetrics.groupGap
        return min(max(beside, 0), OnDeckMetrics.padMaximumWidth)
    }

    /// Where the On Deck bar sits, as `padOnDeck` places it, also while
    /// nothing is on deck (`OnDeckZoom.landing`).
    var padFrame: CGRect? {
        guard padWidth > 0 else { return nil }
        return CGRect(x: window.minX + IPadTabMenuMetrics.edge, y: menuFrame.maxY - OnDeckMetrics.padHeight,
                      width: padWidth, height: OnDeckMetrics.padHeight)
    }
}

/// Hands `OnDeckZoom` the bar's place. A view of its own, as is `OnDeckWidth`:
/// both change at every pixel while a window is resized.
private struct OnDeckPlace: View {
    let bottom: BottomChrome?

    var body: some View {
        Color.clear.onChange(of: bottom?.padFrame, initial: true) { OnDeckZoom.padFrame = $1 }
    }
}

private struct OnDeckWidth: ViewModifier {
    let bottom: BottomChrome

    func body(content: Content) -> some View { content.frame(width: bottom.padWidth) }
}

/// The On Deck bar as the tab bar's accessory, as tall as iOS makes it. It
/// reports where it is, for the reader's card (`OnDeckZoom.landing`).
private struct PhoneOnDeck<Bar: View>: View {
    @ViewBuilder let bar: (CGFloat) -> Bar
    @State private var height = OnDeckMetrics.phoneHeight

    var body: some View {
        bar(height)
            // Also lower than the bar in it (44 pt folded, sideways).
            .frame(minHeight: 0, maxHeight: .infinity)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                height = $0.height
                OnDeckZoom.accessoryFrame = $0
            }
            .onDisappear { OnDeckZoom.accessoryFrame = nil }
    }
}

private extension View {
    /// The tab bar's accessory, gone while `isShown` is false. iOS 26.0 has
    /// no switch for it, but takes an empty one away by itself.
    @ViewBuilder
    func bottomAccessory(isShown: Bool, @ViewBuilder content: () -> some View) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isShown, content: content)
        } else {
            let bar = content()
            tabViewBottomAccessory { if isShown { bar } }
        }
    }
}
