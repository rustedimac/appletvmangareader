import SwiftUI
import UIKit
import os
import MangaCore

// Holding a page (docs/IOS.md §3, docs/LOOKUP.md): with Look Up on, a hold
// reads the part of the page under the finger (nothing is read ahead, like
// text selection in Photos) and on Japanese text opens Look Up on that
// bubble. A hold anywhere else does nothing, and its release doesn't count as a tap (John,
// 2026-12-02: "lose hold to bookmark"; only text scan holds). Bookmark is
// the top bar's button. Share Page is in the reader options' header
// (`ReaderShareButton`).
//
// Hold then drag (John, 2026-12-04): once a hold on text has lasted the
// page hold (the bubble fills in), the finger's moves belong to Look Up. A
// move opens it at once if it isn't open yet, and the selection runs from
// the held word to the character under the finger (`LookupSession.drag`);
// the page doesn't swipe, scroll or close meanwhile. A move before that is a
// swipe or scroll, as always.

extension View {
    /// Adds the page hold to an image reader.
    func readerPageMenu(session: ReaderSession, annotations: ReaderAnnotations? = nil) -> some View {
        modifier(ReaderPageMenu(session: session, annotations: annotations))
    }
}

private struct ReaderPageMenu: ViewModifier {
    let session: ReaderSession
    /// A Pencil held on the page draws; it doesn't look up.
    let annotations: ReaderAnnotations?
    /// Where the finger came down, while it's down (global coordinates).
    @State private var touch: CGPoint?
    /// Reads the text under a hold, then opens Look Up when the hold lasts
    /// `LookupSession.holdDuration`.
    @State private var holdTask: Task<Void, Never>?
    /// The finger now down, while Look Up reads under it.
    @State private var press: Press?
    /// The ring under the finger while a hold on the page may become Look
    /// Up (`LookupHoldRing`), from the moment the finger comes down.
    @State private var ring: HoldRing?

    /// One hold's state, shared with its task (a class, so the task sees a
    /// lift that happens while it reads).
    private final class Press {
        let start = ContinuousClock.now
        var reading = true
        var lifted = false
        /// The hold on text passed the page hold: moves extend the selection.
        var owns = false
        /// The text under the finger, once read.
        var hit: LookupSession.Hit?
        var elapsed: Double { start.duration(to: .now) / .seconds(1) }
    }

    /// A finger that moves further than this is scrolling or swiping, not holding.
    private static let holdSlop: CGFloat = 10
    /// The hold's steps, for debugging Look Up (`log stream --predicate 'category == "LookUp"'`).
    static let log = Logger(subsystem: "com.rustedimac.MangaReader", category: "LookUp")

    func body(content: Content) -> some View {
        content
            // Simultaneous, so it fires as soon as the hold passes with the
            // finger still down: as a plain long press it waited for the
            // page's tap gesture to fail, which only happens on release.
            .simultaneousGesture(LongPressGesture(minimumDuration: ReaderTouch.holdDuration).onEnded { _ in
                guard canHold else { return }
                // A hold does nothing by itself (Look Up opens on text a
                // moment later, `pressBegan`), and its release must not
                // count as a tap on the page (turn, bars).
                session.holdConsumesRelease = true
            }, including: gestureMask)
            // Where the finger is, for a hold on text; when it lifts, the
            // release has been ignored and later taps work.
            .simultaneousGesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { value in
                    if touch == nil {
                        touch = value.startLocation
                        pressBegan(at: value.startLocation)
                    } else if let press, press.owns {
                        dragSelection(press, to: value.location)
                    } else if hypot(value.translation.width, value.translation.height) > Self.holdSlop {
                        cancelPress()
                    }
                }
                .onEnded { _ in
                    touch = nil
                    if press?.owns == true {
                        // Held then dragged (or just held): Look Up is open
                        // on what the finger chose; the release does nothing.
                        session.holdConsumesRelease = true
                        holdTask?.cancel()
                        holdTask = nil
                        press = nil
                        ring = nil
                        session.lookup.endPress()
                        // A beat later, so the readers' own drag endings
                        // still see that the drag was Look Up's.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            session.lookup.releaseTouch()
                            session.holdConsumesRelease = false
                        }
                        return
                    }
                    // A finger lifted after a hold (past the page hold's
                    // 0.4 s) while the text under it is still being read:
                    // the read goes on and Look Up opens when it's done
                    // (a read can take longer than the hold).
                    if let press, press.reading, press.elapsed >= ReaderTouch.holdDuration {
                        press.lifted = true
                        session.lookup.endPress()
                    } else {
                        cancelPress()
                    }
                    guard session.holdConsumesRelease else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { session.holdConsumesRelease = false }
                }, including: gestureMask)
            .overlay { ringLayer }
    }

    /// The ring at the finger, placed in this view's own space.
    private var ringLayer: some View {
        GeometryReader { geo in
            if let ring {
                let origin = geo.frame(in: .global).origin
                LookupHoldRing(ring: ring)
                    .position(x: ring.point.x - origin.x, y: ring.point.y - origin.y)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// While ink is being drawn, the page's own gestures stay out of the way.
    private var gestureMask: GestureMask {
        annotations?.blocksReaderGestures == true ? .subviews : .all
    }

    private var canHold: Bool {
        session.loadState == .loaded && session.edge == nil && !session.isMenuPresented && !session.isTutorial
            && annotations?.inkTouchIsRecent != true && annotations?.fingerDraws != true
    }

    /// A finger came down with Look Up on: the part of the page under it is
    /// read; on Japanese text the bubble fills in for the rest of the hold,
    /// and if the finger stays, Look Up opens on it. Look Up off: nothing
    /// happens here.
    private func pressBegan(at point: CGPoint) {
        guard session.settings.lookUp, canHold else {
            Self.log.debug("hold: Look Up off or no hold here (lookUp \(session.settings.lookUp), canHold \(canHold))")
            return
        }
        guard let spot = lookupSpot(at: point) else {
            Self.log.debug("hold: no page under \(Double(point.x)), \(Double(point.y))")
            return
        }
        holdTask?.cancel()
        let current = Press()
        press = current
        let hold = LookupSession.holdDuration
        ring = HoldRing(point: point, start: .now, duration: hold)
        holdTask = Task { @MainActor in
            // A move, or a lift before the hold passed, cancels this task (`cancelPress`).
            let hit = await session.lookup.read(at: spot)
            current.reading = false
            Self.log.debug("hold: read at \(spot.x), \(spot.y) found \(hit == nil ? "nothing" : "a bubble", privacy: .public), cancelled \(Task.isCancelled), lifted \(current.lifted)")
            guard let hit, !Task.isCancelled else {
                // No text under the finger: the ring goes; the hold does nothing.
                if !Task.isCancelled { ring = nil }
                return
            }
            if current.lifted {
                // Held, then let go before the read finished: open now.
                open(hit, after: current, consumesRelease: false)
                return
            }
            current.hit = hit
            // The panel opens as soon as both the hold and the read are
            // done: no extra wait after a read that outlasted the hold.
            if hold - current.elapsed > 0.02 {
                session.lookup.beginPress(hit, duration: hold - current.elapsed, start: current.elapsed / hold)
            }
            // Past the page hold, the finger's moves are Look Up's (hold then drag).
            let untilOwned = max(0, ReaderTouch.holdDuration - current.elapsed)
            if untilOwned > 0 { try? await Task.sleep(for: .seconds(untilOwned)) }
            guard !Task.isCancelled, session.lookup.pressing == hit || session.lookup.pressing == nil else { return }
            current.owns = true
            session.lookup.holdTouch()
            let rest = hold - current.elapsed
            if rest > 0.02 {
                try? await Task.sleep(for: .seconds(rest))
                guard !Task.isCancelled, session.lookup.pressing == hit else { return }
            }
            open(hit, after: current)
        }
    }

    /// The hold on text opens Look Up: a tap of feedback, and (with the
    /// finger still down) its release doesn't count as a tap on the page.
    private func open(_ hit: LookupSession.Hit, after press: Press, consumesRelease: Bool = true) {
        Self.log.debug("hold: Look Up opens \(Int(press.elapsed * 1000)) ms after the finger came down")
        ring = nil
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        if consumesRelease { session.holdConsumesRelease = true }
        session.lookup.select(hit)
    }

    /// The held finger moved: Look Up opens now if the bubble was still
    /// filling in, and the selection follows the finger (a light tick each
    /// time the card changes).
    private func dragSelection(_ press: Press, to point: CGPoint) {
        if session.lookup.pressing != nil, let hit = press.hit {
            holdTask?.cancel()
            holdTask = nil
            open(hit, after: press)
        }
        guard session.lookup.selection != nil, let spot = lookupSpot(at: point) else { return }
        if session.lookup.drag(to: spot) { UISelectionFeedbackGenerator().selectionChanged() }
    }

    /// The finger moved or lifted: the read stops and Look Up doesn't open.
    private func cancelPress() {
        holdTask?.cancel()
        holdTask = nil
        press = nil
        ring = nil
        session.lookup.endPress()
        session.lookup.releaseTouch()
    }

    /// The page point under the finger: the vertical reader asks its strip
    /// (UIKit), the page reader the pages' overlays.
    private func lookupSpot(at point: CGPoint) -> LookupSession.Spot? {
        switch session.settings.mode {
        case .webtoon: return session.webtoonInput?.lookupSpot(atWindowPoint: point)
        case .paged: return session.lookup.spot(atScreen: point)
        }
    }
}

/// Share Page: the page on screen at a good sharing size, in the system
/// share sheet. In the reader options' header (iPhone and iPad).
///
/// With annotations shown and ink on the page, the shared picture carries
/// the visible layers drawn on top (`AnnotatedPageRenderer`); otherwise
/// it is the plain page. In a two-page spread it is the current page only.
struct ReaderShareButton: View {
    let session: ReaderSession
    @Environment(\.imagePipeline) private var pipeline
    /// The open chapter's ink; nil in the book reader.
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    @State private var sharing: SharedPage?
    @State private var loading = false

    var body: some View {
        Button {
            Task { await share() }
        } label: {
            Image(systemName: "square.and.arrow.up")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                // The glyph's trailing edge on the rows' trailing line; the
                // whole 44 pt square is the target.
                .frame(width: Size.minTarget, height: Size.minTarget, alignment: .trailing)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(loading || session.loadState != .loaded || session.pageCount == 0)
        .accessibilityLabel("Share Page")
        .accessibilityIdentifier("reader.menu.share")
        .sheet(item: $sharing) { page in
            ActivitySheet(items: page.items)
                .presentationDetents([.medium, .large]) // sheet-ok: the share sheet draws its own header; a tap outside still closes it
        }
    }

    private func share() async {
        let index = session.currentPage
        guard !loading, let url = session.page(index)?.url else { return }
        loading = true
        defer { loading = false }
        let images = PageImages(pipeline: pipeline, server: session.server,
                                targetSize: CGSize(width: 2048, height: 2048))
        guard let loaded = try? await images.load(url) else {
            session.show(ReaderNotice(text: "Couldn't load the page", systemImage: "exclamationmark.triangle"))
            return
        }
        let drawings = annotations?.visibleDrawings(page: index) ?? []
        // The page hidden under the ink (layers page): the tracing alone,
        // on white at the page's size, as a named PNG file.
        if annotations?.hidesPage == true {
            let image = AnnotatedPageRenderer.image(page: loaded.cgImage, drawings: drawings, paperOnly: true)
            let name = AnnotationExport.tracingFileName(seriesTitle: session.series.title,
                                                        chapterTitle: session.chapter.title, page: index)
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("TracingShare", isDirectory: true)
            try? FileManager.default.removeItem(at: folder)
            let file = folder.appendingPathComponent(name)
            if (try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)) != nil,
               let data = image.pngData(), (try? data.write(to: file)) != nil {
                sharing = SharedPage(items: [file])
                return
            }
        }
        sharing = SharedPage(items: [AnnotatedPageRenderer.image(page: loaded.cgImage, drawings: drawings)])
    }
}

private struct SharedPage: Identifiable {
    let id = UUID()
    /// The picture, or the tracing's PNG file.
    let items: [Any]
}

/// The system share sheet.
struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}

/// One hold's ring: where the finger came down (global points), when, and
/// the hold's length.
struct HoldRing: Equatable {
    var point: CGPoint
    var start: Date
    var duration: Double
}

/// A ring around the finger, wide enough to show past a fingertip, that
/// fills in over the hold, so a hold shows it is working from the start,
/// before the text under it has been read (John, 2026-12-05: "almost a
/// second for the look up hold box to show up"). It waits `delay` before
/// it shows, so a tap that turns the page never flashes it. With Reduce
/// Motion it shows whole, without filling.
struct LookupHoldRing: View {
    let ring: HoldRing
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A tap is shorter than this; a hold shows its ring after it.
    static let delay = 0.15
    static let diameter: CGFloat = 72
    static let lineWidth: CGFloat = 4

    var body: some View {
        TimelineView(.animation) { context in
            let elapsed = context.date.timeIntervalSince(ring.start)
            let progress = reduceMotion ? 1 : min(1, max(0, elapsed / ring.duration))
            ZStack {
                Circle().stroke(Color.accentColor.opacity(0.25), lineWidth: Self.lineWidth)
                Circle()
                    .trim(from: 0, to: progress)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
            .frame(width: Self.diameter, height: Self.diameter)
            .shadow(color: .black.opacity(0.25), radius: 3)
            .opacity(elapsed < Self.delay ? 0 : min(1, (elapsed - Self.delay) / 0.08))
        }
        .accessibilityIdentifier("reader.lookup.holdRing")
    }
}
