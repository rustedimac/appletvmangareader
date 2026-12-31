import SwiftUI
import MangaCore

/// Cover, title and tags, Continue/Start with the round download button
/// beside it, the synopsis, and the chapter list. On iPhone and iPad the
/// heart and the "…" menu sit in the top bar (John, 2026-12-04). Chapters open the reader full screen. Each chapter row has
/// a "…" button to its right (and the same items on a long press) with Mark
/// as Read, Mark as Unread and Mark Previous as Read; only the series "…"
/// menu marks the whole series. The "…" button means none of this needs a long
/// press, which is easy to miss on the remote and in the Simulator.
struct SeriesDetailView: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary

    var body: some View {
        // A Blurred and Locked series asks for the parental PIN on every
        // visit before any of it (cover, chapters, pages) loads. With no
        // parental PIN set there's nothing to ask for, so it opens; so do
        // Blurred (cover only) and Not on Home series.
        if model.asksPIN(toOpen: series) {
            PINGate(reason: "Enter the parental PIN to open \(series.title).") {
                SeriesDetailContent(series: series)
            }
        } else {
            SeriesDetailContent(series: series)
        }
    }

    /// Kavita synopses can contain HTML.
    static func plainText(_ s: String) -> String {
        s.replacingOccurrences(of: "<br\\s*/?>", with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
            // Markdown bold ("**Alternative titles:**" from MangaDex) as
            // plain words; "- " list lines read fine as they are.
            .replacingOccurrences(of: "\\*\\*(.+?)\\*\\*", with: "$1", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// The series page itself, once `SeriesDetailView` lets it show.
struct SeriesDetailContent: View {
    @Environment(AppModel.self) var model
    let series: SeriesSummary
    #if targetEnvironment(macCatalyst)
    /// Beside the covers of this page instead of on its own (`panelPage`).
    var panel: MacSeriesPage?
    @AppStorage("mac.detailsTab") var panelTab = PanelTab.chapters
    /// What was known of the series when its chapters were loaded.
    @State private var loadedAs: SeriesSummary?
    private var isPanel: Bool { panel != nil }
    #else
    private let isPanel = false
    #endif

    @State var detail: SeriesDetail?
    @State var errorMessage: String?
    /// The chapter order for this visit once the sort arrow flipped it;
    /// until then the profile's Chapter Order (`newestFirst`).
    @State private var newestFirstOverride: Bool?
    @State private var reader: ReaderRoute?
    @State private var markError: MarkError?
    /// Apple TV: a change to many chapters' read marks waiting for OK.
    @State private var confirmBulk: BulkMark?
    /// Which libraries/categories of its server the series is in.
    @State var placement: SeriesPlacement?
    #if os(iOS)
    /// A tapped title or author waiting for Search in App / Search the Web.
    @State private var lookup: Lookup?
    #endif
    /// The genre page a tag opened, or a title's or author's results, on
    /// top of this page so Back returns here (every platform; John
    /// 2026-12-04).
    @State private var query: SeriesQuery?
    /// The server's library page the location line opened: like `query`,
    /// only the fallback for a stack without a path.
    @State private var libraryPage: ServerLibraryRoute?
    @Environment(\.openServerLibrary) var openServerLibrary
    /// Pushes `query` onto the tab's path; `query` is only the fallback
    /// for a stack without one (`seriesNavigation(path:)`).
    @Environment(\.openSeriesQuery) private var openSeriesQuery
    /// The cover enlarged over the page.
    @State private var showsCover = false
    /// The Tracking sheet (AniList / MyAnimeList links).
    @State var showsTracking = false
    @State private var asksHideActivity = false
    /// Asks for a new list's name (More > Add to List > New List).
    @State private var listPrompt: ListNamePrompt?
    #if os(iOS)
    /// Delete Downloads asks first.
    @State private var confirmsDeleteDownloads = false
    /// The chapters picked after Select in a chapter's menu (docs/IOS.md,
    /// "Selecting several").
    @State private var chapterSelection = SelectionSession<Chapter>()
    #if os(iOS)
    /// The chapter row a short swipe left open (`rowSwipe`); a scroll or
    /// another row's swipe closes it, as in a system List.
    @State private var openSwipeRow: String?
    /// The chapters on screen, and the first of them (or `pageTop`) where the
    /// last scroll ended: what `page` goes back to when the phone folds or
    /// turns. Not read in `body`: they change as the page scrolls.
    @State private var visibleChapters: Set<Chapter.ID> = []
    #if targetEnvironment(macCatalyst)
    /// The page scrolls there next.
    @State private var goesTo: Chapter.ID?
    @State private var wentToPlace = false
    @State private var typed = TypedWord()

    /// A chapter's number goes to it, as letters go to a cover.
    private func typeNumber(_ letters: String, _: UIView) {
        guard typed.type(letters, at: CACurrentMediaTime()) != nil, let detail else { return }
        goesTo = shown(detail).chapters.numbered(typed.text)?.id
    }
    #endif
    @State private var place: Chapter.ID?
    private static let pageTop = "series.top"
    #endif
    /// Share Book… from a chapter's hold menu.
    @State private var bookShare: BookShareRequest?
    /// Delete Book from a Books chapter's hold menu asks first.
    @State private var bookToDelete: Chapter?
    /// Delete Download on a finished one asks first.
    @State private var downloadToDelete: Chapter?
    @State private var bookDeleteError: String?
    /// Closes the page when Delete Book took its series with it.
    @Environment(\.dismiss) private var dismiss
    #endif
    #if os(iOS)
    @Environment(\.openURL) private var openURL
    /// Where in the meta line the last tap landed, so the author choices
    /// point at the name that was tapped, not the middle of the page.
    @State private var metaTap: CGPoint?
    /// The server line shows the library and source too (iPhone and iPad).
    @State private var showsPlacement = false
    /// Where the title was tapped (its x places the choices).
    @State private var titleTap: CGPoint?
    #endif

    #if os(iOS)
    fileprivate struct Lookup: Identifiable {
        let id = UUID()
        var text: String
        /// What was tapped; the choices point at it.
        var source: Source = .title
        enum Source { case title, author }
    }
    #endif

    private struct MarkError: Identifiable {
        let id = UUID()
        var title: String
        var message: String
    }
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// A change to many chapters' read marks at once. On iPhone and iPad it
    /// happens right away with Undo at the bottom of the screen; on Apple
    /// TV it asks first (docs/CONTROLS.md, "Undo and confirmations").
    enum BulkMark: Identifiable {
        /// Chapters to mark read: every unread one, or the ones before a
        /// chapter (Mark Previous as Read).
        case read([Chapter], previous: Bool)
        /// The whole series; the chapters that were read or started, to put back.
        case seriesUnread(hadProgress: [Chapter])
        /// One volume (Group by Volume): its chapters, read or unread.
        case volume(VolumeSection, read: Bool)

        var id: String {
            switch self {
            case .read(let c, let previous): return "read-\(previous)-\(c.count)"
            case .seriesUnread: return "unread"
            case .volume(let v, let read): return "volume-\(v.id)-\(read)"
            }
        }

        static func chapters(_ n: Int) -> String { n == 1 ? "1 chapter" : "\(n.formatted()) chapters" }

        var notice: String {
            switch self {
            case .read(let c, _): return "Marked \(Self.chapters(c.count)) read"
            case .seriesUnread: return "Marked the series unread"
            case .volume(let v, let read): return "Marked \(v.title) \(read ? "read" : "unread")"
            }
        }

        var question: String {
            switch self {
            case .read(let c, true): return "Mark \(Self.chapters(c.count)) before this one as read?"
            case .read: return "Mark the whole series as read?"
            case .seriesUnread: return "Mark the whole series as unread?"
            case .volume(let v, let read): return "Mark \(v.title) as \(read ? "read" : "unread")?"
            }
        }

        var message: String {
            switch self {
            case .read(let c, _): return "\(Self.chapters(c.count)) will show as read."
            case .seriesUnread: return "Every chapter shows as unread and your place in the series is cleared."
            case .volume(let v, true): return "\(Self.chapters(v.chapters.count)) will show as read."
            case .volume: return "Its chapters show as unread and your place in them is cleared."
            }
        }

        var confirm: String {
            switch self {
            case .read: return "Mark as Read"
            case .seriesUnread: return "Mark as Unread"
            case .volume(_, let read): return read ? "Mark as Read" : "Mark as Unread"
            }
        }
    }
    @FocusState private var focus: Field?
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSearch) private var macSearch
    #endif
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif
    @Environment(\.dynamicTypeSize) private var textSize
    /// Apple TV: the focused chapter row, by id; the chapter list's fast
    /// navigation (`ChapterHold`) moves it.
    @FocusState private var chapterFocus: String?
    #if os(tvOS)
    @State private var chapterHold = ChapterHoldState()
    @State private var scrollTop = ScrollTopTracker()
    #endif

    fileprivate enum Field: Hashable {
        case primary
        #if os(tvOS)
        case title
        case location
        case author(String)
        case chip(String)
        case cover
        case favorite
        case sort
        case more
        /// Chapter Layout, on the Chapters line.
        case layout
        /// The Release menu ("All Releases") on the Chapters line.
        case release
        case bookmark(String)
        #endif
    }
    #if os(tvOS)
    /// The bookmark card that last had focus, for Left from All Releases.
    @State private var lastBookmark: String?
    /// The header item focus came to the cover from, for Right back to it.
    @State private var coverReturn: Field?
    #endif

    /// Mac: the window has room for the chapters beside the details.
    @State private var isWide = false

    var body: some View {
        #if targetEnvironment(macCatalyst)
        if panel != nil { asks(panelPage) } else { asks(ownPage) }
        #else
        asks(ownPage)
        #endif
    }

    private var ownPage: some View {
        page
        // iPad: the whole page on the reading column, centered; iPhone and
        // compact iPad windows: the screen margins.
        // The Mac: as wide as the title row, like the covers it came from.
        .iPadReadingScrollColumn(columnMax: Platform.isMac ? .infinity : IPadShellLayout.columnMax)
        #if targetEnvironment(macCatalyst)
        .onGeometryChange(for: Bool.self) { $0.size.width >= MacWindowMetrics.widePage } action: { isWide = $0 }
        .macPage(macActions)
        .modifier(MacPageNotice()) // a pushed page doesn't have its first page's
        .onChange(of: macShown, initial: true) { _, shown in
            macActions.shown = shown
            macActions.favorite = { model.toggleFavorite(summary) }
            macActions.mark = {
                guard let detail else { return }
                if shown.isRead { markSeriesUnread(detail) } else { markSeriesRead(detail) }
            }
            macActions.markUnread = { if let detail { markSeriesUnread(detail) } }
            macActions.download = { choice in if let detail { model.downloads?.download(choice, of: detail) } }
            macActions.deleteDownloads = { confirmsDeleteDownloads = true }
        }
        #endif
        .modifier(SeriesBackdrop(url: summary.coverURL, server: model.client(for: series.ref),
                                 isCovered: reader != nil || showsTracking))
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        #if os(tvOS)
        .overlay(alignment: .bottom) { ChapterJumpBadge(state: chapterHold) }
        #endif
        .defaultFocus($focus, .primary)
        #if os(tvOS)
        .background(FocusMoves(focus: $focus) { old, now in
            if case .bookmark(let id) = now { lastBookmark = id }
            if now == .cover, let old, isHeaderField(old) { coverReturn = old }
        })
        #endif
        #if os(iOS)
        // The heart beside the "…" menu, in the top bar (John, 2026-12-04:
        // Favorite and Tracking as buttons on the page were redundant).
        .toolbar {
            if !chapterSelection.isActive {
                #if targetEnvironment(macCatalyst)
                // The Mac draws a primary action after Search.
                if macSearch?.showsAll != true { MacBarItem { favoriteButton; moreMenu } }
                MacSearchItem(search: macSearch, width: MacSearchField.fullWidth)
                #else
                ToolbarItemGroup(placement: .primaryAction) {
                    favoriteButton
                    moreMenu
                }
                #endif
            }
        }
        .selectionTopBar(chapterSelection)
        .modifier(ChapterSelectionBar(session: chapterSelection, detail: detail,
                                      isOffline: model.downloads?.isShowingSavedCopy(series.ref) ?? false,
                                      offersDownload: !isBooks,
                                      mark: { markSelected($0, read: $1) }))
        // The chapters a tap or a slide can pick, in the page's order.
        .onChange(of: selectableChapterIDs, initial: true) {
            chapterSelection.items = selectableChapters
            chapterSelection.keepOnly(chapterSelection.items)
            place = nil // sorted the other way: another chapter is there now
        }
        #endif
    }

    /// What the page can ask or open, and its loading: the Mac's details beside
    /// the covers (`SeriesPanel`) have the same.
    private func asks(_ content: some View) -> some View {
        content
        .navigationDestination(item: $query) {
            SeriesQueryView(query: $0)
                #if targetEnvironment(macCatalyst)
                .macSeriesPage()
                #endif
        }
        .navigationDestination(item: $libraryPage) {
            ServerLibraryRoutePage(route: $0)
                #if targetEnvironment(macCatalyst)
                .macSeriesPage()
                #endif
        }
        #if os(iOS)
        .confirmDestructive(deleteDownloadsTitle, isPresented: $confirmsDeleteDownloads,
                            action: "Delete Downloads", actionID: "series.download.deleteConfirm",
                            message: "They can be downloaded again.") {
            model.downloads?.deleteAll(of: series.ref)
        }
        .confirmDestructive("Delete 1 downloaded chapter?",
                            isPresented: Binding(get: { downloadToDelete != nil }, set: { if !$0 { downloadToDelete = nil } }),
                            action: "Delete Download", actionID: "chapter.deleteDownload.confirm",
                            message: "It can be downloaded again.") {
            if let chapter = downloadToDelete { model.downloads?.delete([chapter]) }
        }
        .bookShare($bookShare)
        .confirmDestructive("Delete \u{201C}\(bookToDelete?.title ?? "")\u{201D}?",
                            isPresented: Binding(get: { bookToDelete != nil }, set: { if !$0 { bookToDelete = nil } }),
                            action: "Delete Book", actionID: "series.deleteBook.confirm",
                            message: "It's deleted from this \(Platform.deviceName). Open it in \(AppName.written) from another app to add it back.") {
            if let chapter = bookToDelete { deleteBook(chapter) }
        }
        .alert("Couldn't delete the book", isPresented: Binding(get: { bookDeleteError != nil }, set: { if !$0 { bookDeleteError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(bookDeleteError ?? "")
        }
        #endif
        #if os(iOS)
        .onAppear { WordListModel.shared.bind(model) } // for "Words from This Series"
        #endif
        .task {
            // Not while the arrows go from cover to cover.
            if isPanel, (try? await Task.sleep(for: .milliseconds(250))) == nil { return }
            await load()
        }
        #if targetEnvironment(macCatalyst)
        // Beside the covers: marked or read from a cover, not from here.
        .task(id: model.current(series)) {
            guard isPanel, detail != nil, (try? await Task.sleep(for: .milliseconds(300))) != nil,
                  model.current(series) != loadedAs else { return }
            await load()
        }
        #endif
        .readerCover(item: $reader, onDismiss: {
            // After the reader's last save lands, or the server answers
            // with the old page.
            Task {
                await model.waitForProgressSaves(series.ref)
                await load()
            }
        }) { route in
            ReaderHost(route: route)
        }
        #if os(tvOS)
        // Full screen, like every other Apple TV page: a tvOS sheet sizes
        // to its content, and the Form inside has none, so the sheet showed
        // only the title with nothing to pick (John, 2026-12-09).
        .fullScreenCover(isPresented: $showsTracking) {
            SeriesTrackingView(series: summary)
        }
        #else
        .sheet(isPresented: $showsTracking) {
            SeriesTrackingView(series: summary)
                .outsideTabMenu()
        }
        #endif
        .listNamePrompt($listPrompt)
        .alert(markError?.title ?? "", isPresented: Binding(get: { markError != nil }, set: { if !$0 { markError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(markError?.message ?? "")
        }
        .alert("Hide Activity?", isPresented: $asksHideActivity) {
            Button("Hide Activity") { model.setHidesActivity(true, of: series.ref) }
                .accessibilityIdentifier("series.hideActivity.confirm")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Turns off History, Stats, Continue Reading, read marks and sync for this series.")
        }
        // Apple TV only: iPhone and iPad offer Undo instead of asking.
        .alert(confirmBulk?.question ?? "", isPresented: Binding(get: { confirmBulk != nil }, set: { if !$0 { confirmBulk = nil } }),
               presenting: confirmBulk) { mark in
            Button(mark.confirm, role: .destructive) { perform(mark) }
                .accessibilityIdentifier("series.bulk.confirm")
            Button("Cancel", role: .cancel) {}
        } message: { mark in
            Text(mark.message)
        }
    }

    #if os(iOS)
    /// iPhone and iPad: a plain scroll view, not a List: inside a system
    /// List, iOS 27 adds Ask Siri to every long-press menu and lifts the
    /// whole cell, so a chapter grid shrank to fit (John, 2026-12-20). The
    /// chapter rows sit on the page with separators between them (no card)
    /// and keep their full swipe to mark read (`rowSwipe`).
    private var page: some View {
        ScrollViewReader { proxy in
            HStack(spacing: isWide ? MacSeriesMetrics.gap : FoldLine.paneGap) {
                if isSplit { column { header }.frame(width: isWide ? MacSeriesMetrics.details : nil) }
                column {
                    Color.clear.frame(height: 0).id(Self.pageTop)
                    if !isSplit { header }
                    chapterPart
                }
                // The Mac's rows light up past their text: the column cut that off.
                .safeAreaPadding(.leading, isWide ? Space.s : 0) // margin-ok: taken back on the next line
                .padding(.leading, isWide ? -Space.s : 0)
                // Not as they change: the window turns before the fold does,
                // and the old layout then shows other chapters.
                .onScrollPhaseChange { _, phase in
                    guard phase == .idle else { return }
                    let chapters = selectableChapterIDs
                    let first = chapters.first(where: visibleChapters.contains) ?? chapters.first
                    place = first == chapters.first ? Self.pageTop : first
                }
            }
            .onChange(of: isSplit) {
                // Once the new layout is there.
                if let place { Task { proxy.scrollTo(place, anchor: .top) } }
            }
            #if targetEnvironment(macCatalyst)
            // A long list opens at the chapter to read, beside the header only:
            // under it, that would go out of view.
            .onChange(of: isSplit && detail != nil, initial: true) {
                // Not once it was scrolled: a window made wider keeps its place. Nor
                // with nothing read: newest first, chapter 1 is the last row.
                guard $1, !wentToPlace, detail?.hasProgress == true, place == nil || place == Self.pageTop, let next = detail.map(shown)?.continueAction?.chapter else { return }
                wentToPlace = true
                if !next.isRead { Task { proxy.scrollTo(next.id, anchor: .center) } }
            }
            .onChange(of: goesTo) { _, chapter in
                guard let chapter else { return }
                goesTo = nil
                withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : .easeInOut(duration: 0.25)) { proxy.scrollTo(chapter, anchor: .center) }
            }
            .background {
                MacPageKeys(step: { _, _, _ in }, read: {}, clear: { _ = MacSearch.endInFront() }, selectAll: {}, delete: {}, type: typeNumber,
                            secondary: { _, _ in }, hasCovers: { false }, takesLetters: true, turns: 0)
                    .accessibilityHidden(true)
            }
            #endif
        }
        // Text with no font of its own (the author line, the location)
        // in the UI font (docs/DESIGN_GUIDE.md "Typefaces").
        .font(AppFont.ui(.body))
        .contentMargins(.bottom, Space.xl, for: .scrollContent)
        #if targetEnvironment(macCatalyst)
        // The cover and its shadow start clear of the bar.
        .contentMargins(.top, Space.xl, for: .scrollContent)
        #endif
        // Text scrolled up fades out under the bar's buttons, as the List's
        // edge effect did.
        .scrollEdgeEffectStyle(.soft, for: .top)
        .environment(\.chapterSelection, chapterSelection)
        // While selecting, a sideways slide that starts on a chapter picks
        // the chapters it passes; a slide up or down still scrolls.
        // Rows may also start on their checkbox and go up or down. (A pan
        // on the window, `SlideSelectRecognizer`.)
        .slideToSelect(chapterSelection,
            checkboxColumn: model.browsePreferences.chapterLayout(for: series.ref) == .grid ? 0 : Size.icon + Space.m)
    }

    /// An iPhone held open wide: what the series is on the left of the fold,
    /// its bookmarks and chapters on the right, each scrolling by itself. A
    /// wide Mac window splits the same way.
    private var isSplit: Bool { isWide || FoldLine.current?.isVertical == true }

    private func column<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 0) { content() }
        }
        .onScrollPhaseChange { _, phase in if phase == .interacting { openSwipeRow = nil } }
    }

    /// The bookmarks and the chapters, under the header or beside it.
    @ViewBuilder
    private var chapterPart: some View {
        if let detail {
            if !model.bookmarks(for: series.ref).isEmpty {
                Section {
                    SeriesBookmarksSection(series: series.ref, chapters: detail.chapters,
                                           focus: $focus, focusKey: { bookmarkField($0) },
                                           rightFromLast: rightFromLastBookmark(detail)) { open($0, page: $1.page, bookOffset: $1.bookOffset) }
                        .padding(.top, isSplit ? 0 : Space.l)
                        // Room for the header's 44 pt target, which
                        // reaches past the row when it's collapsed (the
                        // row's cell would cut it); the Chapters line
                        // adds nothing on top of it.
                        .padding(.bottom, Space.m)
                }
            }
            chapterSections(shown(detail), all: detail)
        } else if let errorMessage {
            Section {
                BrowseMessage(title: "Couldn't load this series", message: errorMessage,
                              systemImage: "exclamationmark.triangle") { Task { await load() } }
                    .padding(.top, Space.l)
            }
        } else {
            Section {
                ProgressView().frame(maxWidth: .infinity)
                    .padding(.top, Space.l)
            }
        }
    }

    /// The chapters the page shows, in its order, for the selection.
    private var selectableChapters: [Chapter] {
        guard let detail else { return [] }
        return shown(detail).displayChapters(newestFirst: newestFirst)
    }

    private var selectableChapterIDs: [Chapter.ID] { selectableChapters.map(\.id) }

    /// The selection's Mark as Read or Unread: done at once, with Undo, like
    /// one chapter's (`markOne`).
    func markSelected(_ chapters: [Chapter], read: Bool) {
        let changed = read ? chapters.filter { !$0.isRead } : chapters.filter { $0.isRead || $0.lastPageRead > 0 }
        guard !changed.isEmpty else { return }
        let mark = model.readMark(read ? .read : .unread, changed, of: series.ref, libraryID: summary.libraryID)
        if read { markRead(changed) } else { markUnread(changed) }
        let what = changed.count == 1 ? "the chapter" : "\(changed.count.formatted()) chapters"
        model.offerUndo("Marked \(what) \(read ? "read" : "unread")", of: [mark], then: load)
    }
    #else
    private var page: some View {
        ScrollView(.vertical) {
            // Touch: the same 16 pt between the header's parts and the
            // Chapters line, whose 44 pt row adds a little above its label.
            VStack(alignment: .leading, spacing: platformValue(tv: 50, touch: Space.l)) {
                header
                if let detail {
                    // One stack, not a Group: on Apple TV focus arriving from
                    // the buttons above lands by `lowerEntry`, which needs
                    // the bookmarks and the chapters in one region.
                    VStack(alignment: .leading, spacing: platformValue(tv: 50, touch: Space.xl)) {
                        SeriesBookmarksSection(series: series.ref, chapters: detail.chapters,
                                               focus: $focus, focusKey: { bookmarkField($0) },
                                               rightFromLast: rightFromLastBookmark(detail)) { open($0, page: $1.page, bookOffset: $1.bookOffset) }
                        chapterList(shown(detail), all: detail)
                    }
                    #if os(tvOS)
                    .modifier(FocusEntry(focus: $focus) { lowerEntry(detail, from: $0) })
                    #endif
                } else if let errorMessage {
                    BrowseMessage(title: "Couldn't load this series", message: errorMessage,
                                  systemImage: "exclamationmark.triangle") { Task { await load() } }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            }
            .tvPadding(.horizontal, 20)
            .padding(.bottom, platformValue(tv: 60, touch: Space.xl))
            #if os(tvOS)
            // Apple TV: Back from anywhere on the page but Continue scrolls
            // to the top and puts focus on Continue; Back on Continue
            // leaves the page, scrolled or not (John, 2026-12-08). A page
            // with no Continue (no chapters, or still loading) scrolls to
            // the top first, like the other pages.
            .background(ScrollViewFinder(tracker: scrollTop))
            .modifier(BackToItem(focus: $focus, item: hasContinue ? .primary : nil, action: backToContinue))
            .backScrollsToTop(enabled: !hasContinue)
            .readableButtons()
            #endif
        }
    }
    #endif

    private var synopsisMaxWidth: CGFloat {
        #if os(iOS)
        sizeClass == .compact ? .infinity : Size.readableText
        #else
        Size.readableText
        #endif
    }

    /// The grey lines under the title. Over the backdrop they are pulled
    /// 50 % toward the title color (secondary is the label at 60 %), which
    /// keeps them at text contrast on every cover tried (accent sample
    /// sheet, 24 covers).
    private var metaStyle: Color {
        SeriesBackdrop.shows(url: summary.coverURL, reduceTransparency: reduceTransparency)
            ? Color.primary.opacity(SeriesBackdropMetrics.metaOpacity) : Color.secondary
    }

    var summary: SeriesSummary {
        // Keep the summary we navigated with (it has the library id and
        // cover), but take a better title from detail when there is one.
        var s = series
        if let d = detail?.summary {
            s.title = d.title.isEmpty ? s.title : d.title
            s.coverURL = s.coverURL ?? d.coverURL
            s.libraryID = s.libraryID ?? d.libraryID
            s.unreadCount = d.unreadCount ?? s.unreadCount
        }
        return s
    }

    @ViewBuilder
    private var header: some View {
        #if os(tvOS)
        HStack(alignment: .top, spacing: 60) {
            coverButton(width: 360)
            VStack(alignment: .leading, spacing: 20) {
                titleBlock
                aboutBlock
                actions
                    .headerRow()
                    .modifier(FocusEntry(focus: $focus) { headerEntry(from: $0) })
                    .padding(.top, 10)
            }
        }
        // The section spans the page's width, so Up from the Release menu
        // (trailing end of the Chapters line, under no button) still lands
        // in the header instead of going nowhere.
        .frame(maxWidth: .infinity, alignment: .leading)
        .tvFocusSection()
        .modifier(FocusEntry(focus: $focus) { headerEntry(from: $0) })
        #else
        // iPhone, compact iPad windows: a small cover beside the title, the
        // rest full width below. Regular width: the TV layout, smaller.
        // iPhone in landscape: everything beside the small cover, Continue
        // ending on the cover's bottom line, so the description sits above
        // the floating tab bar when the page opens (stacked, it started
        // 4 pt into the tab bar's band).
        if isWide {
            VStack(alignment: .leading, spacing: Space.l) {
                cover(width: 220)
                VStack(alignment: .leading, spacing: Space.s) {
                    titleBlock
                    tagLine
                }
                actions
                synopsisBlock
            }
        } else if verticalSizeClass == .compact, !isSplit {
            let coverWidth: CGFloat = 120
            HStack(alignment: .top, spacing: Space.l) {
                cover(width: coverWidth)
                VStack(alignment: .leading, spacing: Space.s) {
                    // At least the cover's height, Continue at its foot,
                    // so their bottoms share a line; a taller title block
                    // just pushes it down. One 8 pt gap above Continue at
                    // least, not one each side of the spacer, so the
                    // demo's block fits the cover in the UI font.
                    VStack(alignment: .leading, spacing: 0) {
                        VStack(alignment: .leading, spacing: Space.s) {
                            titleBlock
                            tagLine
                        }
                        Spacer(minLength: Space.s)
                        actions
                    }
                    .frame(minHeight: coverWidth * 1.5, alignment: .top)
                    synopsisBlock
                }
                .frame(maxWidth: Size.readableText, alignment: .leading)
            }
        } else if sizeClass == .compact || isSplit {
            // The tags sit beside the cover, under the progress line; the
            // synopsis comes after the buttons, so opening it never moves
            // them.
            // At the accessibility text sizes the title goes under the
            // cover: beside it, words break in the middle.
            let head = textSize.stacksRows
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.l))
                : AnyLayout(HStackLayout(alignment: .top, spacing: Space.l))
            VStack(alignment: .leading, spacing: Space.l) {
                head {
                    cover(width: 120)
                    VStack(alignment: .leading, spacing: Space.s) {
                        titleBlock
                        tagLine
                    }
                }
                actions
                synopsisBlock
            }
        } else {
            HStack(alignment: .top, spacing: Space.xl) {
                cover(width: 220)
                VStack(alignment: .leading, spacing: Space.m) {
                    titleBlock
                    tagLine
                    actions.padding(.vertical, Space.xs)
                    synopsisBlock
                }
                // Lines stay readable on a wide iPad.
                .frame(maxWidth: Size.readableText, alignment: .leading)
            }
        }
        #endif
    }

    #if os(tvOS)
    /// The cover takes focus like any poster; a click shows it enlarged
    /// over the dimmed page (`CoverViewer`, John, 2026-11-29). Menu or
    /// Select closes it and focus comes back here.
    private func coverButton(width: CGFloat) -> some View {
        Button { showsCover = true } label: {
            PosterImage(url: summary.coverURL, server: model.client(for: series.ref), title: summary.title)
                .frame(width: width, height: width * 1.5)
                .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                .focusRing(in: RoundedRectangle(cornerRadius: Radius.cover))
        }
        .buttonStyle(.card)
        .focused($focus, equals: .cover)
        // Right goes back to where Left came from (Right alone found the
        // server line, whatever was left of the cover).
        .onMoveCommand { if $0 == .right { focus = coverReturn ?? (hasContinue ? .primary : .title) } }
        .accessibilityLabel("Cover of \(summary.title)")
        .accessibilityHint("Shows the cover larger")
        .accessibilityIdentifier("series.cover")
        .coverViewer(isPresented: $showsCover, url: summary.coverURL,
                     server: model.client(for: series.ref), title: summary.title)
    }
    #endif

    @ViewBuilder
    private func cover(width: CGFloat) -> some View {
        let image = PosterImage(url: summary.coverURL, server: model.client(for: series.ref), title: summary.title)
            .frame(width: width, height: width * 1.5)
            .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
            .shadow(radius: platformValue(tv: 20, touch: 8))
        #if os(iOS)
        // Tap for the cover enlarged over the page (John, 2026-11-29).
        Button { showsCover = true } label: { image }
            .buttonStyle(.plain)
            .accessibilityLabel("Cover")
            .accessibilityHint("Shows the cover larger")
            .accessibilityIdentifier("series.cover")
            #if targetEnvironment(macCatalyst)
            .seriesMenu(summary, title: [summary.title]) { MacReadSeries(series: summary) }
            #endif
            .coverViewer(isPresented: $showsCover, url: summary.coverURL,
                         server: model.client(for: series.ref), title: summary.title)
        #else
        image
        #endif
    }

    /// Title, authors and status, and where the series lives.
    @ViewBuilder
    private var titleBlock: some View {
        #if os(iOS)
        // Tap the title for Search in App / Search the Web (John, 2026-11-29).
        // The choices hang off the title itself, so their arrow points at
        // it (they used to hang off the whole page and point at nothing).
        // A wrapped title's frame is as wide as its longer line, so the
        // choices hang at the finger's x, like authors.
        Button { DispatchQueue.main.async { lookup = Lookup(text: summary.title, source: .title) } } label: {
            // DM Serif Display (the UI font, semibold, for a title it
            // can't draw), as the Look mockup's series page. title2, not
            // the mockup's 28 pt: beside a 120 pt cover on an iPhone the
            // larger size cut "Ember Chronicles 1" to one line. The Mac's
            // title2 is only 17 pt, and its cover leaves more room; a very
            // long one is smaller, or Continue is at the window's edge.
            // A very long title stops at three lines with "…"; the tap's
            // choices show it whole (John, 2026-12-21: the other way round
            // before). Fixed vertically so a tight proposal can't cut it
            // shorter than that.
            Text(summary.title)
                .font(AppFont.title(Platform.isMac && summary.title.count < 80 ? .title : .title2, for: summary.title))
                .multilineTextAlignment(.leading)
                .lineLimit(Platform.isMac ? nil : 3) // full-text: tap shows the whole title above Search in App
                .fixedSize(horizontal: false, vertical: true)
                .hoverFill(past: Space.xs)
        }
        .buttonStyle(.plain)
        .simultaneousGesture(SpatialTapGesture().onEnded { titleTap = $0.location })
        // Under the whole title (not the tapped line), so the choices
        // never hide its second line.
        .overlay(alignment: .bottomLeading) {
            Color.clear
                .frame(width: 1, height: 1)
                .modifier(lookupChoices(for: .title))
                .padding(.leading, max(1, titleTap?.x ?? 12))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .accessibilityHint("Search for this title")
        .accessibilityIdentifier("series.title")
        #if targetEnvironment(macCatalyst)
        .seriesMenu(summary, title: [summary.title]) { MacReadSeries(series: summary) }
        #endif
        #if targetEnvironment(macCatalyst)
        if let detail {
            MacAuthors(credits: detail.credits, rest: metaDetails(detail), show: show).foregroundStyle(metaStyle)
        }
        #else
        // No long-press menu: a menu here lifted the whole header, so the
        // description couldn't be selected. The tap shows the whole title.
        if let line = metaText {
            // The author names are links (`handleLookup`). A link inside
            // Text has no frame of its own, so the choices hang off a
            // point-sized anchor where the finger landed (the start of
            // the line when VoiceOver opens the link).
            line
                .foregroundStyle(metaStyle)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction(handler: handleLookup))
                .simultaneousGesture(SpatialTapGesture().onEnded { metaTap = $0.location })
                .overlay(alignment: .topLeading) {
                    lookupAnchor(.author, tap: metaTap, lineHeight: AppFont.uiFont(.body).lineHeight)
                }
                .accessibilityIdentifier("series.meta")
        }
        #endif
        #else
        // Click the title to search the app for it (John, 2026-11-29; no
        // web search since 2026-12-04). Plain text until it has focus.
        Button { searchInApp(summary.title) } label: {
            Text(summary.title)
                .font(AppFont.title(.title, for: summary.title))
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(LookupTextStyle())
        .focused($focus, equals: .title)
        .accessibilityHint("Search for this title")
        .accessibilityIdentifier("series.title")
        .headerRow()
        if let detail { metaLine(detail) }
        #endif
        if let server = model.state.server(series.ref.serverID),
           let location = SeriesPlacement.line(server: server.name, placement: placement) {
            // "kavita-en.home · Manga": the server and the library or
            // categories the series is in there.
            // Wraps (only after a dot) into the room beside the cover
            // instead of cutting off (John, 2026-11-29).
            // A link to that server's library page, opened on the library
            // the series is in (John, 2026-12-05). Back returns here.
            #if os(iOS)
            // Just the server, small, until tapped: the whole line on
            // every series took too much room (John, 2026-12-21).
            // The Mac has the room, and one click opens it.
            let collapsed = !Platform.isMac && !showsPlacement && location != server.name
            #else
            let collapsed = false
            #endif
            Button {
                #if os(iOS)
                if collapsed { withMotion(.smooth(duration: 0.3)) { showsPlacement = true }; return }
                #endif
                let route = ServerLibraryRoute(serverID: server.id, category: placement?.categories.first)
                if let openServerLibrary { openServerLibrary(route) } else { libraryPage = route }
            } label: {
                Label(MetaLine.wrapping(collapsed ? server.name : location), panelImage: server.kind.symbolName)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .hoverFill(past: Space.xs)
            }
            #if os(iOS)
            // In the tint, like the author links on the line above.
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .font(AppFont.ui(.footnote))
            #else
            .buttonStyle(LookupTextStyle(color: metaStyle))
            .focused($focus, equals: .location)
            #endif
            .accessibilityLabel(collapsed ? server.name : location)
            .accessibilityHint(collapsed ? "Shows the library and source" : "Opens this library")
            .accessibilityIdentifier("series.location")
            #if os(tvOS)
            .headerRow()
            #endif
        }
    }

    #if os(tvOS)
    /// Author and tag chips, then the synopsis.
    @ViewBuilder
    private var aboutBlock: some View {
        lookupChips
        synopsisBlock.headerRow()
    }
    #endif

    #if os(iOS)
    /// The genres and tags on one line: as many as fit, three at most, then
    /// "+N" for the rest (John, 2026-12-04). Each tag opens every series
    /// with it on this server.
    @ViewBuilder
    private var tagLine: some View {
        if let genres = detail?.genres, !genres.isEmpty {
            TagChips(tags: genres, collapsedLimit: SeriesPageMetrics.collapsedTags) {
                show(.genre($0, serverID: series.ref.serverID))
            }
        }
    }
    #endif

    /// Three lines, then "more" to open the rest (John, 2026-12-04; two
    /// lines before, five before that were too long and still cut off).
    @ViewBuilder
    private var synopsisBlock: some View {
        if let synopsis = detail?.synopsis.map(SeriesDetailView.plainText), !synopsis.isEmpty {
            // Callout, as ExpandableText's default `uiFont` (its text view).
            ExpandableText(text: synopsis, collapsedLines: SeriesPageMetrics.synopsisLines, identifier: "series.synopsis")
                .font(AppFont.ui(.callout))
                // On a phone it ends where the button row ends; wider
                // windows keep lines readable.
                .frame(maxWidth: synopsisMaxWidth, alignment: .leading)
        }
    }

    #if os(iOS)
    /// Pencil "Writer A" · paintbrush "Artist B" (no icons when one
    /// person did both or the server doesn't say), then `metaDetails`,
    /// with each name a link to search for them. Icons, not words:
    /// "Writer & Artist" took too much room (John, 2026-12-21). An icon
    /// stays on the line of its first name.
    private var metaText: Text? {
        guard let detail else { return nil }
        var out = AttributedString()
        var line = Text("")
        var started = false
        func flush() { line = Text("\(line)\(out)"); out = AttributedString() }
        for credit in detail.credits {
            if started { out += AttributedString(MetaLine.separator) }
            started = true
            if let role = credit.role {
                flush()
                line = Text("\(line)\(Text(Image(systemName: role.symbol)).accessibilityLabel(Text(role.title)))") // system-symbol: no Panel paintbrush; the pair stays one style
                out += AttributedString(MetaLine.noBreakSpace)
            }
            for (index, name) in credit.names.enumerated() {
                if index > 0 { out += AttributedString(", ") }
                var run = AttributedString(name)
                run.link = Self.lookupURL(name)
                out += run
            }
        }
        for part in metaDetails(detail) {
            if started { out += AttributedString(MetaLine.separator) }
            started = true
            out += AttributedString(part)
        }
        guard started else { return nil }
        flush()
        return line
    }

    private static let lookupScheme = "atoreader-lookup"

    static func lookupURL(_ text: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = lookupScheme
        parts.host = "search"
        parts.queryItems = [URLQueryItem(name: "q", value: text)]
        return parts.url
    }

    private func handleLookup(_ url: URL) -> OpenURLAction.Result {
        guard url.scheme == Self.lookupScheme,
              let text = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "q" })?.value else { return .systemAction }
        // The tap gesture and the link fire on the same touch; let the tap
        // move the anchor first so the choices open at the name.
        DispatchQueue.main.async { lookup = Lookup(text: text, source: .author) }
        return .handled
    }

    /// A point just under the tapped line, at the finger, for the choices
    /// to point at, so the arrow doesn't sit on the letters. Without a tap
    /// (VoiceOver) it is under the start of the first line.
    private func lookupAnchor(_ source: Lookup.Source, tap: CGPoint?, lineHeight: CGFloat) -> some View {
        let x = max(1, tap?.x ?? 12)
        let line = max(1, ((tap?.y ?? 0) / lineHeight).rounded(.up))
        return Color.clear
            .frame(width: 1, height: 1)
            .modifier(lookupChoices(for: source))
            .padding(.leading, x)
            .padding(.top, line * lineHeight)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// Search in App / Search the Web for a lookup from `source`, attached
    /// to the view it should point at.
    private func lookupChoices(for source: Lookup.Source) -> LookupChoices {
        LookupChoices(lookup: $lookup, source: source,
                      // On top of this page, like a tag, so Back returns
                      // here (John 2026-12-04; was the Search tab). After
                      // the popover's dismissal, which a push can't share.
                      searchInApp: { text in DispatchQueue.main.async { show(.search(text)) } },
                      searchWeb: { if let url = Self.webSearchURL($0) { openURL(url) } })
    }

    #endif

    /// A web search for a title or author, in the default browser (iPhone
    /// and iPad; Apple TV searches the app only).
    static func webSearchURL(_ text: String) -> URL? {
        var parts = URLComponents(string: "https://www.google.com/search")
        parts?.queryItems = [URLQueryItem(name: "q", value: text)]
        return parts?.url
    }

    /// Opens a tag's series or a search's results on top of this page.
    func show(_ next: SeriesQuery) {
        if let openSeriesQuery { openSeriesQuery(next) } else { query = next }
    }

    #if os(tvOS)
    /// "Demo Author · Completed · 2 of 8 read", the same line as on iPhone
    /// and iPad: each author name is text in the link color that takes
    /// focus like the title, and a click shows their series in this app
    /// (John, 2026-12-04: not a chip, and no web search). Each part is its
    /// own piece with the dots `Space.xs` either side (a word space, as on
    /// the server line below), so every gap matches and a focused name's
    /// platter (`Space.xs` past it) stays clear of the dot after it.
    @ViewBuilder
    private func metaLine(_ detail: SeriesDetail) -> some View {
        let credits = detail.credits
        let parts = metaDetails(detail)
        if !credits.isEmpty || !parts.isEmpty {
            FlowLayout(spacing: 0, lineSpacing: 0) {
                ForEach(Array(credits.enumerated()), id: \.offset) { group, credit in
                    if group > 0 { metaDot.padding(.leading, Space.xxs) }
                    // Pencil, paintbrush: icons before the names.
                    if let role = credit.role {
                        Image(systemName: role.symbol) // system-symbol: no Panel paintbrush; the pair stays one style
                            .foregroundStyle(metaStyle)
                            .frame(minHeight: Size.minTarget)
                            .padding(.trailing, Space.xs)
                            .accessibilityHidden(true) // each name's button says its role
                    }
                    ForEach(Array(credit.names.enumerated()), id: \.offset) { index, name in
                        // The comma rides inside the name's button, so the
                        // platter never covers it half-way.
                        Button { searchInApp(name) } label: {
                            Text(index < credit.names.count - 1 ? name + ", " : name)
                        }
                        .buttonStyle(LookupTextStyle(color: .accentColor, inline: true))
                        .focused($focus, equals: .author("\(group) \(name)"))
                        .accessibilityLabel(credit.role.map { "\($0.title) \(name)" } ?? name)
                        .accessibilityHint("Shows this author's series")
                        .accessibilityIdentifier("series.author.\(name)")
                    }
                }
                if !parts.isEmpty {
                    HStack(spacing: 0) {
                        ForEach(Array(parts.enumerated()), id: \.offset) { index, part in
                            if index > 0 || !credits.isEmpty {
                                // `Space.xxs` more after a name, so its
                                // focus platter doesn't touch the dot.
                                metaDot.padding(.leading, index == 0 ? Space.xxs : 0)
                            }
                            metaText(part)
                        }
                    }
                    // VoiceOver and tests read the details as one line.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(MetaLine.join(parts))
                    .accessibilityAddTraits(.isStaticText)
                    .accessibilityIdentifier("series.meta")
                }
            }
            .headerRow()
        }
    }

    /// The dot between parts of the author line.
    private var metaDot: some View {
        metaText("·")
            .padding(.horizontal, Space.xs)
    }

    /// Plain text on the author line, as tall as the author buttons so the
    /// line shares one center.
    private func metaText(_ text: String) -> some View {
        Text(text)
            .foregroundStyle(metaStyle)
            .lineLimit(1) // full-text: fixed label (status, counts and dots; authors are their own buttons)
            .frame(minHeight: Size.minTarget)
    }

    /// Genres and tags, as focusable chips; each opens every series with it
    /// on this server.
    @ViewBuilder
    private var lookupChips: some View {
        if let detail {
            let chips = detail.genres.map { LookupChip(text: $0) }
            if !chips.isEmpty {
                TagChips(chips: chips.reduce(into: [LookupChip]()) { if !$0.contains($1) { $0.append($1) } },
                         collapsedTagLimit: SeriesPageMetrics.collapsedTags,
                         focus: $focus, focusKey: { Field.chip($0.id) }) { chip in
                    show(.genre(chip.text, serverID: series.ref.serverID))
                }
            }
        }
    }

    /// A title's or author's results, on top of this page, so Back comes
    /// back here with focus where it was (John, 2026-12-01: the Search
    /// tab's Back closed the app).
    private func searchInApp(_ text: String) {
        show(.search(text))
    }
    #endif

    /// Status, format and how much is read, each kept whole when wrapping.
    private func metaDetails(_ detail: SeriesDetail) -> [String] {
        var parts: [String] = []
        if let status = detail.status, !status.isEmpty { parts.append(MetaLine.whole(status)) }
        if let format = (detail.summary.format ?? series.format), format != .images { parts.append(MetaLine.whole(format.displayName)) }
        // "17 of 1242 read (1%)": the percentage sits with the count it
        // describes (John, 2026-11-29), when Show Percentage Read is on.
        // With one release picked, counts its chapters (gaps filled).
        let shown = shown(detail)
        var read = "\(shown.readCount.formatted()) of \(shown.chapters.count.formatted()) read"
        if model.browsePreferences.showsProgressPercent,
           let percent = PosterBadges.readPercent(detail: detail, summary: series) {
            read += " (\(percent))"
        }
        parts.append(MetaLine.whole(read))
        return parts
    }

    @ViewBuilder
    private var actions: some View {
        #if os(tvOS)
        // One under the other at the large text sizes, so no name is cut.
        let row = textSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 30)) : AnyLayout(HStackLayout(spacing: 30))
        row {
            continueButton
            favoriteButton
            moreMenu
        }
        #else
        // Touch: Continue, with the round download button beside it, like
        // Apple Music (John, 2026-12-04). Continue takes the rest of the
        // line on a phone. Favorite and "…" are in the top bar, the chapter
        // order on the Chapters line.
        HStack(spacing: Space.m) {
            continueButton
                .buttonStyle(SeriesPrimaryButtonStyle())
            if let detail, let downloads = model.downloads, downloads.canDownload, !isBooks {
                downloadButton(detail, downloads: downloads)
            }
        }
        #endif
    }

    @ViewBuilder
    private var continueButton: some View {
        if let action = detail.map(shown)?.continueAction {
            Button {
                open(action.chapter, continues: !action.chapter.isRead) // Read Again starts over
            } label: {
                Group {
                    if Platform.isMac {
                        // Too narrow: the chapter matters, not the word before it.
                        ViewThatFits(in: .horizontal) {
                            Label(action.label, panelImage: "play.fill")
                            Label(action.chapter.title, panelImage: "play.fill")
                        }
                        .help(action.label)
                    } else {
                        Label(action.label, panelImage: "play.fill")
                    }
                }
                    .rowLines()
                    #if os(iOS)
                    .frame(maxWidth: sizeClass == .compact || isSplit ? .infinity : nil)
                    #endif
            }
            .focused($focus, equals: .primary)
            #if os(tvOS)
            // Left is the cover, even when the tags above wrap and push
            // Continue below the cover's bottom edge (John, 2026-12-08).
            .onMoveCommand { if $0 == .left { focus = .cover } }
            #endif
            .onPlayButton { open(action.chapter) }
            #if os(iOS)
            // Offline, Continue opens only a chapter on the device.
            .disabled(model.downloads.map { $0.isShowingSavedCopy(series.ref) && !$0.isReadableOffline(action.chapter) } ?? false)
            #endif
            .accessibilityIdentifier("series.continue")
        }
    }

    #if targetEnvironment(macCatalyst)
    @State private var macActions = MacSeriesActions()

    private var macShown: MacSeriesActions.Shown {
        var shown = MacSeriesActions.Shown(count: 1, selected: [summary], isOnPage: true, isFavorite: model.isFavorite(series.ref),
                                           hasDownloads: model.downloads?.entries(of: series.ref).isEmpty == false)
        guard let detail else { return shown }
        shown.isRead = detail.chapters.allSatisfy(\.isRead)
        shown.canMark = !detail.chapters.isEmpty
        if let downloads = model.downloads, downloads.canDownload, !isBooks, !downloads.isShowingSavedCopy(series.ref) {
            shown.canDownload = detail.chapters.contains { !downloads.rowState(for: $0).isOnDevice }
            shown.hasNext = SeriesDownloadState.nextChoice.chapters(in: detail).allSatisfy { downloads.rowState(for: $0).isOnDevice }
        }
        return shown
    }
    #endif

    private func markSeriesRead(_ detail: SeriesDetail) {
        bulk(.read(detail.chapters.filter { !$0.isRead }, previous: false))
    }

    private func markSeriesUnread(_ detail: SeriesDetail) {
        bulk(.seriesUnread(hadProgress: detail.chapters.filter { $0.isRead || $0.lastPageRead > 0 }))
    }

    private var favoriteButton: some View {
        let favorite = model.isFavorite(series.ref)
        return Button {
            model.toggleFavorite(summary)
        } label: {
            Label(favorite ? "Favorited" : "Favorite", panelImage: favorite ? "heart.fill" : "heart")
        }
        #if os(tvOS)
        .focused($focus, equals: .favorite)
        #endif
        .accessibilityIdentifier("series.favorite")
        .accessibilityValue(favorite ? "on" : "off")
    }

    /// Chapters newest first unless the profile's Chapter Order says oldest
    /// first (Customize Home > Series Pages; John, 2026-12-14), or the sort
    /// arrow flipped it on this page.
    private var newestFirst: Bool {
        newestFirstOverride
            ?? !(model.browsePreferences.chaptersOldestFirst || UITestingSeed.chaptersStartOldestFirst)
    }

    #if os(iOS)
    /// A square around an icon of the Chapters line, not its whole height.
    private static let iconFill = EdgeInsets(top: Space.s, leading: 0, bottom: Space.s, trailing: 0)
    #endif

    /// The chapter order, at the trailing end of the Chapters line, its
    /// glyph over the rows' download marks: one tap flips it, no menu
    /// (John, 2026-12-14). It looks and sits like the Chapter Layout switch
    /// beside it, on Apple TV too (John, 2026-12-16).
    @ViewBuilder
    private var sortArrow: some View {
        if let detail, detail.chapters.count > 1 {
            Button {
                newestFirstOverride = !newestFirst
            } label: {
                #if os(tvOS)
                Image(panelName: "arrow.up.arrow.down")
                    .font(AppFont.ui(.body, weight: .semibold))
                #else
                Image(panelName: "arrow.up.arrow.down")
                    .font(AppFont.ui(.callout, weight: .semibold))
                    .iconColumn()
                    .frame(minHeight: Size.minTarget)
                    .contentShape(Rectangle())
                    .hoverFill(edge: Self.iconFill)
                #endif
            }
            #if os(tvOS)
            .focused($focus, equals: .sort)
            .onMoveCommand { chapterLineMove($0, from: .sort) }
            #else
            .buttonStyle(.borderless)
            #endif
            .accessibilityLabel("Chapter Order")
            .accessibilityValue(newestFirst ? "Newest First" : "Oldest First")
            .accessibilityHint(newestFirst ? "Lists the oldest chapters first" : "Lists the newest chapters first")
            .accessibilityIdentifier("series.sort")
        }
    }

    @ViewBuilder
    private var moreMenu: some View {
        // On the Mac in its place from the start, not once the page is in.
        if Platform.isMac || detail != nil {
            Menu {
                if let detail {
                    // The series long-press menu's order (docs/CONTROLS.md):
                    // Add to List, then the whole-series marks.
                    AddToListMenu(series: summary, prompt: $listPrompt) // series-menu-ok: page menu, same order
                    Button {
                        markSeriesRead(detail)
                    } label: {
                        Label("Mark Series as Read", panelImage: "checkmark.circle") // series-menu-ok: the series page "…" menu
                    }
                    .disabled(detail.chapters.allSatisfy(\.isRead))
                    .accessibilityIdentifier("series.more.read")
                    Button {
                        markSeriesUnread(detail)
                    } label: {
                        Label("Mark Series as Unread", panelImage: "circle") // series-menu-ok: the series page "…" menu
                    }
                    .disabled(!detail.hasProgress)
                    .accessibilityIdentifier("series.more.unread")
                    if !model.isGuest { rateMenu }
                    let hidesActivity = model.hidesActivity(of: series.ref)
                    // Not when nothing here is kept anyway: a guest, or a Not
                    // Tracked library.
                    if !model.isGuest, !model.state.isUntracked(summary) {
                        // Turning it on says first what it stops.
                        Toggle(isOn: Binding(get: { hidesActivity }, set: { hides in
                            if hides { asksHideActivity = true } else { model.setHidesActivity(false, of: series.ref) }
                        })) {
                            Label("Hide Activity", panelImage: "eye.slash")
                        }
                        .accessibilityIdentifier("series.more.hideActivity")
                    }
                    // Only with a tracker signed in (docs/TRACKERS.md).
                    if model.showsTrackers && model.hasActiveTracker && !hidesActivity {
                        Button {
                            showsTracking = true
                        } label: {
                            Label("Tracking", panelImage: "chart.line.uptrend.xyaxis")
                        }
                        .accessibilityIdentifier("series.more.tracking")
                    }
                    #if os(iOS)
                    SeriesWordsMenuItem(series: series.ref)
                    #endif
                    groupByVolumeSection(detail)
                }
            } label: {
                Label("More", panelImage: "ellipsis")
            }
            .disabled(detail == nil)
            #if os(tvOS)
            .focused($focus, equals: .more)
            #endif
            // Apple TV: a menu's own label doesn't reach VoiceOver.
            .accessibilityLabel("More")
            .accessibilityIdentifier("series.more")
        }
    }

    /// One to five stars, for Your Ratings on Stats.
    private var rateMenu: some View {
        let stars = model.rating(of: series.ref)
        return Menu {
            Picker("Rate", selection: Binding(get: { stars ?? 0 },
                                              set: { model.setRating($0 == 0 ? nil : $0, of: summary) })) {
                ForEach(SeriesRating.choices.reversed(), id: \.self) { Text(SeriesRating.title($0)).tag($0) }
                Text("No Rating").tag(0)
            }
            .pickerStyle(.inline)
        } label: {
            Label(stars.map { "Rated \(SeriesRating.title($0))" } ?? "Rate", panelImage: stars == nil ? "star" : "star.fill")
        }
        .accessibilityIdentifier("series.more.rate")
    }

    /// The detail as the page shows it: only the picked release's chapters
    /// (docs/RELEASE_GROUPS.md), or all of them.
    func shown(_ detail: SeriesDetail) -> SeriesDetail {
        detail.filtered(by: model.releaseChoice(for: series.ref))
    }

    /// Release: All Releases or one group's, with Fill Gaps from Other
    /// Releases. Only on a series with chapters from two or more groups.
    @ViewBuilder
    private func releaseMenu(_ detail: SeriesDetail) -> some View {
        let groups = detail.releaseGroups
        if !groups.isEmpty {
            let ref = series.ref
            let picked = ReleaseGroups.resolved(model.releaseChoice(for: ref), in: detail.chapters).group
            let fill = model.fillsReleaseGaps(for: ref)
            Menu {
                Picker("Release", selection: Binding(
                    get: { picked ?? "" },
                    set: { model.setReleaseGroup($0.isEmpty ? nil : $0, for: ref) })) {
                    Text("All Releases (\(detail.chapters.count))").tag("")
                    ForEach(groups) { group in
                        Text(group.menuTitle).tag(group.name)
                    }
                }
                .pickerStyle(.inline)
                .accessibilityIdentifier("series.release.picker")
                Section {
                    Toggle(isOn: Binding(get: { fill.value }, set: { model.setFillsReleaseGaps($0, for: ref) })) {
                        Text("Fill Gaps from Other Releases")
                        Text(fill.isOverride ? (fill.value ? "On" : "Off") : "Default (\(fill.profileDefault ? "On" : "Off"))")
                    }
                    .disabled(picked == nil)
                    .accessibilityIdentifier("series.release.fillGaps")
                    if fill.isOverride {
                        Button {
                            model.setFillsReleaseGaps(nil, for: ref)
                        } label: {
                            Label("Reset Fill Gaps", panelImage: "arrow.uturn.backward")
                        }
                        .accessibilityIdentifier("series.release.fillGaps.reset")
                    }
                }
            } label: {
                #if os(tvOS)
                // Its whole name: a cut-off "All Releas…" read as broken.
                Label(picked ?? "All Releases", panelImage: "person.2")
                    .lineLimit(1) // full-text: menu lists it
                    .fixedSize()
                #else
                // A quiet control on the Chapters header line: the group
                // name (truncated) and the up-down chevrons of a menu.
                HStack(spacing: Space.xxs) {
                    Text(picked ?? "All Releases")
                        .lineLimit(1) // full-text: menu lists it
                        .truncationMode(.tail) // full-text: menu lists it
                    Image(panelName: "chevron.up.chevron.down")
                        .imageScale(.small)
                }
                .font(AppFont.ui(.callout, weight: .semibold))
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
                #endif
            }
            #if os(tvOS)
            .focused($focus, equals: .release)
            .onMoveCommand { chapterLineMove($0, from: .release) }
            #elseif targetEnvironment(macCatalyst)
            .buttonStyle(.plain) // As in `MenuValueRow`.
            .foregroundStyle(.tint)
            #endif
            .accessibilityLabel("Release")
            .accessibilityValue(picked ?? "All Releases")
            .accessibilityIdentifier("series.release")
        }
    }

    #if os(iOS)
    /// The Chapters line, then the chapters: one run of rows, a run per
    /// volume under its header (Group by Volume), or a grid of covers.
    @ViewBuilder
    private func chapterSections(_ detail: SeriesDetail, all: SeriesDetail) -> some View {
        if detail.chapters.isEmpty {
            Section {
                BrowseMessage(title: "No chapters", message: "This series has no chapters on the server yet.",
                              systemImage: "doc")
                    .padding(.top, Space.xl)
            }
        } else {
            let chapters = detail.displayChapters(newestFirst: newestFirst)
            let showsGroups = all.showsChapterGroups
            let showsGrid = model.browsePreferences.chapterLayout(for: series.ref) == .grid
            Section {
                VStack(alignment: .leading, spacing: Space.xs) {
                    // Release sits at the header's trailing end, its text
                    // on the page margin like the header's.
                    ValueRowStack {
                        RowCardHeader("Chapters")
                            // Room of its own, for text taller than the buttons.
                            .padding(.vertical, Space.m)
                        Spacer(minLength: 0)
                        HStack(spacing: Space.m) {
                            #if targetEnvironment(macCatalyst)
                            if let next = detail.continueAction?.chapter { MacGoToChapter(chapter: next, onScreen: $visibleChapters) { goesTo = next.id } }
                            #endif
                            releaseMenu(all)
                            chapterLayoutSwitch
                            sortArrow
                        }
                        .padding(textSize.stacksRows ? .leading : .trailing, RowCardMetrics.inset)
                    }
                    if let downloads = model.downloads {
                        SeriesDownloadsLine(summary: downloads.summaryLine(for: series.ref),
                                            isOffline: downloads.isShowingSavedCopy(series.ref))
                    }
                }
                // With the title's own 12 pt it is `Space.l` under the
                // header, as Bookmarks is. Beside the header, its title starts
                // level with the cover, as Bookmarks does.
                .padding(.top, !model.bookmarks(for: series.ref).isEmpty ? 0 : isSplit ? -Space.m : Space.xs)
                .padding(.bottom, Space.s)
            }
            if let sections = volumeSections(chapters) {
                // Group by Volume: each volume's rows under its header.
                ForEach(sections) { section in
                    Section {
                        VolumeHeader(section: section, isFirst: section.id == sections.first?.id,
                                     markRead: { bulk(.volume(section, read: true)) },
                                     markUnread: { bulk(.volume(section, read: false)) })
                    }
                    chapterCard(section.chapters, detail: detail, showsGroups: showsGroups, showsGrid: showsGrid)
                }
            } else {
                chapterCard(chapters, detail: detail, showsGroups: showsGroups, showsGrid: showsGrid)
            }
        }
    }

    /// The chapter rows, straight on the page, or their grid of covers.
    @ViewBuilder
    private func chapterCard(_ chapters: [Chapter], detail: SeriesDetail, showsGroups: Bool, showsGrid: Bool) -> some View {
        if showsGrid {
            chapterGrid(chapters, detail: detail)
        } else {
            let upToFirstUnread = detail.chapterIDsUpToFirstUnread
            Section {
                ForEach(chapters) { chapter in
                    chapterRow(chapter, detail: detail, showsGroups: showsGroups,
                               hasUnreadBefore: !upToFirstUnread.contains(chapter.id))
                        // Lines between rows, from the title to the margin.
                        .cardRow(last: chapter.id == chapters.last?.id, separatorLeading: Size.icon + Space.m)
                        .modifier(NotesOnScreen(id: chapter.id, ids: $visibleChapters))
                }
            }
        }
    }
    #else
    @ViewBuilder
    private func chapterList(_ detail: SeriesDetail, all: SeriesDetail) -> some View {
        if detail.chapters.isEmpty {
            BrowseMessage(title: "No chapters", message: "This series has no chapters on the server yet.",
                          systemImage: "doc")
        } else {
            let chapters = detail.displayChapters(newestFirst: newestFirst)
            LazyVStack(alignment: .leading, spacing: 12) {
                // Release at the header's trailing end, as on iPhone and
                // iPad: in the button row it squeezed "Start Reading".
                HStack(alignment: .center, spacing: Space.m) {
                    RowCardHeader("Chapters")
                    Spacer(minLength: 0)
                    releaseMenu(all)
                    chapterLayoutSwitch
                    sortArrow
                }
                // Its own row for focus, page wide: Up from any chapter
                // row or grid tile and Down from the row above stop here
                // (the grid's tiles went past it to Continue).
                .tvFocusSection()
                #if os(tvOS)
                // From the bookmarks or the cover: its first button, not
                // the one tvOS remembers.
                .modifier(FocusEntry(focus: $focus) { chapterLineEntry(all, from: $0) })
                #endif
                let showsGroups = all.showsChapterGroups
                let showsGrid = model.browsePreferences.chapterLayout(for: series.ref) == .grid
                if let sections = volumeSections(chapters) {
                    // Group by Volume: the volume's header, then its chapters.
                    ForEach(sections) { section in
                        VolumeHeader(section: section, isFirst: section.id == sections.first?.id,
                                     markRead: { bulk(.volume(section, read: true)) },
                                     markUnread: { bulk(.volume(section, read: false)) })
                        chapterBlock(section.chapters, grid: showsGrid, detail: detail, showsGroups: showsGroups)
                    }
                } else {
                    chapterBlock(chapters, grid: showsGrid, detail: detail, showsGroups: showsGroups)
                }
            }
            .tvFocusSection()
            #if os(tvOS)
            .background(ChapterHoldCatchers(state: chapterHold,
                                            chapters: volumeSections(chapters)?.flatMap(\.chapters) ?? chapters,
                                            focus: $chapterFocus))
            #endif
        }
    }
    #endif

    /// A run of chapters in the series' Chapter Layout: a grid of covers or
    /// rows on one card.
    @ViewBuilder
    private func chapterBlock(_ chapters: [Chapter], grid: Bool, detail: SeriesDetail,
                              showsGroups: Bool) -> some View {
        if grid {
            chapterGrid(chapters, detail: detail)
        } else {
            let upToFirstUnread = detail.chapterIDsUpToFirstUnread
            ForEach(chapters) { chapter in
                chapterRow(chapter, detail: detail, showsGroups: showsGroups,
                           hasUnreadBefore: !upToFirstUnread.contains(chapter.id))
            }
        }
    }

    /// The chapters as a grid of their covers (`ChapterGrid`).
    private func chapterGrid(_ chapters: [Chapter], detail: SeriesDetail) -> some View {
        let server = model.client(for: series.ref)
        let blurred = model.isBlurred(summary)
        let upToFirstUnread = detail.chapterIDsUpToFirstUnread
        return ChapterGrid(chapters: chapters) { chapter in
            ChapterTile(chapter: chapter, seriesTitle: summary.title, server: server, blurred: blurred,
                        open: { click(chapter) },
                        menu: ChapterMenuItems(chapter: chapter, hasUnreadBefore: !upToFirstUnread.contains(chapter.id),
                                               markRead: { markOne(chapter, read: true) },
                                               markUnread: { markOne(chapter, read: false) },
                                               markPreviousRead: { bulk(.read(detail.chapters(before: chapter).filter { !$0.isRead }, previous: true)) },
                                               prefix: "chapter.menu",
                                               select: selectAction(chapter), read: { open(chapter) }))
                #if os(iOS)
                .environment(\.chapterDownload, downloadContext(chapter, detail: detail))
                .selectable(in: chapterSelection, item: chapter, label: chapter.title,
                            identifier: "chapter.\(chapter.id)")
                .modifier(NotesOnScreen(id: chapter.id, ids: $visibleChapters))
                #endif
        }
        #if os(iOS)
        // Tiles line up with the Chapters and volume headers' text, which
        // sit on the row card's inset.
        .padding(.horizontal, RowCardMetrics.inset)
        #endif
    }

    /// Chapter Layout, at the trailing end of the Chapters line: rows or a
    /// grid of covers. A series remembers a layout that differs from the
    /// default (Settings > Customize Home > Series Pages); switching back
    /// to the default forgets it. The icon shows the layout a tap switches
    /// to, as on See All.
    private var chapterLayoutSwitch: some View {
        let ref = series.ref
        let layout = model.browsePreferences.chapterLayout(for: ref)
        let next: HomeGridLayout = layout == .grid ? .list : .grid
        return Button {
            model.updateBrowse { $0.setChapterLayout(next, for: ref) }
        } label: {
            #if os(tvOS)
            Image(panelName: next.symbolName)
                .font(AppFont.ui(.body, weight: .semibold))
            #else
            Image(panelName: next.symbolName)
                .font(AppFont.ui(.callout, weight: .semibold))
                .iconColumn()
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(edge: Self.iconFill)
            #endif
        }
        #if os(iOS)
        .buttonStyle(.borderless)
        #else
        .focused($focus, equals: .layout)
        .onMoveCommand { chapterLineMove($0, from: .layout) }
        #endif
        .accessibilityLabel("Show Chapters as \(next.title)")
        .accessibilityValue(layout.title)
        .accessibilityIdentifier("series.chapterLayout")
    }

    /// On the Mac a click with ⌘ or ⇧ picks.
    private func click(_ chapter: Chapter) {
        #if targetEnvironment(macCatalyst)
        if chapterSelection.takes(chapter.id) { return }
        #endif
        open(chapter)
    }

    private func chapterRow(_ chapter: Chapter, detail: SeriesDetail, showsGroups: Bool,
                            hasUnreadBefore: Bool) -> some View {
        let row = ChapterRow(chapter: chapter, seriesTitle: summary.title, group: showsGroups ? ReleaseGroups.name(of: chapter) : nil,
                             hasUnreadBefore: hasUnreadBefore,
                             open: { click(chapter) }, read: { open(chapter) },
                             markRead: { markOne(chapter, read: true) },
                             markUnread: { markOne(chapter, read: false) },
                             markPreviousRead: { bulk(.read(detail.chapters(before: chapter).filter { !$0.isRead }, previous: true)) },
                             listFocus: $chapterFocus)
        #if os(iOS)
        let picked = chapterSelection.isSelected(chapter.id)
        let read = chapter.readState == .read
        return row
            .environment(\.chapterDownload, downloadContext(chapter, detail: detail))
            // While selecting, a tap picks the chapter (`selectable`).
            .selectable(in: chapterSelection, item: chapter, label: chapter.title,
                        identifier: "chapter.\(chapter.id)")
            // Swipe right all the way: Mark as Read, or Mark as Unread on a
            // read chapter (John, 2026-12-13), like Mail's read swipe. None
            // while selecting: a slide picks chapters then.
            .rowSwipe(read ? "Mark as Unread" : "Mark as Read", symbol: read ? "circle" : "checkmark.circle",
                      identifier: read ? "chapter.swipe.unread" : "chapter.swipe.read",
                      enabled: !chapterSelection.isActive,
                      id: chapter.id, openRow: $openSwipeRow) { markOne(chapter, read: !read) }
            // Rows on the page, no card (John, 2026-12-20: like Apple Music).
            // A picked row's tint reaches past the margin, so the checkbox
            // and download glyph sit inside it, not on its edge.
            .background((picked ? AppColor.selection : Color.clear).padding(.horizontal, -Space.s))
        #else
        return row
        #endif
    }

    /// The chapters cut into volumes when Group by Volume is on for the
    /// series and its files carry volumes; nil for one list.
    private func volumeSections(_ chapters: [Chapter]) -> [VolumeSection]? {
        guard model.browsePreferences.groupsByVolume(for: series.ref).isOn else { return nil } // rows-above-ok: its switch is in the … menu in the top bar, above the chapter list
        return VolumeSections.sections(chapters)
    }

    /// Group by Volume in the series menu: the series' own choice or the
    /// default (Settings > Customize Home > Series Pages), with a reset
    /// once it has its own. Only on a series whose files carry volumes.
    @ViewBuilder
    private func groupByVolumeSection(_ detail: SeriesDetail) -> some View {
        if VolumeSections.applies(to: detail.chapters) {
            let ref = series.ref
            let choice = model.browsePreferences.groupsByVolume(for: ref)
            Section {
                Toggle(isOn: Binding(get: { choice.isOn },
                                     set: { value in model.updateBrowse { $0.setGroupsByVolume(value, for: ref) } })) {
                    Text("Group by Volume")
                    Text(choice.detail)
                }
                .accessibilityIdentifier("series.more.groupByVolume")
                if choice.isOverride {
                    Button {
                        model.updateBrowse { $0.setGroupsByVolume(nil, for: ref) }
                    } label: {
                        Label("Reset Group by Volume", panelImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier("series.more.groupByVolume.reset")
                }
            }
        }
    }

    #if os(iOS)
    /// What the row needs for its download control.
    func downloadContext(_ chapter: Chapter, detail: SeriesDetail) -> ChapterDownloadContext? {
        guard let downloads = model.downloads else { return nil }
        let offline = downloads.isShowingSavedCopy(series.ref)
        // Books download as one file, from servers that hand them out. A
        // book in Books is already on the device.
        let canDownload = downloads.canDownload && !isBooks
            && (!(chapter.format?.isText ?? false) || model.offersBookFiles(series.ref))
        let title = series.title
        return ChapterDownloadContext(
            state: downloads.rowState(for: chapter),
            canDownload: canDownload && !offline,
            // Offline only chapters on the device (downloaded or in the
            // Look-Ahead Cache) open.
            isAvailable: !offline || downloads.isReadableOffline(chapter),
            download: { downloads.download([chapter], of: detail) },
            delete: { if downloads.rowState(for: chapter) == .downloaded { downloadToDelete = chapter } else { downloads.delete([chapter]) } },
            retry: { downloads.retry(chapter) },
            shareBook: model.offersBookShare(chapter) ? { bookShare = model.bookShare(chapter, seriesTitle: title) } : nil,
            deleteBook: isBooks ? { bookToDelete = chapter } : nil)
    }

    /// The series is in Books (`BooksLibrary`): its books are files the app
    /// copied in, so there's nothing to download and Delete Book removes one.
    var isBooks: Bool { BooksLibrary.isBooks(series.ref.serverID) }

    /// Delete Book, confirmed: the copy goes, and the page closes when its
    /// series went with it.
    private func deleteBook(_ chapter: Chapter) {
        do {
            if try model.deleteBook(chapter) {
                #if targetEnvironment(macCatalyst)
                // Beside the covers the page is the covers': it stays.
                if let panel { return panel.selection.clear() }
                #endif
                dismiss()
            } else {
                Task { await load() }
            }
        } catch {
            bookDeleteError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    private var deleteDownloadsTitle: String {
        let n = model.downloads?.entries(of: series.ref).count ?? 0
        return n == 1 ? "Delete 1 downloaded chapter?" : "Delete \(n) downloaded chapters?"
    }

    /// The round download button beside Continue. A tap always opens the
    /// choices: nothing downloads until one is picked (John, 2026-12-14).
    /// The glyph shows the state: an arrow, progress, or a check.
    @ViewBuilder
    private func downloadButton(_ detail: SeriesDetail, downloads: DownloadManager) -> some View {
        let offline = downloads.isShowingSavedCopy(series.ref)
        let offersBooks = model.offersBookFiles(series.ref)
        let state = SeriesDownloadState(detail: detail, offline: offline,
                                        downloadable: { !($0.format?.isText ?? false) || offersBooks },
                                        rowState: downloads.rowState(for:))
        Menu {
            downloadMenuItems(detail, downloads: downloads, offline: offline)
        } label: {
            SeriesDownloadGlyph(state: state)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Download")
        .accessibilityValue(state.accessibilityValue)
        .accessibilityHint("Shows the download choices")
        .accessibilityIdentifier("series.download")
    }

    /// Next 5 / Next 10 Unread, Unread, All, Auto-Download New Chapters on
    /// a favorite (in view, not in the submenu: John, 2026-12-21), Download
    /// Settings (the series' own settings, one submenu so the menu fits on a
    /// phone without scrolling; John, 2026-12-14), and Delete Downloads.
    @ViewBuilder
    func downloadMenuItems(_ detail: SeriesDetail, downloads: DownloadManager, offline: Bool) -> some View {
        Section {
            ForEach(DownloadChoice.menu, id: \.self) { choice in
                let picked = choice.chapters(in: detail)
                Button {
                    downloads.download(choice, of: detail)
                } label: {
                    Label(choice.title, panelImage: "arrow.down.circle")
                }
                .disabled(offline || picked.allSatisfy { downloads.rowState(for: $0).isOnDevice })
                .accessibilityIdentifier("series.download.\(Self.identifier(choice))")
            }
        }
        let favorite = model.isFavorite(series.ref)
        if favorite {
            Section { autoDownloadNewMenu(detail) }
        }
        Section {
            Menu {
                removeAfterReadingMenu
                keepNextUnreadMenu(detail)
                if !favorite { autoDownloadNewMenu(detail) }
            } label: {
                Label("Download Settings", panelImage: "gearshape")
            }
            .accessibilityIdentifier("series.download.settings")
        }
        Section {
            Button(role: .destructive) {
                confirmsDeleteDownloads = true
            } label: {
                Label("Delete Downloads", panelImage: "trash")
            }
            .disabled(downloads.entries(of: series.ref).isEmpty)
            .accessibilityIdentifier("series.download.delete")
        }
    }

    /// "Remove After Reading: Default (Off)": the series' own choice or
    /// the profile default, with Reset to Default once it has its own.
    @ViewBuilder
    private var removeAfterReadingMenu: some View {
        let choice = model.removeAfterReading(for: series.ref)
        let ref = series.ref
        // A menu-style picker: a submenu whose title has the current value
        // under it ("Default (Off)").
        Picker(selection: Binding(get: { choice.isOverride ? Optional(choice.value) : nil },
                                  set: { model.setRemoveAfterReading($0, for: ref) })) {
            Text("Default (\(choice.profileDefault.title))").tag(RemoveAfterReading?.none)
            ForEach(RemoveAfterReading.allCases) { value in
                Text(value.title).tag(Optional(value))
            }
        } label: {
            Image(panelName: "clock.arrow.circlepath")
            Text("Remove After Reading")
            Text(choice.isOverride ? choice.value.title : "Default (\(choice.profileDefault.title))")
        }
        .pickerStyle(.menu)
        .accessibilityLabel(choice.menuTitle)
        .accessibilityIdentifier("series.download.removeAfterReading")
        if choice.isOverride {
            Button {
                model.setRemoveAfterReading(nil, for: ref)
            } label: {
                Label("Reset Remove After Reading", panelImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("series.download.removeAfterReading.reset")
        }
    }

    /// "Keep Next Chapters Downloaded / Default (Off)": how many unread chapters this
    /// series keeps on the device, with Reset to Default once it has its own.
    @ViewBuilder
    private func keepNextUnreadMenu(_ detail: SeriesDetail) -> some View {
        let choice = model.keepNextUnread(for: series.ref)
        let ref = series.ref
        Picker(selection: Binding(get: { choice.isOverride ? Optional(choice.value) : nil },
                                  set: { model.setKeepNextUnread($0, for: ref, detail: detail) })) {
            Text("Default (\(KeepNextUnread.title(choice.profileDefault)))").tag(Int?.none)
            ForEach(KeepNextUnread.choices, id: \.self) { count in
                Text(KeepNextUnread.title(count)).tag(Optional(count))
            }
        } label: {
            Image(panelName: "arrow.down.to.line.circle")
            Text("Keep Next Chapters Downloaded")
            Text(choice.subtitle)
        }
        .pickerStyle(.menu)
        .accessibilityLabel("Keep Next Chapters Downloaded: \(choice.subtitle)")
        .accessibilityIdentifier("series.download.keepNextUnread")
        if choice.isOverride {
            Button {
                model.setKeepNextUnread(nil, for: ref, detail: detail)
            } label: {
                Label("Reset Keep Next Chapters Downloaded", panelImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("series.download.keepNextUnread.reset")
        }
    }

    /// "Auto-Download New Chapters / Default (Off)": whether this favorite
    /// downloads chapters added from now on, with Reset to Default once it
    /// has its own. Only favorites take part; for others it's dimmed and
    /// says so.
    @ViewBuilder
    private func autoDownloadNewMenu(_ detail: SeriesDetail) -> some View {
        let choice = model.autoDownloadNew(for: series.ref)
        let ref = series.ref
        let favorite = model.isFavorite(ref)
        let subtitle = favorite ? choice.subtitle : "Favorites Only"
        Picker(selection: Binding(get: { choice.isOverride ? Optional(choice.value) : nil },
                                  set: { model.setAutoDownloadNew($0, for: ref, detail: detail) })) {
            Text("Default (\(AutoDownloadNew.title(choice.profileDefault)))").tag(Bool?.none)
            Text(AutoDownloadNew.title(true)).tag(Optional(true))
            Text(AutoDownloadNew.title(false)).tag(Optional(false))
        } label: {
            Image(panelName: "sparkles")
            Text("Auto-Download New Chapters")
            Text(subtitle)
        }
        .pickerStyle(.menu)
        .disabled(!favorite)
        .accessibilityLabel("Auto-Download New Chapters: \(subtitle)")
        .accessibilityIdentifier("series.download.autoNew")
        if favorite, choice.isOverride {
            Button {
                model.setAutoDownloadNew(nil, for: ref, detail: detail)
            } label: {
                Label("Reset Auto-Download New Chapters", panelImage: "arrow.uturn.backward")
            }
            .accessibilityIdentifier("series.download.autoNew.reset")
        }
    }

    private static func identifier(_ choice: DownloadChoice) -> String {
        switch choice {
        case .all: return "all"
        case .unread: return "unread"
        case .nextUnread(let n): return "next\(n)"
        }
    }
    #endif

    /// The page's focus value for a bookmark card.
    private func bookmarkField(_ bookmark: Bookmark) -> Field {
        #if os(tvOS)
        .bookmark(bookmark.id)
        #else
        .primary
        #endif
    }

    /// Apple TV: Right from the last bookmark card goes to All Releases,
    /// when the series has one.
    private func rightFromLastBookmark(_ detail: SeriesDetail) -> (() -> Void)? {
        #if os(tvOS)
        guard let first = chapterLineStart(detail) else { return nil }
        return { focus = first }
        #else
        return nil
        #endif
    }

    #if os(tvOS)
    /// Continue (Start Reading) is on the page.
    private var hasContinue: Bool { detail.map(shown)?.continueAction != nil }

    /// Back: to Continue from anywhere else (`BackToItem`).
    private func backToContinue() {
        // A jump still walking would pull focus back into the list.
        chapterHold.stopJumping()
        // All the way up, so the whole header and the tab bar show (John,
        // 2026-12-22), not just far enough for Continue.
        scrollTop.scrollToTop(while: { focus == .primary }) { focus = .primary }
    }

    /// Where focus lands moving Down from the buttons into the bookmarks
    /// and chapters (John, 2026-12-08): Continue and Favorite go to the
    /// first bookmark (else the Chapters line's first button), More to the
    /// Chapters line's first button. Nil: the nearest item, as tvOS picks.
    private func lowerEntry(_ detail: SeriesDetail, from focus: Field?) -> Field? {
        switch focus {
        case .primary, .favorite:
            // Else the Chapters line's first button: tvOS picked the
            // order arrow at the far right, the nearest below.
            return model.bookmarks(for: series.ref).first.map { .bookmark($0.id) } ?? chapterLineStart(detail)
        case .more:
            return chapterLineStart(detail)
        default:
            return nil
        }
    }

    /// The Chapters line's first button: All Releases, or Chapter Layout.
    /// Nil when the page has no chapters (no line).
    private func chapterLineStart(_ detail: SeriesDetail) -> Field? {
        if !detail.releaseGroups.isEmpty { return .release }
        return shown(detail).chapters.isEmpty ? nil : .layout
    }

    /// Where focus lands entering the Chapters line from the bookmarks or
    /// the cover. Nil (from the chapters below): as tvOS picks.
    private func chapterLineEntry(_ detail: SeriesDetail, from focus: Field?) -> Field? {
        switch focus {
        case .bookmark, .cover: return chapterLineStart(detail)
        default: return nil
        }
    }

    /// The Chapters line's buttons: Up is More, the button above, not the
    /// bookmarks (John, 2026-12-08); Left from the first is the bookmarks,
    /// when the series has any.
    /// `from`: the button the press came from (`focus` may already hold
    /// where tvOS moved).
    private func chapterLineMove(_ direction: MoveCommandDirection, from: Field) {
        switch direction {
        case .up:
            focus = .more
        case .left where from == detail.flatMap(chapterLineStart):
            if let id = lastBookmark ?? model.bookmarks(for: series.ref).first?.id { focus = .bookmark(id) }
        // Down from the order arrow: the first chapter row, not its "…"
        // under the arrow (a grid's tiles are found as they are).
        case .down where from == .sort && model.browsePreferences.chapterLayout(for: series.ref) != .grid:
            // After tvOS's own move, which would land on the "…".
            if let first = detail.map(shown)?.displayChapters(newestFirst: newestFirst).first {
                DispatchQueue.main.async { chapterFocus = first.id }
            }
        default:
            break
        }
    }

    /// The header's own items (the cover's Right goes back to one).
    private func isHeaderField(_ field: Field) -> Bool {
        switch field {
        case .bookmark, .release, .layout, .sort, .cover: return false
        default: return true
        }
    }

    /// Where focus lands entering the header, and its row of buttons: More
    /// from the Chapters line, else Continue, from the tab bar (it lit the
    /// title for a moment first, or stayed there) and the description too.
    private func headerEntry(from focus: Field?) -> Field? {
        switch focus {
        case .release, .layout, .sort: return .more
        default: return hasContinue ? .primary : nil
        }
    }
    #endif

    /// A chapter tile's Select (`ChapterMenuItems`): picks it and starts
    /// selecting. None while selecting, and none on Apple TV.
    private func selectAction(_ chapter: Chapter) -> (() -> Void)? {
        #if os(iOS)
        guard !chapterSelection.isActive else { return nil }
        let selection = chapterSelection
        return { selection.begin(with: chapter.id) }
        #else
        return nil
        #endif
    }

    func open(_ chapter: Chapter, page: Int? = nil, bookOffset: Int? = nil, continues: Bool = false) {
        guard let detail else { return }
        #if os(tvOS)
        chapterHold.stopJumping()
        #endif
        #if os(iOS)
        if let downloads = model.downloads, downloads.isShowingSavedCopy(series.ref), !downloads.isReadableOffline(chapter) {
            return
        }
        #endif
        reader = ReaderRoute(series: summary, chapters: detail.chapters, start: chapter, startPage: page,
                             startBookOffset: bookOffset, tags: detail.genres + (detail.tags ?? []), continues: continues)
    }

    /// A many-chapter change: Apple TV asks first, iPhone and iPad do it
    /// and offer Undo.
    func bulk(_ mark: BulkMark) {
        if Platform.isTV {
            confirmBulk = mark
        } else {
            perform(mark)
        }
    }

    private func perform(_ mark: BulkMark) {
        func made(_ kind: ReadMarkUndo.Kind, _ changed: [Chapter], ids: Set<String>? = nil) -> AppModel.ReadMark {
            model.readMark(kind, changed, ids: ids, of: series.ref, libraryID: summary.libraryID)
        }
        let undo: AppModel.ReadMark
        switch mark {
        case .read(let chapters, _):
            undo = made(.read, chapters)
            markRead(chapters)
        case .seriesUnread(let hadProgress):
            undo = made(.seriesUnread, hadProgress)
            markUnread(nil)
        case .volume(let v, true):
            let changed = v.chapters.filter { !$0.isRead }
            undo = made(.read, changed)
            markRead(changed)
        case .volume(let v, false):
            // Undo puts back the places these chapters had.
            undo = made(.unread, v.chapters.filter { $0.isRead || $0.lastPageRead > 0 }, ids: Set(v.chapters.map(\.id)))
            markUnread(v.chapters)
        }
        model.offerUndo(mark.notice, of: [undo], then: load)
    }

    /// One chapter's Mark as Read / Unread: done at once, with Undo on
    /// iPhone and iPad (Mark as Unread clears a half-read chapter's page,
    /// which Undo puts back).
    private func markOne(_ chapter: Chapter, read: Bool) {
        let mark = model.readMark(read ? .read : .unread, [chapter], of: series.ref, libraryID: summary.libraryID)
        if read { markRead([chapter]) } else { markUnread([chapter]) }
        model.offerUndo(read ? "Marked the chapter read" : "Marked the chapter unread", of: [mark], then: load)
    }

    /// Shows the chapters as read right away, then saves and reloads.
    private func markRead(_ chapters: [Chapter]) {
        guard let detail, !chapters.isEmpty else { return }
        self.detail = detail.markingRead(Set(chapters.map(\.id)))
        Task {
            do {
                try await model.markRead(chapters, in: series.ref, libraryID: summary.libraryID)
            } catch {
                markError = MarkError(title: "Couldn't mark as read",
                                      message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
            await load()
        }
    }

    /// Shows the chapters (nil: the whole series) as unread right away,
    /// then saves and reloads from the server.
    private func markUnread(_ chapters: [Chapter]?) {
        guard let detail else { return }
        self.detail = detail.markingUnread(chapters.map { Set($0.map(\.id)) })
        Task {
            do {
                if let chapters {
                    try await model.markUnread(chapters, in: series.ref)
                } else {
                    try await model.markSeriesUnread(series.ref)
                }
            } catch {
                markError = MarkError(title: "Couldn't mark as unread",
                                      message: (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
            }
            await load()
        }
    }

    func load() async {
        let profile = model.activeProfile.id
        do {
            let firstLoad = detail == nil
            let loaded = try await model.seriesDetail(series.ref)
            detail = loaded
            #if targetEnvironment(macCatalyst)
            model.noteSeriesDetail(loaded, summary: summary, shown: firstLoad ? model.current(series) : nil)
            loadedAs = model.current(series)
            #else
            model.noteSeriesDetail(loaded, summary: summary)
            #endif
            #if os(iOS)
            DownloadsDemo.seedStatesIfNeeded(loaded, model: model)
            #endif
            errorMessage = nil
            if firstLoad, !isPanel { focus = .primary }
            if let client = model.client(for: series.ref),
               let found = await client.placement(for: series, detail: loaded) {
                placement = found
            }
            // Someone else is reading now: these aren't their counts.
            guard model.activeProfile.id == profile else { return }
            await model.didLoadSeriesDetail(loaded)
        } catch {
            if detail == nil {
                errorMessage = isPanel && error is URLError ? PageLoadFailure.message(for: error)
                    : (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            }
        }
    }
}

enum SeriesPageMetrics {
    /// Tags shown before "+N" (the authors always show on Apple TV).
    static let collapsedTags = 3
    /// Synopsis lines when closed; the last shows only its top half, over
    /// the down arrow (`ExpandableText`). The Mac has the room, and More.
    static let synopsisLines = Platform.isMac ? 12 : 3
    /// Chapter row marks (the Look mockup): the unread dot and the
    /// you-are-here ring.
    static let unreadDot = platformValue(tv: 14, touch: 8)
    static let hereRing = platformValue(tv: 28, touch: 14)
}

#if os(iOS)
/// Continue / Start Reading: the page's one filled button, a capsule at
/// the 44 pt target height, the same height as the round download button
/// beside it. Filled like `filledButtonStyle()`: `AppColor.tintFill` with
/// an `AppColor.onTintFill` label, since a white label on the tint itself
/// fails 4.5:1 in Dark (#418).
struct SeriesPrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ButtonBody(configuration: configuration)
    }

    private struct ButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.dynamicTypeSize) private var textSize

        var body: some View {
            configuration.label
                .font(AppFont.ui(.body, weight: .semibold))
                .foregroundStyle(AppColor.onTintFill)
                .padding(.horizontal, Space.xl)
                // Two lines at the largest sizes: clear of the round ends.
                .padding(.vertical, textSize.stacksRows ? Space.m : 0)
                .frame(minWidth: Size.buttonMinWidth, minHeight: Size.minTarget)
                .background(AppColor.tintFill, in: Capsule())
                .hoverFill(Capsule())
                .contentShape(Capsule())
                .pressDim(isEnabled && configuration.isPressed, touch: 0.7)
                .opacity(isEnabled ? 1 : 0.4)
        }
    }
}
#endif

private struct ChapterRow: View {
    let chapter: Chapter
    let seriesTitle: String
    /// The release group, when the series has more than one.
    let group: String?
    /// Some chapter before this one is unread.
    let hasUnreadBefore: Bool
    let open: () -> Void
    /// The menu's Read, which never picks.
    let read: () -> Void
    let markRead: () -> Void
    let markUnread: () -> Void
    let markPreviousRead: () -> Void
    /// Apple TV: the chapter list's focus, by chapter id, for its fast
    /// navigation (`ChapterHold`). Unused on touch screens.
    var listFocus: FocusState<String?>.Binding? = nil
    /// The series page's selection (iPhone and iPad; nil on Apple TV).
    @Environment(\.chapterSelection) private var selection
    #if os(tvOS)
    @Environment(\.dynamicTypeSize) private var textSize
    #else
    @Environment(\.chapterDownload) private var download
    @Environment(\.horizontalSizeClass) private var sizeClass
    #endif

    var body: some View {
        #if os(tvOS)
        HStack(spacing: Space.m) {
            openButton
            optionsMenu
        }
        #else
        // Touch: no "…" (John, 2026-12-01: the long-press menu has every
        // item, and the row was cramped). The download control takes the
        // trailing end instead, its target the whole trailing end of the
        // row, full height and out to the row's edge
        // (`RowCardMetrics.trailingTarget`), the glyph at the row inset.
        // A row with no download control gives the title the full width.
        Group {
            if hasTrailingControl {
                openButton
                    .padding(.trailing, RowCardMetrics.trailingTarget(sizeClass) - RowCardMetrics.inset)
                    .overlay(alignment: .trailing) {
                        downloadControl
                            .padding(.trailing, -RowCardMetrics.inset)
                    }
            } else {
                openButton
            }
        }
        .hoverFill(past: Space.s)
        #endif
    }

    #if os(tvOS)
    private var tvTitle: some View {
        Text(chapter.title)
            .fullTextOnFocus(1)
            .foregroundStyle(chapter.isRead ? Color.secondary : Color.primary)
    }

    @ViewBuilder private var tvDetails: some View {
        if let badge = chapter.format?.badge {
            FormatBadge(text: badge)
        }
        // Date, pages, then the release group (John,
        // 2026-12-08): the group is the one that gives way.
        if let date = chapter.updatedAt {
            Text(date, format: .dateTime.year().month().day())
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .fixedSize()
                .layoutPriority(2)
        }
        Text(chapter.rowDetail)
            .font(AppFont.ui(.callout))
            .foregroundStyle(.secondary)
            .fixedSize()
            .layoutPriority(2)
        if let group {
            Text(group)
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .fullTextOnFocus(1)
                .accessibilityIdentifier("chapter.group")
        }
    }
    #endif

    private var openButton: some View {
        Group {
            Button(action: open) {
                #if os(tvOS)
                HStack(spacing: 24) {
                    readMark
                        .frame(width: 40)
                    // Under the title at the large text sizes: beside it
                    // they cut "Chapter 1" to "Chapte…".
                    if textSize.isAccessibilitySize {
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            tvTitle
                            HStack(spacing: 24) { tvDetails }
                        }
                        Spacer(minLength: 0)
                    } else {
                        tvTitle
                        Spacer()
                        tvDetails
                    }
                }
                .frame(maxWidth: .infinity)
                #else
                // Touch: the details go under the title so long titles
                // keep their room on a phone.
                HStack(spacing: Space.m) {
                    readMark
                        .frame(width: Size.icon)
                        // While selecting, the checkbox takes the read
                        // mark's place (John, 2026-12-14).
                        .opacity(selection?.isActive == true ? 0 : 1)
                        .overlay {
                            if let selection, selection.isActive {
                                SelectionCheckbox(isSelected: selection.isSelected(chapter.id), onCover: false)
                            }
                        }
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        // One size down from body, so a long title fits
                        // more often on one line (John, 2026-12-01). The
                        // chapter you are in is semibold.
                        Text(chapter.title)
                            .font(AppFont.ui(Platform.isMac ? .body : .subheadline, weight: isHere ? .semibold : nil))
                            .rowLines(2)
                            .foregroundStyle(chapter.isRead ? Color.secondary : Color.primary)
                        if let failure = downloadFailure {
                            // A failed download says why, where the
                            // details were, in red (warnings are red,
                            // orange is reading progress only).
                            Text(failure)
                                .font(TextStyle.detail)
                                .foregroundStyle(AppColor.errorText)
                                .lineLimit(2) // full-text: Downloads screen queue
                                .accessibilityIdentifier("chapter.downloadFailed")
                        } else {
                            Text(touchDetail)
                                .font(TextStyle.detail)
                                .foregroundStyle(.secondary)
                                .rowLines()
                        }
                    }
                    Spacer(minLength: 0)
                    if let badge = chapter.format?.badge {
                        FormatBadge(text: badge)
                    }
                }
                // Room above the title and below the details, so the text
                // never sits on the separators.
                .padding(.vertical, Space.m)
                .frame(maxWidth: .infinity, minHeight: Size.minTarget)
                .contentShape(Rectangle())
                #endif
            }
            #if os(iOS)
            .buttonStyle(PressDimButtonStyle(fills: false))
            // Offline, a chapter that isn't downloaded can't open.
            .disabled(download?.isAvailable == false)
            .opacity(download?.isAvailable == false ? 0.45 : 1)
            #endif
            .selectableIdentifier("chapter.\(chapter.id)", selecting: selection?.isActive == true)
            // Apple TV: Play/Pause opens the chapter too, like Select.
            .onPlayButton(perform: open)
            .accessibilityValue(chapter.readState == .read ? "read" : chapter.readState == .unread ? "unread" : "in progress")
            .contextMenu {
                // The whole title and line, which the row can cut.
                // Copies the series and chapter, never the date or pages (John, 2026-12-20).
                FullTextSection(chapter.title, chapter.detailLine(group: group), copy: "\(seriesTitle) \(chapter.title)")
                items(prefix: "chapter.menu").menuInk()
            }
            #if os(tvOS)
            .modifier(OptionalFocus(binding: listFocus, value: chapter.id))
            #endif
        }
    }

    #if os(iOS)
    /// Whether the row has anything at its trailing end: the download
    /// control, or (offline) the empty slot that keeps the format badges in
    /// one column.
    private var hasTrailingControl: Bool {
        guard let download else { return false }
        return download.canDownload || download.state.isOnDevice || !download.isAvailable
    }

    /// The download control at the row's trailing end, its target the full
    /// trailing end (`RowCardMetrics.trailingTarget`, out to the card's
    /// edge).
    @ViewBuilder private var downloadControl: some View {
        let target = RowCardMetrics.trailingTarget(sizeClass)
        if let download, download.canDownload || download.state.isOnDevice {
            ChapterDownloadButton(title: chapter.title, identifier: "chapterDownload.\(chapter.id)",
                                  state: download.state, download: download.download,
                                  delete: download.delete, retry: download.retry, target: target)
        } else if let download, !download.isAvailable {
            Color.clear
                .frame(width: target)
                .accessibilityHidden(true)
        }
    }

    #endif

    #if os(tvOS)
    /// The same items without a long press: move right, then click. (Touch
    /// rows have only the long-press menu.)
    private var optionsMenu: some View {
        Menu {
            items(prefix: "chapter.actions")
        } label: {
            Label("Chapter Options", panelImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .accessibilityIdentifier("chapterOptions.\(chapter.id)")
        .accessibilityLabel("Options for \(chapter.title)")
    }
    #endif

    private func items(prefix: String) -> some View {
        ChapterMenuItems(chapter: chapter, hasUnreadBefore: hasUnreadBefore, markRead: markRead,
                         markUnread: markUnread, markPreviousRead: markPreviousRead, prefix: prefix,
                         select: selectAction, read: read)
    }

    /// The long-press menu's Select, where the page offers it.
    private var selectAction: (() -> Void)? {
        guard let selection, !selection.isActive else { return nil }
        let id = chapter.id
        return { selection.begin(with: id) }
    }

    #if os(iOS)
    /// "Download failed: no connection", for a chapter whose download gave up.
    private var downloadFailure: String? {
        guard case .failed(let message)? = download?.state else { return nil }
        return DownloadRowState.failureLine(message)
    }
    #endif

    /// "Nov 15, 2023 · 20 pages · Kizen Manga" (`Chapter.detailLine`): the
    /// date first, the group last, so the group is what gets cut.
    private var touchDetail: String { chapter.detailLine(group: group) }

    private var isHere: Bool {
        if case .inProgress = chapter.readState { return true }
        return false
    }

    /// The Look's chapter marks (mockup "Series page and chapter rows"):
    /// an orange dot on an unread chapter, the 。 ring filled to your page
    /// on the one you are in, and a quiet check on a read one.
    @ViewBuilder private var readMark: some View {
        if chapter.readState == .read, !Platform.isMac {
            Image(panelName: "checkmark")
                .font(AppFont.ui(.callout, weight: .semibold))
                .foregroundStyle(.secondary)
        } else {
            ReadMark(state: chapter.readState)
        }
    }
}

/// Before a chapter's name: a dot while it's unread, the ring filled to your page
/// in the one you are in. Nothing for a read one, whose name is grey.
struct ReadMark: View {
    let state: ChapterReadState

    var body: some View {
        ZStack {
            switch state {
            case .unread:
                Circle()
                    .fill(AppColor.progressOnPage)
                    .frame(width: SeriesPageMetrics.unreadDot, height: SeriesPageMetrics.unreadDot)
            case .inProgress(let page, let count):
                ProgressRing(fraction: count.map { Double(page) / Double(max(1, $0)) } ?? 0,
                             diameter: SeriesPageMetrics.hereRing)
            case .read: EmptyView()
            }
        }
        .frame(width: SeriesPageMetrics.hereRing)
    }
}

#if os(iOS)
/// The title/author lookup choices, a popover whose arrow points at the
/// view this modifier is on, on iPhone and iPad alike. Always a popover
/// (John, 2026-12-01: a `confirmationDialog` sometimes came up as a
/// centered alert instead, which covers the page; the bubble is less in
/// the way). A tap outside closes it.
private struct LookupChoices: ViewModifier {
    @Binding var lookup: SeriesDetailContent.Lookup?
    let source: SeriesDetailContent.Lookup.Source
    let searchInApp: (String) -> Void
    let searchWeb: (String) -> Void

    func body(content: Content) -> some View {
        content.popover(
            isPresented: Binding(get: { lookup?.source == source }, set: { if !$0 { lookup = nil } }),
            arrowEdge: .top
        ) {
            if let item = lookup {
                VStack(spacing: Space.s) {
                    // The whole title or name: the header may cut it.
                    Text(item.text)
                        .font(AppFont.ui(.body))
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, Space.xs)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("series.lookup.title")
                    choice("Search in App") { searchInApp(item.text) }
                    choice("Search the Web") { searchWeb(item.text) }
                }
                .padding(Space.l)
                .frame(width: 300)
                .presentationCompactAdaptation(.popover)
            }
        }
    }

    private func choice(_ title: String, action: @escaping () -> Void) -> some View {
        Button {
            lookup = nil
            action()
        } label: {
            Text(title).frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .buttonBorderShape(.capsule)
        .controlSize(.large)
        .tint(.primary)
    }
}
#endif


/// A chapter's long-press items (and, on Apple TV, its options menu): read
/// marks, and on iPhone and iPad its download. Rows and grid tiles share them.
struct ChapterMenuItems: View {
    let chapter: Chapter
    let hasUnreadBefore: Bool
    let markRead: () -> Void
    let markUnread: () -> Void
    let markPreviousRead: () -> Void
    let prefix: String
    /// Select: this chapter, then more (iPhone and iPad); nil for none.
    var select: (() -> Void)? = nil
    /// The Mac: Read, on top.
    var read: (() -> Void)? = nil
    #if os(iOS)
    @Environment(\.chapterDownload) private var download
    #endif

    @ViewBuilder
    var body: some View {
        if Platform.isMac, let read {
            Button(action: read) { Label("Read", panelImage: "book") }
            Divider()
        }
        if let select {
            SelectMenuItem(identifier: "\(prefix).select", select: select)
        }
        if chapter.readState != .read {
            Button(action: markRead) {
                Label("Mark as Read", panelImage: "checkmark.circle")
            }
            .accessibilityIdentifier("\(prefix).read")
        }
        if chapter.readState != .unread {
            Button(action: markUnread) {
                Label("Mark as Unread", panelImage: "circle")
            }
            .accessibilityIdentifier("\(prefix).unread")
        }
        if hasUnreadBefore {
            Button(action: markPreviousRead) {
                Label("Mark Previous as Read", panelImage: "text.badge.checkmark")
            }
            .accessibilityIdentifier("\(prefix).previousRead")
        }
        // Mark Series as Unread lives only in the series "…" menu
        // (John, 2026-12-05), never on a chapter row.
        #if os(iOS)
        Section { downloadItems(prefix: prefix) }
        #endif
    }

    #if os(iOS)
    @ViewBuilder
    private func downloadItems(prefix: String) -> some View {
        if let download {
            switch download.state {
            case .none:
                if download.canDownload {
                    Button(action: download.download) { Label("Download", panelImage: "arrow.down.circle") }
                        .accessibilityIdentifier("\(prefix).download")
                }
                shareBookItem(prefix: prefix, download: download)
                deleteBookItem(prefix: prefix, download: download)
            case .failed, .paused:
                Button(action: download.retry) { Label("Retry Download", panelImage: "arrow.clockwise") }
                    .accessibilityIdentifier("\(prefix).retryDownload")
                shareBookItem(prefix: prefix, download: download)
                deleteDownloadItem(prefix: prefix, download: download)
            case .queued, .downloading, .downloaded:
                shareBookItem(prefix: prefix, download: download)
                deleteDownloadItem(prefix: prefix, download: download)
            }
        }
    }

    /// Share Book…: the original EPUB or PDF, to Books or anywhere else.
    @ViewBuilder
    private func shareBookItem(prefix: String, download: ChapterDownloadContext) -> some View {
        if let share = download.shareBook {
            Button(action: share) { Label("Share Book…", panelImage: "square.and.arrow.up") }
                .accessibilityIdentifier("\(prefix).shareBook")
        }
    }

    /// Books: deletes the book's copy in the app, after a confirmation.
    @ViewBuilder
    private func deleteBookItem(prefix: String, download: ChapterDownloadContext) -> some View {
        if let deleteBook = download.deleteBook {
            Button(role: .destructive, action: deleteBook) { Label("Delete Book", panelImage: "trash") }
                .accessibilityIdentifier("\(prefix).deleteBook")
        }
    }

    private func deleteDownloadItem(prefix: String, download: ChapterDownloadContext) -> some View {
        Button(role: .destructive, action: download.delete) {
            Label(download.state == .downloaded ? "Delete Download" : "Stop Download", panelImage: "trash")
        }
        .accessibilityIdentifier("\(prefix).deleteDownload")
    }
    #endif
}

#if os(tvOS)
extension View {
    /// A row of the series page's header (title, authors, server, tags,
    /// description, buttons): its own focus section as wide as the column,
    /// so Up and Down stop at every row whatever is right above. Rows are as
    /// short as their text, and Up from a tag further right went past them
    /// to the tab bar, or nowhere (John, 2026-12-22).
    func headerRow() -> some View {
        frame(maxWidth: .infinity, alignment: .leading).focusSection()
    }
}

// These follow the page's focus with `FocusReader`, so moving between two
// buttons doesn't redraw the whole page.

/// Calls `action` as focus moves.
private struct FocusMoves<Field: Hashable>: View {
    var focus: FocusState<Field?>.Binding
    let action: (_ old: Field?, _ new: Field?) -> Void

    var body: some View {
        FocusReader(focus) { Color.clear.onChange(of: $0, action) }
    }
}

/// Where focus lands entering this content, by where it comes from.
private struct FocusEntry<Field: Hashable>: ViewModifier {
    var focus: FocusState<Field?>.Binding
    let entry: (Field?) -> Field?

    func body(content: Content) -> some View {
        FocusReader(focus) { content.defaultFocus(focus, entry($0), priority: .userInitiated) }
    }
}

/// Back does `action`, except with focus on `item` (or no item), where it
/// goes on as usual.
private struct BackToItem<Field: Hashable>: ViewModifier {
    var focus: FocusState<Field?>.Binding
    let item: Field?
    let action: () -> Void

    func body(content: Content) -> some View {
        FocusReader(focus) { content.onExitCommand(perform: item != nil && $0 != item ? action : nil) }
    }
}
#endif

/// The series page on a wide Mac window: details, then chapters.
private enum MacSeriesMetrics {
    static let details: CGFloat = 300
    static let gap: CGFloat = 40
}

#if os(iOS)
/// A chapter row or tile keeps its id in `ids` while at least half of it is
/// on screen. (`onScrollTargetVisibilityChange` never reports the tiles of a
/// grid inside a lazy stack.)
private struct NotesOnScreen: ViewModifier {
    let id: Chapter.ID
    @Binding var ids: Set<Chapter.ID>

    func body(content: Content) -> some View {
        content
            .onScrollVisibilityChange { if $0 { ids.insert(id) } else { ids.remove(id) } }
            .onDisappear { ids.remove(id) }
    }
}
#endif
