import UIKit
import SwiftUI
import MangaCore

/// Runs the webtoon strip: lays out chapters as one continuous column with
/// `WebtoonLayout` (whole device pixels, so pages join with no seam), keeps
/// only the views near the screen alive, loads the next and previous
/// chapters into the strip as the reader nears either end, and reports the
/// reading position to the session.
///
/// Positions are kept as a `WebtoonAnchor` across every re-layout, so when
/// a page's real height arrives or a chapter is added or dropped above, what
/// is on screen stays exactly where it was.
@MainActor
final class WebtoonStripController: NSObject, UIScrollViewDelegate, WebtoonInputTarget {
    let container = WebtoonContainerView()
    private var scrollView: WebtoonScrollView { container.scrollView }
    private let session: ReaderSession
    private let loader: WebtoonImageLoader
    private let driver = WebtoonScrollDriver()
    /// Frame-rate meter (Settings > Diagnostics), nil when off.
    private let meter: FrameMeter?

    private(set) var strip = WebtoonStrip()
    private(set) var layout = WebtoonLayout(segments: [], columnPixels: 0, breakHeight: 0)
    /// The chapter the session is on, as far as the strip knows.
    private var currentChapterID: String?
    private var settings: ReaderSettings
    private var scale: CGFloat = 1
    /// The offset at the last scroll, for Webtoon Distance; nil after a
    /// move that isn't reading.
    private var lastScrollY: CGFloat?
    private var viewport: CGSize = .zero
    private var columnX = 0
    /// The half the strip was last laid out on (`FoldLine.bentStripHalf`).
    private var bentHalf: HorizontalEdge?
    /// Page to put at the top once the strip has a size.
    private var pendingScroll: (segment: String, page: Int)?
    private var handledJumpID: UUID?
    private var relayoutScheduled = false
    /// Bumped by every re-layout; part of `VisibleKey`.
    private var layoutGeneration = 0
    /// What the last full visible-views pass was for. Scrolling calls
    /// `updateVisible` every frame (120 a second on ProMotion), and most
    /// frames show the same pages, so those skip straight to the position.
    private var lastVisibleKey: VisibleKey?
    /// The page the reading position was last on, for the frame meter's
    /// page-change count.
    private var lastPosition: (segment: String, page: Int)?

    private struct VisibleKey: Equatable {
        var visible: Range<Int>
        var prefetch: Range<Int>
        var generation: Int
    }

    private var pageViews: [WebtoonItemKind: WebtoonPageView] = [:]
    private var pagePool: [WebtoonPageView] = []
    private var breakViews: [String: WebtoonBreakView] = [:]
    private var endView: WebtoonEndView?

    /// Pages whose image didn't load after automatic retries, with the
    /// reason. They stay failed (no reload on every scroll) until the user
    /// presses Select while one is on screen.
    private var failedPages: [WebtoonItemKind: String] = [:]

    private var fetchingChapters: Set<String> = []
    private var failedFetch: [String: Date] = [:]
    private var userHasScrolled = false
    private var panStartOffset: CGFloat = 0
    #if os(iOS)
    /// Closes the reader: a swipe right (iPhone/iPad, `ReaderTouch.swipeRightCloses`).
    var onClose: () -> Void = {}
    /// Takes the whole reader, bars included, along with a swipe right
    /// (ReaderCloseDrag.swift).
    var closeDrag: ReaderCloseDrag?
    /// What the current one-finger drag turned out to be.
    private enum PanKind { case undecided, scroll, close }
    private var panKind: PanKind = .undecided
    /// Pinch zoom, like Photos (MangaCore `PinchZoom`, docs/CONTROLS.md):
    /// the strip is scaled by `zoom` with a transform on the scroll view,
    /// and `zoomX` is where the screen's left edge falls in the zoomed
    /// column (`ZoomTransform.x`). Vertical position stays the scroll
    /// view's own offset, so loading, the reading position and the driver
    /// work as before; at 1x the transform is the identity.
    private var zoom: CGFloat = 1
    private var zoomX: CGFloat = 0
    private var pinch: PinchZoom?
    /// On the window, not the strip, like the page reader's `WindowPinch`:
    /// on the strip it lost the touches of a pinch back out of a zoomed
    /// strip on iPhone and iPad mini (CI, 2026-12-06). Only touches inside
    /// the reader count (`gestureRecognizer(_:shouldReceive:)`).
    private let pinchRecognizer = UIPinchGestureRecognizer()
    /// Ink over the strip's pages (`WebtoonInk`, docs/ANNOTATIONS.md),
    /// set by `WebtoonReaderView`.
    var ink: WebtoonInk? {
        didSet {
            ink?.pages = { [weak self] chapterID, view in self?.inkPages(chapterID: chapterID, in: view) ?? [] }
        }
    }
    private var pinchLast: (scale: CGFloat, location: CGPoint, touches: Int) = (1, .zero, 0)
    /// The one-finger drag restarts from where it is (after a pinch).
    private var panRebase = false
    private var panStartZoomX: CGFloat = 0
    #endif
    /// Remote touch-surface travel to content travel.
    #if os(tvOS)
    private let swipeGain: CGFloat = 1.5
    /// This drag's travel so far, for the lift-off dead zone (`TouchRelease`).
    private var panSamples: [TouchRelease.Sample] = []
    #else
    /// A finger on glass: the strip moves exactly with it.
    private let swipeGain: CGFloat = 1
    #endif
    /// When auto-scroll was last turned on or off. A second toggle right
    /// after is dropped, in case one controller press arrives both as a
    /// Play/Pause press and as the X button.
    private var lastAutoToggle: CFTimeInterval = 0

    /// Divider and footer heights, in points.
    private let breakHeightPoints: CGFloat = 220
    private let endHeightPoints: CGFloat = 260

    init(session: ReaderSession, pipeline: any ImageLoading) {
        self.session = session
        // The shared pipeline (the demo's in demo mode, with its retry
        // policy), so pages the chapter preloader fetched aren't downloaded again.
        self.loader = WebtoonImageLoader(server: session.server, pipeline: pipeline)
        // Layout settings: on a portrait iPhone/iPad the column fills the
        // width (ReaderTouch.effectiveWebtoonWidth). Same as settings on tvOS.
        self.settings = session.layoutSettings
        self.meter = FrameMeter.isEnabled ? FrameMeter() : nil
        super.init()
        let sv = scrollView
        sv.delegate = self
        sv.contentInsetAdjustmentBehavior = .never
        sv.showsVerticalScrollIndicator = false
        sv.showsHorizontalScrollIndicator = false
        sv.alwaysBounceVertical = true
        sv.clipsToBounds = true
        sv.backgroundColor = .clear
        sv.decelerationRate = .normal
        sv.accessibilityIdentifier = "reader.webtoon.strip"
        #if os(iOS)
        // No scroll edge shade under the status bar: it darkened only the
        // page column, so sideways on iPad it stopped in a hard line at the
        // column's edges (the page reader has none either).
        sv.topEdgeEffect.isHidden = true
        sv.bottomEdgeEffect.isHidden = true
        #endif
        // The system's own scrolling is off: on tvOS a focused, scrollable
        // scroll view also moves half a screen on every arrow click, which
        // fights our click step. Swipes go through our own pan recognizer
        // and every movement through the driver.
        sv.isScrollEnabled = false
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        #if os(tvOS)
        pan.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]
        #else
        // iPhone/iPad: fingers, Apple Pencil and trackpads.
        pan.allowedTouchTypes = [UITouch.TouchType.direct, .indirect, .pencil, .indirectPointer]
            .map { NSNumber(value: $0.rawValue) }
        // A finger that held text drags Look Up's selection, not the strip.
        pan.delegate = self
        #endif
        #if targetEnvironment(macCatalyst)
        // Two fingers on the trackpad scroll as one does on a screen; a
        // wheel's notch moves the strip and stops.
        pan.allowedScrollTypesMask = .continuous
        let wheel = UIPanGestureRecognizer(target: self, action: #selector(handleWheel(_:)))
        wheel.allowedScrollTypesMask = .discrete
        wheel.allowedTouchTypes = []
        sv.addGestureRecognizer(wheel)
        #endif
        pan.allowedPressTypes = []
        sv.addGestureRecognizer(pan)
        #if os(iOS)
        // A finger touching down stops a coasting strip at once, like a
        // scroll view; it needn't move first (the pan needs a few points).
        let touchDown = TouchDownRecognizer(target: nil, action: nil)
        touchDown.onTouchDown = { [weak self] in self?.stopCoastingOnTouch() }
        sv.addGestureRecognizer(touchDown)
        pinchRecognizer.addTarget(self, action: #selector(handlePinch(_:)))
        pinchRecognizer.delegate = self
        // The strip's own pan keeps its touches: it stands aside during a
        // pinch and carries on from a finger left down afterwards.
        pinchRecognizer.cancelsTouchesInView = false
        container.onWindow = { [weak self] window in
            guard let self else { return }
            self.pinchRecognizer.view?.removeGestureRecognizer(self.pinchRecognizer)
            window?.addGestureRecognizer(self.pinchRecognizer)
        }
        if let window = container.window { window.addGestureRecognizer(pinchRecognizer) }
        session.lookup.stripNeighbours = { [weak self] page in self?.lookupNeighbours(of: page) ?? (nil, nil) }
        sv.zoomReport = { [weak self] in
            guard let self, self.isZoomed else { return nil }
            return String(format: "zoom=%.2f", self.zoom)
        }
        #endif
        sv.spokenPage = { [weak self] in self?.session.spokenPage }
        #if os(iOS)
        sv.onAccessibilityStep = { [weak self] forward in self?.accessibilityMove { $0.scrollStep(forward: forward) } }
        #endif
        sv.isFinished = { [weak self] in self?.session.navigator.isChapterComplete ?? false }
        #if os(tvOS)
        sv.onPress = { [weak self] type, began in self?.handlePress(type, began: began) ?? false }
        #else
        // iPhone/iPad: keys come through `ReaderKeyCatcher` (one path for
        // keyboards, page turners and controllers), so the strip must not
        // also act on arrow presses or scroll itself from the keyboard.
        sv.allowsKeyboardScrolling = false
        #endif
        driver.scrollView = sv
        driver.maxOffset = { [weak self] in self?.maxOffsetPoints ?? 0 }
        driver.onMove = { [weak self] in self?.userHasScrolled = true }
        driver.atEnd = { [weak self] in self?.stripReachesEnd ?? true }
        driver.onAutoScrollEnded = { [weak self] in self?.autoScrollDidStop() }
        // While the strip moves, page changes don't save (ReaderSession.stripIsMoving).
        driver.onStart = { [weak self] in self?.session.stripIsMoving = true }
        driver.onIdle = { [weak self] in
            self?.session.stripIsMoving = false
            self?.meter?.flush()
        }
        if let meter {
            driver.onFrame = { [weak meter] interval, duration in meter?.record(interval: interval, duration: duration) }
            driver.onMotion = { [weak meter] step in meter?.recordMotion(step: Double(step)) }
            container.meterView = meter.view
            scrollView.meterReport = { [weak meter] in meter?.stats.report ?? "" }
        }
        session.webtoonInput = self
        container.onLayout = { [weak self] in self?.containerDidLayout() }
    }

    /// Stops the scroll driver and pending loads. Call when the view goes away.
    func teardown() {
        #if os(iOS)
        pinchRecognizer.view?.removeGestureRecognizer(pinchRecognizer)
        #endif
        setAutoScroll(false)
        driver.stop()
        loader.cancelAll()
        for view in pageViews.values { view.recycle() }
    }

    // MARK: Session sync

    /// Called whenever the session's state may have changed.
    func sync() {
        if driver.autoLevel != nil {
            if session.isMenuPresented || session.loadState != .loaded || !session.isAutoScrolling {
                setAutoScroll(false)
            } else {
                driver.autoLevel = session.autoScrollLevel
            }
        }
        let newSettings = session.layoutSettings
        if newSettings != settings {
            let widthChanged = newSettings.clampedWebtoonWidth != settings.clampedWebtoonWidth
            settings = newSettings
            if widthChanged { relayout(preserve: true) }
        }
        if FoldLine.bentStripHalf != bentHalf { relayout(preserve: true) }
        switch session.loadState {
        case .loading, .failed:
            // The session is opening another chapter (e.g. a jump from the
            // menu). Clear the strip; it is rebuilt once the pages load.
            if session.chapter.id != currentChapterID, !strip.isEmpty { clear() }
        case .loaded:
            if strip.isEmpty || session.chapter.id != currentChapterID || !strip.contains(session.chapter.id) {
                rebuildFromSession()
            }
            // A bookmark opened from the menu: scroll to its page.
            if let jump = session.pageJump, jump.id != handledJumpID {
                handledJumpID = jump.id
                if strip.contains(jump.chapterID) {
                    driver.stop()
                    pendingScroll = (jump.chapterID, jump.page)
                    relayout(preserve: false)
                }
            }
        }
    }

    private func rebuildFromSession() {
        guard session.pageCount > 0 else { return }
        clear()
        let segment = WebtoonStrip.Segment(chapter: session.chapter, pages: session.pages, sizes: session.sizes)
        strip.reset(segment)
        currentChapterID = segment.id
        pendingScroll = (segment.id, min(session.currentPage, max(0, segment.pages.count - 1)))
        relayout(preserve: false)
    }

    private func clear() {
        setAutoScroll(false)
        driver.stop()
        loader.cancelAll()
        for view in pageViews.values { view.recycle(); view.removeFromSuperview(); pagePool.append(view) }
        pageViews.removeAll()
        breakViews.values.forEach { $0.removeFromSuperview() }
        breakViews.removeAll()
        failedPages.removeAll()
        endView?.removeFromSuperview()
        endView = nil
        strip = WebtoonStrip()
        currentChapterID = nil
        layout = WebtoonLayout(segments: [], columnPixels: 0, breakHeight: 0)
        layoutGeneration += 1
        lastVisibleKey = nil
        scrollView.contentSize = .zero
        lastScrollY = nil
        scrollView.contentOffset = .zero
    }

    // MARK: Layout

    private func containerDidLayout() {
        let size = container.bounds.size
        let newScale = max(1, container.window?.screen.scale ?? container.traitCollection.displayScale)
        guard size != viewport || newScale != scale else { return }
        #if os(iOS)
        // A new window size (rotation) starts at fit.
        if size != viewport { resetZoom() }
        #endif
        viewport = size
        scale = newScale
        relayout(preserve: true)
    }

    private var viewportPixels: (width: Int, height: Int) {
        (Int((viewport.width * scale).rounded()), Int((viewport.height * scale).rounded()))
    }

    private var offsetPixels: Int { Int((scrollView.contentOffset.y * scale).rounded()) }

    private var maxOffsetPoints: CGFloat {
        CGFloat(layout.maxOffset(viewport: visibleHeightPixels)) / scale
    }

    /// The strip's height on screen in pixels: the screen's, or less of the
    /// strip while zoomed in.
    private var visibleHeightPixels: Int {
        #if os(iOS)
        Int((viewport.height / max(1, zoom) * scale).rounded())
        #else
        viewportPixels.height
        #endif
    }

    /// The screen height in strip points (less while zoomed in).
    private var visibleHeight: CGFloat {
        #if os(iOS)
        viewport.height / max(1, zoom)
        #else
        viewport.height
        #endif
    }

    private func points(_ px: Int) -> CGFloat { CGFloat(px) / scale }

    /// Coalesces bursts of size updates into one re-layout.
    private func scheduleRelayout() {
        guard !relayoutScheduled else { return }
        relayoutScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.relayoutScheduled = false
            self.relayout(preserve: true)
        }
    }

    private func relayout(preserve: Bool) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        let vp = viewportPixels
        let oldOffset = scrollView.contentOffset.y
        let anchor = preserve ? WebtoonAnchor.capture(layout, offsetY: offsetPixels) : nil
        var column = WebtoonGeometry.columnPixels(screenPixels: vp.width, fraction: settings.clampedWebtoonWidth)
        bentHalf = FoldLine.bentStripHalf
        // Bent: inside one half, 20 pt clear of the bend.
        let room = bentHalf == nil ? vp.width : vp.width / 2 - Int((20 * scale).rounded())
        column = min(column, room)
        columnX = WebtoonGeometry.columnX(screenPixels: room, columnPixels: column)
            + (bentHalf == .trailing ? vp.width - room : 0)
        let hasNext = strip.last.flatMap { WebtoonStrip.neighbor(of: $0.id, in: session.chapters, offset: 1) } != nil
        layout = WebtoonLayout(segments: strip.layoutSegments, columnPixels: column,
                               breakHeight: Int((breakHeightPoints * scale).rounded()),
                               endHeight: hasNext ? 0 : Int((endHeightPoints * scale).rounded()))
        layoutGeneration += 1
        scrollView.contentSize = CGSize(width: viewport.width, height: points(layout.totalHeight))

        var target: Int?
        if let pending = pendingScroll, let item = layout.item(segment: pending.segment, page: pending.page) {
            target = item.y
            pendingScroll = nil
        } else if let anchor, let y = anchor.resolve(in: layout) {
            target = y
        }
        if let target {
            let clamped = min(max(0, target), layout.maxOffset(viewport: vp.height))
            let y = points(clamped)
            if abs(y - scrollView.contentOffset.y) > 0.01 {
                lastScrollY = nil // Keeping the place, not reading: no distance.
                scrollView.contentOffset = CGPoint(x: 0, y: y)
            }
        }
        let delta = scrollView.contentOffset.y - oldOffset
        driver.shift(by: delta)
        panStartOffset += delta
        #if os(iOS)
        // The column can move (width setting): keep the zoom inside it.
        if isZoomed, pinch == nil { apply(settledTransform(currentTransform())) }
        #endif
        updateVisible()
    }

    // MARK: Visible views

    private func updateVisible() {
        guard !layout.items.isEmpty, viewport.height > 0 else { return }
        let vp = viewportPixels
        let top = offsetPixels
        let range = layout.itemIndices(from: top - vp.height, to: top + 2 * vp.height)
        let prefetchRange = layout.itemIndices(from: top + vp.height + vp.height / 2, to: top + vp.height * 5)
        let key = VisibleKey(visible: range, prefetch: prefetchRange, generation: layoutGeneration)
        guard key != lastVisibleKey else {
            // Same pages as last frame: only the reading position can change.
            reportPosition(top: top, viewport: visibleHeightPixels)
            loadNeighborsIfNeeded(top: top, viewport: visibleHeightPixels)
            #if os(iOS)
            ink?.refresh()
            #endif
            return
        }
        lastVisibleKey = key
        var wantedPages = Set<WebtoonItemKind>()
        var wantedBreaks = Set<String>()
        var wantsEnd = false

        for i in range {
            let item = layout.items[i]
            let frame = CGRect(x: points(columnX), y: points(item.y),
                               width: points(layout.columnPixels), height: points(item.height))
            switch item.kind {
            case .page(let segmentID, let page):
                wantedPages.insert(item.kind)
                let view = pageViews[item.kind] ?? dequeuePageView()
                pageViews[item.kind] = view
                let url = strip.segment(segmentID)?.pages[safe: page]?.url
                view.prepare(kind: item.kind, url: url, label: "Page \(page + 1)",
                             identifier: "reader.webtoon.page.\(segmentID).\(page)")
                if view.frame != frame { view.frame = frame }
                let kind = item.kind
                view.onRetry = { [weak self, weak view] in
                    guard let self, let view else { return }
                    self.retry(kind, in: view)
                }
                if let message = failedPages[item.kind] {
                    if !view.isShowingFailure { view.showFailure(message, pageNumber: page + 1) }
                } else {
                    loadImage(into: view, segment: segmentID, page: page)
                }
            case .chapterBreak(let before):
                wantedBreaks.insert(before)
                let view = breakViews[before] ?? {
                    let v = WebtoonBreakView()
                    scrollView.addSubview(v)
                    breakViews[before] = v
                    return v
                }()
                let index = strip.index(of: before) ?? 0
                let previousChapter = index > 0 ? strip.segments[index - 1].chapter : nil
                let nextChapter = strip.segment(before)?.chapter
                // Where the list moves on after the chapter above (after
                // its number of chapters): offer the next series here;
                // scrolling on keeps reading this one.
                let finishedIndex = previousChapter.flatMap { p in session.chapters.firstIndex { $0.id == p.id } }
                view.configure(finished: previousChapter?.title, next: nextChapter?.title ?? "",
                               releaseNote: previousChapter.flatMap {
                                   ReleaseHandoff.note(from: $0, to: nextChapter, picked: session.releaseGroup)
                               },
                               nextSeries: finishedIndex.flatMap { session.upNextSeries(after: $0) }?.title) { [weak self] in
                    self?.session.openUpNext(after: finishedIndex)
                }
                view.frame = CGRect(x: 0, y: points(item.y), width: viewport.width, height: points(item.height))
            case .end:
                wantsEnd = true
                let view = endView ?? {
                    let v = WebtoonEndView()
                    scrollView.addSubview(v)
                    endView = v
                    return v
                }()
                view.configure(nextSeries: session.upNextSeries?.title) { [weak self] in
                    self?.session.openUpNext()
                }
                view.frame = CGRect(x: 0, y: points(item.y), width: viewport.width, height: points(item.height))
            }
        }

        for (kind, view) in pageViews where !wantedPages.contains(kind) {
            view.recycle()
            view.isHidden = true
            pagePool.append(view)
            pageViews[kind] = nil
        }
        for (id, view) in breakViews where !wantedBreaks.contains(id) {
            view.removeFromSuperview()
            breakViews[id] = nil
        }
        if !wantsEnd, let endView {
            endView.removeFromSuperview()
            self.endView = nil
        }

        prefetchSizes(in: prefetchRange)
        reportPosition(top: top, viewport: visibleHeightPixels)
        loadNeighborsIfNeeded(top: top, viewport: visibleHeightPixels)
        #if os(iOS)
        ink?.refresh()
        #endif
    }

    private func dequeuePageView() -> WebtoonPageView {
        if let view = pagePool.popLast() {
            view.isHidden = false
            return view
        }
        let view = WebtoonPageView()
        #if os(iOS)
        view.lookupSession = session
        view.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Next Page") { [weak self] _ in self?.accessibilityMove { $0.jumpPage(forward: true) } ?? false },
            UIAccessibilityCustomAction(name: "Previous Page") { [weak self] _ in self?.accessibilityMove { $0.jumpPage(forward: false) } ?? false },
        ]
        #endif
        scrollView.addSubview(view)
        return view
    }

    #if os(iOS)
    /// Moves the strip for VoiceOver, Switch Control or Voice Control, then
    /// says the page once it is there, also when it's still the same one.
    @discardableResult
    private func accessibilityMove(_ move: (WebtoonStripController) -> Void) -> Bool {
        guard session.loadState == .loaded else { return false }
        move(self)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            UIAccessibility.post(notification: .pageScrolled, argument: self?.session.spokenPage)
        }
        return true
    }
    #endif

    // MARK: Images and sizes

    private func loadImage(into view: WebtoonPageView, segment: String, page: Int) {
        guard let url = view.url else { return }
        let width = layout.columnPixels
        guard view.shownWidth != width, view.loadTask == nil else { return }
        if let hit = loader.cachedImage(url, displayWidth: width) {
            view.show(hit)
            learnSize(hit.pixelSize, segment: segment, page: page)
            return
        }
        let kind = view.kind
        view.loadTask = Task { [weak self, weak view] in
            do {
                guard let self else { return }
                let image = try await self.loader.image(url, displayWidth: width)
                guard let view, view.kind == kind, !Task.isCancelled else { return }
                view.loadTask = nil
                // A width change while decoding: decode again at the new width.
                if width == self.layout.columnPixels {
                    view.show(image)
                } else {
                    self.loadImage(into: view, segment: segment, page: page)
                }
                self.learnSize(image.pixelSize, segment: segment, page: page)
            } catch is CancellationError {
                guard let view, view.kind == kind else { return }
                view.loadTask = nil
            } catch {
                guard !Task.isCancelled, let self, let view, view.kind == kind, let kind else { return }
                view.loadTask = nil
                let message = PageLoadFailure.message(for: error)
                self.failedPages[kind] = message
                view.showFailure(message, pageNumber: page + 1)
                // The chapter may end here: nothing more loads on this page.
                self.reportPosition(top: self.offsetPixels, viewport: self.visibleHeightPixels)
            }
        }
    }

    private func learnSize(_ size: PageSize, segment: String, page: Int) {
        guard strip.setSize(size, segment: segment, page: page) else { return }
        if segment == currentChapterID {
            session.reportSize(size, forPage: page)
        }
        scheduleRelayout()
    }

    /// Learns the sizes of pages a few screens ahead so they have their real
    /// height before they come into view (Suwayomi sends no sizes).
    private func prefetchSizes(in range: Range<Int>) {
        var urls: [URL] = []
        var locations: [URL: (segment: String, page: Int)] = [:]
        for i in range {
            guard case .page(let s, let p) = layout.items[i].kind,
                  let segment = strip.segment(s), segment.sizes[safe: p] == .some(nil),
                  let url = segment.pages[safe: p]?.url else { continue }
            urls.append(url)
            locations[url] = (s, p)
        }
        loader.prefetchSizes(urls) { [weak self] url, size in
            guard let self, let location = locations[url] else { return }
            self.learnSize(size, segment: location.segment, page: location.page)
        }
    }

    // MARK: Reading position and chapters

    private func reportPosition(top: Int, viewport: Int) {
        guard session.loadState == .loaded,
              let position = layout.readingPosition(topY: top, bottomY: top + viewport,
                                                    failed: Set(failedPages.keys)) else { return }
        if let meter, driver.isActive, let last = lastPosition,
           last.segment != position.segment || last.page != position.page {
            meter.notePageChange()
        }
        lastPosition = (position.segment, position.page)
        if position.segment == currentChapterID {
            session.reportVisiblePage(position.page, atEnd: position.atEnd)
            return
        }
        guard let segment = strip.segment(position.segment) else { return }
        var atEnd = position.atEnd
        if let current = currentChapterID, let from = strip.index(of: current),
           let to = strip.index(of: position.segment) {
            if to > from, let leaving = strip.segment(current) {
                // Crossing forward finishes the chapter being left.
                session.reportVisiblePage(max(0, leaving.pages.count - 1), atEnd: true)
            } else if to < from, position.page == segment.pages.count - 1 {
                // Back up from the chapter below comes in at the end, whatever heights are still guessed.
                atEnd = true
            }
        }
        currentChapterID = segment.id
        session.adopt(chapter: segment.chapter, pages: segment.pages, sizes: segment.knownSizes, page: position.page,
                      atEnd: atEnd)
        if !strip.trim(around: segment.id, keep: 1).isEmpty { scheduleRelayout() }
    }

    private func loadNeighborsIfNeeded(top: Int, viewport: Int) {
        if WebtoonScrolling.nearEnd(offset: top, viewport: viewport, totalHeight: layout.totalHeight),
           let last = strip.last,
           let next = WebtoonStrip.neighbor(of: last.id, in: session.chapters, offset: 1) {
            fetch(next, append: true)
        }
        if userHasScrolled, WebtoonScrolling.nearStart(offset: top, viewport: viewport),
           let first = strip.first,
           let previous = WebtoonStrip.neighbor(of: first.id, in: session.chapters, offset: -1) {
            fetch(previous, append: false)
        }
    }

    private func fetch(_ chapter: Chapter, append: Bool) {
        guard !fetchingChapters.contains(chapter.id), !strip.contains(chapter.id) else { return }
        if let failed = failedFetch[chapter.id], Date().timeIntervalSince(failed) < 5 { return }
        fetchingChapters.insert(chapter.id)
        let server = session.server
        // The chapter preloader may already have the list (next chapter).
        let known = session.preloader?.pageList(for: chapter.id)
        Task { [weak self] in
            do {
                let pages: [PageDescriptor]
                if let known, !known.isEmpty { pages = known } else { pages = try await server.pages(for: chapter) }
                guard !pages.isEmpty else { throw DownloadError.noPages }
                guard let self else { return }
                self.fetchingChapters.remove(chapter.id)
                let segment = WebtoonStrip.Segment(chapter: chapter, pages: pages)
                // Only join if it's still adjacent to the strip.
                if append, self.strip.last.flatMap({ WebtoonStrip.neighbor(of: $0.id, in: self.session.chapters, offset: 1) })?.id == chapter.id {
                    self.strip.append(segment)
                } else if !append, self.strip.first.flatMap({ WebtoonStrip.neighbor(of: $0.id, in: self.session.chapters, offset: -1) })?.id == chapter.id {
                    self.strip.prepend(segment)
                } else {
                    return
                }
                self.relayout(preserve: true)
            } catch {
                self?.fetchingChapters.remove(chapter.id)
                self?.failedFetch[chapter.id] = Date()
            }
        }
    }

    // MARK: Remote

    private func handlePress(_ type: UIPress.PressType, began: Bool) -> Bool {
        switch type {
        case .downArrow, .upArrow:
            let forward = type == .downArrow
            // A game controller stick may also arrive as arrow presses; the
            // stick already scrolls smoothly.
            if GameControllerHub.shared.stickRecentlyActive { return true }
            if driver.autoLevel != nil {
                // While auto-scrolling, up/down make it slower/faster.
                if began { changeAutoScrollSpeed(by: forward ? 1 : -1) }
                return true
            }
            if began {
                userHasScrolled = true
                session.note(.scroll)
                let from = driver.target ?? scrollView.contentOffset.y
                let target = WebtoonScrolling.stepTarget(from: Double(from), forward: forward,
                                                         viewport: Double(visibleHeight),
                                                         step: settings.webtoonScrollStep,
                                                         maxOffset: Double(maxOffsetPoints))
                driver.glide(to: CGFloat(target))
                driver.beginHold(forward: forward)
            } else {
                driver.endHold()
            }
            return true
        case .leftArrow, .rightArrow:
            if GameControllerHub.shared.stickRecentlyActive { return true }
            if began { jumpPage(forward: type == .rightArrow) }
            return true
        case .select:
            // A click retries a failed page on screen; otherwise it does
            // nothing here (holding Play/Pause opens the options, and
            // Play/Pause stops auto-scroll).
            if began, !retryFailedPagesOnScreen() { _ = session.clickTakesReturnOffer() }
            return true
        default:
            // Play/Pause is caught by `ReaderRemoteCatcher`; Menu goes up
            // the responder chain to `ReaderView`.
            return false
        }
    }

    /// Reloads failed pages that are at least partly on screen. Returns
    /// false if there were none.
    @discardableResult
    func retryFailedPagesOnScreen() -> Bool {
        let visible = scrollView.bounds
        let targets = pageViews.filter { kind, view in
            failedPages[kind] != nil && view.frame.intersection(visible).height > 1
        }
        guard !targets.isEmpty else { return false }
        for (kind, view) in targets { retry(kind, in: view) }
        return true
    }

    /// Reloads one failed page (its Try Again button, or Select).
    func retry(_ kind: WebtoonItemKind, in view: WebtoonPageView) {
        guard failedPages[kind] != nil, pageViews[kind] === view else { return }
        failedPages[kind] = nil
        view.showPlaceholder()
        if case .page(let segment, let page) = kind {
            loadImage(into: view, segment: segment, page: page)
        }
    }

    // MARK: Auto-scroll

    /// Play/Pause, or X on a game controller.
    func toggleAutoScroll() {
        let now = CACurrentMediaTime()
        guard now - lastAutoToggle > 0.3 else { return }
        setAutoScroll(driver.autoLevel == nil)
    }

    func stopAutoScroll() {
        if driver.autoLevel != nil || session.isAutoScrolling { setAutoScroll(false) }
    }

    private func setAutoScroll(_ on: Bool) {
        // Never while annotating (`ReaderSession.pageTurnsLocked`).
        let canRun = on && session.loadState == .loaded && !session.isMenuPresented && !layout.items.isEmpty
            && !session.pageTurnsLocked
        if (driver.autoLevel != nil) != canRun { lastAutoToggle = CACurrentMediaTime() }
        if canRun {
            userHasScrolled = true
            driver.autoLevel = session.autoScrollLevel
        } else {
            driver.autoLevel = nil
        }
        if session.isAutoScrolling != canRun { session.isAutoScrolling = canRun }
    }

    /// The strip ends with the series' last chapter (nothing more to join).
    private var stripReachesEnd: Bool {
        guard let last = layout.items.last else { return true }
        if case .end = last.kind { return true }
        return false
    }

    private func autoScrollDidStop() {
        if session.isAutoScrolling { session.isAutoScrolling = false }
    }

    private func changeAutoScrollSpeed(by steps: Int) {
        guard steps != 0 else { return }
        session.setAutoScrollLevel(WebtoonAutoScroll.stepped(session.autoScrollLevel, by: steps), save: false)
        if driver.autoLevel != nil { driver.autoLevel = session.autoScrollLevel }
    }

    // MARK: Game controller stick

    func stickMoved(y: Double) {
        let speed = GamepadStick.scrollSpeed(y: y, viewport: Double(visibleHeight))
        if speed != 0 { userHasScrolled = true }
        driver.stickVelocity = CGFloat(speed)
    }

    /// One step down or up, as a remote click does (touch tap zones).
    func scrollStep(forward: Bool) {
        if driver.autoLevel != nil { changeAutoScrollSpeed(by: forward ? 1 : -1); return }
        userHasScrolled = true
        session.note(.scroll)
        let from = driver.target ?? scrollView.contentOffset.y
        let target = WebtoonScrolling.stepTarget(from: Double(from), forward: forward,
                                                 viewport: Double(visibleHeight),
                                                 step: settings.webtoonScrollStep,
                                                 maxOffset: Double(maxOffsetPoints))
        driver.glide(to: CGFloat(target))
    }

    /// Puts the top of the next (or previous) page at the top of the screen.
    func jumpPage(forward: Bool) {
        userHasScrolled = true
        session.note(.scroll)
        let current = Int(((driver.target ?? scrollView.contentOffset.y) * scale).rounded())
        guard let i = layout.itemIndex(atY: current) else { return }
        var j = i
        if forward {
            j = min(layout.items.count - 1, i + 1)
        } else if layout.items[i].y >= current, i > 0 {
            j = i - 1
        }
        driver.glide(to: points(layout.items[j].y))
    }

    // MARK: UIScrollViewDelegate

    /// Touch-surface swipes: the content follows the finger, then coasts.
    @objc private func handlePan(_ pan: UIPanGestureRecognizer) {
        let sv = scrollView
        if driver.autoLevel != nil {
            #if os(iOS)
            // It came on in the middle of a swipe to close.
            if panKind == .close {
                panKind = .scroll
                closeDrag?.cancel()
            }
            #endif
            // While auto-scrolling, a swipe up speeds it up and down slows it.
            if pan.state == .ended {
                changeAutoScrollSpeed(by: WebtoonAutoScroll.levelChange(forSwipe: Double(pan.translation(in: sv).y)))
            }
            return
        }
        #if os(iOS)
        // Two fingers belong to the pinch; a finger left down afterwards
        // carries on from where it is, without a jump.
        if pinch != nil { return }
        if panRebase, pan.state == .changed {
            panRebase = false
            pan.setTranslation(.zero, in: sv)
            pan.setTranslation(.zero, in: container)
            panStartOffset = sv.contentOffset.y
            panStartZoomX = zoomX
            panKind = .scroll
            driver.beginInteraction()
        }
        if handleClosePan(pan) {
            // The drag began as a scroll (`beginInteraction` below), so end
            // it or the display link keeps running after a swipe to close.
            if [.ended, .cancelled, .failed].contains(pan.state) { driver.endInteraction() }
            return
        }
        #endif
        switch pan.state {
        case .began:
            driver.stop()
            #if os(iOS)
            // This finger drags, so it never ends in a tap to swallow.
            session.touchStoppedScrollAt = 0
            #endif
            // Keeps the screen at its full refresh rate while the finger moves.
            driver.beginInteraction()
            userHasScrolled = true
            panStartOffset = sv.contentOffset.y
            #if os(iOS)
            panStartZoomX = zoomX
            #else
            panSamples = [TouchRelease.Sample(time: CACurrentMediaTime(), travel: Double(pan.translation(in: sv).y))]
            #endif
        case .changed:
            // In the scroll view's own (zoomed) points, so the strip
            // follows the finger at any zoom.
            let dy = pan.translation(in: sv).y * swipeGain
            let y = min(max(0, panStartOffset - dy), maxOffsetPoints)
            #if os(tvOS)
            // The remote's touch samples don't arrive in step with the
            // frames: setting the offset from each one moved the strip by
            // uneven amounts frame to frame. The strip trails the finger's
            // spot by a few hundredths of a second instead.
            panSamples.append(TouchRelease.Sample(time: CACurrentMediaTime(), travel: Double(pan.translation(in: sv).y)))
            if panSamples.count > 64 { panSamples.removeFirst(panSamples.count - 64) }
            driver.follow(to: y)
            #else
            sv.contentOffset.y = (y * scale).rounded() / scale
            #endif
            #if os(iOS)
            if isZoomed {
                // Sideways over the zoomed column, with a rubber band at its edges.
                let x = panStartZoomX - pan.translation(in: container).x
                zoomX = CGFloat(PinchZoom.bandedOffset(Double(x), canvasLen: columnCanvas.width,
                                                       screenLen: Double(viewport.width), zoom: Double(zoom)))
                applyTransform()
            }
            #endif
        case .ended:
            #if os(iOS)
            panRebase = false
            if isZoomed {
                let settled = settledTransform(currentTransform())
                if abs(CGFloat(settled.x) - zoomX) > 0.5 {
                    UIView.animate(withDuration: 0.3, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                        self.zoomX = CGFloat(settled.x)
                        self.applyTransform()
                    }
                }
            }
            #endif
            #if os(tvOS)
            // The finger rolls a little as it lifts off the remote; that
            // roll used to move the strip and send it coasting back "like a
            // rubber band" (John, 2026-12-08). Small movement in the last
            // moments is dropped, and only a real flick coasts.
            panSamples.append(TouchRelease.Sample(time: CACurrentMediaTime(), travel: Double(pan.translation(in: sv).y)))
            let end = TouchRelease.resolve(panSamples)
            panSamples = []
            let restY = min(max(0, panStartOffset - CGFloat(end.travel) * swipeGain), maxOffsetPoints)
            driver.release(at: restY, velocity: -CGFloat(end.velocity) * swipeGain)
            #else
            driver.fling(velocity: -pan.velocity(in: sv).y * swipeGain)
            #endif
            driver.endInteraction()
            session.note(.scroll)
        case .cancelled, .failed:
            driver.endInteraction()
        default:
            break
        }
    }

    #if targetEnvironment(macCatalyst)
    @objc private func handleWheel(_ pan: UIPanGestureRecognizer) {
        guard driver.autoLevel == nil, pan.state == .began || pan.state == .changed else { return }
        driver.stop()
        userHasScrolled = true
        let y = min(max(0, scrollView.contentOffset.y - pan.translation(in: scrollView).y), maxOffsetPoints)
        pan.setTranslation(.zero, in: scrollView)
        scrollView.contentOffset.y = (y * scale).rounded() / scale
        session.note(.scroll)
    }
    #endif

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        #if targetEnvironment(macCatalyst)
        // The card points at a word that moves away. Nil: a page above got its height, the word stays.
        if let last = lastScrollY, scrollView.contentOffset.y != last, session.lookup.isPanelPresented { session.lookup.dismiss() }
        #endif
        noteScrolled(to: scrollView.contentOffset.y)
        updateVisible()
    }

    /// Adds the strip's movement to Webtoon Distance. A jump or a relayout
    /// moves more than a screen at once, which reading never does, so
    /// those don't count.
    private func noteScrolled(to y: CGFloat) {
        defer { lastScrollY = y }
        guard let last = lastScrollY, viewport.height > 0, session.loadState == .loaded else { return }
        let moved = abs(y - last)
        if moved > 0, moved < viewport.height { session.noteScrolled(points: moved) }
    }

    #if os(iOS)
    /// A touch landed while the strip coasts: stop it where it is, and let
    /// the reader know that lifting this finger isn't a tap (it would turn
    /// or show the bars).
    private func stopCoastingOnTouch() {
        guard driver.isCoasting else { return }
        driver.stop()
        session.touchStoppedScrollAt = CACurrentMediaTime()
        session.note(.scroll)
    }

    // MARK: Swipe right to close (docs/CONTROLS.md)

    /// A drag that leans right (`ReaderTouch.isSideCloseDrag`) takes the
    /// reader along as a card (`ReaderCloseDrag`); let go far or fast enough
    /// and it closes, otherwise the card springs back. Returns true while
    /// it owns the drag. Not while Look Up or the options are open.
    private func handleClosePan(_ pan: UIPanGestureRecognizer) -> Bool {
        let sv = scrollView
        let t = pan.translation(in: nil)
        switch pan.state {
        case .began:
            panKind = .undecided
            return false
        case .changed:
            if panKind == .undecided, hypot(t.x, t.y) > 12 {
                // Zoomed in, a sideways drag pans instead.
                let allowed = !session.isMenuPresented && !session.lookup.isPanelPresented && !isZoomed
                panKind = allowed && ReaderTouch.isSideCloseDrag(dx: Double(t.x), dy: Double(t.y)) ? .close : .scroll
                // The first points scrolled a little; a close keeps the strip
                // where the finger found it.
                if panKind == .close { sv.contentOffset.y = (panStartOffset * scale).rounded() / scale }
            }
            guard panKind == .close else { return false }
            closeDrag?.pull(CGSize(width: max(0, t.x), height: 0))
            return true
        case .ended, .cancelled, .failed:
            guard panKind == .close else { panKind = .undecided; return false }
            panKind = .undecided
            if pan.state == .ended,
               ReaderTouch.swipeRightCloses(dx: Double(t.x), dy: Double(t.y),
                                            velocity: Double(pan.velocity(in: nil).x),
                                            width: Double(container.bounds.width)) {
                closeDrag?.finish(velocity: CGVector(dx: pan.velocity(in: nil).x, dy: 0), close: onClose)
            } else {
                closeDrag?.cancel()
            }
            return true
        default:
            return false
        }
    }
    #endif

    #if os(iOS)
    // MARK: Pinch zoom (docs/CONTROLS.md)

    private var isZoomed: Bool { zoom > 1.001 }

    /// The column as `PinchZoom` sees it: its width and the strip's height, in points.
    private var columnCanvas: Extent {
        Extent(width: Double(points(layout.columnPixels)), height: Double(points(layout.totalHeight)))
    }

    private var screenExtent: Extent { Extent(width: Double(viewport.width), height: Double(viewport.height)) }

    private func currentTransform() -> ZoomTransform {
        let z = isZoomed ? zoom : 1
        let x = isZoomed ? zoomX : -points(columnX)
        return ZoomTransform(zoom: Double(z), x: Double(x), y: Double(scrollView.contentOffset.y * z))
    }

    /// Zoom held to 1...4x, inside the column's sides and the strip's ends.
    private func settledTransform(_ t: ZoomTransform) -> ZoomTransform {
        PagedViewport(t, canvas: columnCanvas, screen: screenExtent).transform(canvas: columnCanvas, screen: screenExtent)
    }

    private func apply(_ t: ZoomTransform) {
        zoom = CGFloat(t.zoom)
        zoomX = CGFloat(t.x)
        let y = CGFloat(t.y) / max(0.01, zoom)
        scrollView.contentOffset.y = (y * scale).rounded() / scale
        applyTransform()
    }

    /// Draws `zoom` and `zoomX`: the screen's top-left shows the strip
    /// point (column left + zoomX / zoom, contentOffset.y).
    private func applyTransform() {
        let sv = scrollView
        guard abs(zoom - 1) > 0.0001 else {
            if sv.transform != .identity { sv.transform = .identity }
            ink?.refresh()
            return
        }
        let c = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        let left = points(columnX) + zoomX / zoom
        sv.transform = CGAffineTransform(translationX: (c.x - left) * zoom - c.x, y: c.y * (zoom - 1))
            .scaledBy(x: zoom, y: zoom)
        ink?.refresh()
    }

    private func resetZoom() {
        pinch = nil
        zoom = 1
        zoomX = 0
        scrollView.transform = .identity
        ink?.refresh()
    }

    /// Two fingers zoom into the spot between them and pan with them, up to
    /// `ReaderTouch.maxZoom`, with a rubber band past the limits, the
    /// column's sides and the strip's ends, settling when they lift.
    @objc private func handlePinch(_ recognizer: UIPinchGestureRecognizer) {
        let location = recognizer.location(in: container)
        let touches = recognizer.numberOfTouches
        switch recognizer.state {
        case .began:
            // Not while the Pencil draws: a resting hand would drop its stroke.
            guard !session.isMenuPresented, driver.autoLevel == nil, viewport.width > 0,
                  !layout.items.isEmpty, ink?.annotations?.pencilDown != true else { return }
            driver.stop()
            // Two fingers zoom page and ink together: the stroke a first
            // finger started is dropped (as in the page reader).
            ink?.annotations?.cancelStroke()
            // Full refresh rate while the fingers move.
            driver.beginInteraction()
            userHasScrolled = true
            // A swipe to close the pinch interrupted slides back.
            if panKind == .close {
                panKind = .scroll
                closeDrag?.cancel()
            }
            // Scale from the fingers' first spread, so a quick pinch isn't cut short.
            let p = PinchZoom(start: currentTransform(), anchorX: Double(location.x), anchorY: Double(location.y))
            pinch = p
            pinchLast = (recognizer.scale, location, touches)
            pinchDraw(p, scale: recognizer.scale, location: location)
        case .changed:
            guard var p = pinch, touches >= 2 else { return }
            if touches != pinchLast.touches {
                p = p.rebased(oldScale: Double(pinchLast.scale), oldX: Double(pinchLast.location.x),
                              oldY: Double(pinchLast.location.y), newScale: Double(recognizer.scale),
                              newX: Double(location.x), newY: Double(location.y))
                pinch = p
            }
            pinchLast = (recognizer.scale, location, touches)
            pinchDraw(p, scale: recognizer.scale, location: location)
        case .ended, .cancelled, .failed:
            guard let p = pinch else { return }
            pinch = nil
            panRebase = true
            // A quick pinch can end with no update since it began.
            if recognizer.scale != pinchLast.scale {
                pinchDraw(p, scale: recognizer.scale, location: pinchLast.location)
            }
            let settled = p.settled(currentTransform(), x: Double(pinchLast.location.x),
                                    y: Double(pinchLast.location.y), canvas: columnCanvas, screen: screenExtent)
                .transform(canvas: columnCanvas, screen: screenExtent)
            UIView.animate(withDuration: 0.35, delay: 0, usingSpringWithDamping: 1, initialSpringVelocity: 0,
                           options: [.allowUserInteraction]) {
                self.apply(settled)
            } completion: { _ in
                self.updateVisible()
            }
            driver.endInteraction()
            session.note(.scroll)
        default:
            break
        }
    }

    private func pinchDraw(_ p: PinchZoom, scale: CGFloat, location: CGPoint) {
        let x = Double(location.x), y = Double(location.y)
        apply(p.banded(p.raw(scale: Double(scale), x: x, y: y), x: x, y: y,
                       canvas: columnCanvas, screen: screenExtent))
    }

    // MARK: Ink (docs/ANNOTATIONS.md)

    /// The annotated chapter's pages near the screen, in `view`'s points:
    /// each page's frame as drawn (zoom included), so its canvas is sized
    /// and zoomed to match.
    private func inkPages(chapterID: String, in view: UIView) -> [InkPage] {
        guard let segment = strip.segments.first(where: { $0.chapter.id == chapterID }) else { return [] }
        var pages: [InkPage] = []
        for (kind, pageView) in pageViews where !pageView.isHidden {
            guard case .page(let segmentID, let page) = kind, segmentID == segment.id else { continue }
            let rect = pageView.convert(pageView.bounds, to: view.window == nil ? container : view)
            guard rect.width >= 1, rect.height >= 1 else { continue }
            let size = segment.sizes[safe: page] ?? nil
            pages.append(InkPage(page: page, rect: rect,
                                 placement: InkPlacement(frame: Extent(width: Double(rect.width),
                                                                       height: Double(rect.height))),
                                 pageSize: size))
        }
        return pages.sorted { $0.page < $1.page }
    }

    // MARK: Look Up (docs/LOOKUP.md)

    /// The pages above and below a page in its chapter, by image address
    /// (Share Panel joins them so a crop can cross the seams).
    func lookupNeighbours(of page: String) -> (above: String?, below: String?) {
        for segment in strip.segments {
            guard let i = segment.pages.firstIndex(where: { $0.url.absoluteString == page }) else { continue }
            return (segment.pages[safe: i - 1]?.url.absoluteString, segment.pages[safe: i + 1]?.url.absoluteString)
        }
        return (nil, nil)
    }

    /// The page point under a point in window coordinates, when Look Up is
    /// on (a hold on text, `ReaderPageMenu`, reads the page around it).
    func lookupSpot(atWindowPoint point: CGPoint) -> LookupSession.Spot? {
        // PDFs select text with Look Up off too (`PDFTextSelection`).
        guard !session.isTutorial, session.settings.lookUp || session.chapter.format == .pdf else { return nil }
        for view in pageViews.values where !view.isHidden {
            guard let page = view.url?.absoluteString else { continue }
            let local = view.convert(point, from: nil)
            let size = view.bounds.size
            guard view.bounds.contains(local), size.width > 0, size.height > 0 else { continue }
            return LookupSession.Spot(page: page, x: Double(local.x / size.width), y: Double(local.y / size.height),
                                      point: point) { [weak view] box in
                let rect = CGRect(x: box.x * size.width, y: box.y * size.height,
                                  width: box.width * size.width, height: box.height * size.height)
                return view?.convert(rect, to: nil) ?? rect
            }
        }
        return nil
    }
    #endif
}

#if os(iOS)
extension WebtoonStripController: UIGestureRecognizerDelegate {
    /// Hold then drag (docs/LOOKUP.md): once a hold on text owns the finger
    /// (`LookupSession.holdsTouch`), its moves extend Look Up's selection
    /// and the strip neither scrolls nor closes.
    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        !session.lookup.holdsTouch
    }

    /// The window's pinch takes only touches inside the reader, so sheets
    /// and other screens keep theirs.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer === pinchRecognizer else { return true }
        guard container.window != nil, !session.isMenuPresented, !session.lookup.isPanelPresented else { return false }
        return container.bounds.contains(touch.location(in: container))
    }

    /// The pinch and the one-finger drag both see the touches; `handlePan`
    /// stands aside while a pinch is under way.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
#endif

#if os(iOS)
/// Reports a finger touching down and then fails at once, so it never
/// holds up or cancels the strip's pan, the reader's taps or Look Up.
private final class TouchDownRecognizer: UIGestureRecognizer {
    var onTouchDown: () -> Void = {}

    override init(target: Any?, action: Selector?) {
        super.init(target: target, action: action)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue),
                             NSNumber(value: UITouch.TouchType.pencil.rawValue)]
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouchDown()
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
#endif

fileprivate extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}

