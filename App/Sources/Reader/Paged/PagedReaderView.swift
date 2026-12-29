import SwiftUI
import MangaCore

/// The page-turner reader. Shows one spread at a time: two pages joined edge
/// to edge at a common height, or one page alone (cover, wide spread, or
/// single-page layout).
///
/// Siri Remote (docs/READER_CONTROLS.md section 10, `ReaderControls`):
/// left/right (click or swipe) turns the page, following the reading
/// direction. Up bookmarks the page (again removes it) and down opens the
/// page thumbnails, unless there is more of the page that way to pan to.
/// Holding Select zooms in; a click zooms out (or retries a page that
/// didn't load). Play/Pause and the tap that shows the page number are
/// caught for every reader by `ReaderRemoteCatcher` in `ReaderView`.
/// Going past the first or last spread shows a chapter transition card;
/// pressing again opens the previous or next chapter.
///
/// Fit and zoom: with Fit Width (or Fit Height on a wide spread) the spread
/// is bigger than the screen and the remote pans over it before turning
/// (`PagedRemote` has the rules). Holding Select zooms in to `zoomScale`
/// around the middle of the screen; a click or Menu zooms out. Turning the
/// page resets the zoom, unless Keep Zoom is on: then the next page opens
/// at the same zoom, at its start (or its end, turning back).
///
/// Crop Borders: each page's white or black margins are detected once
/// (`BorderCropDetector`, cached in `PageCropCache`) and trimmed. In a
/// two-page spread the pages share their top and bottom crop and the
/// inner edges are kept, so the halves still meet seamlessly.
struct PagedReaderView: View {
    let session: ReaderSession

    @State private var preloading: Set<URL> = []
    @State private var cropTasks: [URL: Task<Void, Never>] = [:]
    @State private var viewport = PagedViewport()
    /// Whether the last turn went forward, so the next spread opens at its
    /// start (top) or, reading backward, at its end (bottom).
    @State private var arrivedForward = true
    @State private var container: CGSize = .zero
    /// The viewport when a finger went down on the touch surface.
    @State private var dragStart: PagedViewport?
    /// When a touch-surface drag last moved the page; the swipe's own
    /// move command arrives around then and is ignored.
    @State private var lastDragMove: Date = .distantPast
    @FocusState private var focused: Bool
    /// 4-koma: the panel pair the zoom is settled on (`KomaZoom`). Nil
    /// while moved off it by hand, or on a page that isn't 4-koma.
    @State private var komaIndex: Int?
    /// The pair it was last settled on, kept while panned off it.
    @State private var lastKoma = 0
    /// The screen's safe area, which a settled 4-koma view keeps inside.
    @State private var safeInsets = EdgeInsets()
    /// How far the page slides so the settled view sits in the middle of
    /// the screen where the zoom alone can't put it there: a whole strip on
    /// iPad, or a top pair whose title would sit under the Dynamic Island
    /// (John, 2026-12-20). Set once per settle, so a pan still moves the page.
    @State private var komaShift = CGSize.zero
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #if os(tvOS)
    /// Tells a swipe's move command from an arrow press (`handleMove`).
    @State private var touchActivity = TouchSurfaceActivity()
    /// Left or right is held down and pages are flipping
    /// (`ArrowHoldCatcher`); move commands for that arrow are ignored.
    @State private var holdFlipping = false
    /// Half Page zoom (`HalfPageZoom`): which half is on screen, in reading
    /// order. Nil when not zoomed to a half, or after a drag moved off it.
    @State private var halfIndex: Int?
    /// Half Page zoom: the half the next spread opens on after Down or Up
    /// turned the page (`.nextPage` = its first, `.previousPage` = its last).
    @State private var pendingHalf: HalfPageZoom.Step?
    /// 4-koma: the page picture whose strips are decoded, so `komaStage` can
    /// draw them. `order` counts down: a page left behind fades out on top.
    @State private var stage: (url: URL?, order: Double) = (nil, 0)
    #endif
    #if os(iOS)
    /// How far the spread follows a finger swiping to turn.
    @State private var swipeOffset: CGFloat = 0
    /// Each pair's join decision (`swipePitch`), fixed from a slide's first
    /// frame until it rests, so a page measured mid-slide doesn't jump. A
    /// plain box: writing it doesn't redraw.
    @State private var swipeJoins = SwipeJoins()
    /// The pinch under way (MangaCore `PinchZoom`): zooms around the
    /// fingers and pans with them, like Photos.
    @State private var pinchZoom: PinchZoom?
    /// What the pinch draws, which can stretch past the zoom limits and
    /// the page's edges (the rubber band); nil when no pinch is drawing.
    @State private var pinchDrawn: ZoomTransform?
    /// The pinch's last midpoint, scale and finger count.
    @State private var pinchLast = PinchRecognizer.Value(scale: 1, location: .zero, touches: 0)
    /// The one-finger drag overlapped a pinch: it can't turn or close
    /// until it moves on its own after the pinch.
    @State private var dragSawPinch = false
    /// The next drag update starts the drag afresh from where the finger
    /// is (after a pinch, the finger left down carries on without a jump).
    @State private var dragRebase = false
    /// Translation subtracted from the drag's own after a rebase.
    @State private var dragOrigin: CGSize = .zero
    /// A one-finger drag is under way.
    @State private var dragActive = false
    /// Slides a swiped spread to its place frame by frame (iOS).
    @State private var settler = SwipeSettler()
    /// The drag caught a sliding spread: where it was drawn when caught.
    /// Such a drag only swipes sideways.
    @State private var swipeBase: CGFloat?
    /// When the last pinch ended: a drag ending just after can't turn.
    @State private var pinchEndedAt: Date = .distantPast
    /// A one-finger drag is panning a zoomed (or bigger than the screen)
    /// spread rather than swiping to turn.
    @State private var touchPanning = false
    /// A one-finger drag that began up or down at fit is setting the
    /// screen's brightness (`ReaderTouch.pagedDrag`), not turning.
    @State private var slidingBrightness = false
    /// A swiped page is sliding the rest of the way in.
    @State private var settling = false
    /// Swipe down to close: the whole reader comes along, bars included
    /// (ReaderCloseDrag.swift).
    @Environment(\.readerCloseDrag) private var closeDrag
    @Environment(\.readerClose) private var closeReader
    /// The book's ink (docs/ANNOTATIONS.md); nil outside the reader.
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    #endif
    @Environment(\.displayScale) private var displayScale
    @Environment(\.imagePipeline) private var pipeline

    init(session: ReaderSession) {
        self.session = session
        _viewport = State(initialValue: .start(session.settings.direction))
    }

    private var settings: ReaderSettings { session.settings }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                // The current spread (or chapter card) and, while a finger
                // swipes on iOS, the one it's bringing in beside it. Keyed
                // by what they show, so the incoming spread keeps its view
                // (and loaded images) when the turn lands.
                ForEach(slots(width: geo.size.width)) { slot in
                    slotView(slot.item, viewport: slot.viewport, transform: slot.transform, leaf: slot.leaf, size: geo.size)
                        #if os(iOS)
                        // Where the slot's picture is drawn, for layout UI
                        // tests (`PageSwipeUITests` checks the pictures touch).
                        .background(alignment: .topLeading) {
                            if UITestingSeed.isUITesting {
                                let span = drawnSpan(slot.item, viewport: slot.viewport)
                                Color.clear
                                    .frame(width: CGFloat(span.upperBound - span.lowerBound), height: geo.size.height)
                                    .offset(x: CGFloat(span.lowerBound))
                                    .accessibilityElement()
                                    .accessibilityIdentifier(slot.item == currentItem ? "reader.slot.current" : "reader.slot.neighbor")
                            }
                        }
                        #endif
                        // Nothing a slot draws reaches into the one beside it.
                        .clipped()
                        .offset(x: slot.x, y: slot.y)
                        .zIndex(slot.leaf?.isOnTop == true ? 1 : 0)
                        // Spreads come and go with no fade: a neighbor
                        // that faded in during a fast swipe left a black
                        // blank and ghosted pages (John, 2026-12-05).
                        .transition(.identity)

                }
                if let side = sideBySideStrip {
                    KomaSideBySide(session: session, page: side.page, pairs: side.pairs, pageSize: side.pageSize,
                                   images: images(for: geo.size), scale: displayScale, bounds: komaBounds,
                                   background: settings.background.resolved(appIsDark: colorScheme == .dark)
                                       .color(appIsDark: colorScheme == .dark))
                } else {
                    #if os(tvOS)
                    komaStage(size: geo.size)
                    #else
                    ZStack {
                        if let rect = komaDimHole {
                            KomaDim(hole: rect, color: settings.background.resolved(appIsDark: colorScheme == .dark)
                                .color(appIsDark: colorScheme == .dark))
                                .transition(.opacity)
                        }
                    }
                    // Fades as a finger takes the page and lets go of it.
                    .animation(.easeInOut(duration: 0.2), value: komaDimHole == nil)
                    #endif
                }
                // Not while annotating: Apple's tool picker docks along the
                // bottom on iPhone, and the page bar steps aside then too.
                if session.loadState == .loaded, session.pageCount > 0, !isAnnotating,
                   ReaderHUDPolicy.showsPageNumber(session) || viewport.isZoomed {
                    PageIndicator(session: session, viewport: viewport,
                                  showsPage: ReaderHUDPolicy.showsPageNumber(session),
                                  half: halfCue, leadingInset: geo.safeAreaInsets.leading)
                        .transition(.opacity)
                }
                #if os(iOS)
                // Not while a page on screen shows its failure card: the
                // zones sit above the pages and would take the tap meant for
                // its Try Again button.
                if session.edge == nil, settings.doubleTapZoom != .off, session.visibleFailedPages.isEmpty {
                    doubleTapZones
                }
                // Above the double-tap zones, so the Pencil reaches the page
                // everywhere; touches that don't draw pass through.
                if let annotations, annotations.session != nil, session.edge == nil,
                   let spread = session.currentSpread, geo.size != .zero {
                    // Rides the swipe down to close with the whole reader
                    // (ReaderCloseDrag; John, 2026-12-05: it stayed put).
                    inkOverlay(annotations, spread: spread, size: geo.size)
                }
                #endif
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
            .background {
                #if os(iOS)
                // On the window, so the double-tap zones and the other
                // layers over the page never keep a pinch from starting.
                // Also while Annotate is on: two fingers zoom page and ink
                // together (one finger draws), and a Pencil stroke never
                // starts one (`pinchBegan`).
                WindowPinch(isEnabled: !session.isMenuPresented && !session.lookup.isPanelPresented,
                            began: pinchBegan, changed: pinchChanged, ended: pinchEnded)
                #endif
                #if os(tvOS)
                TouchSurfacePan(isEnabled: canDrag, activity: touchActivity, onChanged: drag, onEnded: { dragStart = nil })
                // Holding Select zooms in as soon as the hold time passes,
                // without letting go (SwiftUI's long press waits for the
                // release on tvOS).
                SelectHoldCatcher(isEnabled: { selectHoldZooms }, onHold: zoomIn, onClick: click)
                // Holding left or right flips through pages (`HoldFlip`).
                ArrowHoldCatcher(isEnabled: { arrowHoldFlips },
                                 onBegin: {
                                     holdFlipping = true
                                     session.beginHoldFlip()
                                 },
                                 onFlip: holdFlip,
                                 onEnd: {
                                     holdFlipping = false
                                     session.endHoldFlip()
                                 })
                #endif
            }
            .onChange(of: geo.size, initial: true) { _, size in
                container = size
            }
            .onChange(of: geo.safeAreaInsets, initial: true) { _, insets in
                safeInsets = insets
                // A turn of the device moves the safe area after the size.
                if let komaIndex { showKoma(komaIndex, animated: false) }
            }
        }
        .ignoresSafeArea()
        .contentShape(Rectangle())
        .tvFocusable()
        .focusEffectDisabled()
        .focused($focused)
        .accessibilityElement(children: .contain)
        #if os(tvOS)
        // What has focus while reading: without a name VoiceOver is silent.
        .accessibilityLabel(session.spokenPage ?? "Loading")
        #endif
        .accessibilityIdentifier("reader.paged")
        .speaksPageTurns(session)
        .onRemoteMove(perform: handleMove)
        #if os(iOS)
        .gesture(touchDrag)
        #endif
        #if targetEnvironment(macCatalyst)
        .modifier(MacPageScroll(isEnabled: annotations?.blocksReaderGestures != true,
                                pans: { session.edge == nil && viewport.canDrag(canvas: currentCanvas, screen: screen) },
                                drag: { value, ended in ended ? dragEnded(value) : dragChanged(value) },
                                turn: { forward in
                                    guard !session.isMenuPresented else { return }
                                    forward ? session.forward() : session.backward()
                                }))
        #endif
        // tvOS: holding Select zooms in and a click zooms out (or retries
        // failed pages), both in `SelectHoldCatcher` in the background.
        // Menu hides the page number, then zooms out; otherwise it falls
        // through to ReaderView (`ReaderSession.back()`, then close).
        .onRemoteExit(perform: exitAction)
        .onAppear {
            focused = true
        }
        .onChange(of: session.isMenuPresented) { _, presented in
            if !presented { focused = true }
        }
        .onChange(of: session.loadState) { _, state in
            // Back from the download card (the reader was disabled under it).
            if state == .loaded { focused = true }
        }
        .onChange(of: session.currentSpread) { _, _ in
            // Keep Zoom (Apple TV): the new page opens at the same zoom.
            // A 4-koma pair's zoom is reading, not a zoom of yours: the next
            // page doesn't keep it.
            let wasZoomed = viewport.isZoomed && komaIndex == nil
            viewport = .arriving(forward: arrivedForward, direction: settings.direction, from: viewport,
                                 keepZoom: settings.keepZoom && Platform.isTV && wasZoomed)
            #if os(tvOS)
            arriveOnHalf(wasZoomed: wasZoomed)
            #endif
            arriveOnKoma()
        }
        #if os(tvOS)
        .onChange(of: stage.url) { _, url in
            // A page's strips were decoded after it opened.
            if url != nil, komaIndex == nil, !viewport.isZoomed { arriveOnKoma() }
        }
        #endif
        .onChange(of: session.edge == nil) { _, onPage in
            // The chapter card shows as itself, not zoomed or slid like the
            // pair before it; back from it, the page opens on its pair again.
            if onPage {
                arriveOnKoma()
            } else if onKomaPage {
                viewport = .start(settings.direction)
                komaIndex = nil
                komaShift = .zero
            }
        }
        #if os(iOS)
        // Turned some other way (a tap, a key, the Pages strip) while a
        // swiped spread was sliding: the slide is over, its turn dropped.
        // Between the halves of a split page, whoever turned placed the
        // picture. A page left part way across by a finger goes to rest.
        .onChange(of: currentItem) { old, new in
            guard !Self.halvesOfOnePage(old, new) else { return }
            if settler.isActive {
                settler.stop()
                settling = false
            } else if swipeOffset == 0 || dragActive {
                return
            }
            withoutAnimation { swipeOffset = 0 }
        }
        #endif
        .onDisappear {
            #if os(iOS)
            settler.stop()
            closeDrag?.pageFrame = { nil }
            #endif
            session.komaStep = nil
        }
        // Called from inside `session.turn`; a slide's own turn goes back
        // in with `stepsKoma: false`, so it never loops.
        .onAppear { session.komaStep = { stepKoma($0) || slideHalf($0) } }
        #if os(iOS)
        .onAppear { closeDrag?.pageFrame = { pageFrame } }
        #endif
        // Pairs found, or the page reshaped (a turn of the device): back on
        // the pair, or onto the first one.
        .onChange(of: komaIndex) { _, index in
            // Moved off the pair by hand: the page eases back, no jump.
            if index == nil, komaShift != .zero { withAnimation(komaMotion) { komaShift = .zero } }
        }
        .onChange(of: currentKomaRegions) { old, regions in
            if let komaIndex, !regions.isEmpty {
                // Panel View changed how many stops the page has: the one nearest the screen's middle.
                showKoma(old.count == regions.count ? komaIndex : nearestKoma(regions) ?? 0, animated: false)
            } else if !regions.isEmpty, Platform.isTV || !viewport.isZoomed {
                // Apple TV: also from a zoom Keep Zoom carried over before the pairs were found.
                arriveOnKoma()
            } else if komaIndex != nil {
                // Panel by Panel was turned off: back to the whole page.
                setZoom(1)
            }
        }
        #if os(iOS)
        .onChange(of: session.loadState, initial: true) { _, state in
            // UI tests: a spread held mid-swipe (`-uiTestingSwipeHold`).
            if state == .loaded, let hold = UITestingSeed.swipeHold { swipeOffset = CGFloat(hold) }
        }
        #endif
        .onChange(of: settings.fit) { _, _ in viewport = .start(settings.direction) }
        .onChange(of: viewport.isZoomed) { _, zoomed in
            #if os(tvOS)
            if !zoomed { halfIndex = nil }
            #else
            // Zoomed on a split page left part way across: onto its half.
            if zoomed, swipeOffset != 0, !settler.isActive { settleSwipe(to: nil) }
            #endif
        }
        // Zoomed on a 4-koma page is reading, not a zoom: taps, keys and the
        // page timer go on stepping through its pairs.
        .onChange(of: viewport.isZoomed && !onKomaPage, initial: true) { _, zoomed in
            session.noteZoom(zoomed)
        }
        #if os(iOS)
        // A controller's A (hold to zoom in, press to zoom out), B and Esc.
        .onAppear { session.zoomPage = { zoomsIn in zoomsIn ? zoomIn() : setZoom(1) } }
        .onDisappear { session.zoomPage = nil }
        #endif
        #if targetEnvironment(macCatalyst)
        .onAppear {
            session.zoomTo = { zoom in
                switch zoom {
                case .closer: setZoom(ReaderTouch.steppedZoom(from: viewport.zoom, closer: true))
                case .away: setZoom(ReaderTouch.steppedZoom(from: viewport.zoom, closer: false))
                case .fit: setZoom(1)
                case .toggle: doubleTapZoom()
                }
            }
        }
        .onDisappear { session.zoomTo = nil }
        #endif
        #if os(tvOS)
        // An image size or crop arriving reshapes the spread: stay on the half.
        .onChange(of: currentCanvas) { _, _ in
            if let halfIndex { showHalf(halfIndex, animated: false) }
        }
        .onChange(of: settings.halfPageZoom) { _, _ in halfIndex = nil }
        #endif
        .task(id: PreloadKey(chapterID: session.chapter.id, spread: session.currentSpread,
                             count: session.pageCount, loaded: session.loadState == .loaded,
                             target: targetPixels(container), crop: settings.cropBorders)) {
            preload()
        }
        .onDisappear {
            pipeline.cancelPrefetch(Array(preloading))
            preloading = []
            cropTasks.values.forEach { $0.cancel() }
            cropTasks = [:]
        }
    }

    private var exitAction: (() -> Void)? {
        if session.isHUDVisible { return { session.hideHUD() } }
        guard viewport.isZoomed else { return nil }
        return { setZoom(1) }
    }

    // MARK: Slots

    /// One thing drawn side by side in the reader: the current spread or
    /// card, and while swiping the neighbor sliding in.
    private struct Slot: Identifiable {
        var item: PageNeighbor
        var viewport: PagedViewport
        /// What a pinch draws instead of `viewport` (current spread only).
        var transform: ZoomTransform? = nil
        var x: CGFloat
        var y: CGFloat = 0
        /// A page turning at a folding iPhone's fold.
        var leaf: SpreadLeaf? = nil
        var id: PageNeighbor { item }
    }

    private var currentItem: PageNeighbor? {
        if let edge = session.edge { return .transition(edge) }
        return session.currentSpread.map { .spread($0) }
    }

    private func slots(width: CGFloat) -> [Slot] {
        guard let current = currentItem else { return [] }
        #if os(iOS)
        var result = [Slot(item: current, viewport: viewport, transform: pinchDrawn, x: swipeOffset)]
        // Dragging left brings in what's on the right, like pressing right,
        // `swipePitch` away: its picture against the current one's where
        // art meets art (John, 2026-12-06, 2026-12-13), else a screen away.
        // Both slots sit on whole device pixels, so no hairline shows.
        let x = (swipeOffset * displayScale).rounded() / displayScale
        result[0].x = x + komaShift.width
        result[0].y = komaShift.height
        if swipeOffset == 0 { swipeJoins.decided.removeAll() }
        if swipeOffset != 0, width > 0 {
            let toward: ScreenDirection = swipeOffset < 0 ? .right : .left
            if let neighbor = swipeNeighbor(toward: toward), turnsAtFold(to: neighbor.item),
               let leaf = PageSwipe.leaf(offset: Double(x), width: Double(width)) {
                result[0].x = 0
                result[0].leaf = leaf.current
                result.append(Slot(item: neighbor.item, viewport: neighbor.viewport, x: 0, leaf: leaf.neighbor))
            } else if let neighbor = swipeNeighbor(toward: toward), let pitch = swipePitch(toward: toward) {
                result.append(Slot(item: neighbor.item, viewport: neighbor.viewport,
                                   x: CGFloat(PageSwipe.neighborX(offset: Double(x), pitch: pitch))))
            }
        }
        if pinchDrawn == nil, let beside = siblingSlot(x: x), !result.contains(where: { $0.item == beside.item }) {
            result.append(beside)
        }
        return result
        #else
        let result = [Slot(item: current, viewport: viewport, x: komaShift.width, y: komaShift.height)]
        return result + [siblingSlot(x: komaShift.width)].compactMap { $0 }
        #endif
    }

    #if os(iOS)
    /// What a swipe toward `side` brings in, and how it's shown: a spread
    /// ahead opens at its start, one behind at its end.
    private func swipeNeighbor(toward side: ScreenDirection) -> (item: PageNeighbor, viewport: PagedViewport)? {
        guard let current = currentItem, let neighbor = session.navigator.neighbor(toward: side),
              neighbor != current else { return nil }
        let forward = settings.direction.isForward(side)
        return (neighbor, forward ? .start(settings.direction) : .end(settings.direction))
    }

    /// Swiping to `neighbor` turns one page at the fold (`PageSwipe.leaf`):
    /// both spreads keep to their halves. A wide picture or a chapter card
    /// spans both, and pages wider than the screen can be panned apart, so
    /// they slide in, as everything does with Reduce Motion.
    private func turnsAtFold(to neighbor: PageNeighbor) -> Bool {
        guard !reduceMotion, let currentItem else { return false }
        return [currentItem, neighbor].allSatisfy { item in
            guard case .spread(let spread) = item else { return false }
            let canvas = spreadLayout(spread, in: container).canvas
            return canvas.meetsAtMiddle && canvas.size.width <= Double(container.width) + 0.5
        }
    }

    /// How far the neighbor toward `side` sits from the current spread:
    /// pictures touching where art meets art on the facing edges, else a
    /// screen apart, keeping the space beside each (`PageSwipe.joins`).
    private func swipePitch(toward side: ScreenDirection) -> Double? {
        guard let current = currentItem, let neighbor = swipeNeighbor(toward: side),
              container.width > 0 else { return nil }
        if turnsAtFold(to: neighbor.item) { return PageSwipe.pitch(width: Double(container.width)) }
        let back: ScreenDirection = side == .right ? .left : .right
        let key = SwipeJoins.Key(current: current, neighbor: neighbor.item)
        let measured = PageSwipe.joins(currentEdgeBlank: edgeIsBlank(current, side: side),
                                       neighborEdgeBlank: edgeIsBlank(neighbor.item, side: back))
        // A test's held swipe has no slide to keep steady: it shows the
        // decision once the pages are measured.
        let joins = UITestingSeed.swipeHold == nil ? swipeJoins.decided[key, default: measured] : measured
        swipeJoins.decided[key] = joins
        guard joins else {
            return PageSwipe.pitch(width: Double(container.width))
        }
        return PageSwipe.pitch(toward: side, current: drawnSpan(current, viewport: viewport),
                               neighbor: drawnSpan(neighbor.item, viewport: neighbor.viewport))
    }

    final class SwipeJoins {
        struct Key: Hashable { var current: PageNeighbor; var neighbor: PageNeighbor }
        var decided: [Key: Bool] = [:]
    }

    /// Whether a spread's `side` edge is a blank margin, nil until known.
    /// The fold of a split wide page and the chapter card (it fills its
    /// screen) are never blank.
    private func edgeIsBlank(_ item: PageNeighbor, side: ScreenDirection) -> Bool? {
        guard case .spread(let spread) = item else { return false }
        let order = spread.screenOrder(settings.direction)
        guard let page = side == .right ? order.last : order.first else { return nil }
        if let half = spread.half, half != (side == .right ? .right : .left) { return false }
        return session.blankSides(ofPage: page)?.isBlank(side)
    }

    #endif

    /// Where a spread's picture is drawn across the screen, in points from
    /// its left edge, as `SpreadView` draws it (pixel-snapped). The chapter
    /// card counts as the whole screen.
    private func drawnSpan(_ item: PageNeighbor, viewport: PagedViewport) -> ClosedRange<Double> {
        let width = Double(container.width)
        guard case .spread(let spread) = item, width > 0 else { return 0...max(0, width) }
        let content = spreadLayout(spread, in: container).canvas.content
        let drawn = viewport.transform(canvas: content, screen: screen).rounded(scale: Double(displayScale))
        let low = max(0, -drawn.x), high = min(width, -drawn.x + content.width * drawn.zoom)
        return high > low ? low...high : 0...width
    }

    /// The side the other half of the split wide page on screen is on; nil
    /// on any other spread, or zoomed in (a zoomed half pans on its own).
    private var siblingSide: ScreenDirection? {
        guard !viewport.isZoomed, case .spread(let spread)? = currentItem, spread.half != nil else { return nil }
        return [ScreenDirection.left, .right].first { side in
            guard case .spread(let other)? = session.navigator.neighbor(toward: side) else { return false }
            return other.half != nil && other.first == spread.first
        }
    }

    /// The other half of a split wide page, drawn against this one at the
    /// fold, so the whole page is there to slide or pan across (John,
    /// 2026-12-21) and no half pops into a side margin. `x` is where the
    /// current half is drawn.
    private func siblingSlot(x: CGFloat) -> Slot? {
        guard let side = siblingSide, let current = currentItem,
              let other = session.navigator.neighbor(toward: side) else { return nil }
        let beside: PagedViewport = settings.direction.isForward(side) ? .start(settings.direction) : .end(settings.direction)
        let pitch = PageSwipe.pitch(toward: side, current: drawnSpan(current, viewport: viewport),
                                    neighbor: drawnSpan(other, viewport: beside))
        return Slot(item: other, viewport: beside, x: x - CGFloat(PageSwipe.target(side, pitch: pitch)))
    }

    #if os(iOS)
    /// Where the page (or spread) on screen is drawn, for the card a closing
    /// reader becomes (`ReaderCard`). The reader fills the window. Nil on a
    /// chapter card.
    private var pageFrame: CGRect? {
        guard session.edge == nil, session.currentSpread != nil, container != .zero else { return nil }
        let content = currentCanvas
        let drawn = viewport.transform(canvas: content, screen: screen)
        return CGRect(x: -drawn.x, y: -drawn.y, width: content.width * drawn.zoom, height: content.height * drawn.zoom)
            .intersection(CGRect(origin: .zero, size: container))
    }
    #endif

    @ViewBuilder
    private func slotView(_ item: PageNeighbor, viewport: PagedViewport, transform: ZoomTransform?,
                          leaf: SpreadLeaf?, size: CGSize) -> some View {
        switch item {
        case .transition(let edge):
            #if os(iOS)
            // One card at both ends of the chapter; the end card's ring
            // plays once the card is the page on screen, not while it waits
            // beside it.
            ReaderChapterCard(session: session, edge: edge, isOnScreen: session.edge == edge)
                .frame(width: size.width, height: size.height)
            #else
            ChapterTransitionCard(session: session, edge: edge)
                .frame(width: size.width, height: size.height)
            #endif
        case .spread(let spread):
            SpreadView(session: session, layout: spreadLayout(spread, in: size), images: images(for: size),
                       viewport: viewport, transform: transform, leaf: leaf, container: size, scale: displayScale,
                       ink: leaf == nil ? neighborInk(item) : nil)
        }
    }

    private var isAnnotating: Bool {
        #if os(iOS)
        annotations?.isAnnotating == true
        #else
        false
        #endif
    }

    #if os(iOS)
    /// The current spread's ink, which takes the Pencil (or, annotating on
    /// iPhone, a finger). It follows a swipe like the spread under it.
    private func inkOverlay(_ annotations: ReaderAnnotations, spread: Spread, size: CGSize) -> some View {
        let layout = spreadLayout(spread, in: size)
        let pages = layout.inkPages(viewport: viewport, transform: pinchDrawn, container: size,
                                    scale: displayScale, session: session)
        return SpreadInkOverlay(annotations: annotations, pages: pages,
                                acceptsInput: !session.isMenuPresented && !settling,
                                revision: annotations.revision, isAnnotating: annotations.isAnnotating)
            .background {
                // The layers page's Page row is off: plain paper over each
                // page's frame (same zoom and pan), so only the ink shows.
                // White, not the reader background: ink is mostly dark.
                if annotations.hidesPage {
                    Canvas { context, _ in
                        for page in pages { context.fill(Path(page.rect), with: .color(.white)) }
                    }
                    .allowsHitTesting(false)
                }
            }
            // The paper too, so ink stays readable on it under Night.
            .inkFollowsNight(session.shownPicture)
            .frame(width: size.width, height: size.height)
            .offset(x: swipeOffset + komaShift.width, y: komaShift.height)
            // Ink comes back once a page turning at the fold lies flat.
            .opacity(slots(width: size.width).first?.leaf == nil ? 1 : 0)
            .allowsHitTesting(annotations.takesInput && !session.isMenuPresented)
            .accessibilityHidden(true)
    }

    /// A spread sliding in shows its ink too (it takes no input).
    private func neighborInk(_ item: PageNeighbor) -> ReaderAnnotations? {
        guard let annotations, annotations.session != nil, item != currentItem else { return nil }
        return annotations
    }
    #else
    private func neighborInk(_ item: PageNeighbor) -> NoInk? { nil }
    #endif

    // MARK: Layout

    /// Frames for the spread under the current fit and crop settings. A
    /// split wide page is laid out as half its width.
    private func spreadLayout(_ spread: Spread, in size: CGSize) -> SpreadLayoutInfo {
        let order = spread.screenOrder(settings.direction)
        let half = spread.half
        let crops: [CropInsets]
        // A 4-koma page stays whole: its pairs are measured on the whole page.
        if komaViews(spread) != nil || !settings.cropBorders {
            crops = order.map { _ in .zero }
        } else if let half {
            crops = order.map { SpreadCrop.half(session.crop(ofPage: $0), half) }
        } else {
            crops = SpreadCrop.insets(order.map { session.crop(ofPage: $0) })
        }
        let sizes: [PageSize?] = zip(order, crops).map { page, crop in
            session.size(ofPage: page).map { size in
                crop.cropped(half == nil ? size : PageSize(width: size.width / 2, height: size.height))
            }
        }
        let canvas = if let fold = spreadFold(spread, sizes: sizes) {
            SpreadGeometry.canvas(for: sizes, in: Double(size.width), Double(size.height),
                                  fit: settings.fit, scale: Double(displayScale), fold: fold)
        } else {
            SpreadGeometry.canvas(for: sizes, in: Double(size.width), Double(size.height),
                                  fit: settings.fit, scale: Double(displayScale))
        }
        return SpreadLayoutInfo(pages: order, crops: crops, half: half, canvas: canvas)
    }

    /// Two pages meet at a folding iPhone's fold, one per half, and a page
    /// alone keeps to its half as in a printed book. Nil without a fold down
    /// the middle, with one page at a time, or for a wide picture, which
    /// spans both halves.
    private func spreadFold(_ spread: Spread, sizes: [PageSize?]) -> SpreadFold? {
        guard let line = FoldLine.current, line.isVertical, spread.half == nil, komaViews(spread) == nil,
              session.layoutSettings.layout == .double,
              sizes.count == 2 || sizes.first??.isWide != true else { return nil }
        return SpreadFold(gap: line.pageGap,
                          loneSide: SpreadFold.loneSide(page: spread.pages.first ?? 0, direction: settings.direction))
    }

    private var screen: Extent { Extent(width: Double(container.width), height: Double(container.height)) }

    /// What zoom and pan move over: the pages' own extent, not the
    /// screen-sized canvas around them, so a zoomed page never pans into
    /// the black bars beside it (`SpreadCanvas.content`).
    private var currentCanvas: Extent {
        guard let spread = session.currentSpread, container != .zero else { return screen }
        return spreadLayout(spread, in: container).canvas.content
    }

    // MARK: Images

    /// Pages are decoded for how they're shown: to fit the screen, or wide
    /// (Fit Width) or tall (Fit Height) enough for the bigger canvas, with
    /// a little headroom when margins are cropped. The same target for
    /// preloads and on-screen loads means preloaded pages are cache hits.
    private func images(for container: CGSize) -> PageImages {
        PageImages(pipeline: pipeline, server: session.server, targetSize: targetPixels(container))
    }

    private func targetPixels(_ container: CGSize) -> CGSize {
        let w = (container.width * displayScale).rounded()
        let h = (container.height * displayScale).rounded()
        // A 4-koma panel pair is about a quarter of its page, shown screen
        // size: decode the page larger so the panels stay sharp.
        // Only in a series known to have them: every page costs the memory.
        let headroom: CGFloat = session.detectsKoma && session.seriesHasKoma ? 2.5 : settings.cropBorders ? 1.2 : 1
        switch settings.fit {
        case .screen: return CGSize(width: (w * headroom).rounded(), height: (h * headroom).rounded())
        case .width: return CGSize(width: (w * headroom).rounded(), height: (h * 3).rounded())
        case .height: return CGSize(width: (w * 3).rounded(), height: (h * headroom).rounded())
        }
    }

    // MARK: Remote

    // MARK: Touch surface

    /// Points the finger travels before the page starts to follow, so a
    /// click on the edge of the touch surface doesn't nudge the page.
    private static let dragThreshold: CGFloat = 20
    /// Touch-surface points per screen point; a full swipe moves a bit
    /// more than a screen, like the vertical reader.
    private static let dragGain = 1.5

    /// A finger on the touch surface moves the page freely while there is
    /// more of it than fits (zoomed in, Fit Width or Fit Height).
    private var canDrag: Bool {
        session.edge == nil && !session.isMenuPresented && session.currentSpread != nil
            && viewport.canDrag(canvas: currentCanvas, screen: screen)
    }

    /// Whether the page can be dragged along this press's axis.
    private func swipeAxisDrags(_ press: PanDirection) -> Bool {
        guard canDrag else { return false }
        let t = viewport.travel(canvas: currentCanvas, screen: screen)
        switch press {
        case .left, .right: return t.width > 0.5
        case .up, .down: return t.height > 0.5
        }
    }

    private func drag(_ translation: CGSize) {
        guard canDrag else { return }
        #if os(tvOS)
        // A finger never drags a 4-koma page: a sideways swipe that also
        // moved it stepped to the wrong pair (`handleMove` has its moves).
        if onKomaPage { return }
        #endif
        let start = dragStart ?? viewport
        dragStart = start
        guard max(abs(translation.width), abs(translation.height)) > Self.dragThreshold else { return }
        // Apple TV: the view goes the way the finger goes unless Natural
        // Scrolling is on (John, 2026-11-30: "ditch natural scrolling").
        let next = start.dragged(dx: Double(translation.width), dy: Double(translation.height),
                                 gain: Self.dragGain, natural: settings.naturalScrolling,
                                 canvas: currentCanvas, screen: screen)
        guard next != viewport else { return }
        viewport = next
        lastDragMove = Date()
        #if os(tvOS)
        // Moved off the half (or 4-koma pair) by hand: Down carries on from
        // the nearest one.
        halfIndex = nil
        komaIndex = nil
        #endif
    }

    private func handleMove(_ direction: RemoteMoveDirection) {
        // The swipe that just dragged the page also arrives as a move
        // command; don't pan or turn a second time for it.
        if Date().timeIntervalSince(lastDragMove) < 0.35 { return }
        let press: PanDirection
        switch direction {
        case .left: press = .left
        case .right: press = .right
        case .up: press = .up
        case .down: press = .down
        @unknown default: return
        }
        #if os(tvOS)
        // While an arrow is held and pages flip on the timer, the system's
        // own repeats of that arrow's move command are not extra turns.
        if holdFlipping, press == .left || press == .right { return }
        let isSwipe = touchActivity.moveIsSwipe()
        // 4-koma: Left and Right, pressed or swiped, step through the pairs,
        // then on to the next or previous page. Up and Down pan, as on any
        // zoomed page (John, 2026-12-23).
        if onKomaPage, press == .left || press == .right {
            session.turn(press == .left ? .left : .right)
            return
        }
        // A swipe along an axis the page can be dragged on only drags it
        // (the finger moves the page, `drag`): its move command would pan
        // a screen the opposite way. Arrow presses (clicks on the edge of
        // the touch surface, a d-pad) still pan, then turn at the edge.
        if session.edge == nil, isSwipe, !onKomaPage, swipeAxisDrags(press) { return }
        #else
        let isSwipe = false
        #endif
        // The transition card has nothing to pan.
        if session.edge != nil {
            if press == .left || press == .right { turn(press == .left ? .left : .right) }
            return
        }
        #if os(tvOS)
        // Half Page zoom: a press of Down or Up steps through the halves.
        if halfPageZoomActive, !onKomaPage, viewport.isZoomed, !isSwipe, press == .up || press == .down {
            stepHalf(down: press == .down)
            return
        }
        #endif
        switch PagedRemote.action(for: press, viewport: viewport, canvas: currentCanvas,
                                  screen: screen, direction: settings.direction) {
        case .pan(let next):
            withMotion(.easeInOut(duration: 0.25)) {
                viewport = next
                komaIndex = nil
                komaShift = .zero
            }
            #if os(tvOS)
            halfIndex = nil
            #endif
        case .turn(let screenDirection):
            turn(screenDirection)
        case .openMenu:
            // Down with nothing below to pan to: page thumbnails. Only a
            // press of Down, never a swipe (John, 2026-11-28).
            if !isSwipe { remoteOnly { session.openScrubber(fromMenu: false) } }
        case .none:
            // Up with nothing above to pan to bookmarks the page (again
            // removes it). Only a press of Up, never a swipe.
            if press == .up, !isSwipe { remoteOnly { session.toggleBookmark(hint: "Press Up again to remove") } }
        }
    }

    /// Up/down extras (bookmark, thumbnails) are Siri Remote only: on a game
    /// controller the d-pad only navigates (Y bookmarks). The controller's
    /// d-pad event can arrive just after the arrow press, so wait a moment.
    private func remoteOnly(_ action: @escaping () -> Void) {
        guard GameControllerHub.shared.hasExtendedGamepad else { return action() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.06) {
            if !GameControllerHub.shared.dpadRecentlyActive { action() }
        }
    }

    private func turn(_ direction: ScreenDirection) {
        arrivedForward = settings.direction.isForward(direction)
        session.turn(direction, stepsKoma: false)
    }

    /// A single page's 4-koma views (`KomaStripDetector.pairs`), if it has any.
    private func komaViews(_ spread: Spread) -> [CropInsets]? {
        guard session.detectsKoma, case .single(let page) = spread, let views = session.komaPairs(ofPage: page), !views.isEmpty
        else { return nil }
        return views
    }

    private func zoomIn() {
        guard session.edge == nil, session.currentSpread != nil, !viewport.isZoomed else { return }
        #if os(tvOS)
        if onKomaPage {
            showKoma(0)
            return
        }
        if halfPageZoomActive {
            showHalf(0)
            return
        }
        #endif
        setZoom(settings.clampedZoomScale)
    }

    #if os(tvOS)
    // MARK: Half Page zoom (`HalfPageZoom`)

    private var halfPageZoomActive: Bool { settings.halfPageZoom }

    /// The current spread's halves, in reading order.
    private var currentHalves: [ZoomRegion] {
        guard let spread = session.currentSpread, container != .zero else { return [] }
        let canvas = spreadLayout(spread, in: container).canvas
        return HalfPageZoom.regions(frames: canvas.frames, origin: canvas.contentOrigin,
                                    direction: settings.direction)
    }

    /// The zoom badge's map: the spread's halves and which one shows.
    private var halfCue: HalfCue? {
        if let komaCue { return komaCue }
        guard halfPageZoomActive, viewport.isZoomed, let halfIndex else { return nil }
        let halves = currentHalves
        guard halves.indices.contains(halfIndex) else { return nil }
        return HalfCue(regions: halves, index: halfIndex, content: currentCanvas)
    }

    private func showHalf(_ index: Int, animated: Bool = true) {
        let halves = currentHalves
        guard !halves.isEmpty else { return }
        let i = min(halves.count - 1, max(0, index))
        let next = HalfPageZoom.viewport(for: halves[i], canvas: currentCanvas, screen: screen)
        halfIndex = i
        if animated {
            withMotion(.easeInOut(duration: 0.3)) { viewport = next }
        } else {
            viewport = next
        }
    }

    /// Down: the next half, or past the last one the next page's first.
    /// Up: the previous half, or the previous page's last.
    private func stepHalf(down: Bool) {
        let halves = currentHalves
        let from = halfIndex
            ?? HalfPageZoom.nearestIndex(to: viewport, regions: halves, canvas: currentCanvas, screen: screen)
        guard let from else { return }
        switch HalfPageZoom.step(down: down, from: from, count: halves.count) {
        case .region(let i):
            showHalf(i)
        case .nextPage:
            pendingHalf = .nextPage
            turn(settings.direction == .rightToLeft ? .left : .right)
        case .previousPage:
            pendingHalf = .previousPage
            turn(settings.direction == .rightToLeft ? .right : .left)
        }
    }

    /// After a page turn: a turn from Down or Up opens on the first or last
    /// half; a Left or Right turn with Keep Zoom opens on the first half
    /// reading forward and the last reading back.
    private func arriveOnHalf(wasZoomed: Bool) {
        let pending = pendingHalf
        guard session.currentSpread != nil else { return }
        pendingHalf = nil
        guard halfPageZoomActive else { return }
        let target: HalfPageZoom.Step?
        if let pending {
            target = pending
        } else if settings.keepZoom, wasZoomed {
            target = arrivedForward ? .nextPage : .previousPage
        } else {
            target = nil
        }
        guard let target else {
            halfIndex = nil
            return
        }
        showHalf(target == .nextPage ? 0 : max(0, currentHalves.count - 1), animated: false)
    }

    /// Whether a Select hold starting now belongs to the page: the page has
    /// focus, and no options, scrubber or chapter card is showing.
    private var selectHoldZooms: Bool {
        focused && !session.isMenuPresented && session.edge == nil && session.currentSpread != nil
    }

    /// Whether an arrow hold starting now may flip pages: the page has
    /// focus and nothing is over it.
    private var arrowHoldFlips: Bool {
        focused && !session.isMenuPresented && session.loadState == .loaded && session.currentSpread != nil
    }

    /// One flip of a held arrow. Only where a press would turn the page
    /// (not while zoomed or with more of the page to pan to), and never
    /// past the chapter's first or last page: the chapter card and the next
    /// chapter take a press of their own. On a 4-koma page, steps pair by pair.
    private func holdFlip(_ direction: ScreenDirection) -> Bool {
        guard arrowHoldFlips, session.edge == nil else { return false }
        let forward = settings.direction.isForward(direction)
        if onKomaPage {
            if session.stepKoma(forward: forward) { return true }
        } else {
            let press: PanDirection = direction == .left ? .left : .right
            guard case .turn = PagedRemote.action(for: press, viewport: viewport, canvas: currentCanvas,
                                                  screen: screen, direction: settings.direction) else { return false }
        }
        if forward ? session.navigator.isOnLastSpread : session.navigator.isOnFirstSpread { return false }
        turn(direction)
        return true
    }

    /// A click retries failed pages on screen first, otherwise zooms out;
    /// with nothing to zoom out of, it takes "Click to go back to page 12"
    /// while that shows (`ReaderPageReturn`).
    private func click() {
        if session.retryVisibleFailedPages() { return }
        if viewport.isZoomed { setZoom(1) } else { _ = session.clickTakesReturnOffer() }
    }
    #endif

    private var onKomaPage: Bool { !currentKomaRegions.isEmpty }

    #if os(iOS)
    private var halfCue: HalfCue? { komaCue }
    #endif

    /// 4-koma: the page's pairs and the one the zoom is on.
    private var komaCue: HalfCue? {
        guard let komaIndex, session.edge == nil else { return nil }
        let regions = currentKomaRegions
        guard regions.indices.contains(komaIndex) else { return nil }
        guard let spread = session.currentSpread, let pairs = komaViews(spread) else { return nil }
        let shown = shownKomaViews(pairs)
        guard shown.indices.contains(komaIndex) else { return nil }
        var cells = KomaZoom.mapCells(pairs: pairs, view: shown[komaIndex])
        // Columns in reading order; right to left reads the right one first.
        if settings.direction == .rightToLeft { cells.reverse() }
        return HalfCue(regions: regions, index: komaIndex, content: currentCanvas, komaCells: cells)
    }

    private func setZoom(_ zoom: Double) {
        #if os(tvOS)
        halfIndex = nil
        #endif
        let next = viewport.zoomed(to: zoom, canvas: currentCanvas, screen: screen)
        withAnimation(komaIndex == nil ? .easeInOut(duration: 0.25) : komaMotion) {
            viewport = next
            komaIndex = nil
            komaShift = .zero
        }
    }

    #if os(iOS)
    // MARK: Touch screen (docs/IOS.md §3; rules in MangaCore `ReaderTouch`)

    /// One finger: pans a spread bigger than the screen (zoomed, Fit Width),
    /// otherwise swipes to turn: the spread follows the finger with the
    /// next one right beside it, and a swipe that turns slides the
    /// next one all the way in (John, 2026-11-29: it snapped back showing
    /// the new page). A touch catches a spread still sliding, so pages flip
    /// as fast as the finger swipes (John, 2026-12-05; MangaCore
    /// `PageSwipe`, PageSwipeRecognizer.swift). A drag that starts up or
    /// down on a side edge of a page at fit sets the screen's brightness
    /// instead (up brighter, down dimmer); in the middle a swipe down
    /// closes the reader. Which job a drag has gets decided once, when it
    /// starts.
    private var touchDrag: PageSwipeRecognizer {
        // Off while ink takes the touch (`ReaderAnnotations.blocksReaderGestures`);
        // the double-tap zones and the ink canvases below keep theirs.
        PageSwipeRecognizer(isEnabled: annotations?.blocksReaderGestures != true,
                            touchDown: swipeTouchDown, touchUp: swipeTouchUp,
                            changed: dragChanged, ended: dragEnded)
    }

    /// A finger touched down: a spread still sliding stops under it.
    private func swipeTouchDown() {
        settler.pause()
    }

    /// It was only a tap: the spread slides on to where it was going.
    private func swipeTouchUp() {
        settler.resume()
    }

    private func dragChanged(_ value: PageSwipeRecognizer.Value) {
        dragActive = true
        session.touchDragActive = true
        guard !session.isMenuPresented, pinchZoom == nil else { return }
        // A finger that held text drags Look Up's selection (ReaderPageMenu).
        if dragStart == nil, lookupHoldsTouch { return }
        // The Mac: the text's drag starts a few points after the page's, and
        // takes it over.
        if Platform.isMac, lookupHoldsTouch, let start = dragStart {
            viewport = start
            dragStart = nil
            swipeBase = nil
            closeDrag?.cancel()
            settleSwipe(to: nil)
            return
        }
        // A Pencil stroke (or a finger drawing) isn't a swipe.
        if annotations?.inkTouchIsRecent == true, dragStart == nil { return }
        // The finger left down after a pinch starts over from
        // where it is, so the page doesn't jump to catch up.
        if dragRebase {
            dragRebase = false
            dragStart = nil
            dragOrigin = value.translation
        }
        let translation = dragTranslation(value)
        if dragStart == nil {
            // The finger caught a spread still sliding: it takes it from
            // exactly where it's drawn and can only swipe on sideways.
            // A split page left part way across goes on from there.
            swipeBase = catchSlidingSpread() ?? (swipeOffset != 0 ? swipeOffset : nil)
            dragStart = viewport
            if let swipeBase {
                touchPanning = false
                slidingBrightness = false
                swipeOffset = swipeBase + translation.width
                return
            }
            let kind = ReaderTouch.pagedDrag(
                dx: Double(translation.width), dy: Double(translation.height),
                canPan: session.edge == nil && viewport.canDrag(canvas: currentCanvas, screen: screen),
                startX: Double(value.startLocation.x + dragOrigin.width), width: Double(container.width),
                brightness: settings.brightnessSlide && !Platform.isMac)
            touchPanning = kind == .pan
            slidingBrightness = kind == .brightness && !viewport.isZoomed
        }
        // A finger left down after a pinch only pans a zoomed page;
        // it never starts a swipe, a close or a brightness slide.
        if dragSawPinch, !touchPanning {
            slidingBrightness = false
            return
        }
        if slidingBrightness {
            ReaderScreenBrightness.shared.slide(dy: Double(translation.height),
                                                height: Double(container.height))
            return
        }
        if let swipeBase {
            swipeOffset = swipeBase + translation.width
        } else if touchPanning, let start = dragStart {
            viewport = start.dragged(dx: Double(translation.width),
                                     dy: Double(translation.height),
                                     canvas: currentCanvas, screen: screen)
        } else if !viewport.isZoomed {
            let dx = Double(translation.width), dy = Double(translation.height)
            if closeDrag?.isPulled == true || (closeDragAllowed && ReaderTouch.isCloseDrag(dx: dx, dy: dy)) {
                swipeOffset = 0
                closeDrag?.pull(CGSize(width: 0, height: translation.height))
            } else {
                // Annotating: the page stays put under a sideways finger.
                swipeOffset = abs(dx) > abs(dy) && !session.pageTurnsLocked ? translation.width : 0
            }
        }
        if !touchPanning { takeNearerHalf() }
    }

    /// A finger panning across a split wide page: once the other half is
    /// the nearer one it becomes the current half, with nothing moving on
    /// screen, so the finger can go on across it (or into the next page)
    /// and the next press finishes the move from where it's let go.
    private func takeNearerHalf() {
        guard let side = siblingSide, PageSwipe.showing(offset: Double(swipeOffset)) == side,
              let pitch = swipePitch(toward: side), abs(Double(swipeOffset)) > pitch / 2 else { return }
        let target = CGFloat(PageSwipe.target(side, pitch: pitch))
        swipeBase = (swipeBase ?? 0) - target
        withoutAnimation {
            turn(side)
            swipeOffset -= target
        }
    }

    private func dragEnded(_ value: PageSwipeRecognizer.Value) {
        // However this ends, a reader pulled down and not closing comes back:
        // it is hidden under its card and gets no more touches.
        defer { closeDrag?.cancel() }
        dragActive = false
        session.touchDragActive = false
        let start = value.startLocation, end = CGPoint(x: start.x + value.translation.width,
                                                        y: start.y + value.translation.height)
        session.lastTouchDrag = (Date(), [(Double(start.x), Double(start.y)), (Double(end.x), Double(end.y))], container)
        let translation = dragTranslation(value)
        let sawPinch = dragSawPinch
        let recentPinch = Date().timeIntervalSince(pinchEndedAt) < 0.6
        let caught = swipeBase != nil
        dragSawPinch = false
        dragRebase = false
        dragOrigin = .zero
        swipeBase = nil
        // A drag that never took the page (menu open, Look Up, ink): a
        // spread it stopped slides on.
        if dragStart == nil { settler.resume() }
        // Look Up's hold-then-drag: not a swipe or a close.
        if dragStart == nil, lookupHoldsTouch { return }
        // The stroke's drag never started a swipe.
        guard dragStart != nil || annotations?.inkTouchIsRecent != true else { return }
        let panned = touchPanning
        dragStart = nil
        touchPanning = false
        if slidingBrightness {
            slidingBrightness = false
            ReaderScreenBrightness.shared.slideEnded()
            return
        }
        guard !settler.isActive, pinchZoom == nil else { return }
        // A drag that was part of a pinch never turns the page or
        // closes the reader: the fingers converging, then lifting,
        // read as a fast swipe (CI, 2026-12-04: a pinch out of 4x
        // turned to page 2).
        if sawPinch || recentPinch {
            settleSwipe(to: nil)
            return
        }
        if !value.isCancelled, !caught, !panned, !viewport.isZoomed, closeDragAllowed,
           ReaderTouch.swipeDownCloses(dx: Double(translation.width),
                                       dy: Double(translation.height),
                                       velocity: Double(value.velocity.height),
                                       height: Double(container.height)) {
            if let closeDrag {
                closeDrag.finish(velocity: CGVector(dx: 0, dy: value.velocity.height), close: closeReader)
            } else {
                closeReader()
            }
            return
        }
        if closeDrag?.isPulled == true { return }
        if panned, settleKoma(dx: Double(translation.width), dy: Double(translation.height),
                              velocity: Double(value.velocity.width)) {
            return
        }
        let sideways = caught || abs(translation.width) > abs(translation.height)
        guard !panned, !viewport.isZoomed, sideways, !session.pageTurnsLocked else {
            settleSwipe(to: nil, velocity: value.velocity.width)
            return
        }
        // Panning across a split wide page: it stays where the finger left
        // it (John, 2026-12-21); a flick goes on to the other half, or back.
        if let side = siblingSide, PageSwipe.showing(offset: Double(swipeOffset)) == side {
            let speed = value.velocity.width
            if abs(Double(speed)) >= ReaderTouch.swipeVelocity {
                settleSwipe(to: (speed < 0) == (side == .right) ? side : nil, velocity: speed)
            }
            return
        }
        let direction = PageSwipe.release(offset: Double(swipeOffset), dx: Double(translation.width),
                                          velocity: Double(value.velocity.width),
                                          width: Double(container.width))
        // From a 4-koma page's whole view, a swipe goes on to its first pair.
        if let direction, stepKoma(direction) {
            settleSwipe(to: nil, velocity: value.velocity.width)
            return
        }
        settleSwipe(to: direction, velocity: value.velocity.width)
    }

    /// The drag's translation since it last started afresh (`dragRebase`).
    private func dragTranslation(_ value: PageSwipeRecognizer.Value) -> CGSize {
        CGSize(width: value.translation.width - dragOrigin.width,
               height: value.translation.height - dragOrigin.height)
    }

    /// A finger started dragging while a swiped spread was sliding (held
    /// since it touched down): the turn the slide was heading for happens
    /// now if the new spread is nearer its place (`PageSwipe.interrupt`),
    /// with nothing moving on screen. Returns the offset the finger takes
    /// over, or nil when nothing was sliding.
    private func catchSlidingSpread() -> CGFloat? {
        guard settler.isActive else { return nil }
        let pending = settler.pending, from = settler.from
        let pitch = pending.flatMap(swipePitch(toward:)) ?? PageSwipe.pitch(width: Double(container.width))
        let caught = PageSwipe.interrupt(offset: Double(swipeOffset), pending: pending, pitch: pitch)
        settler.stop()
        settling = false
        withoutAnimation {
            // A tap may have turned meanwhile; don't turn twice.
            if let turn = caught.turn, currentItem == from { self.turn(turn) }
            swipeOffset = CGFloat(caught.offset)
        }
        return CGFloat(caught.offset)
    }

    /// A finger held text and now drags Look Up's selection (iOS).
    private var lookupHoldsTouch: Bool { session.lookup.holdsTouch }

    /// Swipe down closes the page reader, except while Look Up is open
    /// (its sheet is the thing a swipe down there is aimed at).
    private var closeDragAllowed: Bool {
        !session.lookup.isPanelPresented
    }

    /// A tap, key or the page timer between the two halves of a split wide
    /// page slides the picture across to the other half on a quick spring,
    /// so the whole spread passes by (John, 2026-12-21). From a page a
    /// finger left part way across, a press finishes the move: toward the
    /// other half it slides on there, the other way back to this half.
    /// False otherwise, and the page turns at once. A slide still going
    /// lands its turn first, where it's drawn, so quick presses each count
    /// and nothing jumps.
    private func slideHalf(_ side: ScreenDirection) -> Bool {
        guard pinchZoom == nil, siblingSide != nil else {
            finishSettleNow()
            return false
        }
        let parked = !settler.isActive && swipeOffset != 0
        var velocity: CGFloat = 0
        if settler.isActive {
            velocity = CGFloat(settler.velocity)
            let pending = settler.pending, from = settler.from
            let pitch = pending.flatMap(swipePitch(toward:))
            settler.stop()
            settling = false
            if let pending, let pitch, currentItem == from {
                withoutAnimation {
                    turn(pending)
                    swipeOffset -= CGFloat(PageSwipe.target(pending, pitch: pitch))
                }
            }
        }
        let toOther = siblingSide == side
        if reduceMotion {
            withoutAnimation { swipeOffset = 0 }
            return !toOther && parked
        }
        if toOther {
            settleSwipe(to: side, velocity: velocity)
            return true
        }
        guard parked else { return false }
        settleSwipe(to: nil)
        return true
    }
    #else
    /// The Apple TV remote's left and right between the halves of a split
    /// wide page slide the whole page across on a quick spring (John,
    /// 2026-12-21): both halves are drawn, so the turn itself animates.
    /// A press during the slide takes it from where it is.
    private func slideHalf(_ side: ScreenDirection) -> Bool {
        guard !reduceMotion, siblingSide == side else { return false }
        withAnimation(.spring(duration: SwipeSpring.response, bounce: 0)) { turn(side) }
        return true
    }
    #endif

    /// Two halves of one split wide page.
    private static func halvesOfOnePage(_ a: PageNeighbor?, _ b: PageNeighbor?) -> Bool {
        guard case .spread(let x)? = a, case .spread(let y)? = b else { return false }
        return x.half != nil && y.half != nil && x.first == y.first
    }

    #if os(iOS)
    /// Slides the swiped spread to its place: the incoming one all the way
    /// in when `direction` turns, else back to rest. Then turns with no
    /// animation, so the spread that lands is already where it was drawn.
    /// The finger's speed carries into the slide (MangaCore `SwipeSpring`).
    private func settleSwipe(to direction: ScreenDirection?, velocity: CGFloat = 0) {
        if let direction {
            guard !reduceMotion, container.width > 0,
                  session.navigator.neighbor(toward: direction) != nil else {
                // Leaving the chapter (the next one loads) or Reduce Motion.
                settler.stop()
                settling = false
                turn(direction)
                withoutAnimation { swipeOffset = 0 }
                return
            }
        }
        guard swipeOffset != 0 || direction != nil else {
            settler.stop()
            settling = false
            return
        }
        let target = direction.map { side in
            PageSwipe.target(side, pitch: swipePitch(toward: side) ?? PageSwipe.pitch(width: Double(container.width)))
        } ?? 0
        settling = true
        settler.start(SwipeSpring(position: Double(swipeOffset), velocity: Double(velocity), target: target),
                      pending: direction, from: currentItem,
                      frame: { x in withoutAnimation { swipeOffset = x } },
                      rest: finishSettle)
    }

    /// The slide reached its place: make its turn (unless something else
    /// turned meanwhile) and put the spread at rest.
    private func finishSettle() {
        let pending = settler.pending, from = settler.from
        settler.stop()
        settling = false
        withoutAnimation {
            if let pending, currentItem == from { turn(pending) }
            swipeOffset = 0
        }
    }

    /// Ends a slide at once where it's going (a pinch, or the page turned
    /// some other way meanwhile).
    private func finishSettleNow() {
        guard settler.isActive else { return }
        finishSettle()
    }

    private func withoutAnimation(_ change: () -> Void) {
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant, change)
    }

    /// Where a double tap zooms, by the Double Tap to Zoom setting
    /// (MangaCore `ReaderTouch.doubleTapCells`). Center Only, the default:
    /// the Menu cells of the tap-zone grid, where a single tap doesn't
    /// turn. Everywhere: the whole page. Off: no gesture at all.
    /// A double-tap gesture holds every tap under it back by the
    /// double-tap interval, so cells without one turn the page at once.
    private var doubleTapZones: some View {
        let grid = ReaderTouch.doubleTapCells(for: settings.with(\.tapZones, settings.activeTapZones), zoomed: viewport.isZoomed && !onKomaPage)
        let bars = TapZoneGrid(zones: settings.activeTapZones, mode: .paged, direction: settings.direction,
                               invert: settings.tapZoneInvert).cells
        let cells = (0..<3).flatMap { row in (0..<3).map { col in (row, col) } }
            .filter { grid[$0.0][$0.1] }
            // On the Mac a click there shows the bars at once (`ReaderView.handleTap`).
            .filter { !Platform.isMac || bars[$0.0][$0.1] != .menu }
        return Color.clear
            .contentShape(DoubleTapArea(cells: cells.map { ($0.0, $0.1) }))
            .onTapGesture(count: 2, perform: doubleTapZoom)
            .accessibilityHidden(true)
    }

    /// Two fingers zoom into the spot between them and pan with them, up to
    /// `ReaderTouch.maxZoom`, stretching a little past the limits and the
    /// page's edges and settling back when they lift (MangaCore
    /// `PinchZoom`, John, 2026-12-02: "as robust and flexible as they are
    /// on photos app"). A pinch stops any swipe under way.
    private func pinchBegan(_ value: PinchRecognizer.Value) {
        guard session.edge == nil, session.currentSpread != nil, !session.isMenuPresented,
              !session.lookup.isPanelPresented, annotations?.pencilDown != true,
              container != .zero else { return }
        // A spread still sliding lands first.
        finishSettleNow()
        // The finger that started a drag is one of the pinch's: drop the
        // swipe, the swipe down to close and the brightness slide.
        if slidingBrightness {
            slidingBrightness = false
            ReaderScreenBrightness.shared.slideEnded()
        }
        dragSawPinch = true
        // The first finger's line, drawn while annotating, isn't a stroke.
        annotations?.cancelStroke()
        dragStart = nil
        touchPanning = false
        closeDrag?.cancel()
        if swipeOffset != 0 { settleSwipe(to: nil) }
        let start = pinchDrawn ?? viewport.transform(canvas: currentCanvas, screen: screen)
        // Scale counts from the fingers' first spread (UIKit's own), so the
        // movement before the pinch was recognized isn't lost: a quick pinch
        // goes as far as the fingers did.
        pinchZoom = PinchZoom(start: start, anchorX: Double(value.location.x), anchorY: Double(value.location.y))
        pinchLast = value
        pinchDraw(pinchZoom!, scale: value.scale, location: value.location)
    }

    private func pinchChanged(_ value: PinchRecognizer.Value) {
        guard var pinch = pinchZoom, value.touches >= 2 else { return }
        if value.touches != pinchLast.touches {
            // A finger joined or left: the midpoint and scale jump, the picture doesn't.
            pinch = pinch.rebased(oldScale: Double(pinchLast.scale), oldX: Double(pinchLast.location.x),
                                  oldY: Double(pinchLast.location.y), newScale: Double(value.scale),
                                  newX: Double(value.location.x), newY: Double(value.location.y))
            pinchZoom = pinch
        }
        pinchLast = value
        pinchDraw(pinch, scale: value.scale, location: value.location)
    }

    /// Draws the pinch at this scale and midpoint (with its rubber band).
    private func pinchDraw(_ pinch: PinchZoom, scale: CGFloat, location: CGPoint) {
        let x = Double(location.x), y = Double(location.y)
        let drawn = pinch.banded(pinch.raw(scale: Double(scale), x: x, y: y), x: x, y: y,
                                 canvas: currentCanvas, screen: screen)
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            pinchDrawn = drawn
            viewport = PagedViewport(drawn, canvas: currentCanvas, screen: screen)
        }
    }

    private func pinchEnded(_ value: PinchRecognizer.Value) {
        guard let pinch = pinchZoom else { return }
        pinchZoom = nil
        pinchEndedAt = Date()
        // A finger left down pans on from here, without a jump. With no
        // drag under way, the next drag is a fresh one.
        dragRebase = dragActive
        if !dragActive { dragSawPinch = false }
        dragStart = nil
        touchPanning = false
        // A quick pinch can end with no update since it began: draw its
        // final scale (the fingers' last midpoint; they've lifted now).
        if value.scale != pinchLast.scale {
            pinchDraw(pinch, scale: value.scale, location: pinchLast.location)
        }
        guard let drawn = pinchDrawn else { return }
        // Settle from what was drawn, around the fingers' last midpoint:
        // back to fit just past it, back to the most zoom past that, and
        // inside the page's edges.
        let settled = pinch.settled(drawn, x: Double(pinchLast.location.x), y: Double(pinchLast.location.y),
                                    canvas: currentCanvas, screen: screen)
        withMotion(.spring(duration: 0.35, bounce: 0)) {
            pinchDrawn = nil
            viewport = settled
        }
        snapKoma()
    }

    #endif

    // MARK: 4-koma (`KomaZoom`)

    /// The current page's 4-koma views as zoom regions, in reading order.
    private var currentKomaRegions: [ZoomRegion] {
        guard let spread = session.currentSpread, container != .zero, let views = komaViews(spread) else { return [] }
        let canvas = spreadLayout(spread, in: container).canvas
        guard let frame = canvas.frames.first else { return [] }
        let regions = KomaZoom.regions(shownKomaViews(views), frame: frame, origin: canvas.contentOrigin)
        // Side by Side: every strip of a page that is all strips.
        if sideBySide { return views.contains(.zero) ? [] : regions }
        if showsWholeStrips { return regions.count > 1 ? regions : [] }
        // Nothing worth zooming into (a row of panels as wide as the page, or
        // one strip nearly as wide, WORKING!! fits at 1.16): whole.
        let zooms = regions.contains {
            HalfPageZoom.viewport(for: $0, canvas: canvas.content, screen: screen, range: KomaZoom.zoomRange).zoom > 1.4
        }
        return zooms ? regions : []
    }

    /// A big screen shows a whole strip, four panels, with the one beside
    /// it faded, unless Panel View is Two Panels (John, 2026-12-20).
    /// Apple TV: pairs only, as a strip fit to the screen's height is no
    /// bigger than the whole page.
    private var showsWholeStrips: Bool {
        sideBySide || !Platform.isTV && min(container.width, container.height) >= 700 && settings.komaView == .strip
    }

    /// Apple TV, experimental: a whole strip at a time, its pairs side by
    /// side (`KomaSideBySide`), the arrows stepping strips.
    private var sideBySide: Bool { Platform.isTV && settings.komaView == .sideBySide }

    /// The strip Side by Side shows: its page, pairs in reading order, and
    /// the whole page's size at fit, which the pairs are fractions of.
    private var sideBySideStrip: (page: Int, pairs: [CropInsets], pageSize: CGSize)? {
        guard sideBySide, let komaIndex, session.edge == nil, let spread = session.currentSpread,
              case .single(let page) = spread, let views = komaViews(spread), !currentKomaRegions.isEmpty else { return nil }
        let columns = KomaZoom.columns(views)
        let layout = spreadLayout(spread, in: container)
        guard columns.indices.contains(komaIndex), let frame = layout.canvas.frames.first, let c = layout.crops.first
        else { return nil }
        return (page, columns[komaIndex], CGSize(width: frame.width / (1 - c.left - c.right),
                                                 height: frame.height / (1 - c.top - c.bottom)))
    }

    /// The safe area less a margin, which a settled view keeps inside.
    private var komaBounds: CGRect {
        let m = CGFloat(Space.l)
        return CGRect(x: safeInsets.leading + m, y: safeInsets.top + m,
                      width: max(0, container.width - safeInsets.leading - safeInsets.trailing - 2 * m),
                      height: max(0, container.height - safeInsets.top - safeInsets.bottom - 2 * m))
    }

    private func shownKomaViews(_ pairs: [CropInsets]) -> [CropInsets] {
        showsWholeStrips ? KomaZoom.wholeStrips(pairs) : pairs
    }

    private func showKoma(_ index: Int, animated: Bool = true) {
        let regions = currentKomaRegions
        guard regions.indices.contains(index) else { return }
        #if os(tvOS)
        // A half left from the page before would take the view back when the canvas changes.
        halfIndex = nil
        #endif
        let r = komaPadded(regions[index])
        let next = HalfPageZoom.viewport(for: r, canvas: currentCanvas, screen: screen, range: komaZoom(r, regions))
        let o = next.offset(canvas: currentCanvas, screen: screen)
        let shift = CGSize(width: screen.width / 2 - (r.midX * next.zoom - o.x),
                           height: screen.height / 2 - (r.midY * next.zoom - o.y))
        session.noteKomaZoomed()
        lastKoma = index
        withAnimation(animated ? komaMotion : nil) {
            komaIndex = index
            viewport = next
            komaShift = shift
        }
    }

    /// Every pair of a page at one zoom, the one the largest pair fits at,
    /// so stepping never zooms in and out (John, 2026-12-21: "zooms ... in
    /// 1.1x and 2.2x at times"). A whole-page view keeps its own fit.
    private func komaZoom(_ r: ZoomRegion, _ regions: [ZoomRegion]) -> ClosedRange<Double> {
        func fit(_ r: ZoomRegion) -> Double {
            HalfPageZoom.viewport(for: r, canvas: currentCanvas, screen: screen, range: KomaZoom.zoomRange).zoom
        }
        let own = fit(r)
        guard own > 1.4, let z = regions.map({ fit(komaPadded($0)) }).filter({ $0 > 1.4 }).min() else { return own...own }
        return z...z
    }

    /// A view with room around it for the safe area plus a margin, so its
    /// panels clear the Dynamic Island and home bar and never touch the
    /// screen's edges (John, 2026-12-20).
    private func komaPadded(_ r: ZoomRegion) -> ZoomRegion {
        let m = Double(Space.l)
        let l = Double(safeInsets.leading) + m, t = Double(safeInsets.top) + m
        let w = l + Double(safeInsets.trailing) + m, h = t + Double(safeInsets.bottom) + m
        guard r.width > 0, r.height > 0, screen.width > w, screen.height > h else { return r }
        let z = min(KomaZoom.zoomRange.upperBound,
                    max(1, min((screen.width - w) / r.width, (screen.height - h) / r.height)))
        return ZoomRegion(x: r.x - l / z, y: r.y - t / z, width: r.width + w / z, height: r.height + h / z)
    }

    /// Every 4-koma move: long enough to follow where the panels go, with
    /// no bounce, and a press mid-move carries on from there (John,
    /// 2026-12-23: "substantial enough to make it look seamless and natural").
    /// None with Reduce Motion.
    private var komaMotion: Animation? { reduceMotion ? nil : .smooth(duration: 0.5) }

    /// A new page opens on its first pair, or reading back its last: whole
    /// for a frame, then its panels come forward, so it's clear where on
    /// the page they are. Pages flipped by a held arrow don't move.
    private func arriveOnKoma() {
        komaShift = .zero
        komaIndex = nil
        let regions = currentKomaRegions
        guard !regions.isEmpty else { return }
        let index = arrivedForward ? 0 : regions.count - 1
        let moves = !reduceMotion && !sideBySide && !session.isHoldFlipping
        if moves, viewport.isZoomed { viewport = .start(settings.direction) }
        let spread = session.currentSpread
        func glide() {
            guard komaIndex == nil, !viewport.isZoomed, session.currentSpread == spread, session.edge == nil else { return }
            showKoma(index)
        }
        #if os(tvOS)
        if let url = komaPageURL, !setStage(url) {
            // Not decoded this big yet (a series' first 4-koma page): it
            // stays whole until its strips can move (`stage.url` changes).
            Task {
                _ = try? await images(for: container).load(url)
                if url == komaPageURL, !setStage(url) { glide() }
            }
            if moves { return }
        }
        #endif
        guard moves else { return showKoma(index, animated: false) }
        DispatchQueue.main.async { glide() }
    }

    #if os(tvOS)
    private var komaPageURL: URL? {
        guard case .single(let page)? = session.currentSpread else { return nil }
        return session.page(page)?.url
    }

    /// Brings in the strips of the page at `url` if its picture is decoded.
    private func setStage(_ url: URL) -> Bool {
        let isDecoded = images(for: container).cached(url) != nil
        if stage.url != (isDecoded ? url : nil) { stage = (isDecoded ? url : nil, stage.order - 1) }
        return isDecoded
    }

    /// Two Panels on Apple TV (John, 2026-12-23): the pair being read in the
    /// middle, the strip beside it whole and faded next to it. Each strip is
    /// one view that moves between its place on the page and here, so a
    /// step, a zoom out or a pan is one continuous move. A page left behind
    /// fades out over the next one.
    private func komaStage(size: CGSize) -> some View {
        let isShown = !sideBySide && session.edge == nil && stage.url != nil && stage.url == komaPageURL && onKomaPage
        return ZStack {
            Color.clear.allowsHitTesting(false)
            if isShown { komaStageView(size: size) }
        }
        .animation(reduceMotion || session.isHoldFlipping ? nil : .easeOut(duration: 0.25), value: isShown ? stage.url : nil)
    }

    @ViewBuilder
    private func komaStageView(size: CGSize) -> some View {
        if let spread = session.currentSpread, case .single(let page) = spread,
           let views = komaViews(spread) {
            let color = settings.background.resolved(appIsDark: colorScheme == .dark).color(appIsDark: colorScheme == .dark)
            KomaStage(session: session, page: page, strips: komaStrips(spread, views),
                      isSettled: komaIndex.map { views.indices.contains($0) && views[$0] != .zero } ?? false,
                      images: images(for: size), scale: displayScale, background: color)
                .id(stage.order)
                .zIndex(stage.order)
                // Fades in only when a pair was zoomed to before its strips were decoded.
                .transition(.asymmetric(insertion: komaIndex == nil ? .identity : .opacity, removal: .opacity))
        }
    }

    /// Where each strip is drawn (`KomaStage`).
    private func komaStrips(_ spread: Spread, _ views: [CropInsets]) -> [KomaStage.Strip] {
        let canvas = spreadLayout(spread, in: container).canvas
        guard let frame = canvas.frames.first else { return [] }
        let crops = KomaZoom.wholeStrips(views).filter { $0 != .zero }
        let drawn = viewport.transform(canvas: canvas.content, screen: screen).rounded(scale: Double(displayScale))
        let z = CGFloat(drawn.zoom)
        // Each strip's size at fit, and where it lies on the page as zoomed.
        let onPage = KomaZoom.regions(crops, frame: frame, origin: canvas.contentOrigin).enumerated().map { i, r in
            let home = CGRect(x: CGFloat(r.x) * z - CGFloat(drawn.x) + komaShift.width,
                              y: CGFloat(r.y) * z - CGFloat(drawn.y) + komaShift.height, width: r.width * z, height: r.height * z)
            return KomaStage.Strip(id: i, crop: crops[i], size: CGSize(width: r.width, height: r.height), home: home,
                                   scale: z, x: home.minX, y: home.minY)
        }
        guard let komaIndex, views.indices.contains(komaIndex),
              let reading = KomaZoom.columns(views).firstIndex(where: { $0.contains(views[komaIndex]) }) else { return onPage }
        let pair = views[komaIndex], whole = crops[reading]
        // The strip beside it: whole, on its own side of the one in the middle.
        let bounds = komaBounds, half = onPage[reading].size.width * z / 2 + CGFloat(Space.l)
        return onPage.map { strip in
            var strip = strip
            if strip.id == reading {
                let height = 1 - whole.top - whole.bottom
                strip.lit = (pair.top - whole.top) / height...(1 - pair.bottom - whole.top) / height
            } else {
                let isLeft = strip.x < onPage[reading].x
                strip.scale = min(max(1, bounds.width / 2 - half) / strip.size.width, bounds.height / strip.size.height)
                strip.x = isLeft ? bounds.midX - half - strip.size.width * strip.scale : bounds.midX + half
                strip.y = bounds.midY - strip.size.height * strip.scale / 2
                strip.opacity = 0.22
            }
            return strip
        }
    }
    #endif

    /// The view nearest the middle of the screen. `staysInStrip`: in the
    /// strip last read, for a page that fits the screen's width (Apple TV),
    /// where the middle is between two strips and Down only moves along one.
    private func nearestKoma(_ regions: [ZoomRegion], staysInStrip: Bool = false) -> Int? {
        let o = viewport.offset(canvas: currentCanvas, screen: screen)
        let y = (o.y + screen.height / 2 - komaShift.height) / viewport.zoom
        let x = staysInStrip && regions.indices.contains(lastKoma) ? regions[lastKoma].midX
            : (o.x + screen.width / 2 - komaShift.width) / viewport.zoom
        return regions.indices.min {
            hypot(regions[$0].midX - x, regions[$0].midY - y) < hypot(regions[$1].midX - x, regions[$1].midY - y)
        }
    }

    /// A tap, key or swipe toward `direction`: the next or previous pair on
    /// this page. False past the first or last, and the page turns.
    private func stepKoma(_ direction: ScreenDirection) -> Bool {
        let forward = settings.direction.isForward(direction)
        // Every turn, so reading back from a page without panels lands on the last pair.
        arrivedForward = forward
        let regions = currentKomaRegions
        guard session.edge == nil, !regions.isEmpty else { return false }
        let from = komaIndex ?? (viewport.isZoomed
            ? nearestKoma(regions, staysInStrip: currentCanvas.width * viewport.zoom <= screen.width)
            : nil)
        // Zoomed out to the whole page: forward starts at the first pair.
        guard let from else {
            if forward { showKoma(0) }
            return forward
        }
        guard case .region(let i) = HalfPageZoom.step(down: forward, from: from, count: regions.count) else {
            return false
        }
        showKoma(i)
        return true
    }

    /// After a pan or pinch: settles on a pair it's near, else stays put.
    private func snapKoma() {
        let regions = currentKomaRegions
        guard !regions.isEmpty else { return }
        if let i = KomaZoom.snapIndex(viewport, regions: regions, canvas: currentCanvas, screen: screen) {
            showKoma(i)
        } else {
            komaIndex = nil
        }
    }

    /// A pan on a 4-koma page ended. One sideways like a page swipe steps
    /// to the next pair (or page); otherwise it settles. False on a page
    /// that isn't 4-koma.
    private func settleKoma(dx: Double, dy: Double, velocity: Double) -> Bool {
        let regions = currentKomaRegions
        guard !regions.isEmpty else { return false }
        // Settled on a pair, a swipe's length steps; moved off it by hand
        // (free zoom), only a flick does, so a slow drag still pans.
        if abs(dx) > abs(dy), let side = PageSwipe.release(offset: komaIndex == nil ? 0 : dx, dx: dx, velocity: velocity,
                                                           width: Double(container.width)) {
            if !stepKoma(side) { turn(side) }
            return true
        }
        snapKoma()
        return true
    }

    /// Where the settled pair is on screen, while nothing moves: the rest
    /// of the page is dimmed around it.
    /// (Apple TV: `KomaStage`.)
    private var komaDimHole: CGRect? {
        guard let komaIndex, dragStart == nil, session.edge == nil, !sideBySide else { return nil }
        #if os(iOS)
        guard pinchDrawn == nil, swipeOffset == 0 else { return nil }
        #endif
        let regions = currentKomaRegions
        guard regions.indices.contains(komaIndex) else { return nil }
        let r = regions[komaIndex], z = viewport.zoom
        let o = viewport.offset(canvas: currentCanvas, screen: screen)
        return CGRect(x: r.x * z - o.x + komaShift.width, y: r.y * z - o.y + komaShift.height, width: r.width * z, height: r.height * z)
    }

    #if os(iOS)
    private func doubleTapZoom() {
        guard session.edge == nil, session.currentSpread != nil, !session.isMenuPresented,
              annotations?.inkTouchIsRecent != true else { return }
        setZoom(ReaderTouch.doubleTapTarget(currentZoom: viewport.zoom, zoomScale: settings.clampedZoomScale))
    }
    #endif

    // MARK: Preloading

    /// Loads ±2 spreads around the current one, nearest first, and records
    /// sizes as they arrive so later spreads pair correctly before they are
    /// shown. With Crop Borders on, margins are detected for those pages
    /// too, so a page's crop is known before it comes on screen.
    private func preload() {
        let target = targetPixels(container)
        guard session.loadState == .loaded, container != .zero else { return }
        // Pages on screen are loaded by their own views at full priority.
        let visible = Set(session.visiblePages)
        let indices = session.navigator.pagesToPreload(radius: 2).filter { !visible.contains($0) }
        let urls = indices.compactMap { session.page($0)?.url }
        let byURL = Dictionary(indices.compactMap { i in session.page(i).map { ($0.url, i) } },
                               uniquingKeysWith: { a, _ in a })
        // Drop preloads that fell out of the ±2 spread window.
        let wanted = Set(urls)
        pipeline.cancelPrefetch(Array(preloading.subtracting(wanted)))
        preloading = wanted
        for (url, task) in cropTasks where !wanted.contains(url) { task.cancel(); cropTasks[url] = nil }
        let chapterID = session.chapter.id
        let reader = session
        let onSize: @Sendable (URL, PageSize) -> Void = { url, size in
            Task { @MainActor in
                guard reader.chapter.id == chapterID, let index = byURL[url] else { return }
                reader.reportSize(size, forPage: index)
            }
        }
        // Split wide pages decode at twice the width (see
        // `PageImages.forHalves`), so preload them at that size.
        let split = Set(session.navigator.layout.spreads.compactMap { $0.half == nil ? nil : $0.first })
        let halfURLs = Set(indices.filter { split.contains($0) }.compactMap { session.page($0)?.url })
        let wholeURLs = urls.filter { !halfURLs.contains($0) }
        let whole = PageImages(pipeline: pipeline, server: reader.server, targetSize: target)
        let halves = whole.forHalves()
        pipeline.prefetch(wholeURLs, server: reader.server, targetSize: whole.targetSize, onPixelSize: onSize)
        if !halfURLs.isEmpty {
            pipeline.prefetch(Array(halfURLs), server: reader.server, targetSize: halves.targetSize,
                              onPixelSize: onSize)
        }
        let direction = settings.direction
        for url in urls where cropTasks[url] == nil {
            guard let index = byURL[url] else { continue }
            var needsMargins = reader.detectsMargins && reader.blankSides(ofPage: index) == nil
            let needsKoma = reader.detectsKoma && reader.komaPairs(ofPage: index) == nil
            if needsMargins, let hit = PageCropCache.shared.cached(url) {
                reader.reportMargins(hit, forPage: index)
                needsMargins = false
            }
            guard needsMargins || needsKoma else { continue }
            let images = halfURLs.contains(url) ? halves : whole
            cropTasks[url] = Task {
                defer { cropTasks[url] = nil }
                guard let page = try? await images.load(url), !Task.isCancelled else { return }
                if needsMargins {
                    let margins = await PageCropCache.shared.margins(for: url, image: page.cgImage)
                    guard reader.chapter.id == chapterID else { return }
                    reader.reportMargins(margins, forPage: index)
                }
                if needsKoma {
                    let pairs = await PageCropCache.shared.komaPairs(for: url, image: page.cgImage, direction: direction)
                    guard reader.chapter.id == chapterID else { return }
                    reader.reportKomaPairs(pairs, forPage: index, direction: direction)
                }
            }
        }
    }

    private struct PreloadKey: Hashable {
        var chapterID: String
        var spread: Spread?
        var count: Int
        var loaded: Bool
        var target: CGSize
        var crop: Bool
    }
}

/// Where page images come from: the shared pipeline, at screen size.
struct PageImages {
    let pipeline: any ImageLoading
    let server: MangaServer
    let targetSize: CGSize

    func cached(_ url: URL) -> LoadedImage? {
        pipeline.cachedImage(for: url, targetSize: targetSize, scaling: .fit)
    }

    /// The Mac: the page as decoded for the window's last size, until it's
    /// ready for the new one (One Page to Two Pages went blank).
    func standIn(_ url: URL) -> LoadedImage? {
        Platform.isMac ? pipeline.cachedImageAtAnySize(for: url) : nil
    }

    func load(_ url: URL) async throws -> LoadedImage {
        try await pipeline.load(url, server: server, targetSize: targetSize, scaling: .fit)
    }

    /// For wide pages split in two: each half fills the screen, so the
    /// whole image is decoded at twice the screen's width.
    func forHalves() -> PageImages {
        PageImages(pipeline: pipeline, server: server,
                   targetSize: CGSize(width: targetSize.width * 2, height: targetSize.height))
    }
}

/// A spread's pages in screen order with their crops and frames.
private struct SpreadLayoutInfo {
    var pages: [Int]
    var crops: [CropInsets]
    /// Which half shows, for a split wide page.
    var half: PageHalf?
    var canvas: SpreadCanvas
}

/// One spread, laid out with `SpreadGeometry` so both pages share a height
/// and touch with no seam, then zoomed and panned as one picture.
private struct SpreadView: View {
    let session: ReaderSession
    let layout: SpreadLayoutInfo
    let images: PageImages
    let viewport: PagedViewport
    /// Drawn instead of `viewport` while a pinch stretches it (iOS).
    var transform: ZoomTransform? = nil
    /// One of its pages is turning at the fold.
    var leaf: SpreadLeaf? = nil
    let container: CGSize
    let scale: CGFloat
    #if os(iOS)
    /// Draws the spread's ink, display only (a spread sliding in).
    var ink: ReaderAnnotations? = nil
    #else
    var ink: NoInk? = nil
    #endif

    var body: some View {
        let canvas = layout.canvas
        let screen = Extent(width: Double(container.width), height: Double(container.height))
        // Zoom and pan over the pages alone (no bars), centered on any axis
        // where they're smaller than the screen.
        let content = canvas.content
        let origin = canvas.contentOrigin
        let drawn = (transform ?? viewport.transform(canvas: content, screen: screen)).rounded(scale: Double(scale))
        let halves = layout.half != nil
        ZStack(alignment: .topLeading) {
            ForEach(0..<min(layout.pages.count, canvas.frames.count), id: \.self) { i in
                let frame = canvas.frames[i]
                let crop = layout.crops[i]
                PageImageView(session: session, index: layout.pages[i], images: halves ? images.forHalves() : images,
                              crop: crop, half: layout.half,
                              size: CGSize(width: frame.width, height: frame.height),
                              scale: scale)
                    .frame(width: frame.width, height: frame.height)
                    .modifier(LeafTurn(leaf: leaf, frame: frame, canvas: canvas))
                    .offset(x: frame.x - origin.x, y: frame.y - origin.y)
            }
        }
        .frame(width: content.width, height: content.height, alignment: .topLeading)
        .scaleEffect(drawn.zoom, anchor: .topLeading)
        .offset(x: -drawn.x, y: -drawn.y)
        .frame(width: container.width, height: container.height, alignment: .topLeading)
        .pictureAdjustments(session.shownPicture)
        .dimmedInDarkMode(session)
        #if os(iOS)
        // After the picture controls, so only Night (Invert) touches the ink.
        .overlay {
            if let ink {
                SpreadInkOverlay(annotations: ink,
                                 pages: layout.inkPages(viewport: viewport, transform: transform,
                                                        container: container, scale: scale, session: session),
                                 acceptsInput: false, revision: ink.revision, isAnnotating: false)
                    .inkFollowsNight(session.shownPicture)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        #endif
    }
}

/// Swings the turning page of a spread around the fold (`SpreadLeaf`).
private struct LeafTurn: ViewModifier {
    let leaf: SpreadLeaf?
    let frame: PageFrame
    let canvas: SpreadCanvas

    func body(content: Content) -> some View {
        // Only spreads on a fold: no 3D layer under any other page.
        if canvas.meetsAtMiddle { swung(content) } else { content }
    }

    private func swung(_ content: Content) -> some View {
        let fold = canvas.size.width / 2
        let turns = leaf?.turns(frame, width: canvas.size.width) ?? false
        return content
            .rotation3DEffect(.degrees(turns ? leaf?.degrees ?? 0 : 0), axis: (x: 0, y: 1, z: 0),
                              anchor: UnitPoint(x: (fold - frame.x) / max(1, frame.width), y: 0.5), perspective: 0.4)
            .opacity(turns && leaf?.degrees == nil ? 0 : 1)
    }
}

/// tvOS has no ink.
struct NoInk {}

#if os(iOS)
extension SpreadLayoutInfo {
    /// Where each page of the spread is on screen under this zoom and pan,
    /// and how its ink canvas sits over it (`SpreadInkOverlay`). Matches
    /// `SpreadView`: page frames offset into the content, scaled about the
    /// top-left, then moved by the pan.
    @MainActor
    func inkPages(viewport: PagedViewport, transform: ZoomTransform? = nil, container: CGSize, scale: CGFloat,
                  session: ReaderSession) -> [InkPage] {
        let screen = Extent(width: Double(container.width), height: Double(container.height))
        let content = canvas.content
        let origin = canvas.contentOrigin
        let drawn = (transform ?? viewport.transform(canvas: content, screen: screen)).rounded(scale: Double(scale))
        let offset = (x: drawn.x, y: drawn.y)
        let zoom = drawn.zoom
        let count = min(pages.count, canvas.frames.count, crops.count)
        var result: [InkPage] = []
        for i in 0..<count {
            let frame = canvas.frames[i]
            let x: Double = (frame.x - origin.x) * zoom - offset.x
            let y: Double = (frame.y - origin.y) * zoom - offset.y
            let size = Extent(width: frame.width * zoom, height: frame.height * zoom)
            let rect = CGRect(x: x, y: y, width: size.width, height: size.height)
            let placement = InkPlacement(frame: size, crop: crops[i], half: half)
            result.append(InkPage(page: pages[i], rect: rect, placement: placement,
                                  pageSize: session.size(ofPage: pages[i])))
        }
        return result
    }
}
#endif

/// A single page image. Drawn to exactly the frame it's given (no aspect
/// fit), because the frame already has the page's (cropped) aspect ratio;
/// this keeps the two halves of a spread flush. A cropped page is drawn
/// larger than its frame and clipped, so only the margins are cut.
private struct PageImageView: View {
    let session: ReaderSession
    let index: Int
    let images: PageImages
    /// Margins trimmed from what this view shows (for a split page, from
    /// its half, as fractions of the half).
    let crop: CropInsets
    /// Which half shows, for a split wide page.
    var half: PageHalf? = nil
    /// The size this view is laid out at.
    let size: CGSize
    let scale: CGFloat

    @State private var loaded: LoadedImage?
    /// `loaded` was decoded for another size (`PageImages.standIn`).
    @State private var isStandIn: Bool
    @State private var processed: CGImage?
    #if os(iOS)
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    #endif

    init(session: ReaderSession, index: Int, images: PageImages, crop: CropInsets,
         half: PageHalf? = nil, size: CGSize, scale: CGFloat) {
        self.session = session
        self.index = index
        self.images = images
        self.crop = crop
        self.half = half
        self.size = size
        self.scale = scale
        // A preloaded page shows on the turn's first frame, with no spinner
        // frame while `load()` finds it in the cache (John, 2026-11-29:
        // taps felt late). With Crop Borders, only once its margins are
        // known, so it never appears uncropped and then jumps.
        let ready = !session.settings.cropBorders || session.crop(ofPage: index) != nil
        let url = ready ? session.page(index)?.url : nil
        let exact = url.flatMap(images.cached)
        let standIn = exact == nil ? url.flatMap(images.standIn) : nil
        _loaded = State(initialValue: exact ?? standIn)
        _isStandIn = State(initialValue: standIn != nil)
    }

    private var failure: String? { loaded == nil ? session.pageFailures[index] : nil }

    /// Label, value ("failed", "loading") and hint for VoiceOver. UI tests
    /// also read "loaded" or "cropped", with ", adjusted" when picture
    /// controls change the page.
    private var accessibilityText: (label: String, value: String, hint: String) {
        let name = half.map { "Page \(index + 1), \($0.rawValue) half" } ?? "Page \(index + 1)"
        if loaded != nil {
            guard UITestingSeed.isUITesting else { return (name, "", "") }
            let adjusted = session.shownPicture.onThisDevice.isDefault ? "" : ", adjusted"
            return (name, (crop.isZero ? "loaded" : "cropped") + adjusted, "")
        }
        if failure != nil { return ("Page \(index + 1) didn't load", "failed", Platform.retryHint) }
        return (name, "loading", "")
    }

    var body: some View {
        // The image is an overlay, so its larger (uncropped, or whole
        // page for a split half) size never changes the page's layout or
        // accessibility frame.
        Rectangle()
            .fill(.clear)
            .frame(width: size.width, height: size.height)
            .accessibilityElement()
            .accessibilityLabel(accessibilityText.label)
            .accessibilityValue(accessibilityText.value)
            .accessibilityHint(accessibilityText.hint)
            .accessibilityIdentifier(half.map { "reader.page.\(index).\($0.rawValue)" } ?? "reader.page.\(index)")
            .pageTurnActions(session)
            // On touch screens a failed page's Try Again is a real button,
            // so VoiceOver reaches it; otherwise the page element speaks.
            .overlay(alignment: .topLeading) { content.accessibilityHidden(failure == nil || Platform.isTV) }
            #if os(iOS)
            .overlay(alignment: .topLeading) {
                if let lookupPage {
                    LookupPageOverlay(lookup: session.lookup, page: lookupPage, size: size, crop: crop, half: half)
                }
            }
            // Keeps the page's picture for a hold; nothing is read until a
            // finger holds the page (VoiceOver reads it whole for its elements).
            .task(id: LookupKey(page: lookupPage, loaded: loaded != nil && !isStandIn, voiceOver: voiceOver)) {
                guard let lookupPage, let loaded, !isStandIn, session.settings.lookUp else { return }
                session.lookup.register(page: lookupPage, source: .image(loaded.cgImage))
                if voiceOver { await session.lookup.recognizeForVoiceOver(page: lookupPage) }
            }
            #endif
            .clipped()
            .task(id: LoadKey(url: session.page(index)?.url, target: images.targetSize,
                              crop: session.settings.cropBorders,
                              retry: session.pageRetryTokens[index] ?? 0)) { await load() }
            .task(id: ProcessKey(decoded: loaded?.decodedSize, isStandIn: isStandIn, picture: session.shownPicture, pixels: framePixels)) {
                await process()
            }
    }

    #if os(iOS)
    /// The page's identity unless Hold Text to Look Up is off; nil then, and
    /// nothing of Look Up runs: no picture kept, no hold on text.
    /// A PDF's pages are placed for text selection with Look Up off too (`PDFTextSelection`).
    private var lookupPage: String? {
        guard !session.isTutorial, session.settings.lookUp || session.chapter.format == .pdf, let id = session.page(index)?.url.absoluteString else { return nil }
        return id
    }

    private struct LookupKey: Hashable {
        var page: String?
        var loaded: Bool
        var voiceOver: Bool
    }
    #endif

    /// The size of what this view shows before cropping (the half, for a
    /// split page).
    private var uncropped: CGSize {
        CGSize(width: size.width / crop.visibleWidth, height: size.height / crop.visibleHeight)
    }

    /// The whole page image as drawn: twice the half's width for a split page.
    private var imageSize: CGSize {
        CGSize(width: uncropped.width * (half == nil ? 1 : 2), height: uncropped.height)
    }

    /// The device pixels the drawn image covers, for Lanczos upscaling.
    private var framePixels: CGSize {
        CGSize(width: (imageSize.width * scale).rounded(), height: (imageSize.height * scale).rounded())
    }

    @ViewBuilder
    private var content: some View {
        if loaded != nil {
            let x = -crop.left * uncropped.width - (half == .right ? uncropped.width : 0)
            pageImage
                .frame(width: imageSize.width, height: imageSize.height)
                .offset(x: x, y: -crop.top * uncropped.height)
        } else if let failure {
            PageFailureCard(page: index + 1, message: failure) { session.retryPage(index) }
                .frame(width: size.width, height: size.height)
        } else {
            ProgressView()
                .frame(width: size.width, height: size.height)
        }
    }

    @ViewBuilder
    private var pageImage: some View {
        if let processed {
            Image(decorative: processed, scale: 1)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
        } else if let loaded {
            Image(uiImage: loaded.image)
                .resizable()
                .interpolation(.high)
                .antialiased(true)
        }
    }

    private struct LoadKey: Hashable {
        var url: URL?
        var target: CGSize
        var crop: Bool
        var retry: Int
    }

    private struct ProcessKey: Hashable {
        /// Loaded again larger, it's processed again.
        var decoded: PageSize?
        var isStandIn: Bool
        var picture: PictureSettings
        var pixels: CGSize
    }

    /// Sharpening and Lanczos upscaling (picture controls). Shows the
    /// plain image until the processed one is ready.
    private func process() async {
        guard let loaded, !isStandIn, let url = session.page(index)?.url,
              let request = PictureProcessor.request(for: url, image: loaded.cgImage,
                                                     picture: session.shownPicture,
                                                     framePixels: framePixels) else {
            processed = nil
            return
        }
        if let hit = PictureProcessor.shared.cached(request) {
            processed = hit
            return
        }
        let result = await PictureProcessor.shared.process(loaded.cgImage, request)
        guard !Task.isCancelled else { return }
        processed = result
    }

    private func load() async {
        guard let url = session.page(index)?.url else { return }
        if let hit = images.cached(url) {
            session.reportSize(hit.pixelSize, forPage: index)
            await detectCrop(url, hit)
            loaded = hit
            isStandIn = false
            session.reportPageLoaded(index)
            return
        }
        // A series' first 4-koma page was decoded screen size before its
        // panels were found: decode it again, sharp enough to zoom.
        var needsDetail = session.detectsKoma && session.komaPairs(ofPage: index)?.isEmpty == false
        // The Mac: the window has grown. Once its edge rests; the old picture stays until then.
        if Platform.isMac, let loaded, !isStandIn, !needsDetail,
           loaded.decodedSize.width < images.targetSize.width, loaded.decodedSize.height < images.targetSize.height {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            needsDetail = true
        }
        if let loaded, !isStandIn, !needsDetail || loaded.decodedSize.width >= loaded.pixelSize.width {
            // Already showing (e.g. Crop Borders was just turned on and the
            // decode size changed): keep the image and only find margins.
            // Preloading skips on-screen pages, so this is where they're found.
            await detectCrop(url, loaded)
            return
        }
        do {
            let page = try await images.load(url)
            session.reportSize(page.pixelSize, forPage: index)
            // Find the margins before showing the page, so it appears
            // already cropped instead of jumping.
            await detectCrop(url, page)
            loaded = page
            isStandIn = false
            session.reportPageLoaded(index)
        } catch is CancellationError {
        } catch {
            guard !Task.isCancelled else { return }
            // The failure card shows only in place of a picture.
            if isStandIn { (loaded, isStandIn) = (nil, false) }
            session.reportPageFailure(PageLoadFailure.message(for: error), forPage: index)
        }
    }

    /// Finds the page's margins. With Crop Borders on the page waits for
    /// them; otherwise (only the swipe's blank sides need them) it doesn't.
    private func detectCrop(_ url: URL, _ page: LoadedImage) async {
        let session = session, index = index
        if session.detectsKoma, session.komaPairs(ofPage: index) == nil {
            // Before the page shows, so a 4-koma page opens on its first
            // panels instead of whole.
            let direction = session.settings.direction, chapterID = session.chapter.id
            let pairs = await PageCropCache.shared.komaPairs(for: url, image: page.cgImage, direction: direction)
            // Another chapter opened meanwhile: this page number is now its page.
            if session.chapter.id == chapterID { session.reportKomaPairs(pairs, forPage: index, direction: direction) }
        }
        guard session.detectsMargins, session.blankSides(ofPage: index) == nil else { return }
        let find = Task {
            session.reportMargins(await PageCropCache.shared.margins(for: url, image: page.cgImage), forPage: index)
        }
        if session.settings.cropBorders { await find.value }
    }
}

/// Shown in place of a page that didn't load after automatic retries, with
/// one way to retry: the Try Again pill (John 2026-12-05: no "Tap to retry"
/// line, no tap anywhere). On Apple TV the reader keeps focus (left/right
/// still turn pages), so the pill is drawn as the focused control and
/// Select presses it; on touch screens it's a real button.
struct PageFailureCard: View {
    let page: Int
    let message: String
    var retry: () -> Void = {}

    var body: some View {
        VStack(spacing: 16) {
            Image(panelName: "exclamationmark.triangle")
                .font(AppFont.ui(.title2))
                .foregroundStyle(.secondary)
            Text("Page \(page) didn't load")
                .font(AppFont.ui(.headline))
            Text(message)
                .font(AppFont.ui(.callout))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .fullTextWraps(3)
                .fullTextMenu(message)
            #if os(tvOS)
            pill
                // Select presses it, so VoiceOver calls it a button.
                .accessibilityAddTraits(.isButton)
            #else
            Button(action: retry) { pill }
                .buttonStyle(.plain)
                .contentShape(Capsule())
                .accessibilityIdentifier("reader.page.retry")
            #endif
        }
        .foregroundStyle(.white)
        .minimumScaleFactor(platformValue(tv: 1, touch: 0.6)) // Apple TV text never shrinks below its size (DESIGN_GUIDE §4)
        .padding(32)
        .background(Color(white: 0.12).opacity(0.92), in: RoundedRectangle(cornerRadius: Radius.card))
        .padding(16)
        .frame(maxWidth: 640)
    }

    private var pill: some View {
        Text("Try Again")
            .font(AppFont.ui(.headline))
            .foregroundStyle(.black)
            .padding(.horizontal, 36)
            .padding(.vertical, 10)
            .background(.white, in: Capsule())
    }
}

/// Apple TV Side by Side (experimental): a strip's pairs, each two panels
/// stacked, as columns in reading order, as big as the screen allows.
private struct KomaSideBySide: View {
    let session: ReaderSession
    let page: Int
    let pairs: [CropInsets]
    let pageSize: CGSize
    let images: PageImages
    let scale: CGFloat
    let bounds: CGRect
    let background: Color

    var body: some View {
        let ordered = session.settings.direction == .rightToLeft ? pairs.reversed() : pairs
        let sizes = ordered.map { CGSize(width: pageSize.width * (1 - $0.left - $0.right),
                                         height: pageSize.height * (1 - $0.top - $0.bottom)) }
        let gap = CGFloat(Space.l)
        let z = min((bounds.width - gap * CGFloat(sizes.count - 1)) / max(1, sizes.map(\.width).reduce(0, +)),
                    bounds.height / max(1, sizes.map(\.height).max() ?? 1))
        HStack(alignment: .top, spacing: gap) {
            ForEach(ordered.indices, id: \.self) { i in
                let size = CGSize(width: sizes[i].width * z, height: sizes[i].height * z)
                PageImageView(session: session, index: page, images: images, crop: ordered[i], size: size, scale: scale)
                    .frame(width: size.width, height: size.height)
                    .clipped()
            }
        }
        .pictureAdjustments(session.settings.picture)
        .dimmedInDarkMode(session)
        .position(x: bounds.midX, y: bounds.midY)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(background)
        .allowsHitTesting(false)
    }
}

#if os(tvOS)
/// A 4-koma page's strips, each drawn on its own over the page
/// (`PagedReaderView.komaStage`). While no pair is settled they lie exactly
/// on the page and nothing else shows.
private struct KomaStage: View {
    struct Strip: Identifiable {
        let id: Int
        let crop: CropInsets
        /// Its size on the page at fit, where the page draws it on screen,
        /// and how it's drawn here.
        let size: CGSize
        let home: CGRect
        var scale: CGFloat
        var x: CGFloat
        var y: CGFloat
        /// The part being read, down the strip (0 to 1); the rest is faded.
        var lit: ClosedRange<Double> = 0...1
        var opacity: Double = 1
    }

    let session: ReaderSession
    let page: Int
    let strips: [Strip]
    let isSettled: Bool
    let images: PageImages
    let scale: CGFloat
    let background: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(strips) { strip in
                PageImageView(session: session, index: page, images: images, crop: strip.crop, size: strip.size, scale: scale)
                    .frame(width: strip.size.width, height: strip.size.height)
                    .mask {
                        VStack(spacing: 0) {
                            Color.black.opacity(0.15).frame(height: max(0, strip.size.height * CGFloat(strip.lit.lowerBound)))
                            Color.black
                            Color.black.opacity(0.15).frame(height: max(0, strip.size.height * CGFloat(1 - strip.lit.upperBound)))
                        }
                    }
                    .opacity(strip.opacity)
                    .scaleEffect(strip.scale, anchor: .topLeading)
                    .offset(x: strip.x, y: strip.y)
            }
        }
        .pictureAdjustments(session.shownPicture)
        .dimmedInDarkMode(session)
        .background(alignment: .topLeading) {
            // The page's own strips are covered from the first frame, so a
            // strip never shows twice while it moves. A point smaller, so no
            // edge shows around a strip at rest. The paper around them goes
            // before they get far and comes back once they're home, so the
            // place they leave doesn't stand out on it.
            ZStack(alignment: .topLeading) {
                ForEach(strips) { strip in
                    background
                        .frame(width: max(0, strip.home.width - 2), height: max(0, strip.home.height - 2))
                        .offset(x: strip.home.minX + 1, y: strip.home.minY + 1)
                }
                background.opacity(isSettled ? 1 : 0)
                    .transaction(value: isSettled) {
                        if $0.animation != nil { $0.animation = isSettled ? .easeOut(duration: 0.12) : .easeIn(duration: 0.2).delay(0.3) }
                    }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
#endif

/// The page faded around a 4-koma pair, so its panels stand out. The clear
/// part moves with the page as it steps.
private struct KomaDim: View, Animatable {
    var hole: CGRect
    let color: Color

    var animatableData: CGRect.AnimatableData {
        get { hole.animatableData }
        set { hole.animatableData = newValue }
    }

    var body: some View {
        Canvas { context, size in
            var path = Path(CGRect(origin: .zero, size: size))
            path.addRect(hole)
            context.fill(path, with: .color(color.opacity(0.85)), style: FillStyle(eoFill: true))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Small "12–13 / 40 · 6 min left" indicator at the bottom of the screen.
private struct PageIndicator: View {
    let session: ReaderSession
    let viewport: PagedViewport
    /// The page number shows only with the HUD (a tap); the zoom badge
    /// shows whenever the page is zoomed.
    var showsPage = true
    /// Half Page zoom: the map of halves that replaces the magnification.
    var half: HalfCue? = nil
    /// The screen's leading safe area, for the 4-koma map in the corner.
    var leadingInset: CGFloat = 0
    @Environment(\.readerBarsAreUp) private var barsAreUp

    /// 4-koma, controls hidden: only the map, in the bottom-left corner
    /// (John, 2026-12-20); with the page number it stays out of the way.
    private var komaCorner: Bool { half?.isKoma == true && !showsPage }

    @ViewBuilder var body: some View {
        // The 4-koma map shows only with the controls hidden.
        if !(barsAreUp && half?.isKoma == true) { indicator }
    }

    private var indicator: some View {
        VStack {
            Spacer()
            HStack(spacing: 12) {
                if let half {
                    if !half.isKoma || !showsPage { HalfCueBadge(cue: half) }
                } else if viewport.isZoomed {
                    Label(ReaderMenuOptions.zoomLabel(viewport.zoom), panelImage: "plus.magnifyingglass")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Zoomed \(ReaderMenuOptions.zoomLabel(viewport.zoom))")
                        .accessibilityIdentifier("reader.zoom")
                }
                if showsPage {
                    HStack(spacing: 0) {
                        Text(text)
                            .accessibilityIdentifier("reader.pageIndicator")
                            .accessibilityLabel(text)
                            // Read by UI tests: zoom and pan position.
                            .accessibilityValue(UITestingSeed.isUITesting
                                ? String(format: "zoom %.2f x %.2f y %.2f", viewport.zoom, viewport.x, viewport.y) : "")
                        ReaderTimeLeft(session: session)
                    }
                }
            }
            .textStyle(.caption)
            .monospacedDigit()
            .padding(.horizontal, komaCorner ? 10 : 16)
            .padding(.vertical, 6)
            .infoPlate(in: Capsule())
            .padding(.bottom, barsAreUp ? ReaderPill.abovePageBar : ReaderPill.bottomInset)
            .padding(.leading, komaCorner ? ReaderPill.bottomInset + leadingInset : 0)
            .frame(maxWidth: .infinity, alignment: komaCorner ? .leading : .center)
        }
    }

    private var text: String {
        let total = session.pageCount
        if let edge = session.edge {
            return edge == .end ? "End of chapter" : "Start of chapter"
        }
        let pages = session.visiblePages.map { $0 + 1 }
        guard let first = pages.first else { return "" }
        if let half = session.currentSpread?.half {
            return "\(first) / \(total) · \(half == .left ? "Left" : "Right") half"
        }
        if let last = pages.last, last != first { return "\(first)–\(last) / \(total)" }
        return "\(first) / \(total)"
    }
}

/// Half Page zoom: the spread's halves and the one on screen.
struct HalfCue: Equatable {
    var regions: [ZoomRegion]
    var index: Int
    /// The spread's content size, which the regions are laid out in.
    var content: Extent
    /// 4-koma (iPhone, iPad): the page's panels, one column per strip
    /// left to right, filled where the view is; the map alone, no count.
    var komaCells: [[Bool]]? = nil
    var isKoma: Bool { komaCells != nil }
}

/// The zoom badge in Half Page zoom: a small map of the spread, one cell
/// per half (top and bottom of each page), the one on screen filled, then
/// "2 of 4". Drawn from the real page shapes, so a single page is a tall
/// pair of cells and a two-page spread a 2 × 2 grid.
private struct HalfCueBadge: View {
    let cue: HalfCue
    /// Map height: the caption's cap height, so it sits on the text's line.
    @ScaledMetric(relativeTo: .caption) private var mapHeight: CGFloat = Platform.isTV ? 24 : 14

    var body: some View {
        HStack(spacing: Platform.isTV ? 10 : 6) {
            HalfMap(cue: cue)
                .frame(width: mapWidth, height: mapHeight)
            if !cue.isKoma { Text("\(cue.index + 1) of \(cue.regions.count)") }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(cue.isKoma ? "Panels" : "Zoomed to half a page"), \(cue.index + 1) of \(cue.regions.count)")
        .accessibilityValue("half \(cue.index + 1) of \(cue.regions.count)")
        .accessibilityIdentifier("reader.zoom")
    }

    private var mapWidth: CGFloat {
        if let columns = cue.komaCells?.count { return (mapHeight * 0.5 * CGFloat(max(1, columns))).rounded() }
        guard cue.content.height > 0 else { return mapHeight }
        return (mapHeight * CGFloat(cue.content.width / cue.content.height)).rounded()
    }
}

private struct HalfMap: View {
    let cue: HalfCue

    var body: some View {
        Canvas { context, size in
            let sx = size.width / CGFloat(max(1, cue.content.width))
            let sy = size.height / CGFloat(max(1, cue.content.height))
            // Separate tiles with an even gap between them and at the
            // edges, so every cell (filled or outlined) is the same size.
            let line: CGFloat = Platform.isTV ? 2 : 1
            // 4-koma cells are small: four to a column.
            let gap: CGFloat = Platform.isTV ? 3 : cue.isKoma ? 1 : 2
            // 4-koma: a grid of the page's panels; halves: the real shapes.
            let tiles: [(CGRect, Bool)] = cue.komaCells.map { columns in
                let w = size.width / CGFloat(columns.count)
                return columns.enumerated().flatMap { c, cells in
                    let h = size.height / CGFloat(max(1, cells.count))
                    return cells.enumerated().map { (CGRect(x: CGFloat(c) * w, y: CGFloat($0) * h, width: w, height: h), $1) }
                }
            } ?? cue.regions.enumerated().map { i, r in
                (CGRect(x: CGFloat(r.x) * sx, y: CGFloat(r.y) * sy,
                        width: CGFloat(r.width) * sx, height: CGFloat(r.height) * sy), i == cue.index)
            }
            for (rect, filled) in tiles {
                let cell = rect.insetBy(dx: gap / 2, dy: gap / 2)
                let shape = Path(roundedRect: cell, cornerRadius: line * 1.5)
                if filled {
                    context.fill(shape, with: .foreground)
                } else if cue.isKoma {
                    // Too flat for an outline: its lines would fill the
                    // cell, and every panel looked like the one on screen.
                    var dim = context
                    dim.opacity = 0.3
                    dim.fill(shape, with: .foreground)
                } else {
                    context.stroke(Path(roundedRect: cell.insetBy(dx: line / 2, dy: line / 2),
                                        cornerRadius: line), with: .foreground, lineWidth: line)
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Apple TV: shown between chapters. Names where the next press goes.
/// (iPhone and iPad use `ReaderChapterCard`.)
struct ChapterTransitionCard: View {
    let session: ReaderSession
    let edge: ChapterEdge

    #if os(tvOS)
    private static let inset: CGFloat = 80
    private static let margin: CGFloat = 120
    /// The 。 ring at TV distance: the iPhone's 40 pt, scaled as the TV's
    /// type is (about 1.6 times).
    private static let ringDiameter: CGFloat = 64
    #else
    private static let inset: CGFloat = Space.xxl
    private static let margin: CGFloat = Space.xl
    #endif

    var body: some View {
        let other = session.chapter(across: edge)
        let forwardKey = session.settings.direction == .rightToLeft ? "left" : "right"
        let backKey = session.settings.direction == .rightToLeft ? "right" : "left"
        // Where a list moves on after its number of chapters, before the
        // series' last one: Select keeps reading this series instead.
        let keep = edge == .end ? session.keepReadingChapter : nil
        // After a series' last chapter (or the list's number of chapters)
        // in a list's Start Reading.
        let nextSeries = edge == .end ? session.upNextSeries : nil
        VStack(spacing: 28) {
            #if os(tvOS)
            // Apple TV: the same 。 ring and motion as the iPhone and iPad
            // card at the end of a chapter (dots), or ticks after the last
            // one (John, 2026-12-13). No haptic on a TV.
            if edge == .end {
                CompletionRing(kind: other == nil ? .series : .chapter,
                               diameter: Self.ringDiameter,
                               isActive: session.edge == .end)
            }
            #endif
            Text(edge == .end ? "Finished" : "Current")
                .font(AppFont.ui(.headline))
                .foregroundStyle(.secondary)
            Text(session.chapter.title)
                .font(AppFont.ui(.title2))
                .fullTextWraps(2)
                .fullTextMenu(session.chapter.title)
            Divider().frame(maxWidth: 400)
            if let nextSeries {
                Text("Next Series")
                    .font(AppFont.ui(.headline))
                    .foregroundStyle(.secondary)
                Text(nextSeries.title)
                    .font(AppFont.ui(.title2))
                    .fullTextWraps(2)
                    .fullTextMenu(nextSeries.title)
                    .accessibilityIdentifier("reader.transition.target")
                Text("Press \(forwardKey) again to continue")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
                if let keep, Platform.isTV {
                    Text("Press Select to keep reading \(keep.title)")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("reader.transition.keepReading")
                }
            } else if let other {
                Text(edge == .end ? "Next" : "Previous")
                    .font(AppFont.ui(.headline))
                    .foregroundStyle(.secondary)
                Text(other.title)
                    .font(AppFont.ui(.title2))
                    .fullTextWraps(2)
                    .fullTextMenu(other.title)
                    .accessibilityIdentifier("reader.transition.target")
                // Leaving (or coming back to) the picked release.
                if edge == .end, let note = session.releaseNote {
                    Label(note, panelImage: "person.2")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.tint)
                        .accessibilityIdentifier("reader.transition.release")
                }
                Text("Press \(edge == .end ? forwardKey : backKey) again to continue")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
            } else {
                Text(edge == .end ? "No more chapters" : "This is the first chapter")
                    .font(AppFont.ui(.title3))
                    .accessibilityIdentifier("reader.transition.none")
                Text(Platform.isTV ? "Press Menu to close the reader"
                     : Platform.isMac ? "Close the window to leave the reader" : "Tap Close at the top to leave the reader")
                    .font(AppFont.ui(.callout))
                    .foregroundStyle(.secondary)
            }
        }
        .multilineTextAlignment(.center)
        // On iPhone the TV's 80 pt padding and 400 pt rule made the card
        // about 560 pt wide on a 402 pt screen: cut off at rest, and
        // overlapping the page beside it during a swipe (CI, 2026-12-05).
        .padding(Self.inset)
        .frame(maxWidth: 1240)
        .foregroundStyle(.white)
        .background(Color(white: 0.12), in: RoundedRectangle(cornerRadius: Radius.panel))
        .padding(.horizontal, Self.margin)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.transition")
    }
}

#if os(iOS)
/// The Menu cells of the 3 × 3 tap-zone grid.
private struct DoubleTapArea: Shape {
    var cells: [(row: Int, col: Int)]

    func path(in rect: CGRect) -> Path {
        let w = rect.width / 3, h = rect.height / 3
        var area = Path()
        for cell in cells {
            area.addRect(CGRect(x: rect.minX + CGFloat(cell.col) * w, y: rect.minY + CGFloat(cell.row) * h, width: w, height: h))
        }
        return area
    }
}
#endif
