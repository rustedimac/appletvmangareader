import Foundation
import os
import Observation
import UIKit
import MangaCore
#if os(iOS)
import WebKit
#endif

/// State for reading one text book (EPUB or plain text): which chapter and
/// section is open, the laid-out pages, the settings, and progress saving.
/// The image readers use `ReaderSession`; this is its counterpart for
/// reflowable text.
///
/// - Sections load from the server one at a time (`BookProviding`) and are
///   laid out for the current screen and settings. The next and previous
///   sections are fetched ahead, so turning across a section is instant.
/// - `turn(forward:)` moves one screen. Past the last page of a chapter it
///   shows an end card; another press opens the next text chapter.
/// - Changing a setting or the screen size lays everything out again and
///   keeps the same place in the text.
/// - Progress: the section index goes to the server (Kavita's page number)
///   through `AppModel.recordProgress`; the position inside the section is
///   kept locally in `AppModel.bookPositions`.
/// The book reader drawer's tabs.
enum BookMenuTab: String, CaseIterable, Identifiable {
    case settings
    case contents
    case bookmarks
    case search

    var id: String { rawValue }
    var title: String { rawValue.capitalized }
}

@MainActor
@Observable
final class BookReaderSession {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed(String)
    }

    let series: SeriesSummary
    let chapters: [Chapter]
    @ObservationIgnored let server: BookProviding

    private(set) var chapter: Chapter
    private(set) var manifest: BookManifest?
    private(set) var loadState: LoadState = .loading
    /// The profile's book settings as saved; every edit goes here.
    private(set) var saved: BookSettings
    /// `saved` as this series reads it, for drawing
    /// (`BookSettings.resolved(for:appIsDark:)`).
    private(set) var settings: BookSettings
    private(set) var cursor = BookCursor() {
        didSet {
            guard cursor != oldValue else { return }
            // Read on into another section: Find Next goes on from there.
            if cursor.section != oldValue.section, openedHit?.hasPrefix("\(cursor.section).") == false { openedHit = nil }
            turning = nil
            noteScreenShown()
            if !keepsTextAnchor { textAnchor = nil }
            #if os(iOS)
            showWebPage()
            #endif
        }
    }
    /// Laid-out sections by index.
    /// Laid-out sections: `BookWebSection` on iPhone/iPad when the server
    /// can hand over the page itself, `BookSectionLayout` otherwise.
    private(set) var layouts: [Int: any BookPages] = [:]
    /// Where TextKit pages put the server's unplaced highlights (by their
    /// words), for this chapter only.
    private(set) var guessedHighlights: [UUID: Range<Int>] = [:]
    /// Non-nil while the start or end card is showing.
    private(set) var edge: ChapterEdge?
    var isMenuPresented = false {
        didSet {
            if isMenuPresented != oldValue { paceCovered(isMenuPresented) }
            // The drawer opens on Settings next time (holding Play/Pause
            // means "reader options"); only Contents opens on Contents.
            if !isMenuPresented { menuPicker = nil; menuTab = .settings }
        }
    }
    /// The drawer's tab (`BookReaderMenu`).
    var menuTab: BookMenuTab = .settings
    /// iPhone/iPad: the bottom bar is over the position line, so the page
    /// hides the line meanwhile.
    var positionLineCovered = false

    /// iPhone/iPad: the panel open above the bottom bar (`BookPageBar`).
    enum Panel: Equatable { case chapters, images, search, marks }
    var panel: Panel? {
        didSet {
            if panel == .images { loadGallery() }
            if (panel == nil) != (oldValue == nil) { paceCovered(panel != nil) }
        }
    }
    /// iPhone/iPad: Go to Page's question (`BookPageBar`).
    var asksPrintPage = false
    /// iPhone/iPad: the footnote open over the page (`BookNoteCard`).
    var note: BookNote?
    /// Where the reader was before following a link: the Back pill returns
    /// there. It goes after three page turns or another jump.
    private(set) var linkReturn: BookCursor?
    @ObservationIgnored private var turnsSinceLink = 0

    /// Reading pace (time left): each screen is timed until it's turned
    /// forward (`BookReaderSession+Pace.swift`).
    @ObservationIgnored var dwell = PageDwell()
    @ObservationIgnored var paceBook = ReadingPaceBook()
    @ObservationIgnored var paceNeedsSave = false

    enum GalleryState: Equatable { case idle, loading, loaded }
    /// The book's pictures in reading order, found section by section the
    /// first time Images opens.
    private(set) var gallery: [BookImageRef] = []
    private(set) var galleryState: GalleryState = .idle
    /// Pictures too small to be illustrations (ornaments, scene breaks),
    /// known once their thumbnail has loaded.
    private(set) var galleryOrnaments: Set<String> = []
    @ObservationIgnored private var galleryTask: Task<Void, Never>?
    /// Search in the book (`search(_:)`): the query as searched, the
    /// places found so far, and whether it's still reading sections.
    private(set) var searchQuery = ""
    private(set) var searchHits: [BookSearchHit] = []
    private(set) var openedHit: BookSearchHit.ID?
    private(set) var searchState: SearchState = .idle
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    /// Each section's searchable text, once read (`BookSearch.text`), and
    /// where its anchors are in it.
    @ObservationIgnored private var searchTexts: [Int: (text: String, anchors: [String: Int])] = [:]
    /// The drawer's settings row whose choices are open (`BookReaderMenu`).
    var menuPicker: String?
    /// A part of the book that didn't load (`showPartNotLoaded`). Apple TV:
    /// also "Bookmarked", after an Up press (`toggleBookmark`).
    var notice: ReaderNotice?
    /// The first character on screen before a run of new sizes or
    /// settings: each relayout goes back to it, so turning sideways and
    /// back lands on the same text. A turn or jump lets it go.
    @ObservationIgnored private var textAnchor: Int?
    @ObservationIgnored private var keepsTextAnchor = false
    /// The script the book's text turned out to be in, from the first
    /// section with enough text (`BookScript.detect`).
    private(set) var detectedScript: BookScript?
    /// A section's own style set it vertically (`BookWebSection`), so
    /// Automatic writing reads the book vertically.
    private(set) var declaresVertical = false

    /// Menu (Back): closes the drawer's open choices, then the drawer.
    /// False when the drawer is closed, so the caller closes the reader.
    @discardableResult
    func back() -> Bool {
        #if os(tvOS)
        if let wordByWord {
            wordByWord.close()
            return true
        }
        // A picture zoomed out of the page goes first, back to the book.
        if pictureZoom != nil {
            closePictureZoom()
            return true
        }
        #endif
        // A highlight's panel, then a pick, go back to the page.
        if openHighlightID != nil {
            openHighlightID = nil
            return true
        }
        #if os(tvOS)
        if highlightPick != nil {
            highlightPick = nil
            return true
        }
        #else
        if textSelection != nil {
            clearTextSelection()
            return true
        }
        #endif
        if note != nil {
            note = nil
            return true
        }
        if panel != nil {
            panel = nil
            return true
        }
        guard isMenuPresented else { return false }
        if menuPicker != nil {
            menuPicker = nil
        } else {
            isMenuPresented = false
        }
        return true
    }

    #if os(tvOS)
    /// Apple TV picture zoom (`BookTVPictureZoom`): a picture of the page in
    /// view, shown over it. Nil while reading.
    var pictureZoom: BookTVPictureZoom?
    @ObservationIgnored var pictureZoomTask: Task<Void, Never>?
    /// Apple TV: the sentences being picked for a highlight
    /// (`BookTVHighlights.swift`). Nil while reading.
    var highlightPick: BookHighlightPick?
    /// Apple TV: what Read Aloud marks on the page.
    var spokenMark: BookSpokenMark?
    #endif
    /// The highlight whose card (colour, note) is open.
    var openHighlightID: UUID?
    #if targetEnvironment(macCatalyst)
    /// Its words on the page, which the card points at.
    @ObservationIgnored var openHighlightPlace: CGRect?
    #endif

    /// Word by Word, while it's up over the page (docs/WORD_BY_WORD.md).
    var wordByWord: BookWordByWord?
    /// Read Aloud's or Word by Word's latest sentence.
    @ObservationIgnored var readAloudToken = 0

    #if os(iOS)
    /// Holds the web pages (`BookWebSection`); the reader shows it.
    @ObservationIgnored let webStage = BookWebStage()
    /// The last swipe's page still sliding into place (`BookPageSwipe`).
    @ObservationIgnored var slideEnd: Task<Void, Never>?
    /// Whether this chapter reads through WebKit: `nil` until the first
    /// section answers, `false` when the server can't hand over pages.
    @ObservationIgnored private var usesWeb: Bool?
    @ObservationIgnored private var webLoads: [Int: Task<WebLoad, Never>] = [:]
    @ObservationIgnored private var webRelayout: Task<Void, Never>?
    /// How far into its section the page in view was when WebKit ended it.
    @ObservationIgnored private var lostPlace: (cursor: BookCursor, fraction: Double)?
    @ObservationIgnored var webShowToken = 0
    /// The section Read Aloud's mark is in.
    @ObservationIgnored var readAloudSection: Int?
    /// The page Read Aloud last turned to.
    @ObservationIgnored var readAloudPage: BookCursor?
    private enum WebLoad { case section(BookWebSection), noDocument, failed }
    /// The text blocks on the WebKit page in view, for VoiceOver.
    private(set) var webBlocks: [BookWebBlock] = []
    /// The pictures on the WebKit page in view (picture zoom, VoiceOver's
    /// "View picture" actions); empty until the page has been measured.
    private(set) var webPictures: [BookWebPicture] = []
    /// The links on the WebKit page in view (VoiceOver, link taps).
    private(set) var webLinks: [BookWebLink] = []
    /// The audio and video on the WebKit page in view (VoiceOver); empty
    /// until the page has been measured.
    private(set) var webMedia: [BookWebMedia] = []
    /// The characters on the page in view (`BookWebSection.textRange`), for
    /// bookmarks; nil until measured, and on pages that aren't web pages.
    private(set) var webPageRange: Range<Int>?
    /// The highlights on the page in view, where their lines are.
    var webHighlightBoxes: [BookHighlightBoxes] = []
    /// Highlights on their way to the server, so none is sent twice.
    @ObservationIgnored var sendingHighlights = Set<UUID>()
    /// A web address a tapped link goes to, waiting for a yes.
    var webLink: URL?
    /// Text picked by a hold (`BookTextSelection`), with the Copy menu.
    var textSelection: BookTextSelection?
    /// The text its Look Up panel is open on.
    var textLookUp: String?
    /// A finger is holding text now (no page turns, no menu yet).
    var isSelectingText = false
    /// When the hold that picked text let go: the lift is no tap.
    @ObservationIgnored var selectionEndedAt = Date.distantPast
    /// Opens a picture on the page in view in the viewer (VoiceOver's
    /// "View Picture"); the reader sets it.
    @ObservationIgnored var openPicture: ((BookWebPicture) -> Void)?
    /// Puts the picture in the viewer back into the page (Escape).
    @ObservationIgnored var closePicture: (() -> Void)?
    #endif
    /// A picture is lifted out of the page or open in the viewer: the
    /// bars hide and the page's own gestures wait.
    var isPictureZoomed = false

    @ObservationIgnored let model: AppModel
    /// Who opened the book.
    @ObservationIgnored private let profile: UUID
    /// Their profile is still the active one. Once it isn't, nothing more
    /// is saved: a page can still turn while the reader goes away.
    var belongsToActiveProfile: Bool { model.activeProfile.id == profile }
    @ObservationIgnored let pipeline: any ImageLoading
    @ObservationIgnored private var viewport: CGSize = .zero
    @ObservationIgnored private var sections: [Int: BookSection] = [:]
    @ObservationIgnored private var images: [URL: UIImage] = [:]
    /// The pictures' files' own sizes in pixels (`images` are downsampled
    /// copies), for Apple TV's picture zoom.
    @ObservationIgnored private(set) var pictureSizes: [URL: CGSize] = [:]
    @ObservationIgnored private var fetches: [Int: Task<BookSection?, Never>] = [:]
    /// The page turn under way: no other starts until it ends, or until
    /// the page changes some other way (a jump while the turn waits).
    @ObservationIgnored private var turning: UUID?
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var started = false
    @ObservationIgnored private var lastSaved: Saved?
    /// The place the book opened at or last sent to the server
    /// (`sendPlace`), so closing twice or unmoved sends nothing.
    @ObservationIgnored private var placeSent: BookCursor?
    /// Where to land once the first layout exists (the screen size may not
    /// be known yet when the chapter loads).
    @ObservationIgnored private var pendingStart: (fraction: Double, toEnd: Bool)?
    /// Where the last `load` was asked to open (nil resumes), so Try Again
    /// (`retry`) opens the part there.
    @ObservationIgnored private var requestedStart: Start?
    @ObservationIgnored var saveDelay: Duration = .seconds(2)

    private struct Saved: Equatable {
        var chapterID: String
        var section: Int
        var page: Int
        var completed: Bool
    }

    init(model: AppModel, server: BookProviding, series: SeriesSummary, chapters: [Chapter], start: Chapter,
         appIsDark: Bool = true, pipeline: any ImageLoading = ImagePipeline.shared) {
        self.model = model
        self.profile = model.activeProfile.id
        self.server = server
        self.series = series
        self.chapters = chapters.isEmpty ? [start] : chapters
        self.chapter = start
        self.pipeline = pipeline
        self.appIsDark = appIsDark
        self.saved = model.bookSettings
        self.settings = model.bookSettings.resolved(for: series.ref, appIsDark: appIsDark)
        self.paceBook = ReaderPace.book(for: model, tutorial: false)
        BookFontLibrary.shared.activate(settings)
        #if os(iOS)
        // Compiled once and stored by WebKit; ready before the first page.
        Task { _ = await BookWebRules.list() }
        #endif
        model.openReaders.add(self)
    }

    // MARK: Language and fonts

    /// The language the book says it's in (EPUB `dc:language`).
    var declaredScript: BookScript? { manifest?.language.flatMap(BookScript.init(languageTag:)) }

    /// What Automatic means for this book: its declared language, else
    /// what its text looks like, else Latin.
    var automaticScript: BookScript { declaredScript ?? detectedScript ?? .latin }

    /// The script fonts are picked for: the series' language when set by
    /// hand (Settings > Language), else Automatic.
    var script: BookScript { settings.language(for: series.ref) ?? automaticScript }

    /// nil goes back to Automatic.
    func setLanguage(_ script: BookScript?) {
        updateSettings(saved.withLanguage(script, for: series.ref))
    }

    // MARK: Direction

    /// The series' direction setting, or the profile's default.
    var bookDirection: BookDirection { settings.direction(for: series.ref) }

    /// Which way pages turn here: Automatic follows the book only when it
    /// reads as Japanese or has fixed-layout pages. A book set vertically
    /// always turns right to left.
    var readingDirection: ReadingDirection {
        if isVertical { return .rightToLeft }
        return bookDirection.resolved(progression: manifest?.pageProgression, script: script,
                                      fixedLayout: manifest?.fixedPages.isEmpty == false)
    }

    // MARK: Writing (iPhone and iPad)

    /// The series' writing setting, or the profile's default.
    var bookWriting: BookWriting { settings.writing(for: series.ref) }

    /// Whether this book reads vertically: by the setting, or (Automatic)
    /// because a section of it set itself vertically. Apple TV draws
    /// books across.
    var isVertical: Bool {
        #if os(iOS)
        return bookWriting.isVertical(declared: declaresVertical, script: script)
        #else
        return false
        #endif
    }

    /// nil goes back to the default. The pages are cut again.
    func setWriting(_ writing: BookWriting?) {
        updateSettings(saved.withWriting(writing, for: series.ref))
    }

    /// nil goes back to the default. Nothing moves on the page, so no
    /// new layout.
    func setDirection(_ direction: BookDirection?) {
        save(saved.withDirection(direction, for: series.ref))
    }

    /// Word by Word's speed for this series; nil goes back to the default.
    func setWordsPerMinute(_ speed: Int?) {
        save(saved.withWordsPerMinute(speed, for: series.ref))
    }

    // MARK: Slide for Brightness

    /// The page reader's setting, shared: the series' own, else Settings >
    /// Default Reader Settings > Slide for Brightness.
    var brightnessSlide: Bool { model.readerSettings(for: series).brightnessSlide && !Platform.isMac }

    /// Saved as the series' own, as the page reader's options save it.
    func setBrightnessSlide(_ on: Bool) {
        let old = model.readerSettings(for: series)
        model.recordReaderSettingsChange(from: old, to: old.with(\.brightnessSlide, on), for: series)
    }

    /// A turn toward one side of the screen (tap, remote, page turner):
    /// forward is to the left in a right-to-left book.
    func turn(toward side: ScreenDirection) async {
        await turn(forward: side == ReaderTouch.forwardScreenDirection(readingDirection))
    }

    /// Picks the font for the book's script; a font iOS downloads starts
    /// downloading, and the page changes to it when it's ready.
    func setTypeface(_ id: String) {
        let script = self.script
        updateSettings(saved.withTypeface(id, for: script))
        if let face = BookTypeface.choice(id: id, for: script), face.isDownloadable {
            BookFontLibrary.shared.download(face)
        }
    }

    /// A downloaded font arrived: lay out again in it.
    func fontsDidChange() {
        relayout()
    }

    private func noteScript(of section: BookSection) {
        noteScript(ofText: section.sampleText())
    }

    /// The first section with enough text tells the book's script.
    func noteScript(ofText text: String) {
        guard detectedScript == nil, let found = BookScript.detect(in: text) else { return }
        let before = script
        detectedScript = found
        if script != before, !layouts.isEmpty { relayout() }
    }

    // MARK: Derived state

    var sectionCount: Int { manifest?.sectionCount ?? 0 }
    var pageCounts: [Int: Int] { layouts.mapValues(\.pageCount) }
    var currentLayout: (any BookPages)? { layouts[cursor.section] }

    /// The sections on screen with `section`: two for a fixed-layout
    /// spread in the WebKit reader (`BookFixedLayout`), else just it.
    func webScreen(_ section: Int) -> [Int] {
        #if os(iOS)
        guard usesWeb == true else { return [section] }
        return fixedScreen(section)
        #else
        return [section]
        #endif
    }

    /// How many sections either side of the reader stay loaded: a spread
    /// and the spreads before and after it in a fixed-layout book.
    private var nearbyReach: Int { manifest?.fixedPages.isEmpty == false ? 3 : 1 }

    /// The screen page an `id` in a section is on.
    func page(forAnchor anchor: String, inSection index: Int) -> Int? {
        guard let pages = layouts[index] else { return nil }
        #if os(iOS)
        if let web = pages as? BookWebSection { return web.page(forAnchor: anchor) }
        #endif
        guard let native = pages as? BookSectionLayout,
              let block = sections[index]?.blockIndex(forAnchor: anchor) else { return nil }
        return native.page(forBlock: block)
    }

    /// The screen page a server's reader left off on (`BookScrollMark`):
    /// the web page finds the path's element; laid-out text only knows the
    /// id the path starts from.
    func page(forMark mark: BookScrollMark) async -> Int? {
        #if os(iOS)
        if let web = layouts[mark.section] as? BookWebSection, let page = await web.page(forPath: mark.path) {
            return page
        }
        #endif
        if let page = mark.anchorID.flatMap({ page(forAnchor: $0, inSection: mark.section) }) { return page }
        Logger(subsystem: "com.rustedimac.MangaReader", category: "Book").notice("Kavita's saved place \(mark.path, privacy: .public) isn't in this section")
        return nil
    }

    /// A side request's answer if it comes within `limit`; otherwise it's
    /// cancelled, so a slow server never holds the book back.
    private static func arrived<T: Sendable>(_ task: Task<T?, Never>, within limit: Duration) async -> T? {
        await withTaskGroup(of: T?.self) { group in
            group.addTask { await task.value }
            group.addTask { try? await Task.sleep(for: limit); return nil }
            let first = await group.next() ?? nil
            task.cancel()
            group.cancelAll()
            return first
        }
    }

    /// The screen page a picture is on.
    func page(for image: BookImageRef) -> Int? {
        guard let pages = layouts[image.section] else { return nil }
        #if os(iOS)
        if let web = pages as? BookWebSection { return web.page(forImage: image.url) }
        #endif
        return (pages as? BookSectionLayout)?.page(forBlock: image.block)
    }
    var pageCount: Int { currentLayout?.pageCount ?? 0 }

    /// The table of contents entry the reader is in, if any.
    var currentTOCEntry: BookTOCEntry? {
        guard manifest?.toc.isEmpty == false else { return nil }
        return currentChapterStop?.entry
    }

    // MARK: Chapters inside the book

    /// The Contents rows (`BookChapterNav`), each with the page it starts
    /// on once its section is laid out.
    var chapterStops: [BookChapterStop] {
        BookChapterNav.stops(toc: manifest?.toc ?? [], sectionCount: sectionCount).map { stop in
            var s = stop
            if let layout = layouts[stop.entry.section] {
                let page = stop.entry.anchor.flatMap { self.page(forAnchor: $0, inSection: stop.entry.section) } ?? 0
                s.page = min(page, max(0, layout.pageCount - 1))
            }
            return s
        }
    }

    /// Previous and Next Chapter apply: the book has two or more places.
    var hasChapterNav: Bool { BookChapterNav.hasChapters(chapterStops) }
    var currentChapterStop: BookChapterStop? { BookChapterNav.current(in: chapterStops, at: cursor) }

    /// Where Previous (`forward` false) or Next Chapter goes, if anywhere.
    func chapterStop(forward: Bool) -> BookChapterStop? {
        let stops = chapterStops
        guard BookChapterNav.hasChapters(stops) else { return nil }
        return forward ? BookChapterNav.next(in: stops, at: cursor) : BookChapterNav.previous(in: stops, at: cursor)
    }

    /// The printed book's page the screen is on ("123", "xiv"): the last
    /// one that starts on it or before. Nil when the book lists none, and
    /// before the first.
    var printPage: String? {
        guard let details = manifest?.details, !details.pageList.isEmpty else { return nil }
        let section = lastShownSection
        let seen = details.pageList.filter { $0.section == section }.compactMap(\.anchor)
            .filter { anchor in page(forAnchor: anchor, inSection: section).map { $0 <= cursor.page } ?? false }
        return details.printPage(section: section, anchorsSoFar: Set(seen))
    }

    /// Go to Page: opens a printed page, with the way back a link leaves.
    func goToPrintPage(_ typed: String) async {
        guard let place = manifest?.details.pageNumber(typed) else {
            show(ReaderNotice(text: "No page \(typed) in this book", systemImage: "text.page.slash"))
            return
        }
        await go(toSection: place.section, anchor: place.anchor)
    }

    /// Opens the start of the next or previous chapter in this book.
    func goToChapter(forward: Bool) async {
        guard loadState == .loaded, turning == nil, let stop = chapterStop(forward: forward) else { return }
        await jump(to: stop.entry)
    }

    /// A game controller button (`GamepadMapping`, as in the page reader):
    /// L1/R1 previous and next chapter in the book, Menu the options.
    func handleController(_ button: GamepadButton) {
        #if os(tvOS)
        // Word by Word, a zoomed picture or a highlight being picked takes
        // the remote's presses only; Back closes it.
        guard wordByWord == nil, pictureZoom == nil, highlightPick == nil, openHighlightID == nil else { return }
        #elseif targetEnvironment(macCatalyst)
        // One Word and One Sentence cover the page.
        guard wordByWord == nil else { return }
        #endif
        guard let action = GamepadMapping.action(for: button, mode: .paged, menuOpen: isMenuPresented) else { return }
        switch action {
        case .toggleMenu: isMenuPresented.toggle()
        case .jumpChapter(let forward): Task { await goToChapter(forward: forward) }
        case .turnPage(let side): Task { await turn(toward: side) }
        case .toggleBookmark: toggleBookmark()
        case .togglePlay, .toggleHUD, .click, .zoomIn: break
        }
    }

    /// Apple TV: opens the drawer on Contents. iPhone/iPad: the Chapters
    /// panel above the bottom bar (the chapter list isn't in the options
    /// there; John, 2026-12-04).
    func openContents() {
        #if os(iOS)
        isMenuPresented = false
        panel = .chapters
        #else
        menuPicker = nil
        menuTab = .contents
        isMenuPresented = true
        #endif
    }

    /// Rough share of the chapter read, by section, for the position line.
    var percent: Int {
        guard sectionCount > 0 else { return 0 }
        let within = pageCount > 0 ? Double(cursor.page + 1) / Double(pageCount) : 0
        return Int(((Double(lastShownSection) + within) / Double(sectionCount) * 100).rounded())
    }

    var isAtEnd: Bool {
        BookCursor(section: lastShownSection, page: cursor.page).isAtEnd(pageCounts: pageCounts, sectionCount: sectionCount)
    }

    /// The last section on screen: the cursor's, or the second page of a
    /// fixed-layout spread, so a book ending on a spread counts as read.
    private var lastShownSection: Int { webScreen(cursor.section).last ?? cursor.section }

    private var chapterIndex: Int? { chapters.firstIndex { $0.id == chapter.id } }

    /// The next or previous chapter that is also text. Image chapters in
    /// the same series open from series detail instead.
    func chapter(across edge: ChapterEdge) -> Chapter? {
        guard let i = chapterIndex else { return nil }
        let candidates = edge == .end ? Array(chapters[(i + 1)...]) : Array(chapters[..<i].reversed())
        guard let next = candidates.first else { return nil }
        return next.format?.isText == true ? next : nil
    }

    // MARK: Loading

    /// Opens the book at its saved place, or at `place` (a bookmark).
    func start(at place: BookTextPlace? = nil) async {
        guard !started else { return }
        started = true
        await load(chapter: chapter, at: place.map { .text($0) })
    }

    func retry() async {
        await load(chapter: chapter, at: requestedStart)
    }

    /// Opens a chapter. `at` nil resumes saved progress; `.end` opens on
    /// the last page (going backwards from the next chapter).
    enum Start: Equatable { case beginning, end, text(BookTextPlace) }

    func load(chapter: Chapter, at start: Start?) async {
        #if os(tvOS)
        // First, while its place is still in the chapter it reads.
        BookReadAloud.shared.stop()
        #endif
        dwell.reset()
        flushProgress()
        for task in fetches.values { task.cancel() }
        fetches = [:]
        sections = [:]
        layouts = [:]
        images = [:]
        edge = nil
        lastSaved = nil
        pendingStart = nil
        galleryTask?.cancel()
        galleryTask = nil
        gallery = []
        galleryOrnaments = []
        galleryState = .idle
        searchTask?.cancel()
        searchTexts = [:]
        searchQuery = ""
        searchHits = []
        searchState = .idle
        panel = nil
        note = nil
        linkReturn = nil
        // Word by Word reads the chapter before (a key or a controller can
        // turn the page under it).
        wordByWord?.close()
        #if os(iOS)
        resetWeb()
        #else
        highlightPick = nil
        #endif
        openHighlightID = nil
        self.chapter = chapter
        requestedStart = start
        guessedHighlights = [:]
        loadState = .loading
        // Kavita's highlights for this book, beside the manifest.
        Task { await syncHighlights() }
        do {
            // Asked beside the manifest so it costs no extra wait. Not of a
            // server that isn't answering: a downloaded book opens at once.
            let server = self.server
            let markTask = start == nil && !model.serverHealth.hasFailures(chapter.seriesRef.serverID) ? Task { await server.bookScrollMark(for: chapter) } : nil
            let manifest = try await server.bookManifest(for: chapter)
            BookOpenTiming.mark("manifest")
            guard self.chapter.id == chapter.id else { return }
            self.manifest = manifest
            guard manifest.sectionCount > 0 else {
                loadState = .failed("This book has no readable text.")
                return
            }
            let profile = model.activeProfile.id
            var section = 0
            var fraction = 0.0
            var saved: BookPosition?
            // A first open's place: the start of the text.
            var startAnchor: String?
            switch start {
            case .end:
                section = manifest.sectionCount - 1
                fraction = 1
            case .text(let place):
                section = min(max(0, place.section), manifest.sectionCount - 1)
            case .beginning, nil:
                saved = model.bookPositionStore.position(profile: profile, chapter: chapter)
                if BookPositionStore.isFirstOpen(chapter: chapter, saved: saved), let text = manifest.details.startOfText {
                    section = text.section
                    startAnchor = text.anchor
                    break
                }
                if start == .beginning { break }
                let resume = BookPositionStore.resume(chapter: chapter, saved: saved,
                                                      sectionCount: manifest.sectionCount)
                section = resume.section
                fraction = resume.fraction
            }
            guard await ensureLayout(section) else {
                if self.chapter.id == chapter.id, loadState == .loading {
                    loadState = .failed("Couldn't load this part of the book.")
                }
                return
            }
            guard self.chapter.id == chapter.id else { return }
            // Kavita's own reader's place, found before the page shows.
            var marked: Int?
            if !chapter.isRead, let markTask, let mark = await Self.arrived(markTask, within: .seconds(1)),
               mark.wins(resumeSection: section, saved: saved) {
                marked = await page(forMark: mark)
                guard self.chapter.id == chapter.id else { return }
            }
            // A bookmark's place in the text.
            var textPage: Int?
            if case .text(let place) = start {
                textPage = await page(forTextOffset: place.offset, inSection: section)
                guard self.chapter.id == chapter.id else { return }
            }
            if let startAnchor { textPage = page(forAnchor: startAnchor, inSection: section) }
            loadState = .loaded
            if let count = layouts[section]?.pageCount {
                cursor = BookCursor(section: section,
                                    page: start == .end ? max(0, count - 1)
                                        : marked ?? textPage ?? BookCursor.page(forFraction: fraction, pageCount: count))
                // A blank first section (cover page with no text): move on.
                if count == 0 { await turn(forward: start != .end) }
            } else {
                cursor = BookCursor(section: section, page: 0)
                pendingStart = (fraction, start == .end)
            }
            placeSent = cursor
            // Starts the reading clock when the book opens where the
            // cursor already was.
            noteScreenShown()
            #if os(iOS)
            if currentLayout is BookWebSection {
                showWebPage()
            } else {
                BookOpenTiming.shown(engine: "native")
            }
            #else
            BookOpenTiming.shown(engine: "native")
            #endif
            // Reopened while Read Aloud reads this book: it follows again.
            BookReadAloud.shared.readerOpened(self)
            prefetchNeighbors()
        } catch is CancellationError {
        } catch {
            guard self.chapter.id == chapter.id else { return }
            loadState = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
        }
    }

    /// Fetches (once) and lays out a section. Returns false if it failed.
    @discardableResult
    private func ensureLayout(_ index: Int) async -> Bool {
        if layouts[index] != nil { return true }
        guard index >= 0, index < sectionCount else { return false }
        #if os(iOS)
        if usesWeb != false {
            switch await ensureWebLayout(index) {
            case .section: return true
            case .failed: return false
            case .noDocument:
                // Never mix engines in one chapter.
                if usesWeb == true { return false }
                usesWeb = false
            }
        }
        #endif
        let task: Task<BookSection?, Never>
        if let running = fetches[index] {
            task = running
        } else {
            let chapter = self.chapter
            let server = self.server
            let pipeline = self.pipeline
            task = Task { [weak self] in
                guard let section = try? await server.bookSection(index, of: chapter) else { return nil }
                let loaded = await Self.loadImages(section.imageURLs, server: server, pipeline: pipeline)
                self?.store(images: loaded)
                return section
            }
            fetches[index] = task
        }
        let chapterID = chapter.id
        guard let section = await task.value else {
            // Asked for again next time. Only this task goes: another
            // chapter's may be in its place by now.
            if fetches[index] == task { fetches[index] = nil }
            return false
        }
        guard chapter.id == chapterID else { return false }
        sections[index] = section
        noteScript(of: section)
        BookOpenTiming.mark("text")
        guard viewport.width > 0 else { return true } // Laid out once the size is known.
        if layouts[index] == nil {
            layouts[index] = BookLayoutEngine.layout(section, settings: layoutSettings, script: script, viewport: viewport,
                                                     images: images)
            placeHighlights()
        }
        return true
    }

    private func store(images loaded: [URL: LoadedImage]) {
        images.merge(loaded.mapValues(\.image)) { a, _ in a }
        pictureSizes.merge(loaded.mapValues { CGSize(width: $0.pixelSize.width, height: $0.pixelSize.height) }) { a, _ in a }
    }

    private static func loadImages(_ urls: [URL], server: MangaServer, pipeline: any ImageLoading) async -> [URL: LoadedImage] {
        guard !urls.isEmpty else { return [:] }
        return await withTaskGroup(of: (URL, LoadedImage?).self) { group in
            for url in Set(urls) {
                group.addTask {
                    let image = try? await pipeline.load(url, server: server, targetSize: CGSize(width: 1600, height: 1600),
                                                         scaling: .fit)
                    return (url, image)
                }
            }
            var result: [URL: LoadedImage] = [:]
            for await (url, image) in group { if let image { result[url] = image } }
            return result
        }
    }

    /// Lays out the sections on either side ahead of time.
    private func prefetchNeighbors() {
        let current = cursor.section
        let reach = nearbyReach
        Task { [weak self] in
            guard let self else { return }
            let order = (1...reach).flatMap { [current + $0, current - $0] }
            for index in order where index >= 0 && index < self.sectionCount {
                await self.ensureLayout(index)
            }
            self.trimCache()
        }
    }

    /// Keeps laid-out sections near the reader only; long books have
    /// hundreds of sections.
    private func trimCache() {
        let keep = (cursor.section - max(2, nearbyReach))...(cursor.section + max(2, nearbyReach))
        for index in layouts.keys where !keep.contains(index) {
            #if os(iOS)
            if let web = layouts[index] as? BookWebSection { BookWebPool.shared.give(web) }
            webLoads[index] = nil
            #endif
            layouts[index] = nil
        }
        for index in sections.keys where !keep.contains(index) { sections[index] = nil }
        for index in fetches.keys where !keep.contains(index) { fetches[index] = nil }
    }

    // MARK: Layout

    /// The reader's size in points. Lays out again when it changes.
    /// `panels`: what the panels beside the page take. Automatic columns go by
    /// the window's shape with them, so one opening doesn't change them.
    func setViewport(_ size: CGSize, panels: CGFloat = 0) {
        guard size.width > 0, size.height > 0, size != viewport else { return }
        viewport = size
        panelsWidth = panels
        relayout()
        if loadState == .loaded, webScreen(cursor.section).contains(where: { layouts[$0] == nil }) {
            Task { await loadScreen() }
        }
    }

    @ObservationIgnored private var panelsWidth: CGFloat = 0
    /// `settings` as the pages are laid out with them.
    private var layoutSettings: BookSettings {
        guard panelsWidth > 0 else { return settings }
        var layout = settings
        layout.columns = settings.columns(width: viewport.width + panelsWidth, height: viewport.height)
        return layout
    }

    /// The app's look, which an Automatic theme follows.
    private(set) var appIsDark: Bool

    /// The app turned light or dark: an Automatic theme redraws the page
    /// in place (nothing is saved; the setting is still Automatic).
    func setAppIsDark(_ dark: Bool) {
        appIsDark = dark
        let resolved = saved.resolved(for: series.ref, appIsDark: dark)
        guard resolved != settings else { return }
        settings = resolved
        relayout()
    }

    /// Saves an edited copy of `saved` and lays the pages out again.
    func updateSettings(_ newSettings: BookSettings) {
        guard newSettings != saved else { return }
        save(newSettings)
        relayout()
    }

    private func save(_ newSettings: BookSettings) {
        saved = newSettings
        settings = newSettings.resolved(for: series.ref, appIsDark: appIsDark)
        model.setBookSettings(newSettings)
    }

    /// Lays out every cached section again, keeping the reader on the same
    /// text.
    private func relayout() {
        guard viewport.width > 0 else { return }
        #if os(iOS)
        if usesWeb == true {
            relayoutWeb()
            return
        }
        #endif
        let fraction = cursor.fraction(pageCount: pageCount)
        // The first character on screen: the same text comes back at any size.
        if textAnchor == nil { textAnchor = pageTextRange?.lowerBound }
        var fresh: [Int: any BookPages] = [:]
        for (index, section) in sections {
            fresh[index] = BookLayoutEngine.layout(section, settings: layoutSettings, script: script, viewport: viewport,
                                                   images: images)
        }
        layouts = fresh
        guard let count = fresh[cursor.section]?.pageCount else { return }
        if let start = pendingStart {
            pendingStart = nil
            cursor.page = start.toEnd ? max(0, count - 1) : BookCursor.page(forFraction: start.fraction, pageCount: count)
        } else if let textAnchor, let layout = fresh[cursor.section] as? BookSectionLayout {
            keepsTextAnchor = true
            cursor.page = layout.page(forTextOffset: textAnchor)
            keepsTextAnchor = false
        } else {
            cursor.page = BookCursor.page(forFraction: fraction, pageCount: count)
        }
    }

    // MARK: Navigation

    /// One screen forward or back. At a chapter's edge the first press
    /// shows a card, the next opens the neighboring text chapter.
    func turn(forward: Bool) async {
        guard loadState == .loaded, turning == nil else { return }
        if linkReturn != nil {
            turnsSinceLink += 1
            if turnsSinceLink >= 3 { linkReturn = nil }
        }
        let turn = UUID()
        turning = turn
        defer { if turning == turn { turning = nil } }

        if let edge {
            switch (edge, forward) {
            case (.end, true), (.start, false):
                if let next = chapter(across: edge) {
                    let profile = model.activeProfile.id
                    let left = BookPositionStore.goingOn(to: next, leftAt: leftAt[next.id],
                                                         saved: model.bookPositionStore.position(profile: profile, chapter: next),
                                                         hasRead: model.state.hasRead(next.seriesRef, chapterID: next.id, profile: profile))
                    await load(chapter: left ?? next, at: edge == .start ? .end : left == nil ? .beginning : nil)
                }
            default:
                self.edge = nil
            }
            return
        }

        // The page in view, or ahead of it on screen, didn't come back
        // (`webPageEnded`): this turn asks for it instead of going past it.
        guard !webScreen(cursor.section).contains(where: {
            layouts[$0] == nil && ($0 == cursor.section || forward && $0 > cursor.section)
        }) else {
            await loadScreen()
            return
        }

        var from = cursor
        for _ in 0..<4 {
            var moved = from
            let move = forward ? moved.forward(pageCounts: pageCounts, sectionCount: sectionCount)
                               : moved.backward(pageCounts: pageCounts)
            switch move {
            case .moved:
                // A fixed-layout spread turns as one screen.
                let screen = webScreen(moved.section)
                if screen.count > 1 {
                    if screen.contains(cursor.section) {
                        from = moved
                        continue
                    }
                    for index in screen {
                        guard await loadForReader(index) else { return }
                    }
                    moved = BookCursor(section: screen[0], page: 0)
                }
                cursor = moved
                notePaceTurn(forward: forward)
                scheduleSave()
                prefetchNeighbors()
                return
            case .needsSection(let index, _):
                // Usually already prefetched; otherwise wait for it, then
                // try the same move again.
                guard await loadForReader(index) else { return }
                // A new screen or text size meanwhile changed the page number.
                if from.section == cursor.section { from = cursor }
            case .atEnd:
                edge = .end
                scheduleSave()
                return
            case .atStart:
                if chapter(across: .start) != nil { edge = .start }
                return
            }
        }
    }

    /// Loads the pages on screen that WebKit ended (`webPageEnded`), and
    /// goes back to the same place in the text: the page count may have
    /// changed meanwhile.
    private func loadScreen() async {
        // The page in view first: its partner in a spread may never load.
        for index in [cursor.section] + webScreen(cursor.section) where layouts[index] == nil {
            guard await loadForReader(index) else { return }
        }
        #if os(iOS)
        guard let lost = lostPlace, lost.cursor == cursor, pageCount > 0 else { return }
        lostPlace = nil
        cursor.page = BookCursor.page(forFraction: lost.fraction, pageCount: pageCount)
        #endif
    }

    /// Loads a section the reader is waiting for and says so when it
    /// doesn't load. False, and nothing said, when the reader closed or
    /// moved on meanwhile: what waited would undo that.
    private func loadForReader(_ index: Int) async -> Bool {
        let chapterID = chapter.id
        let place = cursor, count = pageCount, moved = moves
        let loaded = await ensureLayout(index)
        // Moved by hand meanwhile (`moves`), maybe back to this same page, or by Read Aloud: that changes
        // the page number alone, a new screen or text size the page count too.
        guard chapter.id == chapterID, !refreshedOnClose, moves == moved, cursor.section == place.section,
              cursor.page == place.page || pageCount != count else { return false }
        if !loaded { showPartNotLoaded() }
        return loaded
    }

    /// Opens a table-of-contents entry.
    func jump(to entry: BookTOCEntry) async {
        dwell.reset()
        guard await ensureLayout(entry.section), let layout = layouts[entry.section] else { return }
        linkReturn = nil
        pendingStart = nil
        let page = entry.anchor.flatMap { self.page(forAnchor: $0, inSection: entry.section) } ?? 0
        edge = nil
        cursor = BookCursor(section: entry.section, page: min(page, max(0, layout.pageCount - 1)))
        scheduleSave()
        prefetchNeighbors()
    }

    // MARK: Position slider (iPhone/iPad bottom bar)

    /// Where the reader is in the whole book, 0...1 (`BookScrubber`).
    var bookPosition: Double {
        if edge == .end || isAtEnd { return 1 }
        return BookScrubber.position(section: cursor.section, fraction: cursor.fraction(pageCount: pageCount),
                                     sectionCount: sectionCount)
    }

    /// Where a place is in the whole book, 0...1, as `bookPosition`.
    func position(of place: BookCursor) -> Double {
        BookScrubber.position(section: place.section, fraction: place.fraction(pageCount: layouts[place.section]?.pageCount ?? 0),
                              sectionCount: sectionCount)
    }

    /// The Contents row a slider position falls in, for its label.
    func chapterTitle(atPosition position: Double) -> String? {
        guard manifest?.toc.isEmpty == false else { return nil }
        let section = BookScrubber.target(position: position, sectionCount: sectionCount).section
        return BookScrubber.stop(in: chapterStops, section: section)?.entry.title
    }

    /// Opens the place a slider position stands for.
    func jump(toPosition position: Double) async {
        dwell.reset()
        guard loadState == .loaded, sectionCount > 0 else { return }
        let target = BookScrubber.target(position: position, sectionCount: sectionCount)
        guard await ensureLayout(target.section), let layout = layouts[target.section] else { return }
        linkReturn = nil
        pendingStart = nil
        edge = nil
        cursor = BookCursor(section: target.section,
                            page: BookCursor.page(forFraction: target.fraction, pageCount: layout.pageCount))
        // A blank section (a cover page with no text): move on.
        if layout.pageCount == 0 { await turn(forward: target.section < sectionCount - 1) }
        scheduleSave()
        prefetchNeighbors()
    }

    // MARK: Links and notes (iPhone/iPad)

    /// Follows a tapped link in the book: a note opens over the page
    /// (`note`), a place in the book opens with a way back (`linkReturn`).
    /// A web address is the caller's to confirm and open.
    func follow(_ link: BookLink, noteText: String? = nil) async {
        guard case .place(let target, let anchor) = link.target else { return }
        let section = target ?? cursor.section
        guard section >= 0, section < sectionCount else { return }
        if link.isNote, let anchor {
            var text = noteText.flatMap { $0.isEmpty ? nil : $0 }
            if text == nil {
                var parsed = sections[section]
                if parsed == nil { parsed = try? await server.bookSection(section, of: chapter) }
                text = parsed?.noteText(anchor)
            }
            if let text {
                note = BookNote(text: text, section: section, anchor: anchor)
                return
            }
        }
        await go(toSection: section, anchor: anchor)
    }

    /// Opens a place in the book, remembering where the reader was.
    func go(toSection section: Int, anchor: String?) async {
        note = nil
        let from = cursor
        await jump(to: BookTOCEntry(title: "", section: section, anchor: anchor))
        guard cursor != from else { return }
        linkReturn = from
        turnsSinceLink = 0
    }

    /// The Back pill: returns to the page the link was tapped on.
    func returnFromLink() async {
        guard let back = linkReturn, await ensureLayout(back.section), let layout = layouts[back.section] else { return }
        linkReturn = nil
        pendingStart = nil
        edge = nil
        cursor = BookCursor(section: back.section, page: min(back.page, max(0, layout.pageCount - 1)))
        scheduleSave()
        prefetchNeighbors()
    }

    // MARK: Images gallery

    /// The gallery's pictures: illustrations only, each file once.
    var galleryImages: [BookImageRef] { gallery.filter { !galleryOrnaments.contains($0.id) } }

    /// Reads every section once for its pictures. Sections already open
    /// come from memory; the rest are asked from the server one by one, so
    /// the strip fills in reading order.
    func loadGallery() {
        guard galleryState == .idle, loadState == .loaded, sectionCount > 0 else { return }
        galleryState = .loading
        let chapter = self.chapter
        let server = self.server
        let count = sectionCount
        galleryTask = Task { [weak self] in
            for index in 0..<count {
                guard let self, !Task.isCancelled else { return }
                var section = self.sections[index]
                if section == nil { section = try? await server.bookSection(index, of: chapter) }
                guard !Task.isCancelled, self.chapter.id == chapter.id else { return }
                if let refs = section?.imageRefs, !refs.isEmpty {
                    self.gallery = BookGallery.unique(self.gallery + refs)
                }
            }
            guard let self, !Task.isCancelled, self.chapter.id == chapter.id else { return }
            self.galleryState = .loaded
        }
    }

    /// A gallery thumbnail. A picture that turns out to be an ornament
    /// leaves the gallery.
    func galleryThumbnail(_ ref: BookImageRef, targetSize: CGSize) async -> UIImage? {
        guard let loaded = try? await pipeline.load(ref.url, server: server, targetSize: targetSize, scaling: .fit) else {
            return nil
        }
        if !BookGallery.isIllustration(width: loaded.pixelSize.width, height: loaded.pixelSize.height) {
            galleryOrnaments.insert(ref.id)
            return nil
        }
        return loaded.image
    }

    /// Opens the page a picture is on.
    func jump(to image: BookImageRef) async {
        dwell.reset()
        guard loadState == .loaded, await ensureLayout(image.section), let layout = layouts[image.section] else { return }
        linkReturn = nil
        pendingStart = nil
        edge = nil
        cursor = BookCursor(section: image.section,
                            page: min(self.page(for: image) ?? 0, max(0, layout.pageCount - 1)))
        scheduleSave()
        prefetchNeighbors()
    }

    // MARK: Search

    enum SearchState: Equatable { case idle, searching, done }

    /// Searches the open book (every section, `BookSearch`), filling
    /// `searchHits` as each section is read. A new query cancels the old.
    func search(_ query: String) {
        searchTask?.cancel()
        searchHits = []
        openedHit = nil
        #if targetEnvironment(macCatalyst)
        unmarkFound()
        #endif
        guard let q = BookSearch.normalized(query), loadState == .loaded, sectionCount > 0 else {
            searchQuery = ""
            searchState = .idle
            return
        }
        searchQuery = q
        searchState = .searching
        let chapter = self.chapter
        let server = self.server
        let count = sectionCount
        searchTask = Task { [weak self] in
            for index in 0..<count {
                await Task.yield() // so the next key can stop a long book's search
                guard let self, !Task.isCancelled else { return }
                var read = self.searchTexts[index]
                if read == nil {
                    var section = self.sections[index]
                    if section == nil { section = try? await server.bookSection(index, of: chapter) }
                    read = section.map { (BookSearch.text(of: $0), BookSearch.anchorOffsets(in: $0)) }
                }
                guard !Task.isCancelled, self.chapter.id == chapter.id, self.searchQuery == q else { return }
                if let read {
                    // Kept for the next search, so it doesn't fetch again.
                    self.searchTexts[index] = read
                    let room = BookSearch.maxHits - self.searchHits.count
                    self.searchHits += BookSearch.hits(section: index, text: read.text, query: q, limit: room)
                    if self.searchHits.count >= BookSearch.maxHits { break }
                }
            }
            guard let self, !Task.isCancelled, self.searchQuery == q else { return }
            self.searchState = .done
        }
    }

    /// The chapter a search hit is in, by its place in the section's text:
    /// a section can hold several, and may not be laid out.
    func chapterTitle(of hit: BookSearchHit) -> String {
        let stops = BookChapterNav.stops(toc: manifest?.toc ?? [], sectionCount: sectionCount).map { stop in
            var s = stop
            s.page = stop.entry.anchor.flatMap { searchTexts[stop.entry.section]?.anchors[$0] }
            return s
        }
        return BookChapterNav.current(in: stops, at: BookCursor(section: hit.section, page: hit.offset))?.entry.title
            ?? chapter.title
    }

    /// Opens the page a search hit is on.
    func jump(to hit: BookSearchHit) async {
        dwell.reset()
        openedHit = hit.id // before the page is there: ⌘G goes on from it
        guard loadState == .loaded, await ensureLayout(hit.section), let layout = layouts[hit.section],
              openedHit == hit.id else { return } // on to another meanwhile
        #if targetEnvironment(macCatalyst)
        unmarkFound()
        #endif
        // Not found on the laid-out page (the book's own text differs):
        // stay where we are rather than guess.
        guard let page = await layout.page(ofMatch: searchQuery, ordinal: hit.ordinal), openedHit == hit.id else { return }
        pendingStart = nil
        edge = nil
        cursor = BookCursor(section: hit.section, page: min(page, max(0, layout.pageCount - 1)))
        scheduleSave()
        prefetchNeighbors()
    }

    #if targetEnvironment(macCatalyst)
    func findNext(_ step: Int) async {
        guard let next = BookSearch.next(step, from: openedHit, in: searchHits, section: cursor.section) else { return }
        await jump(to: next)
    }
    #endif

    /// The gallery picture on the page in view, if any (marked "Now").
    func isOnCurrentPage(_ image: BookImageRef) -> Bool {
        guard image.section == cursor.section, currentLayout != nil else { return false }
        return page(for: image) == cursor.page
    }

    // MARK: Progress

    /// Which chapters this time in the reader has counted as finished; Read
    /// Aloud keeps it when it goes on without the reader.
    @ObservationIgnored let visit = ReadingVisit()
    /// The section each of the series' books was left at in this session:
    /// `chapters` is from before it.
    @ObservationIgnored private var leftAt: [String: Int] = [:]

    private var pending: Saved? {
        guard loadState == .loaded, sectionCount > 0, belongsToActiveProfile else { return nil }
        let completed = edge == .end || isAtEnd
        return Saved(chapterID: chapter.id, section: cursor.section, page: cursor.page, completed: completed)
    }

    /// How often the reader was moved by hand (turns, jumps, Word by Word).
    /// Read Aloud compares it after a pause: the page number also changes when the
    /// screen turns or the text size does.
    @ObservationIgnored private(set) var moves = 0

    private func scheduleSave(byHand: Bool = true) {
        if byHand {
            moves += 1
            // Turned on while a result's section was loading: it doesn't pull back.
            if openedHit?.hasPrefix("\(cursor.section).") == false { openedHit = nil }
            #if os(tvOS)
            // Moved by Contents, a search or a controller while Read Aloud
            // reads: it reads on from there.
            if isReadingAloud { edge == nil ? BookReadAloud.shared.play(from: self) : BookReadAloud.shared.pause() }
            #endif
        }
        saveTask?.cancel()
        let delay = saveDelay
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.flushProgress()
        }
    }

    /// Saves now if anything changed since the last save. An earlier page
    /// after the end is saved too: the place follows the reader, and the
    /// chapter stays read (`AppState.keepsFinished`).
    func flushProgress() {
        saveTask?.cancel()
        saveTask = nil
        guard let progress = pending, progress != lastSaved else { return }
        let sectionChanged = lastSaved?.section != progress.section || lastSaved?.completed != progress.completed
        lastSaved = progress
        leftAt[progress.chapterID] = progress.completed ? 0 : progress.section
        let place = progress.completed ? BookPositionStore.end(sectionCount: sectionCount)
            : BookPosition(section: progress.section, fraction: cursor.fraction(pageCount: pageCount))
        model.bookPositionStore.setPosition(place, profile: model.activeProfile.id, chapter: chapter)
        // The server only knows sections, so only write when that changes.
        guard sectionChanged else { return }
        let chapter = self.chapter
        let series = self.series
        let model = self.model
        model.startRecordingProgress(chapter: chapter, series: series,
                                     page: progress.section, completed: progress.completed, visit: visit)
    }

    /// A screen of the book is showing: times it for Stats the way the
    /// page reader times a page (`AppModel.notePageShown`, `ReadingClock`),
    /// so a screen counts as a page read. Its text counts as words read and
    /// sets how long the screen may count for (`ReadingClock.showing`); a
    /// web page's arrives later (`showWebPage`).
    private func noteScreenShown() {
        guard loadState == .loaded, belongsToActiveProfile else { return }
        model.notePageShown(chapter: chapter, series: series, page: cursor.section * 100_000 + cursor.page)
        if let layout = currentLayout as? BookSectionLayout {
            model.noteScreenText(BookText(layout.textToRead(onPage: cursor.page), script: script))
        }
    }

    @ObservationIgnored private var refreshedOnClose = false

    /// Tells a server that keeps it (Kavita) which paragraph is at the top
    /// of the screen, once as the book closes, so its own reader opens
    /// there. Off the reading path: only this series' next save or reload
    /// waits for it.
    private func sendPlace() {
        #if os(iOS)
        guard loadState == .loaded, belongsToActiveProfile, cursor != placeSent, !(edge == .end || isAtEnd),
              let web = currentLayout as? BookWebSection else { return }
        placeSent = cursor
        let place = cursor
        let path = Task {
            let path = await web.scrollPath(page: place.page)
            if path == nil {
                Logger(subsystem: "com.rustedimac.MangaReader", category: "Book").notice("No place found to send to the server")
            }
            return path
        }
        model.saveBookPlace(chapter: chapter, series: series, section: place.section, path: path)
        #endif
    }

    func close() {
        model.openReaders.remove(self)
        flushProgress()
        sendPlace()
        savePace()
        // Counts the screen that was showing (`AppModel.stopReadingClock`).
        model.stopReadingClock(for: chapter.seriesRef)
        // The view closes it on Menu and again on disappear.
        if !refreshedOnClose {
            refreshedOnClose = true
            noteOnDeck()
            model.refreshSeriesProgress(series.ref)
        }
        for task in fetches.values { task.cancel() }
        galleryTask?.cancel()
        searchTask?.cancel()
        wordByWord?.pause()
        #if os(iOS)
        // The pages stay on screen while the reader slides away.
        for task in webLoads.values { task.cancel() }
        webRelayout?.cancel()
        // Read Aloud goes on without the reader (On Deck, Lock Screen).
        BookReadAloud.shared.readerClosed(self)
        #else
        // No On Deck or Lock Screen to stop it from.
        BookReadAloud.shared.stop()
        #endif
    }

    private var isLastChapter: Bool { chapterIndex.map { $0 + 1 >= chapters.count } ?? true }

    /// Whether closing now leaves the book On Deck (`noteOnDeck`). The swipe
    /// to close asks before it moves the reader, so the book can close into
    /// the bar instead of sliding off (`OnDeckZoom`).
    var goesOnDeckOnClose: Bool {
        loadState == .loaded && sectionCount > 0
            && OnDeckRule.keeps(chapterFinished: isAtEnd || edge == .end, isLastChapter: isLastChapter)
    }

    /// Leaves the book On Deck (iPhone and iPad) unless it closed at the end
    /// of its last chapter. The label is the book's section title when it
    /// has one, else how far in it is.
    private func noteOnDeck() {
        guard loadState == .loaded, sectionCount > 0 else { return }
        model.noteReaderClosed(series: series, chapter: chapter, chapterCount: chapters.count,
                               isLastChapter: isLastChapter, chapterFinished: isAtEnd || edge == .end,
                               page: cursor.section, pageCount: sectionCount, percent: percent,
                               sectionTitle: currentTOCEntry?.title)
    }
}

extension BookReaderSession: OpenReader {}

#if os(iOS)
// MARK: - WebKit pages (iPhone and iPad)

extension BookReaderSession {
    /// The reader closed: its web views go back to the pool.
    func releaseWebPages() {
        resetWeb()
    }

    private func resetWeb() {
        for task in webLoads.values { task.cancel() }
        webLoads = [:]
        webRelayout?.cancel()
        webRelayout = nil
        lostPlace = nil
        for page in webStage.subviews.compactMap({ $0 as? WKWebView }) { BookWebPool.shared.give(page) }
        usesWeb = nil
        webBlocks = []
        webPictures = []
        webLinks = []
        webMedia = []
    }

    /// Loads section `index` into its own web view. `.noDocument` when the
    /// server can't hand over the page (the native renderer takes over).
    private func ensureWebLayout(_ index: Int) async -> WebLoad {
        let task: Task<WebLoad, Never>
        if let running = webLoads[index] {
            task = running
        } else {
            let chapter = self.chapter
            let server = self.server
            task = Task { [weak self] in
                let document: BookDocument?
                do {
                    document = try await server.bookDocument(index, of: chapter)
                    BookOpenTiming.mark("document")
                } catch {
                    return .failed
                }
                guard let document else { return .noDocument }
                // Without the rules that block the web, a book could call
                // out: it opens in the native renderer instead.
                guard !BookWebRules.forceMissing, await BookWebRules.list() != nil else { return .noDocument }
                guard let self, await self.waitForViewport(), self.chapter.id == chapter.id,
                      !Task.isCancelled else { return .failed }
                let entry = await BookWebPool.shared.take()
                let web = BookWebSection(section: index, entry: entry,
                                         origin: BookWebResources.origin(for: document, server: server),
                                         background: self.settings.theme.backgroundColor)
                web.fixed = self.fixedPlacement(index)
                self.webStage.add(web.webView)
                web.onProcessEnded = { [weak self] web in self?.webPageEnded(web) }
                do {
                    try await web.load(document, settings: self.settings, script: self.script,
                                       writing: self.bookWriting, viewport: self.viewport)
                } catch {
                    BookWebPool.shared.give(web)
                    return .failed
                }
                guard self.chapter.id == chapter.id, !Task.isCancelled else {
                    BookWebPool.shared.give(web)
                    return .failed
                }
                return .section(web)
            }
            webLoads[index] = task
        }
        let chapterID = chapter.id
        let result = await task.value
        guard chapter.id == chapterID else { return .failed }
        switch result {
        case .section(let web):
            usesWeb = true
            web.paint(chapterHighlights.filter { $0.section == index })
            Task { await settleHighlights(in: web) }
            noteScript(ofText: web.sampleText)
            if web.declaresVertical { declaresVertical = true }
            if layouts[index] == nil {
                // Laid out for an older size or settings while it loaded.
                let placement = fixedPlacement(index)
                if web.viewport != viewport || web.settings != layoutSettings || web.script != script || web.fixed != placement {
                    web.fixed = placement
                    await web.layout(settings: layoutSettings, script: script, writing: bookWriting, viewport: viewport)
                }
                layouts[index] = web
            }
            if webScreen(cursor.section).contains(index) { showWebPage() }
        case .noDocument:
            webLoads[index] = nil
        case .failed:
            webLoads[index] = nil
        }
        return result
    }

    /// The reader's size arrives from the view; a section can't be cut
    /// into pages before it does.
    private func waitForViewport() async -> Bool {
        for _ in 0..<200 where viewport.width <= 0 {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return viewport.width > 0
    }

    /// New size or settings: every loaded page lays out again, and the
    /// reader stays at the same place in the section.
    private func relayoutWeb() {
        let fraction = cursor.fraction(pageCount: pageCount)
        // The first character on screen: the same text comes back at any size.
        if textAnchor == nil { textAnchor = webPageRange?.lowerBound }
        let firstCharacter = textAnchor
        let start = pendingStart
        pendingStart = nil
        webRelayout?.cancel()
        let settings = layoutSettings
        let script = self.script
        let writing = bookWriting
        let viewport = self.viewport
        let chapterID = chapter.id
        webRelayout = Task { [weak self] in
            guard let self else { return }
            let sections = self.layouts.values.compactMap { $0 as? BookWebSection }
            // The page in view first, so it comes back soonest.
            let current = self.cursor.section
            for web in sections.filter({ $0.section == current }) + sections.filter({ $0.section != current }) {
                guard !Task.isCancelled else { return }
                web.fixed = self.fixedPlacement(web.section)
                await web.layout(settings: settings, script: script, writing: writing, viewport: viewport)
            }
            guard !Task.isCancelled, self.chapter.id == chapterID else { return }
            self.webRelayout = nil
            self.layouts = self.layouts // Page counts changed.
            guard let count = self.layouts[self.cursor.section]?.pageCount else { return }
            if let start {
                self.cursor.page = start.toEnd ? max(0, count - 1) : BookCursor.page(forFraction: start.fraction, pageCount: count)
            } else if let firstCharacter, let web = self.layouts[self.cursor.section] as? BookWebSection,
                      let page = await web.page(forTextOffset: firstCharacter) {
                guard !Task.isCancelled else { return }
                self.keepsTextAnchor = true
                self.cursor.page = page
                self.keepsTextAnchor = false
            } else {
                self.cursor.page = BookCursor.page(forFraction: fraction, pageCount: count)
            }
            self.showWebPage()
        }
    }

    /// WebKit ended a loaded page's process (iOS may, in the background):
    /// what's on screen is loaded again, at the next turn if it doesn't
    /// load now (`loadScreen`).
    private func webPageEnded(_ web: BookWebSection) {
        let index = web.section
        guard (layouts[index] as? BookWebSection) === web else { return }
        if index == cursor.section { lostPlace = (cursor, cursor.fraction(pageCount: web.pageCount)) }
        web.onProcessEnded = nil
        layouts[index] = nil
        webLoads[index] = nil
        BookWebPool.shared.give(web)
        guard webScreen(cursor.section).contains(index) else { return }
        Task { [weak self] in await self?.loadScreen() }
    }

    /// Puts the cursor's page on screen and reads its text for VoiceOver.
    func showWebPage() {
        guard let web = layouts[cursor.section] as? BookWebSection else { return }
        let page = min(cursor.page, max(0, web.pageCount - 1))
        let partners = webPartners
        web.show(pageNow: page)
        webStage.show(web.webView, beside: partners.map(\.webView))
        clearTextSelection()
        // The Mac's card points at words of the page before.
        if Platform.isMac, openHighlightID != nil { openHighlightID = nil }
        webPictures = []
        webLinks = []
        webMedia = []
        webPageRange = nil
        webHighlightBoxes = []
        webShowToken += 1
        let token = webShowToken
        Task { [weak self] in
            await web.show(page: page)
            for partner in partners { await partner.show(page: 0) }
            guard let self, token == self.webShowToken else { return }
            // A spread's two pages read as one, the other page before or
            // after this one, each where it sits on screen.
            var blocks = web.blocks.map { $0.moved(by: web.webView.frame.minX) }
            for partner in partners {
                let after = partner.section > web.section
                blocks += partner.blocks.map { block in
                    var moved = block.moved(by: partner.webView.frame.minX)
                    moved.order += after ? 100_000 : -100_000
                    return moved
                }
            }
            self.webBlocks = blocks
            if self.loadState == .loaded, self.belongsToActiveProfile {
                self.model.noteScreenText(BookText(self.pageText, script: self.script))
            }
            var pictures = web.pictures.map { $0.shown(in: web) }
            var links = web.links.map { $0.shown(in: web) }
            for partner in partners {
                let shift = partner.section > web.section ? 100_000 : -100_000
                pictures += partner.pictures.map { var p = $0.shown(in: partner); p.order += shift; return p }
                links += partner.links.map { var l = $0.shown(in: partner); l.order += shift; return l }
            }
            self.webPictures = pictures
            self.webLinks = links
            self.webMedia = web.media
            BookOpenTiming.shown(engine: "webkit")
            self.measureHighlights()
            let range = await web.textRange(page: page)
            guard token == self.webShowToken else { return }
            self.webPageRange = range
        }
    }
}

// MARK: - Fixed layout (iPhone and iPad)

extension BookReaderSession {
    /// Spreads pair and sit by the book's own page sides, which follow
    /// the direction it was made in, whatever way the reader turns.
    private var fixedRightToLeft: Bool { manifest?.pageProgression == .rightToLeft }

    func fixedScreen(_ section: Int) -> [Int] {
        guard let pages = manifest?.fixedPages, !pages.isEmpty else { return [section] }
        return BookFixedLayout.screen(of: section, pages: pages, landscape: viewport.width + panelsWidth > viewport.height,
                                      rightToLeft: fixedRightToLeft)
    }

    /// Where a fixed-layout section's page goes on screen; nil for a
    /// reflowable section.
    func fixedPlacement(_ section: Int) -> BookFixedLayout.Placement? {
        guard let pages = manifest?.fixedPages, pages.indices.contains(section), let page = pages[section],
              viewport.width > 0 else { return nil }
        let slot = BookFixedLayout.slots(of: fixedScreen(section), rightToLeft: fixedRightToLeft)[section] ?? .alone
        return BookFixedLayout.placement(of: page, slot: slot, width: viewport.width, height: viewport.height)
    }

    /// The other page of the spread in view, when it's loaded.
    var webPartners: [BookWebSection] {
        webScreen(cursor.section).filter { $0 != cursor.section }.compactMap { layouts[$0] as? BookWebSection }
    }

    /// The web pages on screen: the page in view, then its spread partner.
    var shownWebSections: [BookWebSection] {
        guard let web = currentWebSection else { return [] }
        return [web] + webPartners
    }
}

// MARK: - Read Aloud (iPhone and iPad)

extension BookReaderSession {
    /// A tap on the text while Read Aloud reads this book: it goes on from
    /// that sentence. False when there's nothing to jump to.
    func readAloudJump(to point: CGPoint, in view: UIView) async -> Bool {
        guard let web = shownWebSections.first(where: { $0.webView.bounds.contains(view.convert(point, to: $0.webView)) }),
              let found = await web.readAloudWords(at: view.convert(point, to: web.webView)) else { return false }
        return await BookReadAloud.shared.jump(section: web.section, words: found.words, ordinal: found.ordinal)
    }

    #if targetEnvironment(macCatalyst)
    /// Read Aloud from Here, else from the page.
    func readAloud(from point: CGPoint, in view: UIView) async {
        var place: (section: Int, start: BookReadAloud.Start)?
        if let web = shownWebSections.first(where: { $0.webView.bounds.contains(view.convert(point, to: $0.webView)) }),
           let found = await web.readAloudWords(at: view.convert(point, to: web.webView)) {
            place = (web.section, .words(found.words, ordinal: found.ordinal))
        }
        BookReadAloud.shared.play(from: self, at: place)
    }

    /// A column of text, not a picture or a link in it.
    func isText(at point: CGPoint, in view: UIView) -> Bool {
        guard loadState == .loaded, edge == nil, !isMenuPresented, panel == nil, note == nil, openHighlightID == nil,
              let web = currentWebSection, picture(at: point, in: view) == nil, link(at: point, in: view) == nil else { return false }
        let local = view.convert(point, to: web.webView)
        return web.textAreas.contains { $0.contains(local) }
    }

    /// Look Up on the picked text, else on the word at `point`.
    func lookUpText(at point: CGPoint, in view: UIView) async {
        if textSelection == nil { await holdText(at: point, in: view, extend: false) }
        guard let picked = textSelection else {
            return show(ReaderNotice(text: "No text found there", systemImage: "text.page.slash"))
        }
        textLookUp = picked.text
    }
    #endif

    /// Read Aloud started a sentence (or, with `word`, a word in it, in the
    /// sentence's spaceless text): it's marked on its page, and the reader
    /// turns to that page (another section's too).
    func followReadAloud(section: Int, words: String, ordinal: Int, word: Range<Int>? = nil) {
        guard loadState == .loaded else { return }
        readAloudToken += 1
        let token = readAloudToken
        // Word by Word turns the pages with this too, for its reader.
        let byHand = wordByWord != nil
        Task { [weak self] in
            guard let self, await self.ensureLayout(section), token == self.readAloudToken,
                  let web = self.layouts[section] as? BookWebSection else { return }
            if let marked = self.readAloudSection, marked != section {
                (self.layouts[marked] as? BookWebSection)?.clearReadAloud()
            }
            self.readAloudSection = section
            let highlight = ReadAloudHighlight.current
            let page = await web.markReadAloud(words, ordinal: ordinal, sentence: highlight.marksSentences, word: word)
            guard token == self.readAloudToken else { return }
            let target = BookCursor(section: section, page: page ?? (self.cursor.section == section ? self.cursor.page : 0))
            // A word turns the page only while the reader is on the page
            // being read: one turned by hand stays until the next sentence.
            if word != nil, let followed = self.readAloudPage, followed != self.cursor { return }
            self.readAloudPage = target
            self.edge = nil
            guard target != self.cursor else { return }
            self.cursor = target
            self.scheduleSave(byHand: byHand)
            self.prefetchNeighbors()
        }
    }

    /// Read Aloud stopped reading this book: the mark comes off.
    func clearReadAloud() {
        readAloudToken += 1
        if let marked = readAloudSection { (layouts[marked] as? BookWebSection)?.clearReadAloud() }
        readAloudSection = nil
        readAloudPage = nil
    }

}
#else
// MARK: - Read Aloud (Apple TV)

/// What Read Aloud says, as places in a section's text (`Bookmark.bookOffset`).
struct BookSpokenMark: Equatable {
    var section: Int
    var sentence: Range<Int>
    var word: Range<Int>?
}

extension BookReaderSession {
    /// Play/Pause on the page, and the options' Read Aloud row.
    func toggleReadAloud() {
        let player = BookReadAloud.shared
        if isReadingAloud { return player.pause() }
        guard loadState == .loaded, edge == nil else { return }
        if player.book == nil {
            show(ReaderNotice(text: "Reading aloud · Left and Right move by sentence", systemImage: "speaker.wave.2"), seconds: 4)
        }
        player.play(from: self)
    }

    /// Read Aloud started a sentence (or, with `word`, a word in it) or Word
    /// by Word one: the reader turns to its page (another section's too),
    /// and Read Aloud's is marked there.
    func followReadAloud(section: Int, words: String, ordinal: Int, word: Range<Int>? = nil) {
        guard loadState == .loaded else { return }
        readAloudToken += 1
        let token = readAloudToken
        let byHand = wordByWord != nil
        Task { [weak self] in
            guard let self, await self.ensureLayout(section), token == self.readAloudToken,
                  let layout = self.layouts[section] as? BookSectionLayout else { return }
            let found = layout.places(ofWords: words, ordinal: ordinal, word: word)
            if !byHand { self.spokenMark = found.map { BookSpokenMark(section: section, sentence: $0.words, word: $0.word) } }
            let page = found.map { layout.page(forTextOffset: ($0.word ?? $0.words).lowerBound) }
            let target = BookCursor(section: section, page: page ?? (self.cursor.section == section ? self.cursor.page : 0))
            self.edge = nil
            guard target != self.cursor else { return }
            self.cursor = target
            self.scheduleSave(byHand: byHand)
            self.prefetchNeighbors()
        }
    }

    func clearReadAloud() {
        readAloudToken += 1
        spokenMark = nil
    }
}
#endif

// MARK: - Read Aloud and Word by Word (both engines)

/// Where Read Aloud or Word by Word starts in a section.
enum BookReadingStart {
    /// The first words on the reader's page, and which time they appear.
    case words(String, ordinal: Int)
    /// A share of the section's text (a saved `BookPosition`).
    case fraction(Double)
}

extension BookReaderSession: ReadAloudReader {
    var readAloudBook: BookReadAloud.Book? {
        BookReadAloud.Book(server: server, series: series, chapter: chapter, sectionCount: sectionCount, language: speechLanguage)
    }

    var isReadingAloud: Bool { BookReadAloud.shared.isPlaying(chapter: chapter, series: series.ref) }

    var readAloudTitle: String? { currentTOCEntry?.title }

    var readAloudPlace: BookPosition? {
        pageCount > 0 ? BookPosition(section: cursor.section, fraction: cursor.fraction(pageCount: pageCount)) : nil
    }

    func shows(_ place: BookPosition) -> Bool {
        pageCount > 0 && cursor == BookCursor(section: place.section,
                                              page: BookCursor.page(forFraction: place.fraction, pageCount: pageCount))
    }

    /// The language the book is read in: its own, else its script's.
    var speechLanguage: String { manifest?.language ?? script.languageTag }

    /// Where reading starts: the first words on the page in view, or the
    /// page's share of its section when it has none.
    func readAloudStart() async -> (section: Int, start: BookReadingStart) {
        let section = cursor.section
        #if os(iOS)
        let first = await (currentLayout as? BookWebSection)?.readAloudFirstWords(page: cursor.page)
        #else
        let first = (currentLayout as? BookSectionLayout)?.firstWords(onPage: cursor.page)
        #endif
        if let first { return (section, .words(first.words, ordinal: first.ordinal)) }
        return (section, .fraction(cursor.fraction(pageCount: pageCount)))
    }

    /// Reading finished the chapter: the end card, as turning past the
    /// last page shows it.
    func readAloudReachedEnd() {
        clearReadAloud()
        edge = .end
        scheduleSave(byHand: false)
    }

    /// Started where no text is left (pictures to the chapter's end).
    func showNoMoreText() {
        show(ReaderNotice(text: "No more text in this chapter", systemImage: "text.page.slash"))
    }
}

// MARK: - Bookmarks

/// A book bookmark keeps a place in the text (`Bookmark.bookOffset`), so
/// it lands on the right screen page at any text size or orientation.
/// iPhone/iPad: the top bar's bookmark button. Apple TV: a press of Up, the
/// controller's Y, and the drawer's Bookmarks tab.
extension BookReaderSession {
    /// The places (`Bookmark.bookOffset`) on the page in view; nil until
    /// measured, and at a chapter's edge.
    var pageTextRange: Range<Int>? {
        guard edge == nil else { return nil }
        #if os(iOS)
        if currentLayout is BookWebSection { return webPageRange }
        #endif
        return (currentLayout as? BookSectionLayout)?.textRange(page: cursor.page)
    }

    /// Whether the page in view can take a bookmark. iPhone/iPad: the
    /// button stays while a turned web page is measured, so the bar never
    /// jumps; a tap waits for `webPageRange`.
    var canBookmark: Bool {
        guard loadState == .loaded, edge == nil else { return false }
        #if os(iOS)
        if currentLayout is BookWebSection { return true }
        #endif
        return currentLayout is BookSectionLayout
    }

    /// This series' book bookmarks, in reading order.
    var seriesBookmarks: [Bookmark] { model.bookmarks(for: series.ref).filter { $0.bookOffset != nil } }

    /// Book bookmarks on the page in view.
    var visibleBookmarks: [Bookmark] {
        guard loadState == .loaded, let range = pageTextRange else { return [] }
        // A page with no text (a picture) still holds its first character.
        let span = range.lowerBound..<max(range.upperBound, range.lowerBound + 1)
        return seriesBookmarks.filter {
            $0.chapterID == chapter.id && $0.page == cursor.section && span.contains($0.bookOffset ?? -1)
        }
    }

    var isShowingBookmarkedPage: Bool { !visibleBookmarks.isEmpty }

    /// Bookmarks the page in view, or removes its bookmarks. Apple TV says
    /// so in a notice; a press of Up again undoes it.
    func toggleBookmark() {
        guard canBookmark else { return }
        guard let range = pageTextRange else {
            #if os(iOS)
            // Tapped before the turned page was measured: measure it now.
            guard let web = layouts[cursor.section] as? BookWebSection else { return }
            let token = webShowToken
            let page = min(cursor.page, max(0, web.pageCount - 1))
            Task { [weak self] in
                let range = await web.textRange(page: page)
                guard let self, token == self.webShowToken, let range else { return }
                self.webPageRange = range
                self.toggleBookmark()
            }
            #endif
            return
        }
        let existing = visibleBookmarks
        if existing.isEmpty {
            model.addBookBookmark(series: series, chapter: chapter, section: cursor.section, offset: range.lowerBound,
                                  excerpt: Self.excerpt(pageText))
            if Platform.isTV {
                show(ReaderNotice(text: "Bookmarked · Press Up again to remove", systemImage: "bookmark.fill"))
            }
        } else {
            model.removeBookmarks(existing)
            if Platform.isTV { show(ReaderNotice(text: "Bookmark removed", systemImage: "bookmark.slash")) }
        }
        Haptics.stateChanged()
    }

    /// Opens a book bookmark: its chapter, section and the page with its text.
    func open(_ bookmark: Bookmark) async {
        guard let offset = bookmark.bookOffset else { return }
        isMenuPresented = false
        if bookmark.chapterID == chapter.id, loadState == .loaded {
            await jump(to: BookTextPlace(section: bookmark.page, offset: offset))
        } else if let target = chapters.first(where: { $0.id == bookmark.chapterID }) {
            await load(chapter: target, at: .text(BookTextPlace(section: bookmark.page, offset: offset)))
        }
    }

    /// Opens the page holding a place in this chapter (a bookmark or a
    /// highlight from the list).
    func jump(to place: BookTextPlace) async {
        dwell.reset()
        guard loadState == .loaded, await ensureLayout(place.section), let layout = layouts[place.section] else { return }
        // A place that isn't found opens the section's first page.
        let page = await page(forTextOffset: place.offset, inSection: place.section) ?? 0
        linkReturn = nil
        pendingStart = nil
        edge = nil
        cursor = BookCursor(section: place.section, page: min(page, max(0, layout.pageCount - 1)))
        scheduleSave()
        prefetchNeighbors()
    }

    /// The screen page holding place `offset` of a laid-out section.
    func page(forTextOffset offset: Int, inSection section: Int) async -> Int? {
        #if os(iOS)
        if let web = layouts[section] as? BookWebSection { return await web.page(forTextOffset: offset) }
        #endif
        return (layouts[section] as? BookSectionLayout)?.page(forTextOffset: offset)
    }

    /// The text on the page in view.
    private var pageText: String {
        #if os(iOS)
        if currentLayout is BookWebSection { return webBlocks.map(\.text).joined(separator: "\n") }
        #endif
        return (currentLayout as? BookSectionLayout)?.text(onPage: cursor.page) ?? ""
    }

    /// Shows a notice over the page for a moment.
    func show(_ notice: ReaderNotice, seconds: Double = 1.6) {
        self.notice = notice
        UIAccessibility.post(notification: .announcement, argument: notice.text)
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            if self?.notice?.id == notice.id { self?.notice = nil }
        }
    }

    /// A turn, Read Aloud or Word by Word needs a part that didn't load.
    func showPartNotLoaded() {
        show(ReaderNotice(text: "Couldn't load this part of the book", systemImage: "exclamationmark.triangle"))
    }

    /// The page's first words, cut at a word under 40 characters.
    static func excerpt(_ text: String) -> String {
        let words = text.split(whereSeparator: \.isWhitespace)
        var result = ""
        for word in words {
            let next = result.isEmpty ? String(word) : result + " " + word
            if next.count > 40 { break }
            result = next
        }
        return result.isEmpty ? String(text.prefix(40)) : result
    }
}

// MARK: - Highlights (both engines)

/// Highlights are made on iPhone and iPad (`BookWebHighlights.swift`) and
/// on Apple TV's TextKit pages (`BookTVHighlights.swift`).
extension BookReaderSession {
    /// This chapter's highlights, in reading order.
    var chapterHighlights: [BookHighlight] { model.bookHighlights(for: series.ref, chapterID: chapter.id) }

    /// The highlight whose card is open.
    var openHighlight: BookHighlight? {
        guard let id = openHighlightID else { return nil }
        return chapterHighlights.first { $0.id == id }
    }

    /// A new highlight's colour: the one used last in the chapter, yellow at first.
    var nextHighlightColor: BookHighlightColor { .next(after: chapterHighlights) }

    /// Brings in the chapter's highlights from the server that keeps them
    /// (Kavita), then places them (and on iPhone and iPad sends the app's
    /// own) in every open section.
    func syncHighlights() async {
        guard !model.isGuest, let sync = server.unfiltered as? BookHighlightSyncing else { return }
        let chapter = self.chapter
        guard let list = try? await sync.bookHighlights(for: chapter), self.chapter.id == chapter.id,
              belongsToActiveProfile else { return }
        model.mergeServerHighlights(list, series: series, chapter: chapter)
        #if os(iOS)
        for case let web as BookWebSection in layouts.values { await settleHighlights(in: web) }
        #endif
        placeHighlights()
    }

    /// TextKit pages find the server's new highlights by their words. A
    /// guess (the first run of them) is never saved, so iPhone and iPad
    /// still place it exactly from Kavita's page.
    func placeHighlights() {
        for h in chapterHighlights where !h.isPlaced && guessedHighlights[h.id] == nil {
            guard let layout = layouts[h.section] as? BookSectionLayout, let range = layout.textRange(of: h.text) else { continue }
            guessedHighlights[h.id] = range
        }
    }

    /// A section's highlights as a TextKit page draws them, guesses included.
    func shownHighlights(section: Int) -> [BookHighlight] {
        chapterHighlights.filter { $0.section == section }.map { h in
            guard !h.isPlaced, let guess = guessedHighlights[h.id] else { return h }
            var shown = h
            (shown.start, shown.end) = (guess.lowerBound, guess.upperBound)
            return shown
        }
    }
}

/// A place in a book's text: a section and a character in it, counted as
/// `Bookmark.bookOffset` counts.
struct BookTextPlace: Equatable {
    var section: Int
    var offset: Int
}

/// A footnote shown over the page: its text and where it is in the book.
struct BookNote: Equatable {
    var text: String
    var section: Int
    var anchor: String?
}
