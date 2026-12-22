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
    @Environment(NavigationReset.self) private var navigationReset: NavigationReset?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var onDeckRoute: DeepLinkRoute?
    /// Go to Series zooms out of the bar and back into it, so the system's
    /// swipe down (and edge swipe) closes it, not only its ✕.
    @Namespace private var seriesZoom
    /// The On Deck bar's Add to List > New List… prompt. Kept here, outside
    /// the bar: its keyboard hides the bar.
    @State private var onDeckListPrompt: ListNamePrompt?
    /// Where the bottom chrome is, measured, for the On Deck bar and the
    /// room each tab keeps at its end. Shared by reference, so each tab's
    /// screen redraws when it changes.
    @State private var bottom = BottomChrome()
    @State private var width: CGFloat = 0
    /// A page is selecting: the iPad menu and On Deck step aside for its
    /// actions, as the tab bar does (`SelectionChrome`).
    @State private var selectionChrome = SelectionChrome()

    /// iPad in a regular-width window: the floating menu instead of a tab bar.
    private var usesMenu: Bool {
        UIDevice.current.userInterfaceIdiom == .pad && sizeClass == .regular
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
            .environment(\.isLargeCanvas, width >= LargeCanvas.minWidth)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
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
                if usesMenu, !selectionChrome.isSelecting, let entry = onDeckShown {
                    padOnDeck(entry)
                }
            }
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { bottom.window = $0 }
            .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in
                bottom.keyboardShown = true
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
            .fullScreenCover(item: $onDeckRoute) { route in
                // Opens the chapter at its saved page; a Blurred series asks
                // for the PIN first, as from its page.
                Group {
                    if let source = route.zoomSource, let entry = route.onDeckEntry {
                        // Grows out of the bar as a card, and shrinks back into
                        // it on close (`OnDeckZoom`).
                        OnDeckZoomCover(route: route, entry: entry, source: source)
                    } else if let source = route.seriesZoomSource {
                        DeepLinkView(link: route.link)
                            .navigationTransition(.zoom(sourceID: source, in: seriesZoom))
                    } else {
                        DeepLinkView(link: route.link)
                    }
                }
                .opened(from: route.id)
            }
    }

    // MARK: On Deck

    /// The entry the bar shows, or nil: none on deck, or the keyboard is up
    /// (the bar goes with the tab bar, as in Apple Music).
    private var onDeckShown: OnDeckEntry? {
        bottom.keyboardShown ? nil : model.onDeckEntry
    }

    /// Opens the reader at the bar's chapter: it grows out of the bar as
    /// Music's player does (`OnDeckZoom`).
    private func openOnDeck(_ entry: OnDeckEntry) {
        var route = DeepLinkRoute(link: .read(entry.series, chapterID: entry.chapterID, page: nil, profile: nil))
        // A series that asks for the PIN opens as before (the PIN screen
        // isn't the reader), and so does Reduce Motion.
        if !reduceMotion, !model.asksPIN(toOpen: model.onDeckSummary(entry)) {
            route.zoomSource = usesMenu ? OnDeckZoom.padSource : OnDeckZoom.source(tab: tab)
            route.onDeckEntry = entry
        }
        guard let source = route.zoomSource else {
            onDeckRoute = route
            return
        }
        // The bar as it is now: the card's first frame. The cover itself
        // comes up with no animation; the card does the motion.
        OnDeckZoom.keepBarPicture(source)
        OnDeckZoom.afterTestPause {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { onDeckRoute = route }
        }
    }

    /// The hold menu's Go to Series: the series page over the tabs, with
    /// a ✕, as from Siri or a link.
    private func openOnDeckSeries(_ entry: OnDeckEntry) {
        var route = DeepLinkRoute(link: .series(entry.series, profile: nil))
        route.seriesZoomSource = usesMenu ? OnDeckZoom.padSource : OnDeckZoom.source(tab: tab)
        onDeckRoute = route
    }

    /// iPad: on the menu's row at the leading edge, as tall as the menu,
    /// as wide as the room up to the menu allows (never over it).
    @ViewBuilder
    private func padOnDeck(_ entry: OnDeckEntry) -> some View {
        if bottom.padWidth > 0 {
            OnDeckBar(entry: entry, height: OnDeckMetrics.padHeight, onOpen: { openOnDeck(entry) },
                      onOpenSeries: { openOnDeckSeries(entry) }, onDismiss: { dismissOnDeck() },
                      listPrompt: $onDeckListPrompt)
                .frame(width: bottom.padWidth)
                .matchedTransitionSource(id: OnDeckZoom.padSource, in: seriesZoom)
                // Where the reader's card grows out of and shrinks back into.
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                    OnDeckZoom.barMoved(OnDeckZoom.padSource, to: $0)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .padding([.leading, .bottom], IPadTabMenuMetrics.edge)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
                .ignoresSafeArea(.keyboard)
        }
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
        .onFoldHalf(FoldLine.tabsHalf)
    }

    /// A tab's screen: the window's real size class, and with the iPad menu
    /// no system tab bar and the room every page leaves at its end
    /// (`ipadTabMenuClearance`, applied by the screen margin rules inside
    /// each scroll view) to scroll clear of the menu.
    private func screen<Content: View>(_ value: String, @ViewBuilder _ content: () -> Content) -> some View {
        TabScreen(bottom: bottom, usesMenu: usesMenu, sizeClass: sizeClass,
                  zoomSource: OnDeckZoom.source(tab: value), seriesZoom: seriesZoom,
                  onOpen: openOnDeck, onOpenSeries: openOnDeckSeries, onDismiss: dismissOnDeck,
                  listPrompt: $onDeckListPrompt, content: content()
                    .navigationResetTab(value))
    }
}

/// Where the bottom chrome sits, measured in window (global) coordinates:
/// the window, the iPhone tab bar (`TabBarProbe`) and the iPad menu.
@MainActor
@Observable
final class BottomChrome {
    var window: CGRect = .zero
    private(set) var tabBar: CGRect = .zero
    /// The layout (window size and text size) whose tab bar measurement
    /// has settled. Once settled, later measurements for the same layout
    /// are ignored: tapping a tab makes iOS 26's tab bar bounce and its
    /// glass change size for a moment, and following that made the On
    /// Deck bar shake with every tap (John, 2026-12-13). The two are
    /// separate things; only a new layout (rotation, Split View, text
    /// size) moves the bar.
    @ObservationIgnored private var settledLayout: String?

    /// A measurement from `TabBarProbe`. `settled` marks the last one of a
    /// series, taken once the tab bar has finished animating.
    func reportTabBar(_ frame: CGRect, layout: String, settled: Bool) {
        guard settledLayout != layout else { return }
        if tabBar != frame { tabBar = frame }
        if settled { settledLayout = layout }
    }
    var menuFrame: CGRect = .zero
    var keyboardShown = false

    /// iPad: the bar's width, on the menu's row from the leading edge up to
    /// the menu (John, 2026-12-05: always the left of the bottom row, sized
    /// to fit either orientation), at most `padMaximumWidth`.
    var padWidth: CGFloat {
        guard menuFrame.width > 0 else { return 0 }
        let beside = menuFrame.minX - window.minX - IPadTabMenuMetrics.edge - IPadTabMenuMetrics.groupGap
        return min(max(beside, 0), OnDeckMetrics.padMaximumWidth)
    }
}

/// One tab's screen: the window's real size class, and the room every page
/// leaves at its end (`ipadTabMenuClearance`): the iPad menu's (the On Deck
/// bar shares the menu's row, so it needs none of its own), or on iPhone the
/// On Deck bar's while it shows. Reads the model and the measured chrome
/// itself, so it redraws when either changes.
private struct TabScreen<Content: View>: View {
    let bottom: BottomChrome
    let usesMenu: Bool
    let sizeClass: UserInterfaceSizeClass?
    /// This tab's bar's zoom source (`OnDeckZoom`).
    let zoomSource: String
    /// Go to Series' zoom (`IOSMainTabs.seriesZoom`).
    let seriesZoom: Namespace.ID
    let onOpen: (OnDeckEntry) -> Void
    let onOpenSeries: (OnDeckEntry) -> Void
    let onDismiss: () -> Void
    @Binding var listPrompt: ListNamePrompt?
    let content: Content

    @Environment(AppModel.self) private var model
    @Environment(\.selectionChrome) private var selectionChrome
    @State private var insetFrame: CGRect = .zero

    /// None over the keyboard, or while a page selects (its actions take
    /// the tab bar's place).
    private var entry: OnDeckEntry? {
        bottom.keyboardShown || selectionChrome?.isSelecting == true ? nil : model.onDeckEntry
    }

    /// The room at each page's end: the iPad menu's, or on iPhone the On
    /// Deck bar's height above the safe area's bottom plus some air.
    private var clearance: CGFloat {
        if usesMenu { return IPadTabMenuMetrics.clearance }
        guard entry != nil else { return 0 }
        return OnDeckMetrics.phoneHeight + OnDeckMetrics.phoneGapAboveTabBar - lift + OnDeckMetrics.phoneAir
    }

    /// How far the tab bar's top is below the safe area's bottom (iPhone
    /// landscape), which moves the bar down onto it.
    private var lift: CGFloat {
        let bar = bottom.tabBar
        return bar.width > 0 && insetFrame.width > 0 ? bar.minY - insetFrame.maxY : 0
    }

    var body: some View {
        content
            .environment(\.horizontalSizeClass, sizeClass)
            .environment(\.ipadTabMenuClearance, clearance)
            // No system tab bar with the iPad menu, nor while a page
            // selects: its action bar takes the bar's place (iPhone). Said
            // here, at the tab's root: the pushed page's own `.hidden`
            // (`SelectionChromeLink`) lost to this modifier on iPhone.
            .toolbar(usesMenu || selectionChrome?.isSelecting == true ? .hidden : .automatic, for: .tabBar)
            .background { if !usesMenu { TabBarProbe { bottom.reportTabBar($0, layout: $1, settled: $2) } } }
            // An overlay, with the page's room from `clearance` (applied by
            // each page's margin rule, inside its NavigationStack): a
            // safe-area inset here, outside the stack, didn't reach Forms,
            // Lists and pushed pages, whose last rows ended under the bar
            // (Settings by its whole height; John, 2026-12-13).
            .overlay(alignment: .bottom) { if !usesMenu, let entry { phoneBar(entry).onFoldHalf(FoldLine.tabsHalf) } }
            // Over the On Deck bar and stacked above it (John, 2026-12-07:
            // Undo on top for its 6 s): drawn after it, so it takes the
            // taps, never the bar under it. On iPad the menu row (and On
            // Deck beside it) floats over the safe area, so the notice
            // stacks above it with the menu's own gap, like the
            // slow-servers note.
            .undoBar(clearance: undoClearance)
    }

    /// How far above the safe area's bottom the Undo notice sits: over the
    /// iPad menu row, or over the iPhone On Deck bar while it shows.
    private var undoClearance: CGFloat {
        if usesMenu { return IPadTabMenuMetrics.searchSize + IPadTabMenuMetrics.groupGap }
        guard entry != nil else { return 0 }
        return max(0, OnDeckMetrics.phoneHeight + OnDeckMetrics.phoneGapAboveTabBar - lift)
    }

    /// iPhone (and iPad in a compact window): as wide as the tab bar and
    /// right above it, `phoneGapAboveTabBar` over it, as Apple Music's mini
    /// player. The inset's bottom is where the tab bar's safe area starts,
    /// which in landscape is higher than the bar's top: the measured
    /// difference moves the bar down onto it. Until the tab bar is measured,
    /// `phoneSideInset` from the sides.
    private func phoneBar(_ entry: OnDeckEntry) -> some View {
        let bar = bottom.tabBar
        let measured = bar.width > 0 && insetFrame.width > 0
        let fallback = min(insetFrame.width - 2 * OnDeckMetrics.phoneSideInset, OnDeckMetrics.phoneMaximumWidth)
        let width = measured ? min(bar.width, insetFrame.width - 2 * OnDeckMetrics.phoneSideInset) : fallback
        let dx = measured ? bar.midX - insetFrame.midX : 0
        return OnDeckBar(entry: entry, height: OnDeckMetrics.phoneHeight, onOpen: { onOpen(entry) },
                         onOpenSeries: { onOpenSeries(entry) }, onDismiss: onDismiss, listPrompt: $listPrompt)
            .frame(width: max(width, 0))
            .matchedTransitionSource(id: zoomSource, in: seriesZoom)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .offset(x: dx)
            // Where the reader's card grows out of and shrinks back into.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                OnDeckZoom.barMoved(zoomSource, to: $0)
            }
            // Each tab draws its own bar: hidden for the moment before its
            // inset is measured, so a tab's first visit doesn't show it
            // jump into place.
            .opacity(insetFrame.width > 0 ? 1 : 0)
            .padding(.bottom, OnDeckMetrics.phoneGapAboveTabBar - lift)
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { insetFrame = $0 }
            // After a rotation the bar is redrawn at the tab bar's new width
            // but VoiceOver (and UI tests) kept the old frame: tell it the
            // layout changed.
            .onChange(of: width) { UIAccessibility.post(notification: .layoutChanged, argument: nil) }
    }
}

/// Reports the window's tab bar frame (global coordinates) whenever this
/// screen lays out, rotation included, so the On Deck bar can line up with
/// it. A zero-size, untouchable view.
private struct TabBarProbe: UIViewRepresentable {
    /// The glass frame, the layout it belongs to, and whether the tab bar
    /// had time to settle (the last measurement of a series).
    let report: (CGRect, String, Bool) -> Void

    func makeUIView(context: Context) -> ProbeView {
        let view = ProbeView()
        view.report = report
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: ProbeView, context: Context) {
        view.report = report
        view.setNeedsLayout()
    }

    final class ProbeView: UIView {
        var report: ((CGRect, String, Bool) -> Void)?
        private var last: CGRect = .null
        private var lastLayout: String?

        /// Layout passes (a tab tap, a push) only start a new series when
        /// the layout itself changed; `BottomChrome` ignores the rest once
        /// the bar has settled.
        override func layoutSubviews() {
            super.layoutSubviews()
            if layout != lastLayout { remeasure() } else { measure(settled: false) }
        }

        /// Window size and text size: what the tab bar's place depends on.
        private var layout: String? {
            guard let window else { return nil }
            return "\(window.bounds.size)|\(traitCollection.preferredContentSizeCategory.rawValue)"
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard window != nil else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(remeasure),
                                                   name: UIDevice.orientationDidChangeNotification, object: nil)
            remeasure()
        }

        /// Now, and again while the tab bar settles: after a rotation its
        /// glass animates to its new width (measured mid-way on iPhone
        /// landscape, the bar came out 160 pt too wide).
        @objc private func remeasure() {
            lastLayout = layout
            last = .null
            measure(settled: false)
            let delays = [0.1, 0.35, 0.7, 1.2, 2.0]
            for delay in delays {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    self?.measure(settled: delay == delays.last)
                }
            }
        }

        private func measure(settled: Bool) {
            guard let window, let layout, let bar = Self.tabBar(in: window), !bar.isHidden else { return }
            // Up the side on an iPhone Duo: nothing along the bottom to
            // line up with. (The tabs aren't inside the bar there, so its
            // own shape says so, not its glass.)
            let isUpright = bar.bounds.height > bar.bounds.width
            let frame = isUpright ? .zero : Self.glass(of: bar)
            guard frame != last || settled else { return }
            last = frame
            report?(frame, layout, settled)
        }

        /// The tab bar's visible shape: on iOS 26 the bar's own frame runs
        /// the full width while its glass (the tabs' platter and the Search
        /// circle) is inset from the sides, narrower still in landscape.
        /// First the extent of the tab buttons themselves (the views that
        /// VoiceOver reads as buttons: the tabs and Search, the same ones UI
        /// tests see), then every view that stays within 12 pt of that
        /// extent, which adds the platter around them but not the wider
        /// containers (iPhone landscape has one 160 pt wider than the glass,
        /// which an earlier size-based guess picked up). Never more than
        /// 16 pt beyond the buttons on either side. Button-sized views stand in
        /// if no view reads as a button; the bar's frame if neither is found.
        static func glass(of bar: UITabBar) -> CGRect {
            var all: [CGRect] = []
            var buttons: [CGRect] = []
            func walk(_ view: UIView, depth: Int) {
                guard depth < 10 else { return }
                for sub in view.subviews where !sub.isHidden && sub.alpha > 0.01 {
                    let frame = sub.convert(sub.bounds, to: nil)
                    if frame.width >= 30, frame.height >= 30 {
                        all.append(frame)
                        if sub.isAccessibilityElement, sub.accessibilityTraits.contains(.button) {
                            buttons.append(frame)
                        }
                    }
                    walk(sub, depth: depth + 1)
                }
            }
            walk(bar, depth: 0)
            // Fallback: button-sized views, if the tabs aren't separate
            // accessibility elements in this release.
            if buttons.isEmpty { buttons = all.filter { $0.width <= 140 && $0.height <= 100 } }
            let extent = buttons.reduce(CGRect.null) { $0.union($1) }
            guard !extent.isNull else { return bar.convert(bar.bounds, to: nil) }
            let reach = extent.insetBy(dx: -12, dy: -12)
            let glass = all.filter { reach.contains($0) }.reduce(extent) { $0.union($1) }
            return glass.intersection(extent.insetBy(dx: -16, dy: -16))
        }

        private static func tabBar(in view: UIView) -> UITabBar? {
            if let bar = view as? UITabBar { return bar }
            for sub in view.subviews {
                if let found = tabBar(in: sub) { return found }
            }
            return nil
        }
    }
}
