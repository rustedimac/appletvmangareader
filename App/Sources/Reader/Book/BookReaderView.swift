import SwiftUI
import UIKit
import MangaCore

/// Full-screen reader for reflowable books (EPUB, plain text). `ReaderView`
/// opens this instead of the image readers when the chapter's format is
/// text.
///
/// Siri Remote (`ReaderControls.bookRemote`): left/right (click or swipe)
/// turns the page. A click of Up (not a swipe) bookmarks the page; a click
/// of Down opens Contents on the current chapter. Holding Play/Pause opens the settings drawer, as in the
/// image readers (`ReaderRemoteCatcher`). Menu closes the drawer, or saves
/// progress and closes the book. Game controllers: L1/R1 previous and next
/// chapter in the book, Y bookmarks the page (`GamepadMapping`).
///
/// iPhone/iPad: the bottom bar (`BookPageBar`) is the image readers' bar
/// with Chapters where they have Pages, and Images: Chapters slides up the
/// book's Contents with Previous and Next Chapter, Images its pictures.
/// The top bar's second line names the chapter and the page in it.
struct BookReaderView: View {
    let series: SeriesSummary
    let chapters: [Chapter]
    let start: Chapter
    /// Opens at a book bookmark instead of the saved place.
    var startText: BookTextPlace? = nil
    /// Overrides the server client (UI tests and previews).
    var server: MangaServer? = nil
    /// Called instead of opening when a downloaded EPUB is all pictures
    /// (comics made into EPUBs), so `ReaderView` can use the image readers.
    var onPictureBook: (() -> Void)? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.openedBy) private var openedBy
    @ReaderDismiss private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.appIsDark) private var appIsDark
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.readerIsInWindow) private var isInWindow
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    @Environment(\.readerBarsDocked) private var barsDocked
    #endif
    @State private var session: BookReaderSession?
    @State private var unsupported = false
    #if os(iOS)
    @State private var chromeVisible = true
    /// Takes this whole reader off the screen, bars included.
    @State private var closeDrag = ReaderCloseDrag()
    /// Picture zoom (`BookPictureViewer`): pinch, hold or double tap on a
    /// picture.
    @State private var pictureViewer = BookPictureViewer()
    /// A single tap on a picture waits this long for a second one.
    @State private var pendingPictureTap: (point: CGPoint, work: DispatchWorkItem)?

    private var barCoversPosition: Bool {
        guard let session else { return false }
        return barsVisible(session) && BookPageBar.shows(session)
    }

    /// The Mac's One Word or One Sentence is over the page, which stays
    /// there unseen.
    private func showsWords(_ session: BookReaderSession) -> Bool { Platform.isMac && session.wordByWord != nil }

    /// The Mac: the bars have rows of their own, beside the page.
    private var hasBarRows: Bool {
        #if targetEnvironment(macCatalyst)
        barsDocked
        #else
        false
        #endif
    }

    /// The bars stay up while the options or a panel is open, and hide
    /// while a picture is out of the page.
    private func barsVisible(_ session: BookReaderSession) -> Bool {
        // One Word and One Sentence have controls of their own.
        (hasBarRows || !showsWords(session) && !session.isPictureZoomed
            // Not over the picked text's menu: in full screen the bars come
            // with the pointer on its way there.
            && (chromeVisible && (session.textSelection == nil || Platform.isMac) || session.isMenuPresented || session.panel != nil
                || session.asksPrintPage))
    }

    /// A single tap: a turn or the bars, by the Tap Zones. A tap on a
    /// picture first waits for a second tap, which opens the picture,
    /// where Double Tap to Zoom listens (by default not where a tap turns).
    private func tapped(_ location: TapLocation, session: BookReaderSession) {
        #if targetEnvironment(macCatalyst)
        UIResponder.endTyping() // the panels' fields
        #endif
        guard !session.isMenuPresented, session.panel == nil, session.note == nil, session.openHighlightID == nil,
              !session.isPictureZoomed else { return }
        // The finger lifting off a hold isn't a tap; the next tap drops the pick.
        if session.isSelectingText || Date.now.timeIntervalSince(session.selectionEndedAt) < 0.4 { return }
        if session.textSelection != nil {
            #if targetEnvironment(macCatalyst)
            // A click with Look Up's card open: on to another word.
            let goesOn = session.textLookUp != nil && window.map { $0.isText?($0.pointer) == true } == true
            session.clearTextSelection()
            if goesOn { window?.lookUp?() }
            #else
            session.clearTextSelection()
            #endif
            return
        }
        #if targetEnvironment(macCatalyst)
        session.unmarkFound()
        #endif
        let reader = model.defaultReaderSettings
        // The tap is a fraction of the reader; the viewer covers it all.
        let size = pictureViewer.bounds.size
        let point = CGPoint(x: location.x * size.width, y: location.y * size.height)
        // A tap on a highlight opens its card.
        if let mark = session.highlight(at: point, in: pictureViewer) {
            session.openHighlightID = mark.id
            return
        }
        // Audio or video plays, and a link goes where it points, whatever the Tap Zones.
        if let media = session.media(at: point, in: pictureViewer) {
            Task { await session.play(media) }
            return
        }
        if let (found, link) = session.link(at: point, in: pictureViewer) {
            Task {
                await session.activate(found, target: link)
                if session.note != nil { chromeVisible = hasBarRows }
            }
            return
        }
        // Only where Double Tap to Zoom listens, as on a manga page: by
        // default a tap that turns never waits for a second one.
        if ReaderTouch.doubleTapZooms(location, zones: Platform.isMac ? .disabled : reader.tapZones, invert: reader.tapZoneInvert,
                                      direction: session.readingDirection, setting: reader.doubleTapZoom),
           let (web, picture) = session.picture(at: point, in: pictureViewer) {
            if let pending = pendingPictureTap, hypot(pending.point.x - point.x, pending.point.y - point.y) < 44 {
                pending.work.cancel()
                pendingPictureTap = nil
                pictureViewer.open(web, picture)
                return
            }
            pendingPictureTap?.work.cancel()
            let work = DispatchWorkItem { [session] in
                pendingPictureTap = nil
                act(on: location, session: session)
            }
            pendingPictureTap = (point, work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            return
        }
        // While Read Aloud reads, a tap on a sentence reads on from there,
        // whatever the Tap Zones; on the one being read or off the text it
        // turns or shows the bars.
        if BookReadAloud.shared.isPlaying(chapter: session.chapter, series: session.series.ref) {
            Task {
                if await !session.readAloudJump(to: point, in: pictureViewer) { act(on: location, session: session) }
            }
            return
        }
        act(on: location, session: session)
    }

    #if targetEnvironment(macCatalyst)
    /// Where the pointer is on the page, in the picture viewer's coordinates.
    private func atPointer(_ action: @escaping (CGPoint) async -> Void) {
        guard let window else { return }
        let point = pictureViewer.convert(window.pointer, from: nil)
        Task { await action(point) }
    }
    #endif

    private func act(on location: TapLocation, session: BookReaderSession) {
        // The profile's reader Tap Zones apply, mirrored for a right-to-left book.
        let reader = model.defaultReaderSettings
        // The Mac's clicks are for text here: never a turn.
        switch ReaderTouch.tap(location, zones: Platform.isMac ? .disabled : reader.tapZones, invert: reader.tapZoneInvert,
                               mode: .paged, direction: session.readingDirection) {
        case .turn(let side):
            // The bars stay as they are (docs/CONTROLS.md).
            Task { await session.turn(toward: side) }
        case .toggleChrome:
            #if targetEnvironment(macCatalyst)
            window?.clickedPage()
            #else
            chromeVisible.toggle()
            #endif
        case .scroll, .none: break
        }
    }

    /// "Page 4 of 12", after the chapter's name in the top bar.
    private func pageLabel(_ session: BookReaderSession) -> String? {
        let count = session.pageCount
        guard session.loadState == .loaded, session.edge == nil, count > 0 else { return nil }
        let page = "Page \(min(session.cursor.page, count - 1) + 1) of \(count)"
        return session.timeLeftLabel.map { "\(page) · \($0)" } ?? page
    }

    @Environment(\.readerShowedPage) private var showedPage

    /// Close, swipe down or ⌘W: into the On Deck bar, if the book stays On
    /// Deck (docs/ON_DECK.md).
    private func closeBook() {
        closeDrag.close {
            session?.close()
            dismiss()
        }
    }
    #endif

    /// A game controller goes to this reader now.
    private func takeControls(_ s: BookReaderSession) {
        #if targetEnvironment(macCatalyst)
        // Siri's reader commands are for pages: not a window behind this one.
        ShortcutRouter.shared.reader = nil
        #endif
        var takes: (GamepadButton) -> Bool = { _ in false }
        #if targetEnvironment(macCatalyst)
        takes = { [weak window] in window?.takes($0) == true }
        #endif
        GameControllerHub.shared.push(owner: s, onButton: { [weak s, takes] button in
            if !takes(button) { s?.handleController(button) }
        }, onStick: { _, _ in })
    }

    /// Menu: closes the top layer, or the reader.
    private func goBack() {
        if let session, session.back() { return }
        session?.close()
        dismiss()
    }

    /// A page or the can't-open screen is up (the On Deck zoom's picture lifts).
    private var showsSomething: Bool {
        unsupported || (session.map { $0.loadState != .loading } ?? false)
    }

    var body: some View {
        ZStack {
            Color(uiColor: (session?.settings.theme ?? model.bookSettings.resolved(for: series.ref, appIsDark: appIsDark).theme).backgroundColor)
                .ignoresSafeArea()
            if let session {
                BookReaderContent(session: session)
                    #if os(iOS)
                    .readerTapRegions(isEnabled: !session.isPictureZoomed) { location in
                        tapped(location, session: session)
                    }
                    // Swipe down closes the book, as it closes the page
                    // reader (docs/CONTROLS.md, "Closing and going back");
                    // up and down on a side edge sets the brightness when
                    // Slide for Brightness is on.
                    .readerSwipeDownToClose(isEnabled: !session.isMenuPresented && session.panel == nil
                                                && session.note == nil && session.openHighlightID == nil
                                                && !session.isPictureZoomed
                                                && !session.isSelectingText,
                                            brightness: session.brightnessSlide) { closeBook() }
                    // Sideways swipes turn, the page sliding with the finger.
                    .bookSwipeToTurn(session: session, isEnabled: !session.isMenuPresented && session.panel == nil
                                                && session.note == nil && session.openHighlightID == nil
                                                && !session.isPictureZoomed
                                                && !session.isSelectingText)
                    .ignoresSafeArea()
                    .clearsDockedBars(inFullScreen: true)
                    #endif
                    #if targetEnvironment(macCatalyst)
                    // Under One Word and One Sentence the pages keep a page's
                    // size: the window is too small to lay one out.
                    .fixedPageSize(window?.space.isWords == true ? ReadingSpace.onePagePage : nil)
                    .contextMenu { if let window { MacPageMenu(window: window) } }
                    .onAppear {
                        window?.lookUp = { atPointer { await session.lookUpText(at: $0, in: pictureViewer) } }
                        window?.closeCard = { [weak session] isOnPage in
                            session?.openHighlightID = nil
                            if !isOnPage { session?.textLookUp = nil }
                        }
                        window?.isText = { [weak session, weak pictureViewer] in
                            guard let session, let pictureViewer else { return false }
                            return session.isText(at: pictureViewer.convert($0, from: nil), in: pictureViewer)
                        }
                        window?.highlightAtPointer = { [weak session, weak pictureViewer, weak window] in
                            guard let session, let pictureViewer, let window else { return nil }
                            return session.highlight(at: pictureViewer.convert(window.pointer, from: nil), in: pictureViewer)
                        }
                        window?.readAloud = { atPointer { await session.readAloud(from: $0, in: pictureViewer) } }
                    }
                    #endif
                #if os(iOS)
                // A hold on text picks it (Copy, Look Up, Share).
                BookTextHoldLayer(session: session,
                                  canStart: !showsWords(session) && !session.isMenuPresented && session.panel == nil
                                      && session.note == nil && session.openHighlightID == nil,
                                  pictureAt: { point, view in session.picture(at: point, in: view) != nil })
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)
                    .ignoresSafeArea()
                    .clearsDockedBars(inFullScreen: true)
                #if targetEnvironment(macCatalyst)
                Color.clear
                    .allowsHitTesting(false)
                    .macWordCard(isPresented: Binding(get: { session.openHighlight != nil },
                                                      set: { if !$0 { session.openHighlightID = nil } }),
                                 at: session.openHighlightPlace) {
                        if let open = session.openHighlight {
                            BookHighlightCard(highlight: open) { session.openHighlightID = nil }.id(open.id)
                        }
                    }
                    .ignoresSafeArea()
                    .clearsDockedBars(inFullScreen: true)
                #endif
                // Pictures lift out of the page over everything, bars too.
                BookPictureViewerLayer(viewer: pictureViewer, session: session,
                                       canStart: !showsWords(session) && !session.isMenuPresented && session.panel == nil)
                    .ignoresSafeArea()
                    .clearsDockedBars(inFullScreen: true)
                #endif
            } else if unsupported {
                VStack(spacing: 20) {
                    Text("This server can't open books yet").font(AppFont.ui(.title3))
                    Text("\(start.format?.displayName ?? "This format") reading isn't available for this server.")
                        .foregroundStyle(.secondary)
                }
                // On the book's page colour, not the app's.
                .foregroundStyle(Color(uiColor: model.bookSettings.resolved(for: series.ref, appIsDark: appIsDark).pageTextColor))
                .accessibilityIdentifier("book.unsupported")
            } else {
                ProgressView()
            }
            #if targetEnvironment(macCatalyst)
            if let session, let window {
                MacSidePanels(window: window, reader: .book(session)) { BookReaderMenu(session: session).environment(model) }
            }
            #endif
            #if os(iOS)
            if let session, barsVisible(session) {
                // The series first, the section under it, as the page reader.
                ReaderTouchChrome(title: series.title,
                                  subtitle: session.currentTOCEntry?.title ?? session.chapter.title,
                                  subtitleDetail: pageLabel(session),
                                  // Web pages only: a bookmark keeps a place in the text.
                                  isBookmarked: session.canBookmark ? session.isShowingBookmarkedPage : nil,
                                  onBookmark: { session.toggleBookmark() },
                                  onClose: { closeBook() },
                                  optionsPresented: Binding(get: { session.isMenuPresented },
                                                            set: {
                                                                if $0 { session.panel = nil }
                                                                session.isMenuPresented = $0
                                                            }),
                                  options: { BookReaderMenu(session: session).environment(model) },
                                  bottom: { options in
                                      // Options goes back to the top bar
                                      // while the bar is clear (loading,
                                      // start and end cards).
                                      if let back = session.linkReturn, BookPageBar.shows(session) {
                                          let percent = BookScrubber.percent(session.position(of: back))
                                          ReaderReturnCapsule(text: "\(percent)%", label: "Back to \(percent) percent",
                                                              identifier: "book.linkReturn") {
                                              Task { await session.returnFromLink() }
                                          }
                                      }
                                      BookPageBar(session: session, options: BookPageBar.shows(session) ? options : nil)
                                  },
                                  optionsAtBottom: BookPageBar.shows(session),
                                  // Chapters and Images: a panel above the
                                  // bar, as Pages is in the image readers.
                                  panel: isInWindow ? nil : session.panel.map { AnyView(BookBarPanel(session: session, panel: $0)) },
                                  onPanelDismiss: { session.panel = nil },
                                  // Light and Sepia pages wash out glass.
                                  opaqueOptions: !session.settings.theme.isDark)
                    #if targetEnvironment(macCatalyst)
                    .transition(ReaderStrips(reduceMotion: reduceMotion))
                    #endif
            } else if session == nil {
                // While the book opens, and when it can't.
                ReaderTouchChrome(title: series.title, subtitle: start.title, onClose: closeBook)
                    .closesOnEscape(closeBook)
            }
            if let player = session?.wordByWord {
                #if targetEnvironment(macCatalyst)
                MacWordView(player: player)
                #else
                WordByWordView(player: player)
                    .transition(.opacity)
                #endif
            }
            if let session, let notice = session.notice {
                ReaderNoticeBanner(notice: notice, belowTopBar: barsVisible(session) && session.wordByWord == nil)
                    .transition(.panelSlide(from: .top, reduceMotion: reduceMotion))
            }
            if let session, session.note != nil {
                // A tap anywhere else closes the note.
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { session.note = nil }
                    .accessibilityHidden(true)
            }
            if let session {
                ReaderPanelSlot(panel: session.note.map { AnyView(BookNoteCard(session: session, note: $0)) })
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    #if os(iOS)
                    .clearsDockedBars(inFullScreen: true)
                    #endif
            }
            #if !targetEnvironment(macCatalyst)
            if let session, session.openHighlight != nil {
                // A tap anywhere else closes the card (the note is kept).
                Color.clear
                    .contentShape(Rectangle())
                    .ignoresSafeArea()
                    .onTapGesture { session.openHighlightID = nil }
                    .accessibilityHidden(true)
            }
            if let session {
                ReaderPanelSlot(panel: session.openHighlight.map {
                    AnyView(BookHighlightCard(highlight: $0) { session.openHighlightID = nil }.id($0.id))
                })
                .frame(maxHeight: .infinity, alignment: .bottom)
                    #if os(iOS)
                    .clearsDockedBars(inFullScreen: true)
                    #endif
            }
            #endif
            // The brightness level while a finger slides on a side edge.
            ReaderBrightnessIndicator()
                .ignoresSafeArea()
            #endif
        }
        #if os(iOS)
        .readerCloseDragEffect(closeDrag)
        // VoiceOver's two-finger Z. What's open over the page has its own.
        .accessibilityElement(children: .contain)
        .accessibilityAction(.escape, closeBook)
        // The On Deck zoom's picture over the loading screen lifts once a
        // page shows (or the book can't open).
        .onChange(of: showsSomething, initial: true) { _, shown in
            if shown { showedPage?() }
        }
        .animation(.easeInOut(duration: 0.2), value: chromeVisible)
        .readerSystemOverlays(visible: chromeVisible && session?.isPictureZoomed != true)
        .animation(.easeOut(duration: 0.2), value: session?.note)
        .animation(.easeOut(duration: 0.2), value: session?.openHighlightID)
        .animation(.easeInOut(duration: 0.2), value: session?.notice)
        // A highlight added, recoloured, removed or put back: the marks follow.
        .onChange(of: session?.chapterHighlights) { _, _ in session?.paintHighlights() }
        // Picking text hides the bars, so its menu never sits under them.
        .onChange(of: session?.textSelection != nil) { _, picked in
            guard picked else { return }
            chromeVisible = hasBarRows
            #if targetEnvironment(macCatalyst)
            window?.pickedText()
            #endif
        }
        // After following a link, the bars bring the way back (↩ above the bar).
        .onChange(of: session?.linkReturn) { _, back in if back != nil { chromeVisible = true } }
        .confirmationDialog("Open this link?",
                            isPresented: Binding(get: { session?.webLink != nil }, set: { if !$0 { session?.webLink = nil } }),
                            titleVisibility: .visible, presenting: session?.webLink) { url in
            Button("Open") { UIApplication.shared.open(url) }
            Button("Copy Link") { UIPasteboard.general.url = url }
            Button("Cancel", role: .cancel) {}
        } message: { url in
            Text(verbatim: url.absoluteString)
        }
        .animation(.easeInOut(duration: 0.2), value: session?.isPictureZoomed)
        .bookReaderKeyboardShortcuts(session: session, chromeVisible: $chromeVisible,
                                     onClose: {
                                         #if targetEnvironment(macCatalyst)
                                         if window?.closeLastPanel() == true { return }
                                         #endif
                                         closeBook()
                                     })
        // The brightness set by sliding belongs to the reader.
        .onDisappear { ReaderScreenBrightness.shared.readerClosed() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { ReaderScreenBrightness.shared.appLeft() }
            if phase == .active { ReaderScreenBrightness.shared.appReturned() }
        }
        .onChange(of: barCoversPosition, initial: true) { _, covered in session?.positionLineCovered = covered }
        #if targetEnvironment(macCatalyst)
        .macReader(session.map(MacReader.book), bars: $chromeVisible, close: closeBook)
        #endif
        #else
        .ignoresSafeArea()
        #endif
        .background {
            #if os(tvOS)
            if let session {
                // No screen saver while a book reads itself.
                ScreenAwake { session.wordByWord?.playing == true || BookReadAloud.shared.speaking }
                ReaderRemoteCatcher(onPlayPause: {
                    // Closes the drawer, else plays and pauses: Word by Word
                    // over the page, or Read Aloud on it.
                    if let player = session.wordByWord {
                        player.togglePlay()
                    } else if session.isMenuPresented {
                        session.isMenuPresented = false
                    } else if session.pictureZoom == nil, session.highlightPick == nil, session.openHighlightID == nil {
                        session.toggleReadAloud()
                    }
                }, onPlayPauseHold: {
                    // Not over Word by Word, a zoomed picture or a highlight:
                    // Back returns to the book first.
                    guard session.wordByWord == nil, session.pictureZoom == nil, session.highlightPick == nil,
                          session.openHighlightID == nil else { return }
                    session.isMenuPresented.toggle()
                },
                // Menu with the drawer open closes it (or its open choices),
                // and over a zoomed picture returns to the book, never
                // closing the reader, whatever has focus.
                takesMenu: {
                    session.isMenuPresented || session.wordByWord != nil || session.pictureZoom != nil || session.highlightPick != nil
                        || session.openHighlightID != nil
                },
                onMenu: goBack)
            } else {
                ReaderRemoteCatcher(onPlayPause: {}, onPlayPauseHold: {}, onMenu: goBack)
            }
            #else
            // Keep Screen On's time after the last touch, and while Word by
            // Word or Read Aloud plays (`ReaderScreenSleep`).
            ScreenAwake(whileReading: true) {
                session?.wordByWord?.playing == true || BookReadAloud.shared.speaking
            }
            ReaderInputWatcher(onInput: { ScreenAwake.noteInput() })
            #if targetEnvironment(macCatalyst)
            MacWordSpaces(session: session)
            ReaderChangeWatcher(value: { session?.cursor }, initial: false) { _ in window?.turnedPage() }
            ReaderChangeWatcher(value: { window?.timesInFront }, initial: false) { _ in
                if let session { takeControls(session) }
            }
            #endif
            #endif
        }
        .onRemoteExit(perform: goBack)
        .task {
            guard session == nil, !unsupported, model.isReading(openedBy) else { return }
            BookOpenTiming.begin()
            var client = server ?? model.client(for: series.ref)
            #if os(iOS)
            // A downloaded or Look-Ahead Cache book reads from the device
            // (docs/DOWNLOADS.md §7, §6f).
            if let base = client, model.downloads?.isReadableOffline(start) == true {
                client = model.downloads?.offlineBookServer(base) ?? base
            }
            model.noteReadingForLookAhead(series.ref)
            #endif
            guard let books = client?.unfiltered as? BookProviding else {
                unsupported = true
                return
            }
            if let onPictureBook, books is any DownloadsBookFiles || books is OfflineBookServer,
               let manifest = try? await books.bookManifest(for: start), manifest.isImageOnly {
                onPictureBook()
                return
            }
            // Again: the reader may have closed, or the profile changed,
            // while the server answered.
            guard !Task.isCancelled, model.isReading(openedBy) else { return }
            let s = BookReaderSession(model: model, server: books, series: series, chapters: chapters, start: start,
                                      appIsDark: appIsDark)
            session = s
            #if os(tvOS)
            LookupVoices.preload() // The options' Voice row lists them.
            #else
            closeDrag.reader = .init(series: series, model: model, ground: { [weak s] in s?.settings.theme.backgroundColor ?? .black },
                                     goesOnDeck: { [weak s, model] in s?.goesOnDeckOnClose == true && model.showsOnDeck })
            #endif
            takeControls(s)
            await s.start(at: startText)
        }
        .onDisappear {
            session?.close()
            #if os(iOS)
            session?.releaseWebPages()
            #endif
            if let session { GameControllerHub.shared.remove(owner: session) }
        }
        // An Automatic theme follows the app turning light or dark.
        .onChange(of: appIsDark) { _, dark in session?.setAppIsDark(dark) }
        // Home button or screen saver: save before tvOS may suspend the app.
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { session?.flushProgress(); session?.savePace() }
            #if os(tvOS)
            if phase == .background {
                session?.wordByWord?.pause()
                BookReadAloud.shared.pause()
            }
            #endif
        }
    }
}

private struct BookReaderContent: View {
    let session: BookReaderSession
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var focused: Bool
    /// Tells a click of Down from a swipe down (tvOS).
    @State private var touchActivity = TouchSurfaceActivity()
    #if os(tvOS)
    /// The reader's size, and the zoomed picture's pan when the finger went
    /// down (picture zoom).
    @State private var screen: CGSize = .zero
    @State private var panStart: CGSize?
    #endif

    var body: some View {
        ZStack {
            BookReaderSurface(session: session)
                .tvFocusable()
                .focusEffectDisabled()
                .focused($focused)
                .onRemoteMove(perform: handleMove)
                .onAppear { focused = true }
                .onChange(of: session.isMenuPresented) { _, presented in
                    if !presented { focused = true }
                }
                #if os(tvOS)
                .onChange(of: session.openHighlightID) { _, open in
                    if open == nil { focused = true }
                }
                #endif
                // Keep focus inside the drawer while it's open.
                .disabled(session.isMenuPresented)
            #if os(tvOS)
            // Pans only a zoomed picture bigger than the screen; otherwise
            // just watches touches and arrow presses for `handleMove`.
            TouchSurfacePan(isEnabled: session.pictureZoom?.overflows(screen) == true, activity: touchActivity,
                            onChanged: { translation in
                                let start = panStart ?? session.pictureZoom?.pan ?? .zero
                                panStart = start
                                session.panPictureZoom(to: CGSize(width: start.width + translation.width,
                                                                  height: start.height + translation.height),
                                                       screen: screen)
                            }, onEnded: { panStart = nil })
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
            // Holding Select on a page with a picture zooms it, while still
            // held; clicks then step the zoom (`BookTVPictureZoom`). A click
            // on the page marks a sentence to highlight, and highlights it
            // (`BookTVHighlights`).
            SelectHoldCatcher(isEnabled: {
                session.wordByWord != nil || session.pictureZoom != nil
                    || (!session.isMenuPresented && session.openHighlightID == nil && session.currentTextPage != nil)
            }, onHold: {
                if session.wordByWord == nil, session.pictureZoom == nil, session.highlightPick == nil {
                    session.openPictureZoom()
                }
            }, onClick: {
                if let player = session.wordByWord {
                    player.togglePlay()
                } else if session.pictureZoom != nil {
                    session.stepPictureZoom()
                } else if session.highlightPick != nil {
                    session.confirmHighlightPick()
                } else {
                    session.startHighlightPick()
                }
            })
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            if let player = session.wordByWord {
                WordByWordView(player: player)
                    .transition(.opacity)
            }
            // The bookmark ribbon and "Bookmarked" notice, as in the page reader.
            ReaderBookmarkOverlay(isBookmarked: {
                session.isShowingBookmarkedPage && !session.isMenuPresented && session.wordByWord == nil
            },
                                  notice: { session.notice })
            if session.highlightPick != nil {
                BookTVHighlightHint(marked: session.highlightPickText)
                    .transition(.opacity)
            }
            if let zoom = session.pictureZoom {
                BookTVPictureZoomView(session: session, zoom: zoom)
                    .transition(.opacity)
            }
            if session.isMenuPresented {
                BookReaderMenu(session: session)
                    .transition(.panelSlide(from: .trailing, reduceMotion: reduceMotion))
            }
            #endif
        }
        .animation(.easeInOut(duration: 0.2), value: session.isMenuPresented)
        #if os(tvOS)
        .animation(.easeInOut(duration: 0.2), value: session.wordByWord == nil)
        .animation(.easeInOut(duration: 0.2), value: session.pictureZoom == nil)
        .animation(.easeInOut(duration: 0.2), value: session.notice)
        .animation(.easeInOut(duration: 0.2), value: session.highlightPick == nil)
        .choicePanel(isPresented: session.openHighlight != nil) {
            if let highlight = session.openHighlight {
                BookTVHighlightPanel(session: session, highlight: highlight).id(highlight.id)
            }
        }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { screen = $0 }
        #endif
        // A font downloaded for this book (Settings > Font): lay out again.
        .onChange(of: BookFontLibrary.shared.generation) { _, _ in session.fontsDidChange() }
    }

    private func handleMove(_ direction: RemoteMoveDirection) {
        #if os(tvOS)
        // Word by Word: a sentence back or on, the speed up or down.
        if let player = session.wordByWord {
            switch direction {
            case .left: player.back()
            case .right: player.forward()
            // Presses, as Up and Down on the page: a brushed swipe never
            // changes the speed.
            case .up, .down:
                if !touchActivity.moveIsSwipe() { player.step(direction == .up ? 1 : -1) }
            default: break
            }
            return
        }
        if let zoom = session.pictureZoom {
            // Left and right pick the page's other pictures; a swipe pans
            // a picture bigger than the screen instead.
            guard direction == .left || direction == .right,
                  !(zoom.overflows(screen) && touchActivity.moveIsSwipe()) else { return }
            session.movePictureZoom(forward: direction == .right)
            return
        }
        // A marked sentence: the arrows move and stretch the mark.
        if session.highlightPick != nil {
            switch direction {
            case .left, .right: session.moveHighlightPick(forward: direction == .right)
            case .up, .down: session.resizeHighlightPick(longer: direction == .down)
            default: break
            }
            return
        }
        #endif
        #if os(tvOS)
        // While Read Aloud reads, a sentence back or on; paused, pages turn.
        if session.isReadingAloud, direction == .left || direction == .right {
            direction == .left ? BookReadAloud.shared.back() : BookReadAloud.shared.nextSentence()
            return
        }
        #endif
        switch direction {
        case .left: Task { await session.turn(toward: .left) }
        case .right: Task { await session.turn(toward: .right) }
        case .up:
            #if os(tvOS)
            // Bookmarks the page (again removes it), as in the page reader: a
            // press of Up on the Siri Remote, never a swipe or a d-pad.
            guard !touchActivity.moveIsSwipe() else { return }
            remoteOnly { session.toggleBookmark() }
            #else
            break
            #endif
        case .down:
            #if os(tvOS)
            // Contents, like page thumbnails in the page reader: a press of
            // Down on the Siri Remote, never a swipe, and not a controller's
            // d-pad (which only navigates).
            guard session.loadState == .loaded, !touchActivity.moveIsSwipe() else { return }
            remoteOnly { session.openContents() }
            #else
            break
            #endif
        default: break
        }
    }
}

extension BookReaderContent {
    /// Siri Remote only: a game controller's d-pad only navigates. Its
    /// d-pad event can arrive just after the arrow press, so wait a moment.
    private func remoteOnly(_ action: @escaping () -> Void) {
        guard GameControllerHub.shared.hasExtendedGamepad else { return action() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            if !GameControllerHub.shared.dpadRecentlyActive { action() }
        }
    }
}

/// The page, the position line, and loading and edge states.
private struct BookReaderSurface: View {
    let session: BookReaderSession
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    private var panels: CGFloat { window?.sides.width ?? 0 }
    #else
    private var panels: CGFloat { 0 }
    #endif

    var body: some View {
        GeometryReader { geo in
            ZStack {
                Color(uiColor: session.settings.theme.backgroundColor)
                #if os(iOS)
                // WebKit pages: always here so pages load behind, shown
                // only when the page in view is one of them.
                let web = session.edge == nil && session.loadState == .loaded
                    && session.currentLayout is BookWebSection
                BookWebStageView(stage: session.webStage, visible: web)
                    .accessibilityHidden(true)
                if web {
                    // What VoiceOver reads: the page's text, links and
                    // pictures, in the book's order (`BookAccessibilityPage`).
                    BookAccessibilityPageView(session: session)
                    ForEach(Array(session.webMedia.enumerated()), id: \.offset) { index, media in
                        Color.clear
                            .frame(width: media.rect.width, height: media.rect.height)
                            .position(x: media.rect.midX, y: media.rect.midY)
                            .accessibilityElement()
                            .accessibilityLabel(media.accessibilityLabel)
                            .accessibilityAddTraits(.startsMediaSession)
                            .accessibilityIdentifier("book.media.\(index)")
                            .accessibilityAction { Task { await session.play(media) } }
                    }
                    if let selection = session.textSelection {
                        BookSelectionOverlay(session: session, selection: selection, size: geo.size)
                    }
                }
                #endif
                if let edge = session.edge {
                    BookEdgeCard(session: session, edge: edge)
                } else if let layout = session.currentLayout as? BookSectionLayout, session.loadState == .loaded {
                    let page = min(session.cursor.page, max(0, layout.pageCount - 1))
                    BookPageCanvas(layout: layout, page: page, background: session.settings.theme.backgroundColor,
                                   highlights: session.shownHighlights(section: layout.section),
                                   dark: session.settings.theme.isDark,
                                   spoken: spoken(on: layout),
                                   pick: pick(on: layout, page: page),
                                   pickColor: session.nextHighlightColor)
                        .accessibilityElement()
                        .accessibilityIdentifier("book.page")
                        .accessibilityLabel(layout.text(onPage: page))
                        .uiTestValue("\(layout.section + 1).\(page + 1)")
                }
                VStack {
                    Spacer()
                    if session.loadState == .loaded, !session.positionLineCovered, !isPicking {
                        BookPositionLine(session: session)
                            #if targetEnvironment(macCatalyst)
                            .frame(height: ReaderBarMetrics.dockedHeight)
                            #endif
                    }
                }
                // The Mac, in full screen: in the lower strip's room, under the text.
                #if targetEnvironment(macCatalyst)
                .padding(.bottom, -ReaderBarMetrics.dockedHeight)
                #else
                .padding(.bottom, 44)
                #endif
                BookLoadStateView(session: session)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .onAppear { session.setViewport(geo.size, panels: panels) }
            .onChange(of: geo.size) { _, size in session.setViewport(size, panels: panels) }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.reader")
    }
}

extension BookReaderSurface {
    /// Apple TV: a sentence is marked (its hint takes the position line's place).
    private var isPicking: Bool {
        #if os(tvOS)
        return session.highlightPick != nil
        #else
        return false
        #endif
    }

    /// Apple TV: what Read Aloud marks in this section.
    private func spoken(on layout: BookSectionLayout) -> [BookSpokenRun] {
        #if os(tvOS)
        guard let mark = session.spokenMark, mark.section == layout.section else { return [] }
        let highlight = ReadAloudHighlight.current
        return (highlight.marksSentences ? [BookSpokenRun(range: mark.sentence, isWord: false)] : [])
            + (mark.word.map { [BookSpokenRun(range: $0, isWord: true)] } ?? [])
        #else
        return []
        #endif
    }

    /// Apple TV: the sentences marked for a highlight, on this page.
    private func pick(on layout: BookSectionLayout, page: Int) -> Range<Int>? {
        #if os(tvOS)
        guard let mark = session.highlightPick, mark.section == layout.section, mark.page == page else { return nil }
        return mark.range
        #else
        return nil
        #endif
    }
}

/// A sentence or word Read Aloud says, on Apple TV's page.
struct BookSpokenRun: Equatable {
    var range: Range<Int>
    var isWord: Bool

    /// The brand violet, as strong as the web page's mark (`BookWebSection`).
    func color(dark: Bool) -> UIColor? {
        UIColor(named: "AccentColor")?.resolvedColor(with: UITraitCollection(userInterfaceStyle: dark ? .dark : .light))
            .withAlphaComponent(dark ? (isWord ? 0.55 : 0.32) : (isWord ? 0.36 : 0.22))
    }
}

/// Draws one screen page with the same TextKit objects that paginated it.
private struct BookPageCanvas: UIViewRepresentable {
    let layout: BookSectionLayout
    let page: Int
    let background: UIColor
    let highlights: [BookHighlight]
    let dark: Bool
    var spoken: [BookSpokenRun] = []
    /// Apple TV: the words marked for a highlight, drawn in its colour to be.
    var pick: Range<Int>? = nil
    var pickColor: BookHighlightColor = .yellow

    func makeUIView(context: Context) -> BookPageCanvasView {
        let view = BookPageCanvasView()
        view.isUserInteractionEnabled = false
        view.contentMode = .redraw
        return view
    }

    func updateUIView(_ view: BookPageCanvasView, context: Context) {
        view.backgroundColor = background
        if view.layout !== layout || view.page != page || view.highlights != highlights || view.dark != dark
            || view.spoken != spoken || view.pick != pick || view.pickColor != pickColor {
            layout.paint(highlights, dark: dark)
            view.layout = layout
            view.page = page
            view.highlights = highlights
            view.dark = dark
            view.spoken = spoken
            view.pick = pick
            view.pickColor = pickColor
            view.setNeedsDisplay()
        }
    }
}

final class BookPageCanvasView: UIView {
    var layout: BookSectionLayout?
    var page = 0
    var highlights: [BookHighlight] = []
    var dark = false
    var spoken: [BookSpokenRun] = []
    var pick: Range<Int>?
    var pickColor: BookHighlightColor = .yellow

    override func draw(_ rect: CGRect) {
        guard let layout else { return }
        for run in spoken {
            run.color(dark: dark)?.setFill()
            layout.rects(of: run.range, onPage: page).forEach { UIRectFillUsingBlendMode($0, .normal) }
        }
        // The marked words: their colour to be, stronger than a highlight,
        // with a bar under each line, under the text.
        if let pick {
            for line in layout.rects(of: pick, onPage: page) {
                pickColor.uiColor(alpha: 0.55).setFill()
                UIBezierPath(roundedRect: line.insetBy(dx: -4, dy: 0), cornerRadius: Radius.small).fill()
                pickColor.uiColor(alpha: 1).setFill()
                UIRectFill(CGRect(x: line.minX - 4, y: line.maxY - 2, width: line.width + 8, height: 4))
            }
        }
        layout.draw(page: page)
    }
}

private struct BookPositionLine: View {
    let session: BookReaderSession

    var body: some View {
        HStack(spacing: 16) {
            let title = session.currentTOCEntry?.title ?? session.chapter.title
            if !title.isEmpty {
                Text(title).lineLimit(1) // full-text: long-press menu; Contents shows it on Apple TV
                .fullTextMenu(title)
                Text("·")
            }
            Text(label).accessibilityIdentifier("book.position")
        }
        .textStyle(.caption)
        .foregroundStyle(Color(uiColor: session.settings.pageSecondaryColor))
        .frame(maxWidth: 1400)
    }

    private var label: String {
        let count = session.pageCount
        guard count > 0 else { return "\(session.percent)%" }
        // The printed book's page when it has them, else the screen's in its section.
        let page = session.printPage.map { "p. \($0)" } ?? "Page \(min(session.cursor.page, count - 1) + 1) of \(count)"
        // The Mac's bottom bar takes this line's place: one number for both.
        let line = "\(page) · \(Platform.isMac ? BookScrubber.percent(session.bookPosition) : session.percent)%"
        return session.timeLeftLabel.map { "\(line) · \($0)" } ?? line
    }
}

private struct BookEdgeCard: View {
    let session: BookReaderSession
    let edge: ChapterEdge

    var body: some View {
        let other = session.chapter(across: edge)
        VStack(spacing: 24) {
            Image(panelName: edge == .end ? "book.closed" : "arrow.uturn.backward")
                .font(.system(size: 80))
            Text(edge == .end ? (other == nil ? "The End" : "End of \(session.chapter.title)")
                              : "Start of \(session.chapter.title)")
                .font(AppFont.ui(.title2, weight: .bold))
            if let other {
                Text("\(edge == .end ? "Next" : "Previous"): \(other.title)")
                Text(edge == .end ? "Press right to continue" : "Press left to go back")
                    .foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(Color(uiColor: session.settings.pageTextColor))
        .padding(80)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("book.edge")
    }
}

private struct BookLoadStateView: View {
    let session: BookReaderSession

    var body: some View {
        switch session.loadState {
        case .loading:
            ProgressView().accessibilityIdentifier("book.loading")
        case .failed(let message):
            VStack(spacing: 24) {
                Text("Couldn't open \(session.chapter.title)").font(AppFont.ui(.title3))
                Text(message).foregroundStyle(.secondary)
                Button("Try Again") { Task { await session.retry() } }
                    .readableButtons()
            }
            .padding(60)
            .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel))
            .accessibilityIdentifier("book.error")
        case .loaded:
            EmptyView()
        }
    }
}
