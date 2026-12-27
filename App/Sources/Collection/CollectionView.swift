import SwiftUI
import MangaCore

/// The sections of the Collection tab (docs/COLLECTION.md): the reader's own
/// things, never a server's.
enum CollectionSection: String, CaseIterable, Identifiable {
    case favorites
    /// New chapters of favorites (`UpdatesSection`); not for guests.
    case updates
    /// The profile's own lists of series (`ListsSection`).
    case lists
    case bookmarks
    /// Words and phrases saved from Look Up (docs/WORD_LIST.md). iPhone
    /// and iPad only, like Look Up.
    case wordList
    case history
    /// Offline downloads (docs/DOWNLOADS.md). iPhone and iPad only, not
    /// for guests.
    case downloads
    /// Last everywhere, also as a page to swipe to (John, 2026-12-24).
    case stats

    /// The tab's value in `RootView` / `IOSMainTabs`.
    static let tab = "collection"

    var id: String { rawValue }

    /// The sections this device shows: Apple TV has no Look Up or
    /// downloads.
    static var available: [CollectionSection] {
        #if os(tvOS)
        allCases.filter { $0 != .wordList && $0 != .downloads }
        #else
        allCases
        #endif
    }

    var title: String {
        switch self {
        case .favorites: "Favorites"
        case .updates: "Updates"
        case .lists: "Lists"
        case .bookmarks: "Bookmarks"
        case .wordList: "Word List"
        case .history: "History"
        case .downloads: "Downloads"
        case .stats: "Stats"
        }
    }

    /// The icon in the iPhone's section button and menu.
    var symbolName: String {
        switch self {
        case .favorites: "heart"
        case .updates: "tray"
        case .lists: "list.bullet"
        case .bookmarks: "bookmark"
        case .wordList: "panel.save-word"
        case .history: "clock"
        case .downloads: "arrow.down.to.line"
        case .stats: "chart.line.uptrend.xyaxis"
        }
    }
}

/// The Collection tab: Favorites, Updates, Lists, Bookmarks, Word List,
/// History, Downloads and Stats (no Word List or Downloads on Apple TV) as
/// sections under one title, switched with the section tabs (`SectionTabBar`, as in the
/// reader menu) on Apple TV, the segments in the bar on iPad and the bar's
/// section button on iPhone (`CollectionSectionMenu`).
///
/// The open section is remembered per profile on this device
/// (`AppModel.collectionSection`).
struct CollectionView: View {
    #if targetEnvironment(macCatalyst)
    @State private var macRefresh = MacAction()
    #endif
    /// The one section shown, for the Mac sidebar.
    var only: CollectionSection? = nil
    @Environment(AppModel.self) private var model
    @State private var path = NavigationPath()
    @State private var section: CollectionSection = .favorites
    @State private var restored = false
    /// The last command request this screen carried out.
    @State private var handledRequest: UUID?
    @FocusState private var focus: String?
    #if os(iOS)
    @Environment(\.pageWidth) private var pageWidth
    /// Camera Look Up (docs/LOOKUP.md): the Word List's floating button.
    @State private var showsCameraLookUp = false
    @Environment(\.featureAccess) private var featureAccess
    /// Turns the pager to a picked section, by offset. By the page's id iOS
    /// went to that page again at the next redraw, halfway through a swipe,
    /// and the swipe stuck between two pages (2026-12-24).
    @State private var pagerScroll = ScrollPosition()
    /// What the pager is doing: a tapped section scrolls it only while idle,
    /// and a swipe picks the section only while the finger (or the fling
    /// after it) moves the pages.
    @State private var pagerPhase: ScrollPhase = .idle
    /// The pager's scroll offset in pages, for the section button and dots.
    @State private var pagerPosition = CollectionPagerPosition()
    /// The window's width. Beside Favorites' Sort the section button has
    /// room for its icon and name on the largest iPhones only: others show
    /// the name, and an iPhone SE or mini (375 pt) the icon. With more, the
    /// bar folds the button into a "…" menu.
    @State private var windowWidth: CGFloat = 0
    /// The page nearest the pager's middle, from its scroll offset.
    @State private var pagerIndex = 0
    /// The window's side safe areas (an iPhone in landscape), measured
    /// outside the pager.
    @State private var sideInsets = EdgeInsets()
    /// Held open wide on an iPhone Duo: the rows picked in Lists and
    /// Bookmarks, shown on the right half. Nil shows the first one.
    @State private var pickedList: UUID?
    @State private var pickedBookmark: String?
    /// A list's page is open over Lists, with nothing on top of it.
    @State private var listIsOpen = false
    /// The readers a list's Read and the right half's Open show. Kept here
    /// because both of those go away as the phone turns or folds.
    @State private var starting: PlayRequest?
    @State private var reader: ReaderRoute?
    #endif

    var body: some View {
        NavigationStack(path: $path) {
            pages
            #if os(iOS)
            // Before `browseBar`, so the bar puts it after Sort, at the edge.
            .toolbar {
                if !sectionsInBar, only == nil {
                    // Its own glass, apart from Sort's.
                    ToolbarSpacer(.fixed, placement: .topBarTrailing)
                    ToolbarItem(placement: .topBarTrailing) {
                        CollectionSectionMenu(sections: sections, section: $section, position: pagerPosition,
                                              showsIcon: !sortsFavorites || windowWidth < 390 || windowWidth >= 430,
                                              showsName: !sortsFavorites || windowWidth >= 390,
                                              newChapters: model.newChapters.chapterCount)
                    }
                }
            }
            .browseBar(only?.title ?? "Collection", center: sectionsInBar ? barSections : nil,
                       actionCount: sortsFavorites ? 1 : 0) {
                // Primary like the bar's other icons.
                if sortsFavorites { FavoritesSortControl().tint(.primary) }
            }
            // Alone on its page, the title starts on the column's line.
            .environment(\.titleOnReadingColumn, only != nil && only != .favorites)
            .overlay(alignment: .bottomTrailing) { if offersCameraLookUp { cameraButton } }
            .fullScreenCover(isPresented: $showsCameraLookUp) {
                CameraLookupView { showsCameraLookUp = false }
            }
            #else
            .browseBar("Collection")
            #endif
            .seriesNavigation(path: $path, keepsDetails: only == .favorites)
            #if os(iOS)
            .navigationDestination(for: ReadingListRoute.self) { route in
                ListPage(id: route.id, path: $path, starting: $starting)
                    #if targetEnvironment(macCatalyst)
                    .macSeriesPage()
                    #endif
                    .onAppear { listIsOpen = true; pickedList = route.id }
                    .onDisappear { listIsOpen = false }
            }
            #else
            .navigationDestination(for: ReadingListRoute.self) { ListPage(id: $0.id, path: $path) }
            #endif
            .navigationDestination(for: SmartListEditorRoute.self) { SmartListEditor(id: $0.id, path: $path) }
            .navigationDestination(for: SmartRuleRoute.self) { SmartRuleEditor(list: $0.list, ruleID: $0.rule) }
            #if os(iOS)
            .navigationDestination(for: ReadingListReorderRoute.self) { ListReorderPage(id: $0.id) }
            #endif
            // A day of the Stats calendar: what was read on it.
            .navigationDestination(for: StatsDayRoute.self) { StatsDayView(day: $0.day, path: $path) }
            .navigationDestination(for: StatsStateRoute.self) { StatsStateView(state: $0.state, path: $path) }
            .navigationDestination(for: StatsPageRoute.self) { StatsPageView(page: $0.page, path: $path) }
            .navigationDestination(for: StatsYearRoute.self) { StatsYearView(route: $0, path: $path) }
        }
        .task(id: model.contentFilterKey) { await model.refreshHiddenSeries() }
        .resetsNavigationWhenLeft(path: $path)
        .onAppear {
            PagerTrace.log("appear restored \(restored) section \(section) profile \(model.activeProfile.name)")
            if !restored {
                restored = true
                open(only ?? UITestingSeed.initialCollectionSection ?? model.collectionSection)
                if let only { model.setCollectionSection(only) }
            }
            showRequestedSection()
            leaveHiddenSection()
        }
        .onChange(of: sections) { _, _ in leaveHiddenSection() }
        #if os(iOS)
        .listReader($starting)
        .readerCover(item: $reader) { ReaderHost(route: $0) }
        // Folding keeps the list you're in: beside the lists held wide (also
        // when you come back to it from a series), over them otherwise.
        .onChange(of: path.count == 1 && listIsOpen) { _, listOnTop in
            guard listOnTop, splitsAtFold else { return }
            // No second pop: it catches the list page halfway through Back.
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { path = NavigationPath() }
        }
        // Apart from the one above: a turn without the animation leaves the
        // title off its margin.
        .onChange(of: splitsAtFold) { _, splits in
            if splits, path.count == 1, listIsOpen {
                path = NavigationPath()
            } else if !splits, path.isEmpty, section == .lists, let list = pickedList.flatMap({ model.readingList($0) }) {
                path.append(ReadingListRoute(id: list.id))
            }
        }
        #endif
        .onChange(of: section) { _, new in
            model.setCollectionSection(new)
            #if os(iOS)
            // A tapped tab (or a command) turns the pages; a swipe already has.
            PagerTrace.log("section \(new) w\(pagerWidth) phase \(pagerPhase)")
            if !isSwiping {
                withAnimation(PagerTrace.fix == "1" ? nil : .snappy) { turnPages(to: new, width: pagerWidth) }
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

    #if os(tvOS)
    private var pages: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                tabs
                    // The whole width is one focus area, so Down from the
                    // tab bar and Up from the sort row (which reaches far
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
            .readableButtons()
        }
    }
    #else
    /// iPhone and iPad: the sections side by side as pages, so a swipe left
    /// or right on the content follows the finger to the next section
    /// (John, 2026-12-15). The bar's section button (iPad: its segments)
    /// switches to the page under the finger as it passes halfway. Each page scrolls on its
    /// own, in the reading column, on its own background. Nothing in a
    /// section reacts to a sideways drag, so the swipe takes nothing away:
    /// a row's actions are in its hold menu.
    private var pages: some View {
        VStack(spacing: 0) {
            if !sectionsInBar, only == nil {
                CollectionPageDots(count: sections.count, position: pagerPosition)
            }
            if restored || !["B", "C"].contains(PagerTrace.fix) {
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(sections) { s in
                        page(s)
                        // The pager runs under the side safe areas, so each
                        // page gets them back: its margin rule sees them
                        // and lines up with the title.
                        .safeAreaPadding(.leading, sideInsets.leading)
                        .safeAreaPadding(.trailing, sideInsets.trailing)
                        .containerRelativeFrame(.horizontal)
                    }
                }
            }
            .ignoresSafeArea(.container, edges: .horizontal)
            .scrollTargetBehavior(.paging)
            .scrollPosition($pagerScroll)
            .scrollIndicators(.never)
            .accessibilityIdentifier("collection.pages")
            .overlay(alignment: .bottom) {
                TimelineView(.periodic(from: .now, by: 2)) { _ in
                    Text(PagerTrace.lines.suffix(60).joined(separator: " | ")).font(.system(size: 4))
                        .accessibilityIdentifier("pager.trace")
                }
            }
            .onScrollGeometryChange(for: CGFloat.self) { $0.contentSize.width } action: { _, width in
                PagerTrace.log("content \(width)")
                if PagerTrace.fix == "2", !isSwiping { turnPages(to: section, width: pagerWidth) }
            }
            .onAppear {
                PagerTrace.log("pager appear section \(section) w\(pagerWidth)")
            }
            .task {
                guard PagerTrace.fix == "A" else { return }
                for _ in 0..<50 {
                    try? await Task.sleep(for: .milliseconds(100))
                    if !isSwiping, let index = sections.firstIndex(of: section), index != pagerIndex {
                        PagerTrace.log("loop at \(pagerIndex)")
                        turnPages(to: section, width: pagerWidth)
                    }
                }
            }
            .defaultScrollAnchor(PagerTrace.fix == "C" ? UnitPoint(x: CGFloat(sections.firstIndex(of: section) ?? 0) / CGFloat(max(sections.count - 1, 1)), y: 0) : nil, for: .initialOffset)
            .onScrollPhaseChange { _, phase in
                pagerPhase = phase
                PagerTrace.log("phase \(phase) idx \(pagerIndex)")
                // Settled: the page in view wins, also over a tapped tab's
                // scroll that a swipe cut short.
                guard phase == .idle, sections.indices.contains(pagerIndex) else { return }
                let settled = sections[pagerIndex]
                if section != settled { section = settled }
            }
            .onScrollGeometryChange(for: CGFloat.self) { geometry in
                (geometry.contentOffset.x + geometry.contentInsets.leading) / max(geometry.containerSize.width, 1)
            } action: { _, pages in
                pagerPosition.value = pages
            }
            .onScrollGeometryChange(for: Int.self) { geometry in
                let width = max(geometry.containerSize.width, 1)
                return Int(((geometry.contentOffset.x + geometry.contentInsets.leading) / width).rounded())
            } action: { _, index in
                pagerIndex = index
                PagerTrace.log("index \(index) section \(section)")
                guard isSwiping, sections.indices.contains(index) else { return }
                section = sections[index]
            }
            // A new width (a rotation, or a launch in landscape) keeps
            // the old offset, which can settle on the page before.
            .onScrollGeometryChange(for: CGFloat.self) { $0.containerSize.width } action: { _, width in
                PagerTrace.log("container \(width) section \(section)")
                if !isSwiping { turnPages(to: section, width: width) }
            }
            // A section that comes or goes moves the pages after it.
            .onChange(of: sections) { _, _ in turnPages(to: section, width: pagerWidth) }
            } else { Color.clear }
        }
        .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { sideInsets = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { windowWidth = $0 }
        // After a profile switch the section can be set before the width is
        // known, and the pager would stay on Favorites under its name.
        .onChange(of: pagerWidth) { _, width in
            PagerTrace.log("pagerWidth \(width) section \(section)")
            if !isSwiping { turnPages(to: section, width: width) }
        }
    }

    /// The pager runs under the side safe areas.
    private var pagerWidth: CGFloat { windowWidth + sideInsets.leading + sideInsets.trailing }

    private func turnPages(to section: CollectionSection, width: CGFloat) {
        guard let index = sections.firstIndex(of: section) else { return }
        pagerScroll.scrollTo(x: CGFloat(index) * width)
        PagerTrace.log("turn \(section) x\(CGFloat(index) * width)")
    }

    /// One section's page. Downloads is a `List` (Edit picks its rows),
    /// which scrolls itself.
    @ViewBuilder
    private func page(_ s: CollectionSection) -> some View {
        if s == .downloads {
            DownloadsSection()
        } else {
            Group {
                if s == .updates {
                    // Pulling down checks for new chapters.
                    ScrollView(.vertical) { content(s).frame(maxWidth: .infinity) }
                        .refreshable { await model.refreshStaleFavorites(maxAge: 0) }
                } else if s == .lists || s == .bookmarks {
                    // One view in both layouts, so the rows keep their place
                    // as the phone folds.
                    HStack(spacing: FoldLine.paneGap) {
                        ScrollView(.vertical) { content(s).frame(maxWidth: .infinity) }
                            // The picked row's ground passes the text on both sides (`pickedRow`).
                            .safeAreaPadding(.trailing, splitsAtFold ? Space.s : 0) // margin-ok: room for the picked row's ground, not a side margin
                            .padding(.trailing, splitsAtFold ? -Space.s : 0)
                        if splitsAtFold { pane(s) }
                    }
                } else if s == .stats {
                    StatsScroll(path: $path)
                } else {
                    ScrollView(.vertical) { content(s).frame(maxWidth: .infinity) }
                }
            }
            #if targetEnvironment(macCatalyst)
            .macPage(s == .favorites || s == .updates ? macRefresh : nil)
            .onAppear { macRefresh.run = { Task { await model.refreshStaleFavorites(maxAge: 0) } } }
            #endif
            // iPad: the reading column, centered (the look update's iPad
            // shell); iPhone: the screen margins.
            .iPadReadingScrollColumn()
            // Mac: covers start where Home's and a library's do.
            .environment(\.pageWidth, Platform.isMac && s == .favorites ? .infinity : pageWidth)
            // The Word List's last row stops 16 pt above the camera
            // button, never under it.
            .contentMargins(.bottom, s == .wordList && offersCameraLookUp ? cameraEndRoom : 0, for: .scrollContent) // margin-ok: bottom room for the camera button, not a side margin
        }
    }

    /// An iPhone held open wide: Lists and Bookmarks keep their rows on the
    /// left of the fold and show the picked one on the right.
    private var splitsAtFold: Bool { FoldLine.current?.isVertical == true }

    private var shownList: UUID? {
        guard splitsAtFold else { return nil }
        return pickedList.flatMap { model.readingList($0) }?.id ?? model.readingLists.first?.id
    }

    private var shownBookmark: BookmarkTarget? {
        guard splitsAtFold else { return nil }
        let targets = BookmarkGroup.make(model.visibleBookmarks, highlights: model.visibleBookHighlights)
            .flatMap { $0.bookmarks.map { BookmarkTarget($0) } + $0.highlights.map { BookmarkTarget($0) } }
        return targets.first { $0.id == pickedBookmark } ?? targets.first
    }

    /// The right half; nothing while the section is empty.
    @ViewBuilder private func pane(_ s: CollectionSection) -> some View {
        if s == .lists, let shownList {
            ListPage(id: shownList, path: $path, isPane: true, starting: $starting).id(shownList)
        } else if s == .bookmarks, let shownBookmark {
            BookmarkPane(target: shownBookmark, reader: $reader).id(shownBookmark.id)
        }
    }

    /// The bar's Sort icon sorts Favorites, so only that section has it.
    private var sortsFavorites: Bool { section == .favorites && !model.favorites.isEmpty }

    /// A finger moves the pages, or the fling after it.
    private var isSwiping: Bool { pagerPhase == .interacting || pagerPhase == .decelerating }

    private var offersCameraLookUp: Bool { section == .wordList && featureAccess.isUnlocked(.cameraLookUp) }

    @Environment(\.ipadTabMenuClearance) private var menuClearance

    /// The camera button's bottom above the safe area's: iPad, stacked
    /// on the menu's Search circle; iPhone, over the tab bar and the On Deck
    /// bar, which iOS keeps out of the safe area.
    private var cameraBottom: CGFloat {
        if usesIPadTabMenu { return IPadTabMenuMetrics.edge + IPadTabMenuMetrics.searchSize + CameraButtonMetrics.gap }
        return CameraButtonMetrics.gap
    }

    /// Room the Word List adds to the page's own (the bar's room and the
    /// list's end padding), so its end sits `gap` above the button.
    private var cameraEndRoom: CGFloat {
        max(0, cameraBottom + CameraButtonMetrics.size + CameraButtonMetrics.gap - menuClearance - Space.l)
    }

    /// Look Up on a photo of a printed page (docs/LOOKUP.md): a floating
    /// violet button at the bottom trailing corner of the Word List (John,
    /// 2026-12-20). iPad: on the menu's trailing line.
    private var cameraButton: some View {
        Button { showsCameraLookUp = true } label: {
            Image(panelName: "camera")
                .font(.system(size: 24, weight: .medium))
                .foregroundStyle(AppColor.onTintFill)
                .frame(width: CameraButtonMetrics.size, height: CameraButtonMetrics.size)
                .background(AppColor.tintFill, in: Circle())
                .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Look Up a Photo")
        .accessibilityIdentifier("collection.cameraLookUp")
        .padding(.trailing, usesIPadTabMenu ? IPadTabMenuMetrics.edge : CameraButtonMetrics.gap) // margin-ok: floating button on the menu's or the screen's edge line
        .padding(.bottom, cameraBottom)
        // iPad: the notice is centered, clear of the corner.
        .modifier(AboveUndoBar(isOn: !usesIPadTabMenu))
    }
    #endif

    /// A section a Siri or Shortcuts command asked for, at its top screen.
    /// Each request is carried out once per screen; a screen built later
    /// (or again) opens on it too. A Mac page has one section, and leaves
    /// a request for another to the sidebar.
    private func showRequestedSection() {
        guard let request = ShortcutRouter.shared.collectionRequest, request.id != handledRequest,
              only == nil || request.section == only else { return }
        handledRequest = request.id
        // A command's section wins over the remembered one: on Apple TV the
        // request can land before onAppear's restore, which would undo it.
        restored = true
        path = NavigationPath()
        open(request.section)
        if let recap = request.recap, request.section == .stats, !model.statsPreferences.hidesSection {
            path.append(recap)
        }
    }

    private func open(_ s: CollectionSection) {
        guard CollectionSection.available.contains(s) else { return }
        section = s
        leaveHiddenSection()
    }

    @Environment(NavigationReset.self) private var navigationReset: NavigationReset?

    #if os(iOS)
    @Environment(\.usesIPadTabMenu) private var usesIPadTabMenu
    #endif

    /// iPad with the floating tab menu: the sections are centered in the
    /// top bar, where the top tab bar used to be, instead of a second row
    /// under it (John, 2026-12-01).
    private var sectionsInBar: Bool {
        #if os(iOS)
        usesIPadTabMenu
        #else
        false
        #endif
    }

    #if os(iOS)
    private var barSections: some View {
        _ = Self.segmentsFitTheirNames
        return Picker("Section", selection: $section) {
            ForEach(sections) { s in
                Text(s.title).tag(s).accessibilityIdentifier("collection.section.\(s.rawValue)")
            }
        }
        .pickerStyle(.segmented)
        .fixedSize()
        .accessibilityIdentifier("collection.sections")
    }

    /// Segments as wide as their names, so the gaps between the names are
    /// even (equal-width segments left "Stats" far from "History", John
    /// 2026-12-03). Only the bar's segmented control: Collection's is the
    /// only one in a bar. Set before the control is first made.
    private static let segmentsFitTheirNames: Void = {
        UISegmentedControl.appearance(whenContainedInInstancesOf: [UINavigationBar.self])
            .apportionsSegmentWidthsByContent = true
    }()
    #endif

    /// Back from the section's content: focus on the open section's tab.
    private func focusOpenSection() {
        focus = "section.\(section.rawValue)"
    }

    /// The sections shown: without Stats when the profile turned Show Stats
    /// off (Settings > History and Stats), without Updates and Downloads for
    /// a guest.
    private var sections: [CollectionSection] { only.map { [$0] } ?? Self.sections(model) }

    static func sections(_ model: AppModel) -> [CollectionSection] {
        CollectionSection.available.filter { s in
            if s == .stats { return !model.statsPreferences.hidesSection }
            if s == .updates { return !model.isGuest }
            #if os(iOS)
            if s == .downloads { return model.downloads?.canDownload == true }
            #endif
            return true
        }
    }

    /// A section that isn't shown (Stats, once hidden) opens Favorites.
    private func leaveHiddenSection() {
        if !sections.contains(section) { section = .favorites }
    }

    #if os(tvOS)
    private var tabs: some View {
        SectionTabBar(tabs: sections, selection: $section, title: \.title,
                      identifier: { "collection.section.\($0.rawValue)" }, focus: $focus,
                      focusKey: { "section.\($0.rawValue)" }, trackIdentifier: "collection.sections")
    }
    #endif

    @ViewBuilder
    private func content(_ section: CollectionSection) -> some View {
        switch section {
        case .favorites: FavoritesSection()
        case .updates: UpdatesSection(path: $path)
        case .lists:
            #if os(iOS)
            ListsSection(path: $path, pickedID: shownList, pick: splitsAtFold ? { pickedList = $0 } : nil)
            #else
            ListsSection(path: $path)
            #endif
        case .bookmarks:
            #if os(iOS)
            BookmarksSection(path: $path, pickedID: shownBookmark?.id,
                             pick: splitsAtFold ? { pickedBookmark = $0 } : nil)
            #else
            BookmarksSection(path: $path)
            #endif
        case .wordList:
            #if os(iOS)
            WordListSection(path: $path)
            #else
            FavoritesSection()
            #endif
        case .history: HistorySection(path: $path)
        case .stats: StatsSection(path: $path)
        case .downloads: EmptyView() // a page of its own on iPhone and iPad (`page`); not on Apple TV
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
/// Lifts a floating button over the Undo notice while it shows, by the same
/// spring; the notice ran over it.
private struct AboveUndoBar: ViewModifier {
    let isOn: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        let center = model.undoCenter
        let lift = isOn && center.notice != nil ? UndoBar.gap + center.barHeight : 0
        content
            .padding(.bottom, lift)
            .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0), value: lift)
    }
}

/// The Word List's floating camera button (John, 2026-12-20).
enum CameraButtonMetrics {
    static let size: CGFloat = 56
    /// From the screen's (or menu's) edge, above the bar under it, and
    /// between the button and the list's last row.
    static let gap: CGFloat = 16
}
#endif

@MainActor enum PagerTrace {
    static var lines: [String] = []
    static let start = Date()
    static let fix = UserDefaults.standard.string(forKey: "pagerFix") ?? "0"
    static func log(_ t: String) { lines.append(String(format: "%.2f ", Date().timeIntervalSince(start)) + t) }
}
