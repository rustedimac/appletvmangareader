import SwiftUI
import QuartzCore
import MangaCore

/// Full-screen reader. Present it from series detail:
///
///     .fullScreenCover(item: $reading) { r in
///         ReaderView(series: r.series, chapters: r.chapters, start: r.chapter)
///     }
///
/// It switches on `settings.mode` between the paged and webtoon readers and
/// overlays the in-reader menu.
///
/// Controls (docs/READER_CONTROLS.md section 10, `ReaderControls`):
/// Play/Pause plays (auto-scroll or the page-turn timer) and holding it
/// opens the reader options; a tap on the touch surface shows the page
/// number (`ReaderRemoteCatcher` catches both, whatever has focus). Menu
/// closes one layer at a time (`ReaderSession.back()`) and only then saves
/// progress and closes the reader.
///
/// Game controllers (`GameControllerHub`, mapping in `GamepadMapping`):
/// ☰ toggles the options, Y bookmarks, X plays, L1/R1 jump chapters, View
/// shows the page number, either stick scrolls the webtoon. B and the
/// d-pad act like the remote's Menu and arrows.
struct ReaderView: View {
    let series: SeriesSummary
    let chapters: [Chapter]
    let start: Chapter
    /// Page to open at. Nil resumes the chapter's saved progress.
    var startPage: Int? = nil
    /// A book bookmark's place in section `startPage` (`Bookmark.bookOffset`).
    var startBookOffset: Int? = nil
    /// The series' genres and tags when the caller already has them; nil
    /// fetches them for Panel by Panel (a 4-Koma tag).
    var seriesTags: [String]? = nil
    /// Overrides the server client (UI tests and previews).
    var server: MangaServer? = nil
    /// Runs the controls tutorial in this mode (`ReaderTutorialView`).
    var tutorial: ReadingMode? = nil

    @Environment(AppModel.self) private var model
    @ReaderDismiss private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @Environment(\.appIsDark) private var appIsDark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var session: ReaderSession?
    /// When this reader was asked for (the tap): "Chapter open" times from here.
    @State private var requestedAt = CACurrentMediaTime()
    /// The first-open "Learn the controls?" question is showing.
    @State private var offeringTutorial = false
    #if targetEnvironment(macCatalyst)
    @State private var barsClickedAt = 0.0
    #endif
    /// The tutorial is open over this reader.
    @State private var tutorialMode: ReadingMode?
    #if os(iOS)
    /// The touch chrome (top bar with Close) is showing.
    @State private var chromeVisible = true
    /// The open chapter's ink (docs/ANNOTATIONS.md).
    @State private var annotations = ReaderAnnotations()
    /// Takes this whole reader off the screen, bars included.
    @State private var closeDrag = ReaderCloseDrag()
    #endif
    @Environment(\.readerIsInWindow) private var isInWindow
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    @Environment(\.readerBarsDocked) private var barsDocked
    #endif
    @Environment(\.readerShowedPage) private var showedPage
    @Environment(\.readerUpNext) private var upNext
    @Environment(\.openedBy) private var openedBy

    /// The EPUB turned out to be pictures only (`BookManifest.isImageOnly`):
    /// read it in the image readers.
    @State private var pictureBook = false

    var body: some View {
        if start.format?.isText == true && !pictureBook {
            // EPUB and plain text reflow, so they get the book reader.
            BookReaderView(series: series, chapters: chapters, start: start,
                           startText: startBookOffset.map { BookTextPlace(section: startPage ?? 0, offset: $0) },
                           server: server, onPictureBook: { pictureBook = true })
                #if targetEnvironment(macCatalyst)
                // Its rows are part of the window: in the page's colors.
                .readerChrome(light: !bookTheme.isDark)
                .environment(\.readerBarGround, Color(uiColor: bookTheme.backgroundColor))
                #else
                // The book reader's bars stay dark over every theme.
                .readerChrome(light: false)
                #endif
        } else {
            imageReader
                #if targetEnvironment(macCatalyst)
                .environment(\.readerBarGround, Color(uiColor: .systemBackground))
                .environment(\.readerWindowScheme, appIsDark ? .dark : .light)
                #else
                .environment(\.readerBarGround, backdrop)
                #endif
                // Bars and menus follow the page: light over a white page.
                .readerChrome(light: pageBackground == .white)
        }
    }

    #if targetEnvironment(macCatalyst)
    private var bookTheme: BookTheme { model.bookSettings.resolved(for: series.ref, appIsDark: appIsDark).theme }
    #endif

    /// The Mac: the bars have rows of their own, where the progress bar would be.
    private var hasBarRows: Bool {
        #if targetEnvironment(macCatalyst)
        barsDocked
        #else
        false
        #endif
    }

    /// The page background (black, white, grey…); Automatic follows the app.
    private var backdrop: Color { pageBackground.color(appIsDark: appIsDark) }

    private var pageBackground: ReaderBackground {
        // The Mac: inverted pages are dark, and so is what's around them.
        let settings = session?.settings ?? model.readerSettings(for: series)
        if Platform.isMac, settings.background == .automatic, settings.picture.color == .inverted { return .black }
        return settings.background.resolved(appIsDark: appIsDark)
    }

    private var imageReader: some View {
        ZStack {
            backdrop.ignoresSafeArea()
            if let session {
                ReaderContent(session: session, onCancel: closeReader)
                    #if os(iOS)
                    // The page ends above the chapter progress bar, so the
                    // bar never sits over the picture (John, 2026-12-16).
                    .padding(.bottom, session.settings.showsProgressStrip && !hasBarRows ? ReaderProgressStrip.height : 0)
                    .readerTapRegions(isEnabled: !annotations.blocksReaderGestures) { location in
                        handleTap(location, session: session)
                    }
                    // Swipe down on a page closes the reader (PagedReaderView).
                    .environment(\.readerClose, closeReader)
                    .environment(\.readerBarsAreUp, !hasBarRows && (chromeVisible || session.isMenuPresented))
                    .readerPageMenu(session: session, annotations: annotations)
                    .environment(annotations)
                    .ignoresSafeArea()
                    .modifier(ReaderShape(session: session))
                    .clearsDockedBars()
                    #endif
            } else {
                ProgressView()
                #if os(iOS)
                // The other bars and the swipe come with the session.
                ReaderTouchChrome(title: series.title, subtitle: ReaderTitle.chapterLine(start), onClose: closeReader)
                    .closesOnEscape(closeReader)
                #endif
            }
            if UITestingSeed.isUITesting, let preloader = session?.preloader {
                PreloadStatusProbe(preloader: preloader)
            }
            #if os(iOS)
            // The tap zones, for a moment at first open and after a change
            // (TapZoneOverlay). Under the bars, buttons and notices, which
            // come after it (John, 2026-12-21). They take no touches: a tap
            // on the page puts them away (`handleTap`), a swipe works as ever.
            Color.clear
                .ignoresSafeArea()
                .tapZoneOverlay(session: session?.isTutorial == true ? nil : session)
                .clearsDockedBars()
            // The brightness level while a finger slides up or down on a
            // paged page.
            ReaderBrightnessIndicator()
                .ignoresSafeArea()
                .zIndex(11)
            if let session, !chromeVisible {
                // The top bar's bookmark is filled while the bars are up.
                // In a view of its own: it reads the page on screen, which
                // changes at every page of a scroll, and only it should
                // redraw then, not the whole reader.
                ReaderBookmarkRibbonLayer(session: session)
            }
            if let session, showsProgressStrip(session) {
                // The always-on chapter progress bar, in the page bar's
                // place while the bars are hidden; the bars replace it
                // (ChapterProgressStrip). Its own view: it reads the page
                // on screen, as the ribbon does.
                ReaderProgressStrip(session: session)
                    .transition(.opacity)
                    .zIndex(8)
            }
            if let session, let notice = session.notice {
                // Over the bars' layer, below the top bar when it's up and
                // below the status bar when it isn't, never under them
                // (John, 2026-11-30).
                ReaderNoticeBanner(notice: notice, belowTopBar: chromeVisible || session.isMenuPresented)
                    .staysWhileLookupRaisesPage()
                    .onFoldHalf(FoldLine.controlsHalf)
                    .zIndex(11)
                    .transition(.panelSlide(from: .top, reduceMotion: reduceMotion))
            }
            if let session, !chromeVisible {
                // While the bars are up it sits above the page bar.
                ReaderKomaPill(session: session)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .zIndex(9)
            }
            if let session, !chromeVisible, !annotations.isAnnotating, !annotations.hidesPage, annotations.session != nil {
                // Show or hide the ink without opening the options (John,
                // 2026-12-02): only while nothing else is up, and not while
                // the page is hidden for tracing (a clean screenshot). Its
                // own view, as the ribbon above, since it reads the pages
                // on screen.
                ReaderAnnotationsToggleLayer(session: session, annotations: annotations)
                    .zIndex(9)
            }
            if annotations.showsDemo {
                AnnotationGestureDemo { annotations.showsDemo = false }
                    .transition(.opacity)
                    .zIndex(20)
            }
            #if targetEnvironment(macCatalyst)
            if let session, let window {
                MacSidePanels(window: window, reader: .pages(session)) {
                    ReaderMenu(session: session).environment(model).opensSeriesWords(model: model, closeReader: closeReader)
                }
                .environment(annotations)
            }
            #endif
            if let session, chromeVisible || session.isMenuPresented || annotations.isAnnotating {
                // On a chapter's start or end card the top bar is Close and
                // the title only: no Bookmark, Annotate or Options there
                // (John, 2026-12-14). Options stays while it's open.
                let onCard = session.edge != nil && !annotations.isAnnotating
                // The series first, the chapter's number and title under it,
                // then the time left (John, 2026-12-14). On an iPad wide
                // enough they share one line.
                ReaderTouchChrome(title: session.series.title, subtitle: ReaderTitle.chapterLine(session.chapter),
                                  subtitleDetail: session.timeLeftLabel,
                                  isBookmarked: session.isTutorial || onCard ? nil : session.isShowingBookmarkedPage,
                                  onBookmark: { session.toggleBookmark() },
                                  // Held in place (dimmed) while a paged chapter loads, so
                                  // the bar's buttons don't shift when ink opens (John,
                                  // 2026-12-06: Options sat in Annotate's spot until then).
                                  isAnnotating: onCard ? nil
                                      : annotations.session != nil ? annotations.isAnnotating
                                      : (annotateLoading(session) ? false : nil),
                                  onAnnotate: { annotations.isAnnotating.toggle() },
                                  annotateEnabled: annotations.session != nil,
                                  annotationButtons: annotations.isAnnotating
                                      ? AnyView(AnnotationBarButtons(annotations: annotations)) : nil,
                                  compactAnnotationButtons: annotations.isAnnotating
                                      ? (AnyView(AnnotationBarButtons(annotations: annotations, parts: .undoRedo)),
                                         AnyView(AnnotationBarButtons(annotations: annotations, parts: .layers))) : nil,
                                  onClose: closeReader,
                                  optionsPresented: Binding(get: { session.isMenuPresented && session.overlay == .menu },
                                                            set: { session.isMenuPresented = $0 }),
                                  options: { ReaderMenu(session: session).environment(model).environment(annotations)
                                      .opensSeriesWords(model: model, closeReader: closeReader) },
                                  bottom: { options in
                                      // Apple's tool picker takes the bottom
                                      // while annotating (Options goes back
                                      // to the top bar then, and while the
                                      // page bar is clear).
                                      if !annotations.isAnnotating || Platform.isMac {
                                          ReaderKomaPill(session: session)
                                          ReaderPageReturnRow(session: session)
                                          // Not built at all while hidden: Liquid Glass
                                          // ignores opacity, so a faded bar still drew.
                                          if ReaderPageBar.shows(session) {
                                              ReaderPageBar(session: session, options: options, ink: inkTools)
                                          }
                                      }
                                  },
                                  // While a paged chapter loads, Options already sits where the
                                  // page bar will put it, so the top bar doesn't change on load.
                                  optionsAtBottom: (!annotations.isAnnotating || Platform.isMac)
                                      && (ReaderPageBar.shows(session) || annotateLoading(session)),
                                  showsOptions: !onCard || session.isMenuPresented,
                                  // Pages: a panel up to about the middle of the
                                  // screen, above the page bar (John, 2026-11-29).
                                  panel: !isInWindow && session.isMenuPresented && session.overlay == .scrubber
                                      ? AnyView(ReaderPagePanel(session: session).environment(annotations)) : nil,
                                  // A tap outside the panel only closes it.
                                  onPanelDismiss: { session.isMenuPresented = false })
                // iPad vertical reader: the bars sit inside the page column
                // (ReaderBarSideInset).
                .environment(\.readerColumnFraction, session.settings.mode == .webtoon
                             ? CGFloat(session.layoutSettings.clampedWebtoonWidth) : nil)
                .staysWhileLookupRaisesPage()
                .environment(annotations)
                #if targetEnvironment(macCatalyst)
                .transition(ReaderStrips(reduceMotion: reduceMotion))
                #endif
            }
            if UITestingSeed.isUITesting {
                ReaderAnnotationsProbe(annotations: annotations)
            }
            #endif
            if UITestingSeed.arguments.contains("-screenAwakeProbe") { ScreenAwakeProbe() }
        }
        #if os(iOS)
        // The page's swipe down (or the vertical reader's swipe right)
        // takes everything here along as one card.
        .readerCloseDragEffect(closeDrag)
        // VoiceOver's two-finger Z. What's open over the page has its own.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, closeReader)
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
        // The bars coming back bring Return to page back for its few
        // seconds, when there is a page to go back to.
        .onChange(of: chromeVisible) { _, visible in
            if visible, let session, session.pageReturn.origin != nil { session.refreshReturnOffer() }
        }
        .animation(.easeInOut(duration: 0.2), value: annotations.isAnnotating)
        .animation(.easeInOut(duration: 0.25), value: annotations.showsDemo)
        // Watched in empty views of their own: what they read (the saved
        // state for the profile, the spread on screen) changes at every
        // page of a scroll, and the whole reader mustn't redraw for it.
        .background {
            ReaderChangeWatcher(value: { annotationsKey }, initial: true) { _ in openAnnotations() }
            // The On Deck zoom's picture over the loading screen lifts once
            // the page's image shows (or the chapter can't load).
            ReaderChangeWatcher(value: { session?.showsFirstPage ?? false },
                                initial: true) { shown in
                if shown { showedPage?() }
            }
            ReaderChangeWatcher(value: { session?.currentSpread }, initial: false) { _ in
                #if targetEnvironment(macCatalyst)
                window?.turnedPage()
                #endif
                annotations.flush()
                // A hidden page comes back with the next page (layers don't).
                annotations.hidesPage = false
            }
        }
        // While annotating nothing turns the page (ReaderSession.pageTurnsLocked).
        .onChange(of: session != nil && annotations.isAnnotating, initial: true) { _, locked in
            // The vertical reader's auto-scroll, keys and stick stop too.
            session?.pageTurnsLocked = locked
        }
        // The layer panel's "Layers…" and the demo row: open or close the options.
        .onChange(of: annotations.layersPageRequested) { _, requested in
            if requested { openRequestedOptions(attempt: 0) }
        }
        .onChange(of: annotations.showsDemo) { _, shows in
            if shows { session?.isMenuPresented = false }
        }
        .onChange(of: session?.settings.pencilDraws, initial: true) { _, setting in
            annotations.pencilSetting = setting ?? .always
        }
        .readerSystemOverlays(visible: chromeVisible)
        #if targetEnvironment(macCatalyst)
        .background {
            ReaderChangeWatcher(value: { window?.asksTwoPages == true && session != nil }, initial: true) { asks in
                session?.windowAsksTwoPages = asks
            }
            ReaderChangeWatcher(value: { session?.settings.mode }, initial: true) { mode in
                if let mode { window?.content = mode == .webtoon ? .strip : .pages }
            }
        }
        .onChange(of: window?.timesInFront) { if let session, tutorialMode == nil { takeControls(session) } }
        .macReader(session.map(MacReader.pages), bars: $chromeVisible, close: closeReader)
        .onAppear { window?.ink = annotations }
        #endif
        .readerKeyboardShortcuts(session: session, isActive: remoteIsOurs, yieldsKeys: annotations.isAnnotating,
                                 chromeVisible: $chromeVisible, onClose: closeTop)
        .readerOrientationLock(session?.settings.orientationLock)
        // The page background fills in under a page raised for Look Up.
        .readerLookup(session: session, backdrop: backdrop)
        // The brightness set by sliding belongs to the reader.
        .onDisappear { ReaderScreenBrightness.shared.readerClosed() }
        .onChange(of: scenePhase) { _, phase in
            // Only the background: Control Center and the app switcher
            // (inactive) leave the level as it is.
            if phase == .background { ReaderScreenBrightness.shared.appLeft() }
            if phase == .active { ReaderScreenBrightness.shared.appReturned() }
        }
        #else
        .ignoresSafeArea()
        #endif
        .background {
            // Reading shouldn't dim and lock the screen; on Apple TV only
            // while pages move on their own.
            // On iPhone and iPad also for Keep Screen On's time after the
            // last touch or page turn (`ReaderScreenSleep`).
            ScreenAwake(whileReading: !Platform.isTV) {
                session?.isAutoScrolling == true || session?.isAutoTurning == true || BookReadAloud.shared.speaking
            }
            if let session {
                // Any press or touch takes the reading-direction arrow away,
                // and keeps the screen on.
                ReaderInputWatcher(onInput: {
                    session.hideDirectionCue()
                    ScreenAwake.noteInput()
                })
                // A page turned with a controller or a page-turner pedal.
                ReaderChangeWatcher(value: { session.visiblePages }) { _ in ScreenAwake.noteInput() }
            }
            #if os(tvOS)
            // While the tutorial or its question is over this reader,
            // the remote belongs to them.
            ReaderRemoteCatcher(onPlayPause: { if remoteIsOurs { session?.playPausePressed() } },
                                onPlayPauseHold: { if remoteIsOurs { session?.playPauseHeld() } },
                                onTap: { if remoteIsOurs { session?.selectPressed() } },
                                // Menu with the options or scrubber open
                                // closes them, never the reader, even
                                // when focus has dropped out of them.
                                takesMenu: { remoteIsOurs && session?.menuTakesBack == true },
                                onMenu: goBack)
            #endif
        }
        .onRemoteExit(perform: goBack)
        .task {
            guard session == nil, model.isReading(openedBy) else { return }
            let taskAt = CACurrentMediaTime()
            guard let base = server ?? model.client(for: series.ref) else { return }
            #if os(iOS)
            // Downloaded and Look-Ahead Cache chapters read from the device
            // (docs/DOWNLOADS.md §5, §6f).
            let client = tutorial == nil ? model.downloads?.offlineWrapped(base) ?? base : base
            if tutorial == nil { model.noteReadingForLookAhead(series.ref) }
            #else
            let client = base
            #endif
            // A saved series, or one listed before its server said how it
            // reads, asks once (Kavita: the library's type), so it opens
            // the same way from everywhere (docs/TESTING_GUIDE.md LIB-04c).
            var series = series
            if tutorial == nil, series.serverReadingStyle == nil {
                #if os(iOS)
                let onDevice = model.downloads?.isReadableOffline(start) == true
                #else
                let onDevice = false
                #endif
                // A chapter on the device opens even if the server doesn't answer.
                series.serverReadingStyle = await Deadline.race(.seconds(onDevice ? 2 : 30)) { [series] in
                    await base.readingStyle(for: series)
                } ?? nil
            }
            let clientAt = CACurrentMediaTime()
            // Again: the reader may have closed, or the profile changed,
            // while the server answered.
            guard !Task.isCancelled, model.isReading(openedBy) else { return }
            let s = ReaderSession(model: model, server: client, series: series, chapters: chapters,
                                  start: start, startPage: startPage, tutorial: tutorial,
                                  pipeline: pipeline,
                                  thumbnailSize: ChapterPreloader.thumbnailSize(displayScale: displayScale))
            s.openTiming.begin(at: requestedAt)
            s.openTiming.mark("task", at: taskAt)
            s.openTiming.mark("client", at: clientAt)
            s.openTiming.mark("session")
            if tutorial == nil { s.upNext = upNext }
            session = s
            // The series' genres and tags may say it's 4-koma.
            if tutorial == nil, !s.seriesHasKoma {
                if let seriesTags {
                    s.noteSeriesTags(seriesTags)
                } else {
                    let id = series.ref.seriesID
                    Task { [weak s] in
                        guard let detail = try? await client.seriesDetail(id) else { return }
                        s?.noteSeriesTags(detail.genres + (detail.tags ?? []))
                    }
                }
            }
            #if os(iOS)
            closeDrag.reader = .init(series: series, model: model, ground: { [weak s, appIsDark] in
                                         UIColor((s?.settings.background ?? .black).color(appIsDark: appIsDark))
                                     },
                                     goesOnDeck: { [weak s, model] in s?.goesOnDeckOnClose == true && model.showsOnDeck })
            #endif
            if tutorial == nil, TutorialRecord.shouldOffer {
                TutorialRecord.markOffered()
                offeringTutorial = true
            }
            #if os(iOS)
            // View / Share: the bars carry the page number here.
            // Only the binding: the view holds the session, so capturing it would
            // keep every closed reader alive.
            #if targetEnvironment(macCatalyst)
            s.toggleChrome = { [weak window] in window?.clickedPage() }
            #else
            s.toggleChrome = { [chrome = $chromeVisible] in chrome.wrappedValue.toggle() }
            #endif
            #endif
            takeControls(s)
            s.openTiming.mark("start")
            await s.start()
        }
        .onDisappear {
            #if os(iOS)
            annotations.close()
            ShortcutRouter.shared.readerClosed()
            #endif
            guard let session else { return }
            if ShortcutRouter.shared.reader === session {
                ShortcutRouter.shared.reader = nil
                #if os(iOS)
                ShortcutRouter.shared.annotations = nil
                #endif
            }
            session.close()
            GameControllerHub.shared.remove(owner: session)
        }
        // Home button, screen saver or app switcher: save before tvOS may
        // suspend or end the app.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session?.flushProgress() }
            #if os(iOS)
            if phase != .active {
                annotations.flush()
                annotations.hidesPage = false
            }
            #endif
        }
        .alert("Learn the Controls?", isPresented: $offeringTutorial) {
            Button("Show Me") { tutorialMode = session?.settings.mode ?? .paged }
                .accessibilityIdentifier("reader.tutorialOffer.start")
            Button("Not Now", role: .cancel) {}
                .accessibilityIdentifier("reader.tutorialOffer.skip")
        } message: {
            Text("Try each button on a short sample comic, in about a minute. You can replay it any time in Settings > Remote and Controller.")
        }
        .fullScreenCover(item: $tutorialMode) { mode in
            ReaderTutorialView(mode: mode)
        }
    }

    /// Menu: closes the top layer, or the reader.
    private func goBack() {
        if let session, session.back() { return }
        session?.close()
        dismiss()
    }

    /// Siri's commands and a game controller go to this reader now.
    private func takeControls(_ s: ReaderSession) {
        if tutorial == nil {
            // Siri and Shortcuts reader commands (docs/SHORTCUTS.md).
            ShortcutRouter.shared.reader = s
            #if os(iOS)
            ShortcutRouter.shared.annotations = annotations
            #endif
        }
        var takes: (GamepadButton) -> Bool = { _ in false }
        #if targetEnvironment(macCatalyst)
        takes = { [weak window] in window?.takes($0) == true }
        #endif
        GameControllerHub.shared.push(owner: s, onButton: { [weak s, takes] button in
            if !takes(button) { s?.handleController(button) }
        }, onStick: { [weak s] x, y in
            s?.handleControllerStick(x: x, y: y)
        })
    }

    /// The Mac's own drawing tools stand in the page bar while annotating.
    private var inkTools: AnyView? {
        #if targetEnvironment(macCatalyst)
        if annotations.isAnnotating { return AnyView(MacInkRow(annotations: annotations)) }
        #endif
        return nil
    }

    private var remoteIsOurs: Bool { !offeringTutorial && tutorialMode == nil }

    #if os(iOS)
    /// The chapter progress bar shows: on in the settings, and only while
    /// nothing else is up (MangaCore `ChapterProgressStrip.shows`).
    private func showsProgressStrip(_ session: ReaderSession) -> Bool {
        ChapterProgressStrip.shows(enabled: session.settings.showsProgressStrip, controlsVisible: chromeVisible,
                                   menuOpen: session.isMenuPresented, annotating: annotations.isAnnotating,
                                   loaded: ReaderPageBar.shows(session), onEndCard: session.edge != nil,
                                   tutorial: session.isTutorial)
    }

    /// What decides which chapter's ink is open: the chapter, once loaded,
    /// the profile and an image reader (page or vertical).
    private struct AnnotationsKey: Equatable {
        var chapterID: String?
        var loaded: Bool
        var profile: UUID
        var paged: Bool
    }

    private var annotationsKey: AnnotationsKey {
        AnnotationsKey(chapterID: session?.chapter.id, loaded: session?.loadState == .loaded,
                       profile: model.activeProfile.id, paged: session.map(Self.hasInk) ?? false)
    }

    /// The page reader and the vertical reader carry ink (the book reader doesn't).
    private static func hasInk(_ session: ReaderSession) -> Bool {
        session.settings.mode == .paged || session.settings.mode == .webtoon
    }

    /// A chapter still loading, whose ink opens once it loads.
    private func annotateLoading(_ session: ReaderSession) -> Bool {
        session.loadState == .loading && Self.hasInk(session) && !session.isTutorial
    }

    private func openAnnotations() {
        let key = annotationsKey
        guard let session, key.loaded, key.paged else {
            annotations.close()
            return
        }
        annotations.open(model: model, reader: session)
    }

    /// By the Tap Zones setting (MangaCore `ReaderTouch.tap`): Menu zones
    /// show or hide the chrome, Previous and Next turn (paged) or scroll a
    /// step (vertical; finger scrolling works natively there).
    private func handleTap(_ location: TapLocation, session: ReaderSession) {
        // The release of a hold that opened the page menu (ReaderPageMenu).
        if session.holdConsumesRelease {
            session.holdConsumesRelease = false
            return
        }
        // The finger that stopped a coasting vertical strip (a scroll
        // view's tap to stop): its release neither turns nor shows the bars.
        if session.touchStoppedScrollAt > 0 {
            let stoppedRecently = CACurrentMediaTime() - session.touchStoppedScrollAt < 1
            session.touchStoppedScrollAt = 0
            if stoppedRecently { return }
        }
        // A finger that dragged the page (a swipe that sprang back, a
        // short pull down) and lifted isn't a tap: it turned the page or
        // toggled the bars as well (CI, 2026-12-05).
        #if targetEnvironment(macCatalyst)
        UIResponder.endTyping() // the panels' fields
        #endif
        if session.dragSuppressesTap(location) { return }
        // A Pencil tap or stroke on the page draws; it doesn't turn.
        guard !session.isMenuPresented, !annotations.inkTouchIsRecent else { return }
        // A tap while the tap zones show only puts them away (John, 2026-11-30).
        if session.tapZonesShowing {
            session.tapZonesShowing = false
            return
        }
        // A page that didn't load retries only from its Try Again button
        // (PageFailureCard); a tap elsewhere does what it always does.
        let settings = session.settings
        // Look Up open: a tap on the page closes it and does nothing else
        // (SlideUpSheet.swift). Text is looked up with a hold, never a tap
        // (ReaderPageMenu, docs/LOOKUP.md).
        if session.lookup.isPanelPresented {
            #if targetEnvironment(macCatalyst)
            if let next = window?.lookUpNext { return next() }
            #endif
            session.lookup.dismiss()
            return
        }
        let action = ReaderTouch.tap(location, zones: settings.activeTapZones, invert: settings.tapZoneInvert,
                                     mode: settings.mode, direction: settings.direction, zoomed: session.isZoomed)
        switch action {
        case .toggleChrome:
            // The Annotate button stays while annotating.
            #if !targetEnvironment(macCatalyst)
            if !annotations.isAnnotating { chromeVisible.toggle() }
            #else
            if !annotations.isAnnotating { window?.clickedPage() }
            // The first click showed or hid the bars at once; the second of a
            // double-click has just put them back, and zooms.
            let isSecond = CACurrentMediaTime() - barsClickedAt < 0.35
            barsClickedAt = isSecond ? 0 : CACurrentMediaTime()
            if isSecond, settings.doubleTapZoom != .off { session.zoomTo?(.toggle) }
            #endif
        // A turn leaves the bars as they are: up after a tap showed them,
        // until the next Menu tap (John, 2026-11-30; docs/CONTROLS.md).
        case .turn(let direction):
            session.turn(direction)
        case .scroll(let forward):
            session.scrollStep(forward: forward)
        case .none:
            break
        }
    }

    /// Opens the options for the layers page (`layersPageRequested`). A
    /// popover that is still going away (the top bar's layer panel) can
    /// swallow the presentation, so it tries again until the options take
    /// the request (`ReaderMenu` clears it), at most three times.
    private func openRequestedOptions(attempt: Int) {
        guard let session, annotations.layersPageRequested, attempt < 3 else { return }
        session.isMenuPresented = false
        DispatchQueue.main.async {
            session.isMenuPresented = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                openRequestedOptions(attempt: attempt + 1)
            }
        }
    }
    #endif

    /// Escape with nothing over the page: a panel beside it, then the reader.
    private func closeTop() {
        #if targetEnvironment(macCatalyst)
        if annotations.isAnnotating { annotations.isAnnotating = false; return }
        if window?.closeLastPanel() == true { return }
        #endif
        closeReader()
    }

    private func closeReader() {
        let close = {
            session?.close()
            dismiss()
        }
        #if os(iOS)
        // Into the On Deck bar, if it stays On Deck (docs/ON_DECK.md).
        closeDrag.close(close)
        #else
        close()
        #endif
    }
}

private struct ReaderContent: View {
    let session: ReaderSession
    var onCancel: () -> Void = {}
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isDownloading: Bool { session.loadState == .loading && session.download != nil }

    var body: some View {
        ZStack {
            Group {
                switch session.settings.mode {
                case .paged:
                    PagedReaderView(session: session)
                case .webtoon:
                    WebtoonReaderView(session: session)
                }
            }
            // Keep focus inside the menu while it's open, and on the
            // download card's Cancel while a book downloads (Apple TV:
            // Select must cancel); the reader takes focus back after.
            .disabled(session.isMenuPresented || isDownloading)
            // Nothing behind the card (a placeholder "1 / 1" page).
            .opacity(isDownloading ? 0 : 1)
            ReaderLoadStateView(session: session, onCancel: onCancel)
                // Its button would sit in the bend.
                .padding(.horizontal, FoldLine.current?.isBent == true ? Space.l : 0)
                .onFoldHalf(FoldLine.current?.isBent == true ? FoldLine.controlsHalf : nil)
                // The half ends at the side bar; this layer runs under it.
                .padding(.trailing, FoldLine.current?.isBent == true ? FoldLine.current?.trailingInset ?? 0 : 0)
            ReaderBookmarkOverlay(session: session)
            ReaderHUD(session: session)
            ReaderPageTimerBadge(session: session)
            #if os(tvOS)
            ReaderPageTimerBorder(session: session)
            #endif
            ReaderReturnOffer(session: session)
            #if os(tvOS)
            ReaderKomaPill(session: session)
            #endif
            ReaderDirectionCue(session: session)
            if session.isTutorial {
                ReaderTutorialOverlay(session: session)
            } else {
                ReaderControlsHint(session: session)
            }
            if session.isMenuPresented {
                switch session.overlay {
                case .menu:
                    #if os(tvOS)
                    ReaderMenu(session: session)
                        .transition(.panelSlide(from: .trailing, reduceMotion: reduceMotion))
                        // While it slides away, the page (enabled again and
                        // taking focus) and the overlays that come back must
                        // not draw over it: without a z-index a view being
                        // removed can drop under its siblings, and the drawer
                        // showed cut in half under the page (John, 2026-12-08).
                        .zIndex(30)
                    #else
                    // iPhone/iPad: the options open from the chrome's button
                    // as a popover (a sheet on iPhone), see ReaderTouchChrome.
                    EmptyView()
                    #endif
                case .scrubber:
                    #if os(tvOS)
                    PageScrubberView(session: session)
                        .transition(.panelSlide(from: .bottom, reduceMotion: reduceMotion))
                        .zIndex(30)
                    #else
                    // iPhone/iPad: a panel above the page bar
                    // (`ReaderPagePanel` in ReaderTouchChrome).
                    EmptyView()
                    #endif
                }
            }
        }
        .animation(.easeInOut(duration: 0.2), value: session.isMenuPresented)
        .animation(.easeInOut(duration: 0.2), value: session.overlay)
        .animation(.easeInOut(duration: 0.2), value: session.notice)
        .animation(.easeInOut(duration: 0.2), value: session.isHUDVisible)
        .animation(.easeInOut(duration: 0.2), value: session.isHoldFlipping)
        .animation(.easeInOut(duration: 0.2), value: session.isAutoTurning)
    }
}

/// The page timer while the page reader turns pages on its own
/// (Play/Pause), so it's clear why pages move: just a ring that fills up
/// until the page turns (John, 2026-11-28: a circular timer, no numbers),
/// on a small round plate in the bottom trailing corner (John, 2026-12-13,
/// every platform). Apple TV: above the "Hold for options" hint in that
/// corner. Paused with Play/Pause it holds still and dimmed until the next
/// Play. Hidden while the options are open (the timer stops), while the
/// page is zoomed in (the timer holds still) and over the chapter cards.
/// White, not orange: orange only marks where you are in a book. The
/// speed is in the options (and spoken by VoiceOver here).
struct ReaderPageTimerBadge: View {
    let session: ReaderSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if !session.isMenuPresented, !session.isZoomed, session.edge == nil,
               let countdown = session.pageTimerRing {
                // Held by Play/Pause: the ring stays, still and dimmed,
                // until the next Play or a page turned by hand.
                let held = !session.isAutoTurning
                let text = held ? "Page timer · Paused"
                                : "Page timer · \(WebtoonAutoScroll.label(session.autoScrollLevel))"
                // Reduce Motion: the ring moves in small steps.
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : nil,
                                        paused: countdown.isPaused)) { context in
                    let progress = countdown.progress(at: context.date.timeIntervalSinceReferenceDate)
                    PageTimerRing(progress: progress)
                        .padding(PageTimerRing.platePadding)
                        .infoPlate(in: Circle())
                        .opacity(held ? 0.6 : 1)
                        .accessibilityElement(children: .ignore)
                        .accessibilityIdentifier("reader.paged.pageTimer")
                        .accessibilityLabel(text)
                        // How full the ring is, 0 to 100 (UI tests). Spoken as
                        // a percentage; nothing on screen shows a number.
                        .accessibilityValue("\(Int((progress * 100).rounded()))%")
                }
                // iPhone and iPad: clear of the page bar when it is up,
                // inside the side safe area (sideways iPhone). Apple TV: the
                // row above the "Hold for options" hint.
                .padding(.bottom, platformValue(tv: ReaderPill.secondRowInset, touch: ReaderPill.abovePageBar))
                .padding(.trailing, PageTimerRing.cornerInset)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea(edges: Platform.isTV ? .all : .vertical)
    }
}

#if os(tvOS)
/// Apple TV: a border around the screen that fades in over the last
/// `PageTimerBorder.leadTime` seconds of the page timer, to 90% opacity at
/// the turn, in the colour picked in Timer Border (John, 2026-12-08: seen
/// out of the corner of the eye, so you needn't look at the ring). Gone
/// when the timer stops (Play/Pause), while zoomed in (the timer holds
/// still) and while the options are open. Reduce Motion: it steps every
/// half second instead of fading smoothly.
struct ReaderPageTimerBorder: View {
    let session: ReaderSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static let width: CGFloat = 18

    var body: some View {
        ZStack {
            if session.isAutoTurning, !session.isMenuPresented, !session.isZoomed,
               let color = session.settings.pageTimerBorder.color,
               let countdown = session.autoTurnCountdown, !countdown.isPaused {
                TimelineView(.animation(minimumInterval: reduceMotion ? 0.5 : nil)) { context in
                    let remaining = countdown.remaining(at: context.date.timeIntervalSinceReferenceDate)
                    let opacity = PageTimerBorder.opacity(remaining: remaining)
                    Rectangle()
                        .strokeBorder(color, lineWidth: Self.width)
                        .opacity(opacity)
                        .accessibilityElement()
                        .accessibilityLabel("Page timer border")
                        .accessibilityIdentifier("reader.paged.pageTimerBorder")
                        // How opaque it is, 0 to 90 (UI tests).
                        .accessibilityValue("\(Int((opacity * 100).rounded()))%")
                }
                .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

extension PageTimerBorder {
    /// The border's colour; nil when it's off.
    var color: Color? {
        switch self {
        case .off: return nil
        case .red: return .red
        case .orange: return .orange // color-ok: a border colour picked by name in Timer Border
        case .yellow: return .yellow
        case .green: return .green
        case .blue: return .blue // color-ok: a border colour picked by name in Timer Border
        case .purple: return .purple
        case .white: return .white
        }
    }
}
#endif

/// The page timer's countdown ring: a faint full circle with a brighter arc
/// that grows clockwise from the top and closes as the page turns.
struct PageTimerRing: View {
    /// 0 just after a page turn, 1 at the next one.
    let progress: Double

    #if os(tvOS)
    static let diameter: CGFloat = 26
    static let lineWidth: CGFloat = 4
    static let spacing: CGFloat = 12
    #else
    static let diameter: CGFloat = 15
    static let lineWidth: CGFloat = 2.5
    static let spacing: CGFloat = 7
    #endif
    /// The round plate around the ring (29 pt; 46 pt on Apple TV).
    static let platePadding: CGFloat = platformValue(tv: 10, touch: 7)
    /// From the trailing edge: the bars' side margin; on Apple TV the
    /// "Hold for options" hint's.
    static let cornerInset: CGFloat = platformValue(tv: 60, touch: 20)

    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.25), lineWidth: Self.lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(.white.opacity(0.9),
                        style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: Self.diameter, height: Self.diameter)
    }
}

/// When the page number shows. It hides by default; a tap on the touch
/// surface shows it until the next tap or Menu, page turns included
/// (John, 2026-11-30; it used to hide after 3 seconds). UI tests read the
/// page number constantly, so under `-uiTesting` it stays on unless a test
/// passes `-readerHUDOnTap`.
enum ReaderHUDPolicy {
    static let alwaysShowPageNumber: Bool = {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-uiTesting") && !args.contains("-readerHUDOnTap")
    }()

    /// `-readerHUDPinned`: what a tap shows (title, clock, hint) is up from
    /// the start, as if tapped, for UI tests and screenshots; XCUITest can't
    /// tap the touch surface without clicking.
    static let pinned = ProcessInfo.processInfo.arguments.contains("-readerHUDPinned")

    @MainActor
    static func showsPageNumber(_ session: ReaderSession) -> Bool {
        // iPhone/iPad: the tap shows the page bar, which has the page
        // number; a second one under it only crowded the home indicator.
        // Also while a held arrow flips pages, so it's clear where you are.
        // UI tests on Apple TV read it all the time; on iPhone and iPad it
        // drew a faint second "1 / 6" under the page bar's glass in
        // landscape (critique batch 2), so touch screens never show it.
        (alwaysShowPageNumber || session.isHUDVisible || session.isHoldFlipping) && Platform.isTV
    }
}

/// What a tap shows besides the page number: the series and chapter at the
/// top, and in the corner a Play/Pause icon with "Hold for options", so the
/// route to the options is always one glance away. On Apple TV the other
/// corner has the time of day (`ReaderClock`).
struct ReaderHUD: View {
    let session: ReaderSession

    var body: some View {
        ZStack {
            if session.isHUDVisible, !session.isMenuPresented {
                Text("\(session.series.title) · \(session.chapter.title)")
                    .font(AppFont.ui(.callout))
                    .lineLimit(1) // full-text: brief HUD; the reader menu header shows series and chapter whole
                    .padding(.horizontal, 28)
                    .padding(.vertical, 12)
                    .infoPlate(in: Capsule())
                    .padding(.top, 40)
                    .padding(.horizontal, 200)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .accessibilityIdentifier("reader.hud.title")
                // One row, as tall as its taller pill: the clock's SF digits
                // and the hint's UI font and glyph have different line
                // heights, and the two pills mirror each other.
                HStack(alignment: .bottom) {
                    ReaderClock()
                    Spacer(minLength: 0)
                    HStack(spacing: 12) {
                        Image(panelName: "playpause.fill")
                        Text(ReaderControls.hudHint)
                    }
                    .font(AppFont.ui(.callout))
                    .frame(maxHeight: .infinity)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .infoPlate(in: Capsule())
                    // On the pill itself, so its frame is the pill's.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Hold Play/Pause for options")
                    .accessibilityIdentifier("reader.hud.hint")
                }
                .fixedSize(horizontal: false, vertical: true)
                .padding(.bottom, 24)
                .padding(.horizontal, 60)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .transition(.opacity)
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

/// " · 6 min left" after the page number: how long the rest of the chapter
/// takes at the reader's own pace (`ReaderSession.timeLeftMinutes`). Nothing
/// until there is a pace, and nothing on the last page.
struct ReaderTimeLeft: View {
    let session: ReaderSession

    var body: some View {
        if let minutes = session.timeLeftMinutes {
            Text(" · \(TimeLeft.label(minutes: minutes))")
                .accessibilityLabel(TimeLeft.spokenLabel(minutes: minutes))
                .accessibilityIdentifier("reader.timeLeft")
        }
    }
}

/// The time of day in the bottom left corner while the page number shows,
/// mirroring the "Hold for options" hint on the right. Apple TV only: a TV
/// has no status bar, and on iPhone and iPad the status bar's clock comes
/// back with the reader's controls.
struct ReaderClock: View {
    var body: some View {
        if Platform.isTV {
            TimelineView(.everyMinute) { context in
                Text(context.date, format: .dateTime.hour().minute())
                    .font(AppFont.numbers(.callout))
                    .frame(maxHeight: .infinity)
                    .padding(.horizontal, 22)
                    .padding(.vertical, 12)
                    .infoPlate(in: Capsule())
                    .accessibilityLabel("Time")
                    .accessibilityValue(context.date.formatted(.dateTime.hour().minute()))
                    .accessibilityIdentifier("reader.hud.clock")
            }
        }
    }
}

#if os(iOS)
/// The bookmark ribbon (iPhone/iPad) while the bars are hidden, when a page
/// on screen is bookmarked.
private struct ReaderBookmarkRibbonLayer: View {
    let session: ReaderSession

    var body: some View {
        if !session.isMenuPresented, session.isShowingBookmarkedPage {
            ReaderBookmarkRibbon()
                .transition(.opacity)
        }
    }
}

/// The ink's show/hide button while the bars are hidden, when a page on
/// screen has ink.
private struct ReaderAnnotationsToggleLayer: View {
    let session: ReaderSession
    let annotations: ReaderAnnotations

    var body: some View {
        if !session.isMenuPresented, annotations.hasAnyInk(on: session.visiblePages) {
            ReaderAnnotationsToggle(annotations: annotations)
                .transition(.opacity)
        }
    }
}
#endif

/// Runs `action` when `value` changes, reading it in a body of its own: the
/// view that places it doesn't depend on what `value` reads, so it doesn't
/// redraw each time that changes (the reader at every page of a scroll).
struct ReaderChangeWatcher<Value: Equatable>: View {
    let value: () -> Value
    var initial = false
    let action: (Value) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: value(), initial: initial) { _, new in action(new) }
    }
}

/// Settings > Display > Keep Screen On (iPhone and iPad): how long an open
/// reader keeps the screen from dimming and locking after the last touch,
/// key press or page turn. A setting of this device, like Appearance. Off
/// leaves the screen to Auto-Lock; While Reading keeps it on until the
/// reader closes. Apple's guidelines ask to keep the idle timer off only
/// while it is needed (docs/HIG_AUDIT.md D8; John chose 10 minutes,
/// 2026-12-24, as a Settings choice, not a reader option).
enum ReaderScreenSleep: Int, CaseIterable, Identifiable {
    case off = 0
    case fiveMinutes = 5
    case tenMinutes = 10
    case thirtyMinutes = 30
    case whileReading = -1

    static let storageKey = "mangareader.readerKeepScreenOn"
    static let standard = ReaderScreenSleep.tenMinutes

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .off: "Off"
        case .fiveMinutes: "5 Minutes"
        case .tenMinutes: "10 Minutes"
        case .thirtyMinutes: "30 Minutes"
        case .whileReading: "While Reading"
        }
    }

    /// How long after the last input the screen stays on; nil: until the
    /// reader closes.
    var limit: TimeInterval? {
        self == .whileReading ? nil : TimeInterval(rawValue * 60)
    }

    static var current: ReaderScreenSleep {
        // `integer(forKey:)` also reads a value given at launch, which
        // arrives as text (`-mangareader.readerKeepScreenOn 0` in UI tests).
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: storageKey) != nil else { return standard }
        return ReaderScreenSleep(rawValue: defaults.integer(forKey: storageKey)) ?? standard
    }

    /// Whether the screen is kept on `elapsed` seconds after the last input.
    func keepsOn(afterIdle elapsed: TimeInterval) -> Bool {
        guard let limit else { return true }
        return elapsed < limit
    }
}

/// Keeps the screen on while `isNeeded` (auto-scroll, the page timer, Read
/// Aloud: pages move or a voice reads with no touch) and this view is up.
/// With `whileReading`, also for `ReaderScreenSleep.current` after the last
/// input (`noteInput()`, from `ReaderInputWatcher` and page turns), then
/// the screen dims and locks as usual. It may sleep again after the last of
/// these goes: a reader can close just after the next one opened.
struct ScreenAwake: View {
    var whileReading = false
    let isNeeded: () -> Bool
    @State private var id = UUID()
    @MainActor private static var holders: Set<UUID> = []
    @MainActor private static var readers: Set<UUID> = []
    @MainActor private static var lastInput = Date()
    @MainActor private static var timer: Timer?

    init(whileReading: Bool = false, isNeeded: @escaping () -> Bool) {
        self.whileReading = whileReading
        self.isNeeded = isNeeded
    }

    var body: some View {
        ReaderChangeWatcher(value: isNeeded) { hold($0) }
            .onAppear {
                if whileReading { Self.readers.insert(id); Self.lastInput = Date() }
                hold(isNeeded())
            }
            .onDisappear {
                Self.readers.remove(id)
                hold(false)
            }
    }

    /// A touch, key press or page turn: the screen stays on for the
    /// setting's time from now.
    @MainActor
    static func noteInput() {
        lastInput = Date()
        refresh()
    }

    private func hold(_ on: Bool) {
        if on { Self.holders.insert(id) } else { Self.holders.remove(id) }
        Self.refresh()
    }

    @MainActor
    private static func refresh() {
        timer?.invalidate()
        timer = nil
        var awake = !holders.isEmpty
        if !awake, !readers.isEmpty {
            let setting = ReaderScreenSleep.current
            let elapsed = Date().timeIntervalSince(lastInput)
            awake = setting.keepsOn(afterIdle: elapsed)
            if awake, let limit = setting.limit {
                // Looks again when the time is up, unless input comes first.
                timer = Timer.scheduledTimer(withTimeInterval: limit - elapsed + 0.5, repeats: false) { _ in
                    Task { @MainActor in refresh() }
                }
            }
        }
        UIApplication.shared.isIdleTimerDisabled = awake
    }
}

/// `-screenAwakeProbe`: a hidden element that says whether the screen is
/// kept on, for UI tests. It looks twice a second: the app isn't told when
/// that changes.
private struct ScreenAwakeProbe: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Color.clear
                .frame(width: 1, height: 1)
                .allowsHitTesting(false)
                .accessibilityElement()
                .accessibilityLabel("Screen")
                .accessibilityValue(UIApplication.shared.isIdleTimerDisabled ? "on" : "off")
                .accessibilityIdentifier("reader.screenAwake")
        }
    }
}

/// A ribbon in the corner while a bookmarked page is on screen, and the
/// "Bookmarked" notice after toggling one.
/// The book reader shows it too (`BookReaderView`, Apple TV).
struct ReaderBookmarkOverlay: View {
    /// Read here, not by the caller, so only this view redraws.
    let isBookmarked: () -> Bool
    let notice: () -> ReaderNotice?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(session: ReaderSession) {
        isBookmarked = { session.isShowingBookmarkedPage && !session.isMenuPresented }
        notice = { session.notice }
    }

    init(isBookmarked: @escaping () -> Bool, notice: @escaping () -> ReaderNotice?) {
        self.isBookmarked = isBookmarked
        self.notice = notice
    }

    var body: some View {
        ZStack {
            // iPhone/iPad: `ReaderBookmarkRibbon`, inside the safe area.
            if Platform.isTV, isBookmarked() {
                Image(panelName: "bookmark.fill")
                    .font(.system(size: 44))
                    .foregroundStyle(.red)
                    .shadow(radius: 4)
                    .padding(.top, 30)
                    // On the TV-safe edge, in both readers.
                    .padding(.trailing, Layout.safeSide)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                    .accessibilityIdentifier("reader.bookmarked")
                    .accessibilityLabel("Bookmarked page")
            }
            // iPhone/iPad: `ReaderNoticeBanner`, placed against the bars.
            if Platform.isTV, let notice = notice() {
                Label(notice.text, panelImage: notice.systemImage)
                    .font(AppFont.ui(.callout))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 40)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.panelSlide(from: .top, reduceMotion: reduceMotion))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(notice.text)
                    .accessibilityIdentifier("reader.notice")
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
    }
}

extension EnvironmentValues {
    /// Closes the reader (the page reader's swipe down, iPhone and iPad).
    @Entry var readerClose: () -> Void = {}
    /// The series reading moves on to after this one's last chapter (a
    /// list's Start Reading). Nil everywhere else.
    @Entry var readerUpNext: ReaderUpNext? = nil
}

/// What comes after the last chapter when the reader plays a list: the
/// next series (asked when the end shows up, since reading just finished
/// the one before) and how to open it.
struct ReaderUpNext {
    let next: @MainActor () -> SeriesSummary?
    let open: @MainActor (SeriesSummary) -> Void
    /// After how many chapters the list moves on (`ListMoveOn`): 0 only
    /// after the series' last chapter.
    var moveOnAfter: Int = ListMoveOn.afterLastChapter
}

#if os(iOS)
/// A short notice ("Tap Japanese text to look it up", "Bookmarked") at the
/// top on iPhone and iPad, inside the safe area: under the top bar while the
/// bars are up, under the status bar while they're hidden.
struct ReaderNoticeBanner: View {
    let notice: ReaderNotice
    let belowTopBar: Bool

    var body: some View {
        Label(notice.text, panelImage: notice.systemImage)
            .font(AppFont.ui(.callout))
            // full-text: wraps (a short notice; never cut)
            .fixedSize(horizontal: false, vertical: true)
            .multilineTextAlignment(.center)
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            .infoPlate(in: Capsule())
            .padding(.horizontal, Space.l)
            .padding(.top, belowTopBar ? ReaderBarMetrics.height + Space.xs + Space.s : Space.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .allowsHitTesting(false)
            .animation(.easeInOut(duration: 0.2), value: belowTopBar)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(notice.text)
            .accessibilityIdentifier("reader.notice")
    }
}

/// The bookmarked-page ribbon on iPhone and iPad: small, inside the safe
/// area (under the status bar, clear of the notch and rounded corners) at
/// the trailing content margin (John, 2026-11-30: the TV-sized one was far
/// too big). Apple TV keeps the large one in `ReaderBookmarkOverlay`.
struct ReaderBookmarkRibbon: View {
    static let size: CGFloat = 20
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0
    @State private var safeTop: CGFloat = 0

    var body: some View {
        Image(panelName: "bookmark.fill")
            .font(.system(size: Self.size))
            .foregroundStyle(.red)
            .shadow(color: .black.opacity(0.3), radius: 2)
            // iPad: the hidden status bar leaves no top safe area, so the
            // ribbon keeps the side margin's distance from the top edge too
            // instead of sitting in the corner.
            .padding(.top, max(Space.xs, Layout.contentMargin(width: width, sizeClass: sizeClass) - safeTop))
            .padding(.trailing, Layout.contentMargin(width: width, sizeClass: sizeClass))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.top } action: { safeTop = $0 }
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Bookmarked page")
            .accessibilityIdentifier("reader.bookmarked")
    }
}
#endif

/// "Hold Play/Pause for reader options · …" at the top of the screen the first few
/// times a reader mode opens (`ReaderHintTracker`), so the route to the
/// options is never a secret. It fades after a few seconds and stops
/// showing once the options have been opened in that mode.
struct ReaderControlsHint: View {
    let session: ReaderSession
    @State private var visible = false

    var body: some View {
        ZStack {
            // Remote hints; touch screens show their controls at open instead.
            if Platform.isTV, visible, !session.isMenuPresented, session.notice == nil {
                Label(ReaderControls.hint(for: session.settings.mode), systemImage: "appletvremote.gen4") // system-symbol: hardware keeps Apple's glyph
                    .font(AppFont.ui(.callout))
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.top, 60)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                    .transition(.opacity)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(ReaderControls.hint(for: session.settings.mode))
                    .accessibilityIdentifier("reader.hint")
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.3), value: visible)
        .task(id: session.settings.mode) {
            let mode = session.settings.mode
            guard let tracker = ReaderHintTracker.app, tracker.takeHint(for: mode) else {
                visible = false
                return
            }
            visible = true
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { visible = false }
        }
        .onChange(of: session.isMenuPresented) { _, presented in
            guard presented else { return }
            visible = false
            ReaderHintTracker.app?.menuOpened(in: session.settings.mode)
        }
    }
}

extension ReaderHintTracker {
    /// The app's tracker. UI tests get no hint (it would sit over what they
    /// check) unless they pass `-readerHints`, which starts from a clean
    /// count each launch.
    @MainActor static let app: ReaderHintTracker? = {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uiTesting") else { return ReaderHintTracker() }
        guard args.contains("-readerHints"),
              let defaults = UserDefaults(suiteName: "uiTesting.readerHints") else { return nil }
        let tracker = ReaderHintTracker(defaults: defaults)
        tracker.reset()
        return tracker
    }()
}

/// Spinner while a chapter loads (a progress bar while a whole book file
/// downloads), and an error with Retry if it fails.
struct ReaderLoadStateView: View {
    let session: ReaderSession
    /// Closes the reader, which also stops the download.
    var onCancel: () -> Void = {}

    var body: some View {
        switch session.loadState {
        case .loading:
            if let download = session.download {
                ReaderDownloadCard(download: download, isPDF: session.chapter.format == .pdf, onCancel: onCancel)
            } else {
                ProgressView()
                    .accessibilityIdentifier("reader.loading")
            }
        case .failed(let message):
            VStack(spacing: 24) {
                Text("Couldn't load \(session.chapter.title)").font(AppFont.ui(.title3))
                Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Try Again") { Task { await session.retry() } }
                    .readableButtons()
            }
            .padding(60)
            .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel))
            .accessibilityIdentifier("reader.error")
        case .loaded:
            EmptyView()
        }
    }
}

/// "Downloading PDF", a bar, "34 of 120 MB" and Cancel: the first time a
/// book that comes as one file is opened (Kavita PDFs, OPDS books). It's
/// kept on the device after that, so the next open is immediate.
struct ReaderDownloadCard: View {
    let download: DownloadStatus
    let isPDF: Bool
    let onCancel: () -> Void
    #if os(tvOS)
    @FocusState private var cancelFocused: Bool
    /// The Select press that opened the reader ends on the newly focused
    /// Cancel; a press this soon after the card appears is that one.
    @State private var shownAt = Date.distantPast
    private static let openingPress: TimeInterval = 0.8
    #endif

    private func cancel() {
        #if os(tvOS)
        guard Date().timeIntervalSince(shownAt) > Self.openingPress else { return }
        #endif
        onCancel()
    }

    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// iPad (regular width) gets a longer bar, so the card isn't lost on
    /// a 13" screen. On one half of a bent iPhone Duo, the iPhone's.
    private var barWidth: CGFloat { sizeClass == .regular && FoldLine.current?.isBent != true ? 400 : 260 }
    #else
    private let barWidth: CGFloat = 640
    #endif

    var body: some View {
        VStack(spacing: Space.m) {
            Text(isPDF ? "Downloading PDF" : "Downloading Book")
                .font(AppFont.ui(.headline))
            Group {
                if let fraction = download.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }
            }
            .frame(width: barWidth)
            .accessibilityValue(download.label)
            VStack(spacing: Space.xxs) {
                Text(download.label)
                    .monospacedDigit()
                Text("Only the first time. It opens right away after this.")
            }
            .font(TextStyle.detail)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .frame(maxWidth: barWidth)
            Button("Cancel", role: .cancel, action: cancel)
                .readableButtons()
                .accessibilityIdentifier("reader.download.cancel")
                #if os(tvOS)
                .focused($cancelFocused)
                .onAppear {
                    shownAt = Date()
                    cancelFocused = true
                }
                #endif
        }
        .padding(Space.xl)
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.download")
    }
}

extension ReaderBackground {
    /// The page color, with Automatic resolved against the app's look, so
    /// no caller can draw an unresolved Automatic.
    func color(appIsDark: Bool) -> Color {
        switch resolved(appIsDark: appIsDark) {
        case .black, .automatic: return .black
        case .gray: return Color(white: 0.2)
        case .white: return .white
        }
    }
}
