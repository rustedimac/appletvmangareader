import Foundation
import Observation
import QuartzCore
import MangaCore

/// The panel over the page while the reader menu is open.
/// A reader menu row that opens a list of choices (`ReaderMenu`).
enum ReaderMenuPicker: Hashable {
    case setting(ReaderMenuItem)
    case picture(PictureMenuItem)
    /// Picture Presets (`PicturePreset`).
    case picturePreset
    #if os(iOS)
    case readAloud(ReadAloudSetting)
    #endif
}

enum ReaderOverlay: Equatable {
    /// Settings, chapters and bookmarks (`ReaderMenu`).
    case menu
    /// Page thumbnails (`PageScrubberView`).
    case scrubber
}

/// What the webtoon strip does for game controller input.
@MainActor
protocol WebtoonInputTarget: AnyObject {
    func jumpPage(forward: Bool)
    func toggleAutoScroll()
    func stickMoved(y: Double)
    /// Scrolls one step (`webtoonScrollStep` of a screen), like a remote click.
    func scrollStep(forward: Bool)
    /// Stops auto-scroll at once (Annotate turning on), with no debounce.
    func stopAutoScroll()
    #if os(iOS)
    /// The page point under a point in window coordinates, for a hold on
    /// text, which reads the page there (docs/LOOKUP.md).
    func lookupSpot(atWindowPoint point: CGPoint) -> LookupSession.Spot?
    #endif
}

/// State shared by every reader mode for one reading session: the series,
/// its chapters, the open chapter's pages and their sizes, where the reader
/// is, and the reader settings. The paged reader, the webtoon reader and
/// the in-reader menu all read and drive this object.
///
/// Contract for the readers:
/// - Call `start()` once (ReaderView does this).
/// - Paged: call `turn(_:)` for remote presses. Webtoon: call
///   `reportVisiblePage(_:atEnd:)` as the strip scrolls.
/// - Call `reportSize(_:forPage:)` when an image arrives and its pixel size
///   is known. Spreads re-lay out and the current page stays on screen.
/// - Menu: call `updateSettings(_:)`; it applies live and saves per series.
/// - Progress is written to this profile's saved state on every page
///   change (`AppModel.recordLocalProgress`), so nothing is lost if the app
///   is killed. The server push (`AppModel.recordProgress`) is debounced and
///   also happens on chapter change, `close()` and when the app leaves the
///   foreground (`flushProgress()`).
/// - A chapter opened without a page resumes exactly where it was left
///   (`ResumePosition`), as does a half-read next chapter; the previous
///   chapter, reached from the start of the next one, opens on its last page.
@MainActor
@Observable
final class ReaderSession {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let series: SeriesSummary
    let chapters: [Chapter]
    /// The release group the series reads (Release menu on the series
    /// page), nil for All Releases. `chapters` is already only its
    /// chapters (and the gaps filled from others); see `releaseNote`.
    let releaseGroup: String?
    /// The client that serves this series. Use it for image requests.
    @ObservationIgnored let server: MangaServer

    private(set) var chapter: Chapter
    private(set) var pages: [PageDescriptor] = []
    /// Known pixel sizes by page index. Kavita gives them up front; Suwayomi
    /// fills them in as images download.
    private(set) var sizes: [Int: PageSize] = [:]
    /// Detected page margins by page index (paged reader, Crop Borders).
    private(set) var crops: [Int: CropInsets] = [:]
    private(set) var blankSides: [Int: PageSides] = [:]
    /// 4-koma panel pairs by page index, as crops (`KomaStripDetector`);
    /// empty for a page that isn't 4-koma.
    private(set) var komaPairs: [Int: [CropInsets]] = [:]
    private(set) var settings: ReaderSettings
    private(set) var navigator: ReaderNavigator
    private(set) var loadState: LoadState = .loading
    /// While `loadState` is `.loading`: how far a whole-file download has
    /// got (a Kavita PDF the first time it's opened), for the progress bar.
    private(set) var download: DownloadStatus?
    /// The in-reader menu (workstream G) is showing, or the page scrubber
    /// (`overlay` says which). Either one takes focus from the page.
    var isMenuPresented = false {
        didSet {
            if isMenuPresented != oldValue { paceCoverChanged(covered: isMenuPresented) }
            if isMenuPresented {
                hideDirectionCue()
                if isAutoScrolling { isAutoScrolling = false }
                // A running timer stops; one paused with Play/Pause stays
                // paused, ready for the next Play.
                if isAutoTurning { stopAutoTurn() }
                hideHUD()
                if overlay == .menu { note(.openOptions) }
            } else {
                overlay = .menu
                scrubberFromMenu = false
                menuPicker = nil
                menuTab = nil
                showsTextSearch = false
                note(.closeOptions)
            }
        }
    }
    /// A tab the options should open on (the Pages panel's chapter name
    /// opens Chapters). Nil: the menu's own choice. Cleared on close.
    var menuTab: String?
    /// The open PDF's outline (`PDFOutlineLoader`), empty while it loads,
    /// for PDFs without one and for everything that isn't a PDF.
    private(set) var pdfOutline: [PDFOutlineEntry] = []
    /// Search in the open PDF's words (`ReaderTextSearch`), kept while the
    /// chapter is open.
    @ObservationIgnored let textSearch = ReaderTextSearch()
    /// iPhone/iPad: the Pages panel shows search in the PDF instead of the
    /// strip (its magnifier). Cleared when the panel closes.
    var showsTextSearch = false
    /// The reader menu row whose choices are open in the drawer, if any.
    /// Menu (Back) closes it before it closes the drawer.
    var menuPicker: ReaderMenuPicker?
    /// Apple TV: the picture settings of the choice highlighted in an open
    /// list of picture choices, shown on the page without saving them.
    var previewedPicture: PictureSettings?
    /// iPhone and iPad: Hold to Compare is held, so pages show without
    /// picture changes.
    var comparesOriginal = false

    /// The picture settings pages are drawn with: none while comparing, a
    /// previewed choice while its list is open, otherwise the saved ones.
    /// A preview left behind when the list closes (Menu, a pick, the
    /// options closing) is ignored, so the page shows the saved value.
    var shownPicture: PictureSettings {
        if comparesOriginal { return .default }
        if let previewedPicture, isMenuPresented, menuPicker != nil { return previewedPicture }
        return settings.picture
    }
    /// What shows while `isMenuPresented` is true. Resets to the menu when
    /// it closes, so every way of opening the menu opens the menu.
    private(set) var overlay: ReaderOverlay = .menu
    /// Webtoon auto-scroll is running. The strip sets this; it stops when
    /// the menu opens or a chapter loads. Setting it false stops the strip.
    /// Paged reader on iPhone and iPad: Annotate is on, so nothing turns
    /// the page (John, 2026-12-07): not a tap zone, a swipe, a key, a page
    /// turner, a game controller or the page-turn timer. Set by ReaderView
    /// from `ReaderAnnotations.isAnnotating`. A page picked by hand (Pages)
    /// still opens. On the Mac keys turn too (`isHeld`).
    var pageTurnsLocked = false {
        didSet {
            guard pageTurnsLocked else { return }
            stopAutoTurn()
            // The vertical reader holds still too (docs/ANNOTATIONS.md).
            webtoonInput?.stopAutoScroll()
            webtoonInput?.stickMoved(y: 0)
        }
    }
    /// The Mac's pointer draws, but its keys, menus and arrows turn.
    var isHeld: Bool { pageTurnsLocked && !Platform.isMac }
    var isAutoScrolling = false {
        didSet {
            guard isAutoScrolling != oldValue else { return }
            note(isAutoScrolling ? .startPlay : .stopPlay)
        }
    }
    /// Paged reader: the page-turn timer is running (Play/Pause).
    private(set) var isAutoTurning = false
    /// Paged reader: where the page-turn timer is in its interval, for the
    /// countdown ring (`ReaderPageTimerBadge`). Nil while it isn't running;
    /// paused while the page is zoomed in.
    private(set) var autoTurnCountdown: PageTurnCountdown?
    /// Paged reader: the page-turn timer as Play/Pause paused it, frozen
    /// where it was (John, 2026-12-13). The next Play resumes from there; a
    /// page turned by hand meanwhile drops it, so Play starts afresh.
    private(set) var pausedAutoTurn: PageTurnCountdown?
    /// The ring to draw: running, or held by Play/Pause.
    var pageTimerRing: PageTurnCountdown? { autoTurnCountdown ?? pausedAutoTurn }
    /// The page number and reading info are showing (a tap on the touch
    /// surface). They stay up through page turns, swipes and zoom until the
    /// next tap or Menu (John, 2026-11-30); opening the options hides them.
    private(set) var isHUDVisible = false
    /// The arrow showing which way the book reads is on screen
    /// (`ReaderDirectionCue`). It shows once when the reader opens, if
    /// `ReaderSettings.showsDirectionCue`, and goes away on its own after
    /// `directionCueDuration` or at once on any input (`hideDirectionCue`).
    private(set) var isDirectionCueVisible = false
    /// How the cue last went away: false after its time ran out (it fades),
    /// true after input (it goes at once).
    private(set) var directionCueEndedByInput = false
    @ObservationIgnored private var directionCueShown = false
    @ObservationIgnored private var directionCueTask: Task<Void, Never>?
    @ObservationIgnored var directionCueDuration: Duration = ReaderDirectionCuePolicy.duration
    /// Whether the scrubber was opened from the menu's Pages button (Back
    /// returns to the menu) or straight from the page (Back closes it).
    @ObservationIgnored private var scrubberFromMenu = false
    @ObservationIgnored private var autoTurnTask: Task<Void, Never>?
    /// When a game controller's ☰ last toggled the options. Some
    /// controllers also send ☰ as a Back press; that echo is ignored.
    @ObservationIgnored private var lastGamepadMenu: CFTimeInterval = 0
    @ObservationIgnored private var lastPlayToggle: CFTimeInterval = 0
    /// Set while this session is the controls tutorial on the sample
    /// (`ReaderTutorial`). A tutorial saves nothing: no progress, recent
    /// series, bookmarks or reader settings.
    private(set) var tutorial: ReaderTutorial.Progress?
    var isTutorial: Bool { tutorial != nil }
    /// Tutorial only: pages bookmarked in this run, kept in memory.
    private(set) var tutorialBookmarks: Set<Int> = []
    /// The profile's auto-scroll speed (`WebtoonAutoScroll.levels`).
    private(set) var autoScrollLevel: Int
    /// Paged reader: pages of this chapter whose image didn't load after
    /// the automatic retries, with a short reason. Turning pages still works.
    private(set) var pageFailures: [Int: String] = [:]
    /// Paged reader: a page's image has drawn, or failed, since the chapter
    /// opened.
    private(set) var pageSettled = false
    /// Something real is on screen: the page's image (paged reader), the
    /// chapter (other readers), an end card or why the chapter can't open.
    /// The On Deck zoom's picture lifts then (`OnDeckZoom`).
    var showsFirstPage: Bool {
        switch loadState {
        case .loading: false
        case .failed: true
        case .loaded: settings.mode != .paged || pageSettled || edge != nil
        }
    }
    /// Bumped per page by `retryVisibleFailedPages`; page views reload on a change.
    private(set) var pageRetryTokens: [Int: Int] = [:]
    /// The "Page turn" timing marker (docs/MEASURING.md).
    @ObservationIgnored let turnTiming = PageTurnTiming()
    /// The "Chapter open" timing marker (docs/MEASURING.md).
    @ObservationIgnored let openTiming = ChapterOpenTiming()
    /// A short message shown over the page, such as "Bookmarked".
    var notice: ReaderNotice?
    /// Asks the webtoon strip to scroll to a page (opening a bookmark).
    var pageJump: PageJump?

    @ObservationIgnored let model: AppModel
    /// Who opened the reader.
    @ObservationIgnored private let profile: UUID
    /// Their profile is still the active one. Once it isn't, nothing more
    /// is saved: a page can still move while the reader goes away.
    var belongsToActiveProfile: Bool { model.activeProfile.id == profile }
    #if os(iOS)
    /// A hold just opened the page menu: the finger's release isn't a tap.
    @ObservationIgnored var holdConsumesRelease = false
    /// When a finger last stopped the coasting webtoon strip
    /// (`CACurrentMediaTime`): lifting that finger isn't a tap.
    @ObservationIgnored var touchStoppedScrollAt: CFTimeInterval = 0
    /// iOS paged reader: a one-finger drag (swipe, pull down, pan,
    /// brightness slide) is under way.
    @ObservationIgnored var touchDragActive = false
    /// Where the last one ended and started, in the reader's points, and
    /// when the finger lifted. The tap gesture still reports such a
    /// finger's release (`dragSuppressesTap`).
    @ObservationIgnored var lastTouchDrag: (endedAt: Date, points: [(x: Double, y: Double)], size: CGSize)?

    /// A tap at `location` is a drag's release, not a tap (MangaCore
    /// `PageSwipe.isDragRelease`).
    func dragSuppressesTap(_ location: TapLocation) -> Bool {
        if touchDragActive { return true }
        guard let drag = lastTouchDrag else { return false }
        return PageSwipe.isDragRelease(tapX: location.x * Double(drag.size.width),
                                       tapY: location.y * Double(drag.size.height), dragPoints: drag.points,
                                       secondsSinceDrag: Date().timeIntervalSince(drag.endedAt))
    }
    /// The tap-zone overlay is showing (iOS). A tap on the page then only
    /// puts the zones away; swipes and the bars' buttons still work.
    var tapZonesShowing = false
    /// Japanese Look Up for this reader (docs/LOOKUP.md). iPhone and iPad only.
    /// A language picked in its panel is saved here, as soon as the panel
    /// exists (the reader view gets its session after it appears, so a hook
    /// set from the view was never connected and the pick was lost).
    @ObservationIgnored private(set) lazy var lookup: LookupSession = {
        let lookup = LookupSession(isGuest: model.isGuest)
        lookup.languageSetting = settings.lookUpLanguage
        lookup.pageLanguage = settings.lookUpPageLanguage
        lookup.onChooseLanguage = { [weak self] language in self?.chooseLookUpLanguage(language) }
        // Word List (docs/WORD_LIST.md): a page's identity is its image
        // address; saved words remember the chapter and page it is.
        lookup.wordSource = { [weak self] page in self?.wordListSource(page) }
        return lookup
    }()

    /// The series, chapter and page of a page on screen, for the Word List.
    /// Nil in the tutorial and for a page of another chapter.
    private func wordListSource(_ page: String) -> LookupPageSource? {
        guard !isTutorial, let index = pages.first(where: { $0.url.absoluteString == page })?.index else { return nil }
        return LookupPageSource(series: series, chapter: chapter, page: index)
    }

    /// A target language picked in the Look Up panel sticks until the next
    /// pick (John, 2026-12-03): it becomes the profile's default and this
    /// series' setting, so every series opens with it.
    func chooseLookUpLanguage(_ language: String) {
        if !isTutorial {
            model.setDefaultReaderSettings(model.defaultReaderSettings.with(\.lookUpLanguage, language))
        }
        updateSettings(settings.with(\.lookUpLanguage, language))
    }
    #endif
    /// Loads the whole open chapter and, near its end, the next one
    /// (docs/PRELOADING.md). Nil when preloading is off, for the tutorial,
    /// or with an image loader that has no chapter cache.
    private(set) var preloader: ChapterPreloader?
    /// Left or right is held and pages are flipping (`HoldFlip`), or were
    /// a moment ago: the page number shows.
    private(set) var isHoldFlipping = false
    @ObservationIgnored private var holdFlipTask: Task<Void, Never>?
    /// The way back after a jump (`ReaderPageReturn.swift`).
    var pageReturn = PageReturn()
    /// Apple TV: "Click to go back to page 12" is on screen.
    var isReturnOffered = false
    @ObservationIgnored var returnOfferTask: Task<Void, Never>?
    /// This profile's reading pace, for "6 min left" (`ReaderSession+Pace`).
    var paceBook = ReadingPaceBook()
    @ObservationIgnored var dwell = PageDwell()
    @ObservationIgnored var paceAnchor: PaceAnchor?
    @ObservationIgnored var paceNeedsSave = false
    /// The page the last `load` was asked to open at (nil resumes), so Try
    /// Again (`retry`) opens the chapter there.
    @ObservationIgnored private var requestedPage: Int?
    /// The Mac's Go to Page asks for one.
    var asksPage = false
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var lastSaved: SavedProgress?
    /// Last position written to local state.
    @ObservationIgnored private var lastLocal: SavedProgress?
    /// Which chapters this time in the reader has counted as finished.
    @ObservationIgnored let visit = ReadingVisit()
    /// Where each chapter was left during this session, by chapter id.
    @ObservationIgnored private var visitedPages: [String: Int] = [:]
    @ObservationIgnored private var started = false
    /// How long page turns settle before progress is written.
    @ObservationIgnored var saveDelay: Duration = .seconds(2)
    /// The vertical strip is moving (a finger, a fling, a held button,
    /// auto-scroll). Saving the position changes the app's saved state,
    /// and every screen that reads it, the ones behind the reader too,
    /// updates on the main thread: a dropped frame at each page boundary
    /// (John, 2026-12-08: "like a car running over a bump"). So while it
    /// moves, a page change only moves the page number; the position is
    /// written once the strip rests (`WebtoonStripController`), or at the
    /// latest `longestSaveWait` after the first postponed save.
    @ObservationIgnored var stripIsMoving = false {
        didSet {
            guard oldValue != stripIsMoving else { return }
            if stripIsMoving { return }
            postponedSaveSince = nil
            writeLocalProgress()
        }
    }
    /// The longest a save waits for a moving strip (auto-scroll can run
    /// for minutes).
    @ObservationIgnored var longestSaveWait: TimeInterval = 20
    /// When a save first waited for the strip to rest.
    @ObservationIgnored private var postponedSaveSince: CFTimeInterval?

    private struct SavedProgress: Equatable {
        var chapterID: String
        var page: Int
        var completed: Bool
    }

    /// - Parameter startPage: page to open at. Nil resumes from the
    ///   chapter's saved progress.
    init(model: AppModel, server: MangaServer, series: SeriesSummary, chapters: [Chapter],
         start: Chapter, startPage: Int? = nil, tutorial: ReadingMode? = nil,
         pipeline: (any ImageLoading)? = nil, thumbnailSize: CGSize = .zero) {
        self.model = model
        self.profile = model.activeProfile.id
        self.server = server
        // Lists like Recently Updated and Continue Reading don't say a
        // series' format; the chapter does. Fill it in so PDFs open left to
        // right and Reset to Default goes back there (#247).
        var series = series
        if series.format == nil, let format = start.format, format != .images { series.format = format }
        self.series = series
        // Reading follows the release picked for the series: its chapters,
        // with other groups' filling its gaps (docs/RELEASE_GROUPS.md).
        let choice = tutorial == nil ? model.releaseChoice(for: series.ref) : .all
        let picked = ReleaseGroups.chapters(chapters, for: choice)
        // A chapter outside the release (a bookmark) reads the whole list.
        let inRelease = picked.contains { $0.id == start.id }
        let list = inRelease ? picked : chapters
        self.releaseGroup = inRelease ? ReleaseGroups.resolved(choice, in: chapters).group : nil
        self.chapters = list.isEmpty ? [start] : list
        self.chapter = start
        self.requestedPage = startPage
        self.tutorial = tutorial.map { ReaderTutorial.Progress(mode: $0) }
        let settings = tutorial.map(TutorialSample.settings(for:)) ?? model.readerSettings(for: series)
        self.settings = settings
        self.navigator = ReaderNavigator(pageCount: 0, settings: settings)
        self.autoScrollLevel = WebtoonAutoScroll.nearestStep(model.autoScrollLevel)
        self.paceBook = ReaderPace.book(for: model, tutorial: tutorial != nil)
        openTiming.begin()
        if tutorial == nil, ChapterPreloadSettings.load().enabled,
           let pipeline = pipeline as? ImagePipeline, let cache = pipeline.chapterCache {
            let preloader = ChapterPreloader(pipeline: pipeline, cache: cache, server: server,
                                             thumbnailSize: thumbnailSize)
            preloader.nextChapter = { [weak self] chapter in
                guard let self, let i = self.chapters.firstIndex(where: { $0.id == chapter.id }),
                      i + 1 < self.chapters.count else { return nil }
                return self.chapters[i + 1]
            }
            preloader.onSize = { [weak self] chapterID, page, size in
                guard let self, self.chapter.id == chapterID, self.sizes[page] == nil else { return }
                self.reportSize(size, forPage: page)
            }
            self.preloader = preloader
        }
        seriesHasKoma = ReaderHintTracker.app?.knowsKoma(series.ref.storageKey) == true
        model.openReaders.add(self)
    }

    // MARK: Derived state

    /// The page anchoring what is on screen (first page of the spread).
    var currentPage: Int { navigator.currentPage }
    var currentSpread: Spread? { navigator.currentSpread }
    var visiblePages: [Int] { navigator.visiblePages }

    // MARK: Page failures

    func reportPageFailure(_ message: String, forPage page: Int) {
        pageFailures[page] = message
        if !pageSettled { pageSettled = true }
    }

    func reportPageLoaded(_ page: Int) {
        if pageFailures[page] != nil { pageFailures[page] = nil }
        if !pageSettled { pageSettled = true }
        turnTiming.shown(page)
        openTiming.shown(page)
    }

    /// Failed pages on screen right now.
    var visibleFailedPages: [Int] {
        guard edge == nil else { return [] }
        return visiblePages.filter { pageFailures[$0] != nil }
    }

    /// Reloads the failed pages on screen (Select on a failed page).
    /// Returns false if none had failed, so Select can do its usual job.
    @discardableResult
    func retryVisibleFailedPages() -> Bool {
        let failed = visibleFailedPages
        guard !failed.isEmpty else { return false }
        for page in failed { retryPage(page) }
        return true
    }

    /// Reloads one page that didn't load (its Try Again button).
    func retryPage(_ page: Int) {
        guard pageFailures[page] != nil else { return }
        pageFailures[page] = nil
        pageRetryTokens[page, default: 0] += 1
    }
    /// Non-nil while a chapter transition card is showing.
    var edge: ChapterEdge? { navigator.edge }
    var pageCount: Int { pages.count }

    var chapterIndex: Int? { chapters.firstIndex { $0.id == chapter.id } }

    var nextChapterInList: Chapter? {
        guard let i = chapterIndex, i + 1 < chapters.count else { return nil }
        return chapters[i + 1]
    }

    var previousChapterInList: Chapter? {
        guard let i = chapterIndex, i > 0 else { return nil }
        return chapters[i - 1]
    }

    /// "Next chapter is from <group>" where reading leaves the picked
    /// release for another group's chapter, or comes back to it.
    var releaseNote: String? {
        ReleaseHandoff.note(from: chapter, to: nextChapterInList, picked: releaseGroup)
    }

    /// The chapter on the other side of an edge, if there is one.
    func chapter(across edge: ChapterEdge) -> Chapter? {
        edge == .end ? nextChapterInList : previousChapterInList
    }

    /// The series reading moves on to after the last chapter (or after the
    /// list's number of chapters), when the reader plays a list
    /// (`ReaderUpNext`).
    @ObservationIgnored var upNext: ReaderUpNext? {
        didSet { upNextStart = chapterIndex }
    }
    /// The chapter the list opened this series at (index in reading
    /// order): chapters are counted from it for `ListMoveOn`.
    @ObservationIgnored private var upNextStart: Int?

    /// Whether the list moves on to its next series after the chapter at
    /// `index`: after the last chapter, or after every `moveOnAfter`
    /// chapters read from where the list opened the series.
    func movesOnToNextSeries(after index: Int) -> Bool {
        guard let upNext else { return false }
        if index + 1 >= chapters.count { return true }
        guard let start = upNextStart else { return false }
        return ListMoveOn.movesOn(after: index, start: start, chapters: upNext.moveOnAfter)
    }

    /// The series after this one in the list being played, once the
    /// chapter open is where the list moves on: the end card names it and
    /// turning past the card opens it.
    var upNextSeries: SeriesSummary? {
        guard let index = chapterIndex else { return nil }
        return upNextSeries(after: index)
    }

    /// `upNextSeries` after the chapter at `index` (the webtoon strip asks
    /// for each chapter break).
    func upNextSeries(after index: Int) -> SeriesSummary? {
        guard let upNext, movesOnToNextSeries(after: index) else { return nil }
        return upNext.next()
    }

    /// Where the list moves on before the series' last chapter: the
    /// chapter after this one, which Keep Reading opens instead of the next
    /// series. Nil at the last chapter or anywhere else.
    var keepReadingChapter: Chapter? {
        guard let next = nextChapterInList, upNextSeries != nil else { return nil }
        return next
    }

    /// Something to turn onto past this edge: a chapter, or after the last
    /// one the list's next series.
    func canLeave(across edge: ChapterEdge) -> Bool {
        chapter(across: edge) != nil || (edge == .end && upNextSeries != nil)
    }

    /// Closes this series (saving where reading got to) and opens the
    /// list's next one at its Continue chapter. `index`: the chapter the
    /// webtoon break follows, else the chapter open.
    @discardableResult
    func openUpNext(after index: Int? = nil) -> Bool {
        guard let upNext,
              let next = index.map({ upNextSeries(after: $0) }) ?? upNextSeries else { return false }
        // Moving on finishes the chapter, as in `load`.
        if index == nil || index == chapterIndex { navigator.finishStrip() }
        close()
        upNext.open(next)
        return true
    }

    /// The end card's Keep Reading, where the list would move on before
    /// the series' last chapter: stays in this series and opens its next
    /// chapter. The list offers the next series again after as many more.
    func keepReading() async {
        guard let next = keepReadingChapter else { return }
        await goOn(to: next)
    }

    func size(ofPage index: Int) -> PageSize? { sizes[index] }

    func page(_ index: Int) -> PageDescriptor? {
        pages.indices.contains(index) ? pages[index] : nil
    }

    // MARK: Loading

    func start() async {
        guard !started else { return }
        started = true
        if !isTutorial { model.noteReading(series) }
        await load(chapter: chapter, startPage: requestedPage)
    }

    /// Opens a chapter. `startPage` nil resumes saved progress (or page 0 if
    /// the chapter is read). Pass `Int.max` to open on the last page.
    func load(chapter: Chapter, startPage: Int? = nil) async {
        // Vertical reader: moving on from the last image finishes the chapter.
        if chapter.id == nextChapterInList?.id { navigator.finishStrip() }
        flushProgress()
        loadTask?.cancel()
        // The first chapter's open is timed from init (the tap).
        if !openTiming.isTiming { openTiming.begin() }
        self.chapter = chapter
        #if os(iOS)
        // Another chapter or a manga opens: what Read Aloud was reading is
        // done (its Live Activity goes).
        BookReadAloud.shared.readerOpened(self)
        lookup.readAloudPDF = nil
        #endif
        requestedPage = startPage
        isAutoScrolling = false
        stopAutoTurn()
        loadState = .loading
        download = nil
        pages = []
        sizes = [:]
        crops = [:]
        blankSides = [:]
        komaPairs = [:]
        pageFailures = [:]
        navigator = ReaderNavigator(pageCount: 0, settings: layoutSettings)
        lastSaved = nil
        lastLocal = nil
        pdfOutline = []
        textSearch.reset()
        let prefetched = preloader?.pageList(for: chapter.id)
        openTiming.mark("load")
        let task = Task { [server] in
            self.openTiming.mark("run")
            do {
                if let prefetched, !prefetched.isEmpty {
                    // Fetched while the last chapter was being read.
                    self.apply(pages: prefetched, chapter: chapter, startPage: startPage)
                    return
                }
                // A slow or briefly unreachable server gets a few tries
                // before the chapter shows its error card (which has Retry).
                let policy = ReaderDemo.isEnabled ? ReaderDemo.retryPolicy : RetryPolicy.pageLists
                let progress = DownloadProgress { [weak self] received, expected in
                    Task { @MainActor in self?.noteDownload(received: received, expected: expected, chapter: chapter) }
                }
                // A PDF is downloaded whole for as long as that takes (the
                // request's own idle timeout still catches a stall); a limit
                // on the whole attempt would cut a big one off.
                let isPDF = chapter.format == .pdf
                let loaded = try await DownloadProgress.$current.withValue(progress) {
                    try await policy.run(timingEachAttempt: !isPDF) { _ in try await server.pages(for: chapter) }
                }
                try Task.checkCancellation()
                guard !loaded.isEmpty else { throw DownloadError.noPages }
                self.openTiming.mark("fetched")
                self.apply(pages: loaded, chapter: chapter, startPage: startPage)
            } catch is CancellationError {
            } catch {
                guard self.chapter.id == chapter.id, !Task.isCancelled else { return }
                self.download = nil
                self.loadState = .failed(ConnectionErrorText.message(for: error))
            }
        }
        loadTask = task
        await task.value
    }

    func retry() async {
        await load(chapter: chapter, startPage: requestedPage)
    }

    private func noteDownload(received: Int64, expected: Int64?, chapter: Chapter) {
        guard self.chapter.id == chapter.id, loadState == .loading else { return }
        let status = DownloadStatus(received: received, expected: expected)
        // Page lists are a few KB; only a book file gets the bar.
        guard status.isWorthShowing else { return }
        download = status
    }

    private func apply(pages loaded: [PageDescriptor], chapter: Chapter, startPage: Int?) {
        guard self.chapter.id == chapter.id else { return }
        download = nil
        let ordered = loaded.sorted { $0.index < $1.index }
        pages = ordered
        var known: [Int: PageSize] = [:]
        for (i, page) in ordered.enumerated() { if let size = page.size { known[i] = size } }
        sizes = known
        let resume = startPage ?? model.resumePage(for: chapter, sessionPage: visitedPages[chapter.id])
        let sizeList: [PageSize?] = (0..<ordered.count).map { known[$0] }
        navigator = ReaderNavigator(sizes: sizeList, settings: layoutSettings, startPage: resume)
        clearPageReturn()
        openTiming.listed(openingOn: navigator.currentPage)
        loadState = .loaded
        preloader?.open(chapter, pages: ordered, at: navigator.currentPage)
        loadOutline(chapter: chapter, pages: ordered)
        #if os(iOS)
        loadReadAloud(chapter: chapter)
        #endif
        notePaceAfterMove()
        if ReaderHUDPolicy.pinned { showHUD() }
        showDirectionCueOnOpen()
    }

    // MARK: Direction cue

    /// Shows the reading-direction arrow the first time a chapter of this
    /// reader loads (not on later chapters: the book is already open).
    private func showDirectionCueOnOpen() {
        guard !directionCueShown else { return }
        directionCueShown = true
        guard settings.showsDirectionCue, !isTutorial, ReaderDirectionCuePolicy.isEnabled,
              !isMenuPresented else { return }
        directionCueEndedByInput = false
        isDirectionCueVisible = true
        let duration = directionCueDuration
        directionCueTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, self.isDirectionCueVisible else { return }
            self.directionCueEndedByInput = false
            self.isDirectionCueVisible = false
        }
    }

    /// Any press, touch or controller input: the arrow goes at once.
    func hideDirectionCue() {
        directionCueTask?.cancel()
        directionCueTask = nil
        guard isDirectionCueVisible else { return }
        directionCueEndedByInput = true
        isDirectionCueVisible = false
    }

    /// Webtoon reader: makes `chapter` current using pages the strip has
    /// already loaded, without a loading state, when the reader scrolls
    /// across a chapter boundary. Saves progress for the chapter it leaves.
    /// `atEnd`: as in `reportVisiblePage`.
    func adopt(chapter: Chapter, pages loaded: [PageDescriptor], sizes known: [Int: PageSize], page: Int, atEnd: Bool) {
        guard chapter.id != self.chapter.id else { return }
        flushProgress()
        loadTask?.cancel()
        self.chapter = chapter
        #if os(iOS)
        BookReadAloud.shared.readerOpened(self)
        lookup.readAloudPDF = nil
        loadReadAloud(chapter: chapter)
        #endif
        let ordered = loaded.sorted { $0.index < $1.index }
        pages = ordered
        sizes = known
        crops = [:]
        blankSides = [:]
        komaPairs = [:]
        pageFailures = [:]
        let sizeList: [PageSize?] = (0..<ordered.count).map { known[$0] }
        navigator = ReaderNavigator(sizes: sizeList, settings: layoutSettings, startPage: page)
        // Before the first save: scrolled back up into, a read chapter isn't being read again.
        if atEnd { navigator.finishStrip() }
        clearPageReturn()
        lastSaved = nil
        lastLocal = nil
        pdfOutline = []
        textSearch.reset()
        loadState = .loaded
        preloader?.open(chapter, pages: ordered, at: navigator.currentPage)
        loadOutline(chapter: chapter, pages: ordered)
        progressChanged()
    }

    /// Moves to the next chapter in reading order. Returns false at the end.
    @discardableResult
    func nextChapter() async -> Bool {
        // After the last chapter of a series in a list Start Reading
        // opened: on to the list's next series (John, 2026-12-15).
        guard let next = nextChapterInList else { return openUpNext() }
        // After the list's number of chapters (John, 2026-12-21): on to
        // the next series too; the card's Keep Reading stays.
        if upNextSeries != nil, openUpNext() { return true }
        await goOn(to: next)
        return true
    }

    /// A chapter left partway opens where it was left, not on its first page.
    private func goOn(to chapter: Chapter) async {
        await load(chapter: chapter, startPage: model.pageGoingOn(to: chapter, sessionPage: visitedPages[chapter.id]))
    }

    /// Moves to the previous chapter, opening on its last page.
    @discardableResult
    func previousChapter() async -> Bool {
        guard let previous = previousChapterInList else { return false }
        await load(chapter: previous, startPage: Int.max)
        return true
    }

    // MARK: PDF chapters (outline)

    /// Reads the PDF's outline in the background (it may download the file
    /// once, `PDFOutlineLoader`); the Chapters tab's "In This Book" list and the chapter buttons
    /// appear when it arrives.
    private func loadOutline(chapter: Chapter, pages: [PageDescriptor]) {
        guard chapter.format == .pdf, !isTutorial else { return }
        let server = self.server
        Task { [weak self] in
            let outline = await PDFOutlineLoader.shared.outline(for: chapter, pages: pages, server: server)
            guard let self, self.chapter.id == chapter.id else { return }
            self.pdfOutline = outline
        }
    }

    var outlineStops: [PDFOutlineNav.Stop] { PDFOutlineNav.stops(pdfOutline, pageCount: pageCount) }
    /// The PDF has two or more chapters to move between.
    var hasOutline: Bool { PDFOutlineNav.hasChapters(outlineStops) }
    var currentOutlineStop: PDFOutlineNav.Stop? { PDFOutlineNav.current(in: outlineStops, page: currentPage) }

    func outlineStop(forward: Bool) -> PDFOutlineNav.Stop? {
        let stops = outlineStops
        guard PDFOutlineNav.hasChapters(stops) else { return nil }
        return forward ? PDFOutlineNav.next(in: stops, page: currentPage)
                       : PDFOutlineNav.previous(in: stops, page: currentPage)
    }

    /// Opens the start of the next or previous chapter of this PDF.
    func goToOutline(forward: Bool) {
        guard let stop = outlineStop(forward: forward) else { return }
        jump(toPage: stop.page)
    }

    /// Opens the options on the Chapters tab, where a PDF's own chapters
    /// come first.
    func openContents() { openMenu(tab: "chapters") }

    /// Nil: the menu's own first tab.
    func openMenu(tab: String?) {
        overlay = .menu
        menuTab = tab
        isMenuPresented = true
    }

    // MARK: PDF text search

    /// A PDF chapter is open, so its words can be searched (scanned PDFs
    /// say they have none once read).
    var canSearchText: Bool { chapter.format == .pdf && !isTutorial && loadState == .loaded && pageCount > 0 }

    /// Searches the open PDF (`ReaderTextSearch`). A hit's section is its
    /// page index: `jump(toPage:)` opens it.
    func searchText(_ query: String) {
        guard canSearchText else { return }
        textSearch.search(query, chapter: chapter, pages: pages, server: server)
    }

    /// "Page 12", or with the PDF's own chapter: "The Storm · Page 12".
    func textSearchHeading(_ hit: BookSearchHit) -> String {
        let chapter = hasOutline ? PDFOutlineNav.current(in: outlineStops, page: hit.section)?.title : nil
        return ReaderTextSearch.heading(page: hit.section, chapter: chapter)
    }

    /// Opens the next or previous chapter (a game controller's triggers, the
    /// Mac's menu). Does nothing past either end of the list.
    func jumpChapter(forward: Bool) {
        hideDirectionCue()
        guard let target = forward ? nextChapterInList : previousChapterInList else { return }
        Task { await goOn(to: target) }
    }

    // MARK: Navigation

    /// A remote press in the paged reader. Handles chapter transitions:
    /// the first press past an edge shows the transition card, the second
    /// opens the next (or previous) chapter.
    @discardableResult
    func turn(_ direction: ScreenDirection, stepsKoma: Bool = true) -> PageTurnResult {
        hideDirectionCue()
        guard loadState == .loaded, !isHeld else { return .none }
        // A tap or key on a 4-koma page moves to its next panel pair first.
        if stepsKoma, komaStep?(direction) == true {
            // A step is a turn for the page timer and a held key.
            restartAutoTurnInterval()
            return .moved
        }
        let result = navigator.turn(direction)
        handle(result)
        return result
    }

    func forward() { hideDirectionCue(); guard loadState == .loaded, !isHeld, !stepKoma(forward: true) else { return }; handle(navigator.forward()) }
    func backward() { hideDirectionCue(); guard loadState == .loaded, !isHeld, !stepKoma(forward: false) else { return }; handle(navigator.backward()) }

    /// The page timer (and anything else that reads on) steps through a
    /// 4-koma page's pairs before the page turns.
    func stepKoma(forward: Bool) -> Bool {
        let side: ScreenDirection = forward == (settings.direction == .leftToRight) ? .right : .left
        guard komaStep?(side) == true else { return false }
        restartAutoTurnInterval()
        return true
    }

    private func handle(_ result: PageTurnResult) {
        switch result {
        case .moved, .showTransition:
            if case .moved = result, edge == nil { turnTiming.begin(pages: visiblePages) } else { turnTiming.end() }
            notePageTurnForReturn()
            note(.turnPage)
            progressChanged()
            // Turned by hand while paused: the timer is off until Play.
            pausedAutoTurn = nil
            restartAutoTurnInterval()
        case .leaveChapter(let edge):
            guard canLeave(across: edge) else { return }
            Task {
                if edge == .end { await nextChapter() } else { await previousChapter() }
            }
        case .none:
            break
        }
    }

    /// Webtoon reader: the page now at the top of the screen, and whether
    /// the chapter's end is on it (`WebtoonLayout.readingPosition`).
    func reportVisiblePage(_ page: Int, atEnd: Bool) {
        guard loadState == .loaded, page != navigator.currentPage || navigator.edge != nil
                || (atEnd && !navigator.stripFinished) else { return }
        // Scrolling on, not the strip settling where a jump landed.
        if abs(page - navigator.currentPage) == 1 { notePageTurnForReturn() }
        navigator.go(toPage: page)
        if atEnd { navigator.finishStrip() }
        progressChanged()
    }

    /// Jumps the paged reader to a page.
    func go(toPage page: Int) {
        // A jump while Play/Pause holds the timer: off until Play.
        if page != currentPage { pausedAutoTurn = nil }
        navigator.go(toPage: page)
        progressChanged()
    }

    /// Opens the page scrubber: in place of the menu (its Pages button), or
    /// straight from the page (paged reader, Down at the bottom).
    func openScrubber(fromMenu: Bool = true) {
        guard loadState == .loaded, pageCount > 0 else { return }
        scrubberFromMenu = fromMenu && isMenuPresented
        overlay = .scrubber
        isMenuPresented = true
    }

    /// The Mac's Home and End.
    func jumpToEnd(forward: Bool) {
        if !isHeld { jump(toPage: forward ? pageCount - 1 : 0) }
    }

    /// Opens a page of this chapter from the scrubber, in either reader,
    /// and closes the scrubber.
    func jump(toPage page: Int) {
        guard loadState == .loaded, pageCount > 0 else { return }
        let page = min(max(0, page), pageCount - 1)
        let from = currentPage
        isMenuPresented = false
        go(toPage: page)
        if settings.mode == .webtoon {
            pageJump = PageJump(chapterID: chapter.id, page: page)
        }
        noteJump(from: from)
    }

    /// Records a page's pixel size once its image is known.
    func reportSize(_ size: PageSize, forPage page: Int) {
        guard pages.indices.contains(page), sizes[page] != size else { return }
        sizes[page] = size
        navigator.setSize(size, forPage: page)
    }

    func crop(ofPage index: Int) -> CropInsets? { crops[index] }

    /// The page's blank (paper) sides, once detected: the paged swipe joins
    /// pages edge to edge only where art meets art (`PageSwipe.joins`).
    func blankSides(ofPage index: Int) -> PageSides? { blankSides[index] }

    /// Margins are found for Crop Borders, and on touch screens always, for
    /// the swipe's blank sides.
    var detectsMargins: Bool {
        #if os(iOS)
        true
        #else
        settings.cropBorders
        #endif
    }

    /// Records a page's detected margins. The crop only changes layout
    /// while Crop Borders is on.
    func reportMargins(_ margins: PageMargins, forPage page: Int) {
        guard pages.indices.contains(page) else { return }
        if crops[page] != margins.crop { crops[page] = margins.crop }
        if blankSides[page] != margins.blank { blankSides[page] = margins.blank }
    }

    /// Panel by Panel (John, 2026-12-19): 4-koma pages are read two panels
    /// at a time in the paged reader, on every device and in every page
    /// layout: such a page shows on its own, as a wide one does.
    var detectsKoma: Bool { komaIsOn && settings.mode == .paged && !isTutorial }
    var komaIsOn: Bool { settings.fourKoma != .off }
    /// 4-koma pages were found in this series, now or before on this
    /// device, or its server tags it 4-Koma (`FourKoma.isTag`).
    private(set) var seriesHasKoma = false
    @ObservationIgnored private var seriesHasKomaTag = false
    func noteSeriesTags(_ names: [String]) {
        guard FourKoma.isTag(names) else { return }
        seriesHasKomaTag = true
        seriesHasKoma = true
    }
    /// The options lead with Panel by Panel: also in a series with its own
    /// choice, so one turned off can be turned on again.
    var offersKoma: Bool {
        settings.mode == .paged && !isTutorial
            && (seriesHasKoma || settings.fourKoma != model.libraryDefaultReaderSettings(for: series).fourKoma)
    }
    /// "Panel by panel" shows over the page (`ReaderKomaPill`).
    private(set) var isKomaPillShown = false
    /// A 4-koma page just zoomed to its first panels. The first time in a
    /// series, a pill says so for 4 seconds; a 4-Koma tag means it's no
    /// surprise, so none then (John, 2026-12-23).
    func noteKomaZoomed() {
        guard ReaderHintTracker.app?.takeKomaHint(for: series.ref.storageKey) == true, !seriesHasKomaTag else { return }
        isKomaPillShown = true
        Task { [weak self] in
            // UI tests get longer, as Undo does (`UndoCenter.duration`).
            try? await Task.sleep(for: .seconds(ProcessInfo.processInfo.arguments.contains("-uiTesting") ? 20 : 4))
            self?.isKomaPillShown = false
        }
    }
    /// The paged reader's step to the next or previous pair on a 4-koma
    /// page, or (iOS) its slide to the other half of a split wide page;
    /// false when there's none that way and the page turns at once.
    @ObservationIgnored var komaStep: ((ScreenDirection) -> Bool)?

    func komaPairs(ofPage index: Int) -> [CropInsets]? { komaPairs[index] }

    /// Records a page's panel pairs, found for `direction`; a page with
    /// none stays whole. Pairs found before the direction changed are turned around.
    func reportKomaPairs(_ pairs: [CropInsets], forPage page: Int, direction: ReadingDirection) {
        let pairs = direction == settings.direction ? pairs : KomaStripDetector.flipped(pairs)
        guard pages.indices.contains(page), komaPairs[page] != pairs else { return }
        komaPairs[page] = pairs
        guard !pairs.isEmpty else { return }
        seriesHasKoma = true
        showKomaPagesAlone()
    }

    private func showKomaPagesAlone() {
        navigator.setAlonePages(detectsKoma ? Set(komaPairs.filter { !$0.value.isEmpty }.keys) : [])
    }

    // MARK: Settings

    /// Applies settings live and saves what changed for this series (only
    /// the changed settings become its own; the rest follow the default).
    func updateSettings(_ newSettings: ReaderSettings) {
        guard newSettings != settings else { return }
        let old = settings
        follow(newSettings)
        guard !isTutorial else { return }
        model.recordReaderSettingsChange(from: old, to: newSettings, for: series)
    }

    /// Applies settings that are saved already (the Mac's Settings window).
    func follow(_ newSettings: ReaderSettings) {
        guard newSettings != settings else { return }
        let old = settings
        settings = newSettings
        // Panel views are kept in reading order; the visible page isn't
        // detected again, so turn them around here.
        if old.direction != newSettings.direction { komaPairs = komaPairs.mapValues(KomaStripDetector.flipped) }
        // The vertical reader has no page timer: a paused one would linger.
        if newSettings.mode != .paged { stopAutoTurn() }
        navigator.updateSettings(layoutSettings)
        showKomaPagesAlone()
    }

    /// Sets the auto-scroll / page-turn speed. Only named steps are used
    /// (`WebtoonAutoScroll.steps`). The options' steppers save it for the
    /// profile; a swipe, click or key while auto-scrolling (`save: false`)
    /// changes it for this reading only, so a stray touch never becomes
    /// the speed every later chapter starts at.
    func setAutoScrollLevel(_ level: Int, save: Bool = true) {
        let level = WebtoonAutoScroll.nearestStep(level)
        guard level != autoScrollLevel else { return }
        autoScrollLevel = level
        restartAutoTurnInterval()
        if save { model.setAutoScrollLevel(level) }
        note(.changeSpeed)
    }

    // MARK: Remote: Play/Pause, HUD, Back

    /// Play/Pause pressed (`ReaderRemoteCatcher`): closes the options if
    /// they're open, otherwise plays.
    func playPausePressed() {
        hideDirectionCue()
        if isMenuPresented {
            isMenuPresented = false
        } else {
            togglePlay()
        }
    }

    /// Play/Pause held: the one route to the reader options.
    func playPauseHeld() {
        hideDirectionCue()
        guard !(isMenuPresented && overlay == .scrubber && scrubberFromMenu) else {
            overlay = .menu
            scrubberFromMenu = false
            return
        }
        isMenuPresented.toggle()
    }

    /// The reader's "play": auto-scroll in the vertical reader, the
    /// page-turn timer in the page reader.
    func togglePlay() {
        guard loadState == .loaded else { return }
        // One controller press can arrive both as X and as a Play/Pause
        // press; the second toggle is dropped.
        let now = CACurrentMediaTime()
        guard now - lastPlayToggle > 0.3 else { return }
        lastPlayToggle = now
        #if os(iOS)
        // Only one of them turns the pages.
        if BookReadAloud.shared.isPlaying(chapter: chapter, series: series.ref) { BookReadAloud.shared.pause() }
        #endif
        if settings.mode == .webtoon {
            // While annotating the strip holds still (`pageTurnsLocked`).
            guard !pageTurnsLocked else { return }
            webtoonInput?.toggleAutoScroll()
        } else if isAutoTurning {
            pauseAutoTurn()
        } else {
            startAutoTurn()
        }
    }

    /// Paged reader: turns forward every `WebtoonAutoScroll.secondsPerPage`
    /// at the profile's speed, and stops at the end of the chapter (the
    /// transition card), when the options open, or on Play/Pause. Any page
    /// turn starts a fresh interval; zooming in pauses it.
    func startAutoTurn() {
        guard settings.mode == .paged, loadState == .loaded, !isAutoTurning, !pageTurnsLocked,
              edge == nil || autoTurnCarriesOn else { return }
        isAutoTurning = true
        var countdown: PageTurnCountdown
        if var held = pausedAutoTurn {
            // Play after Pause: on from where the ring stopped.
            held.changeDuration(edge == nil ? WebtoonAutoScroll.secondsPerPage(autoScrollLevel) : Self.finishedCardHold)
            if !isZoomed { held.resume(at: Self.clock) }
            countdown = held
        } else {
            countdown = PageTurnCountdown(duration: edge == nil ? WebtoonAutoScroll.secondsPerPage(autoScrollLevel)
                                                                : Self.finishedCardHold,
                                          now: Self.clock)
            if isZoomed { countdown.pause(at: Self.clock) }
        }
        pausedAutoTurn = nil
        autoTurnCountdown = countdown
        note(.startPlay)
        scheduleAutoTurn()
    }

    /// Play/Pause while the timer runs: it stops turning and the ring holds
    /// where it is until the next Play.
    func pauseAutoTurn() {
        guard isAutoTurning, var countdown = autoTurnCountdown else { return stopAutoTurn() }
        countdown.pause(at: Self.clock)
        stopAutoTurn()
        pausedAutoTurn = countdown
    }

    /// Stops the timer altogether; the next Play starts a fresh interval.
    func stopAutoTurn() {
        autoTurnTask?.cancel()
        autoTurnTask = nil
        autoTurnCountdown = nil
        pausedAutoTurn = nil
        if isAutoTurning {
            isAutoTurning = false
            note(.stopPlay)
        }
    }

    /// The clock `PageTurnCountdown` runs on: the same one as a
    /// `TimelineView` date, so the ring and the timer agree.
    static var clock: Double { Date().timeIntervalSinceReferenceDate }

    /// Sleeps until the countdown is due, then turns. Nothing is scheduled
    /// while it's paused (zoomed in).
    private func scheduleAutoTurn() {
        autoTurnTask?.cancel()
        autoTurnTask = nil
        guard isAutoTurning, let countdown = autoTurnCountdown, !countdown.isPaused else { return }
        let wait = countdown.remaining(at: Self.clock)
        autoTurnTask = Task { [weak self] in
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard !Task.isCancelled, let self, self.isAutoTurning else { return }
            if self.edge == .end {
                // The chapter-finished card has had its moment: on into
                // the next chapter, still playing.
                guard self.autoTurnCarriesOn else { return self.stopAutoTurn() }
                await self.nextChapter()
                if self.loadState == .loaded, !self.isMenuPresented { self.startAutoTurn() }
                return
            }
            self.forward()
            if self.edge == .end, self.autoTurnCarriesOn {
                // Hold on the chapter-finished card while its ring plays,
                // then a moment more (John, 2026-12-13).
                self.autoTurnCountdown?.restart(at: Self.clock, duration: Self.finishedCardHold)
                self.scheduleAutoTurn()
            } else if self.edge != nil {
                self.stopAutoTurn()
            } else if self.autoTurnCountdown?.isDue(at: Self.clock) == true {
                // The turn didn't move (nothing restarted the interval).
                self.restartAutoTurnInterval()
            }
        }
    }

    /// How long the page timer stays on the chapter-finished card before
    /// it opens the next chapter: the ring's motion (1.3 s), time to take in
    /// the card, then a second more (John, 2026-12-13: "2~3 seconds until
    /// the chapter finished animation finishes playing then additional
    /// second afterward").
    static let finishedCardHold: Double = 3.5

    /// The page timer goes on past the end of this chapter: there is a next
    /// one. After the last chapter it stops on the series-finished card.
    /// Past the end card into the next chapter. Not where a list moves on
    /// to its next series: the timer stops there, as at a series' end.
    var autoTurnCarriesOn: Bool { edge == .end && chapter(across: .end) != nil && upNextSeries == nil }

    /// A page turned or the speed changed while the timer runs: a full
    /// interval from now at the current speed.
    private func restartAutoTurnInterval() {
        guard isAutoTurning, autoTurnCountdown != nil else { return }
        autoTurnCountdown?.restart(at: Self.clock,
                                   duration: edge == .end ? Self.finishedCardHold
                                                          : WebtoonAutoScroll.secondsPerPage(autoScrollLevel))
        if isZoomed { autoTurnCountdown?.pause(at: Self.clock) }
        scheduleAutoTurn()
    }

    /// An arrow has been held long enough: pages flip and the page number
    /// shows until a moment after it is let go.
    func beginHoldFlip() {
        holdFlipTask?.cancel()
        holdFlipTask = nil
        hideDirectionCue()
        if !isHoldFlipping { isHoldFlipping = true }
    }

    func endHoldFlip() {
        holdFlipTask?.cancel()
        holdFlipTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(HoldFlip.pageNumberLinger))
            guard !Task.isCancelled else { return }
            self?.isHoldFlipping = false
        }
    }

    /// Select on the Siri Remote: on the end card where a list moves on
    /// before the series' last chapter, keeps reading this series;
    /// anywhere else shows or hides the bars.
    func selectPressed() {
        if edge == .end, keepReadingChapter != nil, !isMenuPresented {
            Task { await keepReading() }
        } else {
            toggleHUD()
        }
    }

    /// A tap on the touch surface: shows the page number (or hides it).
    func toggleHUD() {
        hideDirectionCue()
        if isHUDVisible { hideHUD() } else { showHUD() }
    }

    /// Shows the page number and reading info until the next tap or Menu.
    /// No timer: turning pages (click or swipe, zoomed or not) keeps them up.
    func showHUD() {
        guard !isMenuPresented else { return }
        isHUDVisible = true
        // The tap that shows the page number also shows the way back.
        refreshReturnOffer()
        note(.showPageNumber)
    }

    func hideHUD() {
        if isHUDVisible { isHUDVisible = false }
    }

    /// Menu (Back) belongs to the open options or page scrubber, whatever
    /// has focus (`ReaderRemoteCatcher.takesMenu`), so it can never fall
    /// through to the full-screen cover and close the reader. Also true
    /// just after a controller's ☰, whose Back echo `back()` ignores.
    var menuTakesBack: Bool {
        !isEditingNote && (isMenuPresented || CACurrentMediaTime() - lastGamepadMenu < 0.35)
    }

    /// A bookmark note editor is open over the options (Apple TV: full
    /// screen). Menu then belongs to the editor and its keyboard, so it
    /// closes those one at a time and never the options behind them.
    var isEditingNote = false

    /// Menu (Back): closes the top layer. Returns false when nothing was
    /// open, so the caller closes the reader. Order (docs/READER_CONTROLS.md
    /// section 5): an open list of choices in the options, the scrubber
    /// (back to the options if it came from them), options, page number,
    /// then auto-scroll or the page-turn timer. The paged reader zooms out
    /// before asking here.
    @discardableResult
    func back() -> Bool {
        hideDirectionCue()
        if CACurrentMediaTime() - lastGamepadMenu < 0.35 { return true }
        if isMenuPresented {
            if overlay == .menu, menuPicker != nil {
                // ReaderMenu puts focus back on the row.
                menuPicker = nil
            } else if overlay == .scrubber, scrubberFromMenu {
                overlay = .menu
                scrubberFromMenu = false
            } else {
                isMenuPresented = false
            }
            return true
        }
        if isHUDVisible {
            hideHUD()
            return true
        }
        if isAutoScrolling {
            isAutoScrolling = false
            return true
        }
        if isAutoTurning {
            stopAutoTurn()
            return true
        }
        return false
    }

    // MARK: Tutorial

    /// Something the person did, for the tutorial's current step.
    func note(_ goal: ReaderTutorial.Goal) {
        guard tutorial != nil else { return }
        tutorial?.record(goal)
    }

    /// Paged reader: the page was zoomed in or out (the view owns zoom).
    func noteZoom(_ zoomed: Bool) {
        isZoomed = zoomed
        // The page-turn timer holds still while the page is zoomed in.
        if isAutoTurning {
            if zoomed { autoTurnCountdown?.pause(at: Self.clock) } else { autoTurnCountdown?.resume(at: Self.clock) }
            scheduleAutoTurn()
        }
        note(zoomed ? .zoomIn : .zoomOut)
    }

    // MARK: Touch screens

    /// The paged reader is zoomed in (side taps then don't turn).
    private(set) var isZoomed = false

    /// The reader's window is taller than wide. Portrait shows single pages
    /// (`ReaderTouch.effectiveLayout`); the saved layout isn't changed.
    /// Always false on Apple TV.
    var isPortrait = false {
        didSet {
            guard isPortrait != oldValue else { return }
            navigator.updateSettings(layoutSettings)
        }
    }

    #if targetEnvironment(macCatalyst)
    /// The window is in the Two Pages space.
    var windowAsksTwoPages = false {
        didSet { if windowAsksTwoPages != oldValue { navigator.updateSettings(layoutSettings) } }
    }
    #endif

    /// `settings` as the navigator pairs pages with them.
    var layoutSettings: ReaderSettings {
        var s = settings
        #if targetEnvironment(macCatalyst)
        // Two pages, asked for by the setting or the space, only while they fit.
        if s.layout == .double || windowAsksTwoPages { s.layout = .automatic }
        #endif
        s.layout = ReaderTouch.effectiveLayout(s.layout, portrait: isPortrait)
        s.webtoonWidth = ReaderTouch.effectiveWebtoonWidth(s.webtoonWidth, portrait: isPortrait,
                                                           foldsWide: FoldLine.current?.isVertical == true)
        return s
    }

    /// Vertical reader: one step down or up (touch tap zones).
    func scrollStep(forward: Bool) {
        hideDirectionCue()
        guard loadState == .loaded, !isHeld else { return }
        webtoonInput?.scrollStep(forward: forward)
    }

    /// Vertical reader: the next or previous page's top to the top (keyboard).
    func jumpWebtoonPage(forward: Bool) {
        hideDirectionCue()
        guard loadState == .loaded, !isHeld else { return }
        webtoonInput?.jumpPage(forward: forward)
    }

    /// Tutorial only: bookmarks the page on screen in memory.
    func toggleTutorialBookmark() {
        let page = min(currentPage, max(0, pageCount - 1))
        if tutorialBookmarks.contains(page) {
            tutorialBookmarks.remove(page)
            show(ReaderNotice(text: "Bookmark removed", systemImage: "bookmark.slash"))
        } else {
            tutorialBookmarks.insert(page)
            show(ReaderNotice(text: "Bookmarked page \(page + 1)", systemImage: "bookmark.fill"))
        }
        note(.bookmark)
    }

    // MARK: Game controller

    /// The webtoon strip, while it's on screen, for controller input that
    /// only it can carry out.
    @ObservationIgnored weak var webtoonInput: WebtoonInputTarget?

    #if os(iOS)
    /// The page reader's zoom, while it's on screen (true zooms in, false
    /// out), for a controller's A and for B and Esc.
    @ObservationIgnored var zoomPage: ((_ zoomIn: Bool) -> Void)?
    #if targetEnvironment(macCatalyst)
    /// The page reader's zoom, for the menus.
    @ObservationIgnored var zoomTo: ((MacReader.Zoom) -> Void)?
    #endif
    /// Shows or hides the reader's bars, where iPhone and iPad show the page
    /// number (a controller's View / Share button).
    @ObservationIgnored var toggleChrome: (() -> Void)?
    #endif

    /// A game controller button (see `GamepadMapping`).
    func handleController(_ button: GamepadButton) {
        hideDirectionCue()
        guard let action = GamepadMapping.action(for: button, mode: settings.mode,
                                                 menuOpen: isMenuPresented) else { return }
        switch action {
        case .toggleMenu:
            lastGamepadMenu = CACurrentMediaTime()
            isMenuPresented.toggle()
        case .jumpChapter(let forward):
            // In a PDF with chapters of its own, L1/R1 move between those,
            // as in the book reader; at either end they open the next or
            // previous book.
            if hasOutline, outlineStop(forward: forward) != nil {
                goToOutline(forward: forward)
            } else {
                jumpChapter(forward: forward)
            }
        case .turnPage(let direction):
            if settings.mode == .webtoon {
                webtoonInput?.jumpPage(forward: direction == .right)
            } else {
                turn(direction)
            }
        case .togglePlay:
            togglePlay()
        case .toggleBookmark:
            toggleBookmark()
        case .toggleHUD:
            #if os(iOS)
            toggleChrome?()
            #else
            toggleHUD()
            #endif
        case .click:
            // A on iPhone and iPad: the remote's click (Apple TV gets that
            // from the focus engine, so never sends this).
            #if os(iOS)
            if retryVisibleFailedPages() { return }
            if isZoomed { zoomPage?(false) } else { _ = clickTakesReturnOffer() }
            #else
            break
            #endif
        case .zoomIn:
            #if os(iOS)
            zoomPage?(true)
            #else
            break
            #endif
        }
    }

    /// A game controller stick moved (GameController axes, -1...1).
    func handleControllerStick(x: Double, y: Double) {
        if abs(x) > 0.3 || abs(y) > 0.3 { hideDirectionCue() }
        let active = settings.mode == .webtoon && !isMenuPresented && !pageTurnsLocked
        webtoonInput?.stickMoved(y: active ? y : 0)
    }

    // MARK: Progress

    private var pendingProgress: SavedProgress? {
        guard loadState == .loaded, pageCount > 0, belongsToActiveProfile else { return nil }
        return SavedProgress(chapterID: chapter.id,
                             page: min(navigator.progressPage, pageCount - 1),
                             completed: navigator.isChapterComplete)
    }

    /// Saves the position locally right away and schedules the server push.
    private func progressChanged() {
        // Read back to a 4-koma page that waited (`ReaderNavigator.setAlonePages`).
        if detectsKoma { showKomaPagesAlone() }
        preloader?.moved(to: navigator.currentPage)
        notePaceAfterMove()
        if stripIsMoving {
            notePageShownWhileMoving()
        } else {
            writeLocalProgress()
        }
        scheduleSave()
    }

    /// A page change while the strip moves: only the reading clock (stats)
    /// hears of it now; `writeLocalProgress` follows when it rests.
    private func notePageShownWhileMoving() {
        guard !isTutorial, let progress = pendingProgress else { return }
        visitedPages[progress.chapterID] = progress.page
        model.notePageShown(chapter: chapter, series: series, page: progress.page)
    }

    /// The vertical strip moved by `points` (Webtoon Distance). A point is
    /// about 0.17 mm on iPhone and iPad and about 0.6 mm on a living-room
    /// TV, so the distance is roughly what the eye followed.
    func noteScrolled(points: CGFloat) {
        guard !isTutorial, belongsToActiveProfile else { return }
        #if os(tvOS)
        let metresPerPoint = 0.0006
        #else
        let metresPerPoint = 0.00017
        #endif
        model.noteScrolled(metres: Double(points) * metresPerPoint)
    }

    /// Whether a save that's due should wait for the strip to rest.
    private func saveWaitsForStrip() -> Bool {
        guard stripIsMoving else { return false }
        let now = CACurrentMediaTime()
        let since = postponedSaveSince ?? now
        postponedSaveSince = since
        return now - since < longestSaveWait
    }

    /// Writes the position to this profile's saved state if it moved. Cheap
    /// enough for every page turn; survives the app being killed.
    private func writeLocalProgress() {
        guard !isTutorial, let progress = pendingProgress else { return }
        visitedPages[progress.chapterID] = progress.page
        guard progress != lastLocal else { return }
        lastLocal = progress
        model.recordLocalProgress(chapter: chapter, series: series, page: progress.page, completed: progress.completed,
                                  visit: visit)
    }

    private func scheduleSave() {
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            // A moving strip: wait for it to rest (`stripIsMoving`).
            while self?.saveWaitsForStrip() == true {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
            }
            self?.postponedSaveSince = nil
            self?.flushProgress()
        }
    }

    /// Writes progress now if it changed since the last save.
    func flushProgress() {
        saveTask?.cancel()
        saveTask = nil
        savePace()
        writeLocalProgress()
        guard !isTutorial, let progress = pendingProgress, progress != lastSaved else { return }
        // Never move a finished chapter back to unread.
        if let last = lastSaved, last.chapterID == progress.chapterID, last.completed, !progress.completed { return }
        lastSaved = progress
        let chapter = self.chapter
        let series = self.series
        let model = self.model
        model.startRecordingProgress(chapter: chapter, series: series,
                                     page: progress.page, completed: progress.completed, visit: visit,
                                     quietly: !progress.completed)
    }

    @ObservationIgnored private(set) var refreshedOnClose = false

    /// Call when the reader closes. Posters of the series pick up the new
    /// progress once the save lands.
    func close() {
        model.openReaders.remove(self)
        flushProgress()
        #if os(iOS)
        BookReadAloud.shared.readerClosed(self)
        #endif
        if !isTutorial { model.stopReadingClock(for: chapter.seriesRef) }
        model.showQuietChanges()
        loadTask?.cancel()
        preloader?.stop()
        stopAutoTurn()
        isAutoScrolling = false
        holdFlipTask?.cancel()
        returnOfferTask?.cancel()
        directionCueTask?.cancel()
        textSearch.reset()
        // The view closes it on Menu and again on disappear.
        if !refreshedOnClose, !isTutorial {
            refreshedOnClose = true
            noteOnDeck()
            model.refreshSeriesProgress(series.ref)
        }
    }

    /// Whether closing now leaves the series On Deck: the chapter loaded and
    /// this isn't the end of the last chapter (`noteOnDeck`). The swipe to
    /// close asks before it moves the reader, so the reader can close into
    /// the bar instead of sliding off (`OnDeckZoom`).
    var goesOnDeckOnClose: Bool {
        guard !isTutorial, let progress = pendingProgress else { return false }
        return OnDeckRule.keeps(chapterFinished: progress.completed, isLastChapter: nextChapterInList == nil)
    }

    /// Leaves the series On Deck (iPhone and iPad) unless the reader closed
    /// at the end of the last chapter. Nothing when the chapter never loaded.
    private func noteOnDeck() {
        guard let progress = pendingProgress else { return }
        model.noteReaderClosed(series: series, chapter: chapter, chapterCount: chapters.count,
                               isLastChapter: nextChapterInList == nil, chapterFinished: progress.completed,
                               page: progress.page, pageCount: pageCount)
    }
}

extension ReaderSession: OpenReader {}
