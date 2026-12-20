import SwiftUI
import MangaCore

/// The sections of the Collection tab (docs/COLLECTION.md): the reader's own
/// things, never a server's.
enum CollectionSection: String, CaseIterable, Identifiable {
    case favorites
    /// The profile's own lists of series (`ListsSection`).
    case lists
    case bookmarks
    /// Words and phrases saved from Look Up (docs/WORD_LIST.md). iPhone
    /// and iPad only, like Look Up.
    case wordList
    case history
    case stats

    /// The tab's value in `RootView` / `IOSMainTabs`.
    static let tab = "collection"

    var id: String { rawValue }

    /// The sections this device shows: Apple TV has no Look Up, so no Word List.
    static var available: [CollectionSection] {
        #if os(tvOS)
        allCases.filter { $0 != .wordList }
        #else
        allCases
        #endif
    }

    var title: String {
        switch self {
        case .favorites: "Favorites"
        case .lists: "Lists"
        case .bookmarks: "Bookmarks"
        case .wordList: "Word List"
        case .history: "History"
        case .stats: "Stats"
        }
    }
}

/// The Collection tab: Favorites, Lists, Bookmarks, History and Stats as sections
/// under one title,
/// switched with the section tabs (`SectionTabBar`, as in the reader menu).
/// The section bar sits at the content's leading edge, on the same line as
/// the posters and rows below it.
///
/// The open section is remembered per profile on this device
/// (`AppModel.collectionSection`).
struct CollectionView: View {
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var section: CollectionSection = .favorites
    @State private var restored = false
    /// The last command request this screen carried out.
    @State private var handledRequest: UUID?
    @FocusState private var focus: String?
    #if os(iOS)
    /// Offline downloads: a sheet from the bar (docs/DOWNLOADS.md).
    @State private var showsDownloads = false
    /// Camera Look Up (docs/LOOKUP.md): from the Word List's bar.
    @State private var showsCameraLookUp = false
    @Environment(\.featureAccess) private var featureAccess
    /// The top row's width, for the iPad column's side inset.
    @State private var topRowWidth: CGFloat = 0
    /// The page the section pager rests on (iPhone and iPad).
    @State private var page: CollectionSection?
    /// What the pager is doing: a tapped section scrolls it only while idle,
    /// and a swipe picks the section only while the finger (or the fling
    /// after it) moves the pages.
    @State private var pagerPhase: ScrollPhase = .idle
    /// The page nearest the pager's middle, from its scroll offset.
    @State private var pagerIndex = 0
    /// The window's side safe areas (an iPhone in landscape), measured
    /// outside the pager.
    @State private var sideInsets = EdgeInsets()
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            pages
            .groupedPageBackground(Self.isGrouped(section))
            #if os(iOS)
            // No title: the selected tab names the screen (the Look's tab
            // rule). The sections row stays put above the pages.
            .untitledTabRoot("Collection", scrollsUnderStatusBar: false)
            .sheet(isPresented: $showsDownloads) {
                DownloadsView().environment(\.tabBarNamesScreen, false)
                    .outsideTabMenu()
                    // Escape on a keyboard or the Mac (CloseGestures.swift).
                    .closesOnEscape { showsDownloads = false }
            }
            .fullScreenCover(isPresented: $showsCameraLookUp) {
                CameraLookupView { showsCameraLookUp = false }
            }
            #else
            .browseBar("Collection")
            #endif
            .seriesNavigation(path: $path)
            .navigationDestination(for: ReadingListRoute.self) { ListPage(id: $0.id) }
            .navigationDestination(for: SmartListEditorRoute.self) { SmartListEditor(id: $0.id) }
            // A day of the Stats calendar: what was read on it.
            .navigationDestination(for: StatsDayRoute.self) { StatsDayView(day: $0.day, path: $path) }
        }
        .task(id: model.contentFilterKey) { await model.refreshHiddenSeries() }
        .resetsNavigationWhenLeft(path: $path)
        .onAppear {
            if !restored {
                restored = true
                section = UITestingSeed.initialCollectionSection ?? model.collectionSection
            }
            showRequestedSection()
            leaveHiddenSection()
        }
        .onChange(of: model.statsPreferences.hidesSection) { _, _ in leaveHiddenSection() }
        .onChange(of: section) { _, new in
            model.setCollectionSection(new)
            #if os(iOS)
            // A tapped tab (or a command) turns the pages; a swipe already has.
            if page == nil {
                page = new
            } else if !isSwiping, page != new {
                withAnimation(.snappy) { page = new }
            }
            #endif
            // Picking another section ends a command's request.
            if let request = ShortcutRouter.shared.collectionRequest, request.section != new {
                ShortcutRouter.shared.collectionRequest = nil
            }
        }
        // Tapping Collection's tab again goes back to Favorites, from any
        // section (John, 2026-12-15).
        .onChange(of: navigationReset?.reselection(for: CollectionSection.tab) ?? 0) { _, _ in
            section = .favorites
        }
        // "Open Stats in Ato Reader" and the like (docs/SHORTCUTS.md).
        .onChange(of: ShortcutRouter.shared.collectionRequest) { _, _ in showRequestedSection() }
    }

    /// Sections whose rows sit on the grouped background, like Settings.
    private static func isGrouped(_ section: CollectionSection) -> Bool {
        [.lists, .bookmarks, .wordList, .history].contains(section)
    }

    #if os(tvOS)
    private var pages: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                sectionPicker
                    // The whole width is one focus area, so Down from the
                    // tab bar and Up from the sort chips (which reach far
                    // past the pills) land on the pills.
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .tvFocusSection()
                    .padding(.top, 20)
                content(section)
                    .frame(maxWidth: .infinity)
                    // Apple TV: Back from anywhere in the section goes to
                    // its open tab first (John, 2026-12-07).
                    .backFocusesSectionRow(focusOpenSection)
            }
            // Apple TV: Back scrolls up before it goes to the tab bar.
            .backScrollsToTop()
        }
    }
    #else
    /// iPhone and iPad: the sections side by side as pages, so a swipe left
    /// or right on the content follows the finger to the next section
    /// (John, 2026-12-15). The tabs stay above the pages and switch to the
    /// page under the finger as it passes halfway. Each page scrolls on its
    /// own, in the reading column, on its own background. Nothing in a
    /// section reacts to a sideways drag, so the swipe takes nothing away.
    private var pages: some View {
        VStack(spacing: 0) {
            topRow
                .padding(.top, TabScreenMetrics.rootTopMargin)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(sections) { s in
                        ScrollView(.vertical) {
                            content(s).frame(maxWidth: .infinity)
                        }
                        // iPad: the reading column, centered (the look
                        // update's iPad shell); iPhone: the screen margins.
                        .iPadReadingScrollColumn()
                        // The pager runs under the side safe areas, so each
                        // page gets them back: its margin rule sees them
                        // and lines up with the title.
                        .safeAreaPadding(.leading, sideInsets.leading)
                        .safeAreaPadding(.trailing, sideInsets.trailing)
                        .groupedPageBackground(Self.isGrouped(s))
                        .containerRelativeFrame(.horizontal)
                        .id(s)
                    }
                }
                .scrollTargetLayout()
            }
            .ignoresSafeArea(.container, edges: .horizontal)
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: $page)
            .scrollIndicators(.hidden)
            .accessibilityIdentifier("collection.pages")
            .onScrollPhaseChange { _, phase in
                pagerPhase = phase
                // Settled: the page in view wins, also over a tapped tab's
                // scroll that a swipe cut short.
                guard phase == .idle, sections.indices.contains(pagerIndex) else { return }
                let settled = sections[pagerIndex]
                if page != settled { page = settled }
                if section != settled { section = settled }
            }
            .onScrollGeometryChange(for: Int.self) { geometry in
                let width = max(geometry.containerSize.width, 1)
                return Int(((geometry.contentOffset.x + geometry.contentInsets.leading) / width).rounded())
            } action: { _, index in
                pagerIndex = index
                guard isSwiping, sections.indices.contains(index) else { return }
                section = sections[index]
            }
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { sideInsets = $0 }
        .onAppear { if page == nil { page = section } }
    }

    /// A finger moves the pages, or the fling after it.
    private var isSwiping: Bool { pagerPhase == .interacting || pagerPhase == .decelerating }

    private var offersCameraLookUp: Bool { section == .wordList && featureAccess.isUnlocked(.cameraLookUp) }
    #endif

    /// A section a Siri or Shortcuts command asked for, at its top screen.
    /// Each request is carried out once per screen; a screen built later
    /// (or again) opens on it too.
    private func showRequestedSection() {
        guard let request = ShortcutRouter.shared.collectionRequest, request.id != handledRequest else { return }
        handledRequest = request.id
        // A command's section wins over the remembered one: on Apple TV the
        // request can land before onAppear's restore, which would undo it.
        restored = true
        section = request.section
        leaveHiddenSection()
        path = NavigationPath()
    }

    @Environment(NavigationReset.self) private var navigationReset: NavigationReset?

    #if os(iOS)
    @Environment(\.usesIPadTabMenu) private var usesIPadTabMenu
    #endif

    #if os(iOS)
    /// The top row. iPhone: the section pills, scrolling sideways from the
    /// window's leading edge, then the bar's buttons. iPad (floating tab
    /// menu): one segmented control on the reading column, the buttons as
    /// glass circles in the window's trailing corner, the segments ending
    /// short of them where the column is that wide (iPad mini).
    @ViewBuilder private var topRow: some View {
        if usesIPadTabMenu {
            // The column's sides by hand: the margin rule would also add
            // the page-end room under the row.
            let side = Layout.iPadColumnInset(available: topRowWidth > 0 ? topRowWidth : Layout.windowWidth)
            segments
                .padding(.leading, side)
                .padding(.trailing, max(side, CollectionTopRow.circle + IPadTabMenuMetrics.edge + Space.s))
                .frame(maxWidth: .infinity)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { topRowWidth = $0 }
                .overlay(alignment: .trailing) {
                    HStack(spacing: Space.s) { actionButtons }
                        .buttonStyle(CircleActionStyle())
                        .padding(.trailing, IPadTabMenuMetrics.edge)
                }
        } else {
            HStack(spacing: Space.xxs) {
                sectionPicker.frame(maxWidth: .infinity, alignment: .leading)
                actionButtons.buttonStyle(IconActionStyle())
            }
            .iPadReadingScrollColumn()
        }
    }

    /// Look Up a Photo (Word List) and Downloads.
    @ViewBuilder private var actionButtons: some View {
        // Look Up on a photo of a printed page, beside the words it saves.
        if offersCameraLookUp {
            Button { showsCameraLookUp = true } label: {
                Label("Look Up a Photo", panelImage: "camera")
            }
            .accessibilityIdentifier("collection.cameraLookUp")
        }
        // Offline downloads (docs/DOWNLOADS.md). Guests can't download,
        // so they don't see it.
        if model.downloads?.canDownload == true {
            Button { showsDownloads = true } label: {
                Label("Downloads", panelImage: "arrow.down.circle")
            }
            .accessibilityIdentifier("collection.downloads")
        }
    }

    private var segments: some View {
        Picker("Section", selection: $section) {
            ForEach(sections) { s in
                Text(s.title).tag(s).accessibilityIdentifier("collection.section.\(s.rawValue)")
            }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("collection.sections")
    }
    #endif

    /// Back from the section's content: focus on the open section's tab.
    private func focusOpenSection() {
        focus = "section.\(section.rawValue)"
    }

    /// The sections shown: without Stats when the profile turned Show Stats
    /// off (Settings > History and Stats).
    private var sections: [CollectionSection] {
        CollectionSection.available.filter { $0 != .stats || !model.statsPreferences.hidesSection }
    }

    /// A section that isn't shown (Stats, once hidden) opens Favorites.
    private func leaveHiddenSection() {
        if !sections.contains(section) { section = .favorites }
    }

    private var tabs: some View {
        SectionTabBar(tabs: sections, selection: $section, title: \.title,
                      identifier: { "collection.section.\($0.rawValue)" }, focus: $focus,
                      focusKey: { "section.\($0.rawValue)" }, trackIdentifier: "collection.sections")
    }

    /// The section tabs. On an iPhone too narrow for all the pills they
    /// scroll sideways from window edge to window edge, with the open one
    /// kept in view. The system segmented control was the fallback for
    /// four, but at five it cut "Bookmarks" short.
    @ViewBuilder
    private var sectionPicker: some View {
        #if os(tvOS)
        tabs
        #else
        ViewThatFits(in: .horizontal) {
            tabs
            ScrollViewReader { proxy in
                ScrollView(.horizontal) { tabs }
                    .edgeToEdgeStrip(.leading)
                    .onAppear { proxy.scrollTo(section.id, anchor: .center) }
                    .onChange(of: section) { _, new in
                        withAnimation { proxy.scrollTo(new.id, anchor: .center) }
                    }
            }
        }
        #endif
    }

    @ViewBuilder
    private func content(_ section: CollectionSection) -> some View {
        switch section {
        case .favorites: FavoritesSection()
        case .lists: ListsSection(path: $path)
        case .bookmarks: BookmarksSection(path: $path)
        case .wordList:
            #if os(iOS)
            WordListSection(path: $path)
            #else
            FavoritesSection()
            #endif
        case .history: HistorySection(path: $path)
        case .stats: StatsSection(path: $path)
        }
    }
}

extension AppModel {
    private var collectionSectionKey: String { "mangareader.collection.section.\(activeProfile.id.uuidString)" }

    /// The Collection section this profile last opened on this device. UI
    /// tests always start on Favorites (or the seeded section), whatever an
    /// earlier test left.
    var collectionSection: CollectionSection {
        guard !UITestingSeed.isUITesting else { return .favorites }
        return UserDefaults.standard.string(forKey: collectionSectionKey).flatMap(CollectionSection.init(rawValue:))
            .flatMap { CollectionSection.available.contains($0) ? $0 : nil } ?? .favorites
    }

    /// Remembers the open section. A guest's choice isn't kept.
    func setCollectionSection(_ section: CollectionSection) {
        guard !isGuest, !UITestingSeed.isUITesting else { return }
        UserDefaults.standard.set(section.rawValue, forKey: collectionSectionKey)
    }
}

#if os(iOS)
enum CollectionTopRow {
    /// The iPad's glass circle buttons (mockup: 48 pt).
    static let circle: CGFloat = 48
}

/// An icon button at the end of the iPhone's sections row: the tint, a
/// 44 pt target.
private struct IconActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(AppFont.ui(.title2))
            .foregroundStyle(.tint)
            .frame(width: Size.minTarget, height: Size.minTarget)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// An icon button as a glass circle in the iPad's trailing corner.
private struct CircleActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .labelStyle(.iconOnly)
            .font(AppFont.ui(.title3, weight: .medium))
            .foregroundStyle(.primary)
            .frame(width: CollectionTopRow.circle, height: CollectionTopRow.circle)
            .contentShape(Circle())
            .glassChrome(in: Circle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}
#endif
