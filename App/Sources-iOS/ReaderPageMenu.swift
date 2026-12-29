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
//
// PDF pages with words (`PDFTextSelection`): a hold on a word selects it
// instead, Look Up on or off, and a drag extends it; on lift, Copy, Look Up
// and Share. A scanned page reads the picture as above (Look Up on).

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
    /// Text picked on a PDF page.
    @State private var pdf = PDFTextSelection()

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

    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    func body(content: Content) -> some View {
        content
            #if targetEnvironment(macCatalyst)
            .contextMenu { if let window { MacPageMenu(window: window) } }
            .onAppear {
                window?.lookUp = { lookUpAtPointer() }
                window?.lookUpNext = { lookUpAtPointer(orCloses: true) }
                window?.highlight = {
                    guard let picked = pdf.picked else { return }
                    pdf.clear()
                    highlight(picked)
                }
                window?.closeCard = { [session, pdf] isOnPage in
                    pdf.openHighlight = nil
                    guard !isOnPage else { return }
                    pdf.lookUp = nil
                    session.lookup.dismiss()
                }
            }
            .modifier(PageSharing(session: session, page: { window?.sharedPage }, asks: Binding(get: { window?.sharesPage == true }, set: { window?.sharesPage = $0 })))
            #endif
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
            .background {
                if session.chapter.format == .pdf {
                    PDFTextHoldLayer(session: session, selection: pdf, canHold: canHold) { lookupSpot(at: $0) }
                }
            }
            // The PDF opens with the chapter; its highlights are found on
            // their pages again whenever one is added, recoloured or removed.
            .task(id: PDFMarksKey(chapter: session.chapter.id, pages: session.pages.count, highlights: pdfHighlights)) {
                guard session.chapter.format == .pdf else {
                    session.lookup.pdfMarks = [:]
                    return
                }
                await pdf.prepare(session)
                session.lookup.pdfMarks = pdf.marks(pdfHighlights, in: session)
            }
            // Outside the gestures above, so a tap on its menu isn't a touch off the pick.
            .overlay {
                if session.chapter.format == .pdf {
                    PDFSelectionOverlay(selection: pdf,
                                        highlightTitle: pdf.picked.flatMap(highlight(around:)) == nil
                                            ? "Highlight" : "Edit Highlight",
                                        onHighlight: { highlight($0) },
                                        lookUpNext: lookUpNext(at:))
                    highlightCard
                }
            }
            .animation(.easeOut(duration: 0.2), value: pdf.openHighlight)
            .onChange(of: session.currentPage) { pdf.clear() }
            .onAppear { session.lookup.pdfText = pdf }
            .onChange(of: session.chapter.id) {
                pdf.clear()
                pdf.openHighlight = nil
            }
            // The pick sits at fixed screen places: anything that moves the page drops it.
            .onChange(of: session.isZoomed) { pdf.clear() }
            .onGeometryChange(for: CGSize.self, of: { $0.size }) { _ in pdf.clear() }
    }

    /// The PDF's word at a place of the window: picked and looked up.
    private func lookUpNext(at place: CGPoint) {
        guard let spot = lookupSpot(at: place), let found = pdf.word(at: spot, in: session) else { return }
        pdf.begin(found.word, page: found.page, point: found.point, spot: spot)
        pdf.finish()
        pdf.lookUp = pdf.picked?.text
    }

    // MARK: PDF highlights (docs/BOOKS-AND-PDF.md, "PDF highlights")

    private struct PDFMarksKey: Equatable {
        var chapter: String
        var pages: Int
        var highlights: [BookHighlight]
    }

    /// This PDF chapter's highlights: a highlight's `section` is the PDF
    /// page and `start..<end` its characters in the page's text.
    private var pdfHighlights: [BookHighlight] {
        guard session.chapter.format == .pdf else { return [] }
        return session.model.bookHighlights(for: session.series.ref, chapterID: session.chapter.id)
    }

    /// The highlight the picked words are inside, if any.
    private func highlight(around picked: PDFTextSelection.Picked) -> BookHighlight? {
        pdfHighlights.first {
            $0.section == picked.page && $0.start <= picked.range.lowerBound && picked.range.upperBound <= $0.end
        }
    }

    /// Highlight in the pick's menu: marks the words in the colour used last
    /// in the chapter (yellow at first) and opens the card; Edit Highlight
    /// opens the card of the highlight they're in.
    private func highlight(_ picked: PDFTextSelection.Picked) {
        pdf.openHighlightPlace = picked.bounds
        if let existing = highlight(around: picked) {
            pdf.openHighlight = existing.id
            return
        }
        let new = BookHighlight(series: session.series, chapterID: session.chapter.id, chapterTitle: session.chapter.title,
                                section: picked.page, start: picked.range.lowerBound, end: picked.range.upperBound,
                                text: picked.text, color: .next(after: pdfHighlights))
        session.model.setBookHighlight(new)
        pdf.openHighlight = new.id
    }

    /// The open highlight's card above the bottom bar, as in the book reader;
    /// a tap anywhere else closes it (the note is kept).
    @ViewBuilder
    private var highlightCard: some View {
        let open = pdfHighlights.first { $0.id == pdf.openHighlight }
        #if targetEnvironment(macCatalyst)
        Color.clear
            .allowsHitTesting(false)
            .macWordCard(isPresented: Binding(get: { open != nil }, set: { if !$0 { pdf.openHighlight = nil } }),
                         at: pdf.openHighlightPlace, isInWindow: true) {
                if let open { BookHighlightCard(highlight: open) { pdf.openHighlight = nil }.id(open.id) }
            }
        #else
        if open != nil {
            Color.clear
                .contentShape(Rectangle())
                .ignoresSafeArea()
                .onTapGesture { pdf.openHighlight = nil }
                .accessibilityHidden(true)
        }
        ReaderPanelSlot(panel: open.map { highlight in
            AnyView(BookHighlightCard(highlight: highlight) { pdf.openHighlight = nil }.id(highlight.id))
        })
        // The page runs under the bars here: keep clear of the bottom bar
        // and the home indicator (the window's, kept when the pick began).
        .padding(.bottom, pdf.safeArea.bottom + Space.xs + ReaderBarMetrics.height)
        .frame(maxHeight: .infinity, alignment: .bottom)
        #endif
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
        if session.chapter.format == .pdf, canHold, let spot = lookupSpot(at: point) {
            pdfPressBegan(spot)
            return
        }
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
        holdTask = Task { @MainActor in _ = await lookUpHold(spot, current) }
    }

    /// A hold on a PDF page: a word under the finger is the window hold's
    /// (`PDFTextHoldLayer`); on a page with no words, Look Up reads the picture
    /// (when on), and if that finds nothing the page says it has no text.
    private func pdfPressBegan(_ spot: LookupSession.Spot) {
        holdTask?.cancel()
        let current = Press()
        press = current
        holdTask = Task { @MainActor in
            let found = await pdf.find(at: spot, in: session)
            guard !Task.isCancelled else { return }
            // A word: the window hold picks it (`PDFTextHoldLayer`), and
            // this press lets go so its moves don't release that hold.
            if case .word = found {
                if press === current { press = nil }
                return
            }
            if session.settings.lookUp, await lookUpHold(spot, current) { return }
            current.reading = false
            guard case .pictureOnly = found else { return }
            let rest = LookupSession.holdDuration - current.elapsed
            if rest > 0 { try? await Task.sleep(for: .seconds(rest)) }
            guard !Task.isCancelled, !current.lifted, pdf.shouldTellPictureOnly(session) else { return }
            session.show(ReaderNotice(text: "No text to select on this page", systemImage: "text.page.slash"))
        }
    }

    /// Reads the text under a hold and opens Look Up on it when the hold
    /// lasts `LookupSession.holdDuration`. False when there's no text there.
    /// A move, or a lift before the hold passed, cancels it (`cancelPress`).
    private func lookUpHold(_ spot: LookupSession.Spot, _ current: Press) async -> Bool {
        let hold = LookupSession.holdDuration
        let hit = await session.lookup.read(at: spot)
        current.reading = false
        Self.log.debug("hold: read at \(spot.x), \(spot.y) found \(hit == nil ? "nothing" : "a bubble", privacy: .public), cancelled \(Task.isCancelled), lifted \(current.lifted)")
        guard let hit else { return false }
        guard !Task.isCancelled else { return true }
        if current.lifted {
            // Held, then let go before the read finished: open now.
            open(hit, after: current, consumesRelease: false)
            return true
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
        guard !Task.isCancelled, session.lookup.pressing == hit || session.lookup.pressing == nil else { return true }
        current.owns = true
        session.lookup.holdTouch()
        let rest = hold - current.elapsed
        if rest > 0.02 {
            try? await Task.sleep(for: .seconds(rest))
            guard !Task.isCancelled, session.lookup.pressing == hit else { return true }
        }
        open(hit, after: current)
        return true
    }

    /// The hold on text opens Look Up: a tap of feedback, and (with the
    /// finger still down) its release doesn't count as a tap on the page.
    private func open(_ hit: LookupSession.Hit, after press: Press, consumesRelease: Bool = true) {
        Self.log.debug("hold: Look Up opens \(Int(press.elapsed * 1000)) ms after the finger came down")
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

    #if targetEnvironment(macCatalyst)
    /// Look Up in the menus: what the pointer is on. `orCloses`: a click with
    /// the card open goes to another word, and closes it beside one.
    private func lookUpAtPointer(orCloses: Bool = false) {
        guard canHold, let window else { return }
        let spot = lookupSpot(at: window.pointer)
        Task {
            guard let spot, let hit = await session.lookup.read(at: spot) else {
                if orCloses { return session.lookup.dismiss() }
                return session.show(ReaderNotice(text: "No text found there", systemImage: "text.page.slash"))
            }
            session.lookup.select(hit)
        }
    }
    #endif

    /// The finger moved or lifted: the read stops and Look Up doesn't open.
    private func cancelPress() {
        holdTask?.cancel()
        holdTask = nil
        // Only its own hold: a PDF word's window hold may own the finger.
        let held = press != nil
        press = nil
        session.lookup.endPress()
        if held { session.lookup.releaseTouch() }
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
///
/// A PDF read as pages also offers Share Book… (the whole original PDF):
/// the button opens a menu with both.
struct ReaderShareButton: View {
    let session: ReaderSession
    @Environment(AppModel.self) private var model
    @State private var bookShare: BookShareRequest?
    /// Set to share the page; off again once its picture is ready.
    @State private var loading = false

    private var pageUnavailable: Bool { loading || session.loadState != .loaded || session.pageCount == 0 }

    var body: some View {
        Group {
            if session.chapter.format == .pdf, model.offersBookShare(session.chapter) {
                Menu {
                    Button {
                        loading = true
                    } label: {
                        Label("Share Page", panelImage: "photo.on.rectangle")
                    }
                    .disabled(pageUnavailable)
                    .accessibilityIdentifier("reader.menu.sharePage")
                    Button {
                        bookShare = model.bookShare(session.chapter, seriesTitle: session.series.title)
                    } label: {
                        Label("Share Book…", panelImage: "book")
                    }
                    .accessibilityIdentifier("reader.menu.shareBook")
                } label: {
                    ReaderHeaderShareGlyph()
                }
                .accessibilityLabel("Share")
            } else {
                Button {
                    loading = true
                } label: {
                    ReaderHeaderShareGlyph()
                }
                .disabled(pageUnavailable)
                .accessibilityLabel("Share Page")
            }
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("reader.menu.share")
        .modifier(PageSharing(session: session, asks: $loading))
        .bookShare($bookShare)
    }
}

/// Shares the page on screen when `asks` turns on.
private struct PageSharing: ViewModifier {
    let session: ReaderSession
    /// nil: the one on screen.
    var page: () -> Int? = { nil }
    @Binding var asks: Bool
    @Environment(\.imagePipeline) private var pipeline
    /// The open chapter's ink; nil in the book reader.
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    @State private var sharing: SharedPage?

    func body(content: Content) -> some View {
        content
            .sheet(item: $sharing) { page in
                ActivitySheet(items: page.items)
                    .presentationDetents([.medium, .large]) // sheet-ok: the share sheet draws its own header; a tap outside still closes it
            }
            .onChange(of: asks) { _, asks in if asks { Task { await share() } } }
    }

    private func share() async {
        let index = page() ?? session.currentPage
        defer { asks = false }
        guard let url = session.page(index)?.url else { return }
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
