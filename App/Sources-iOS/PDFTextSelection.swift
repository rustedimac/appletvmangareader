import NaturalLanguage
import PDFKit
import SwiftUI
import UIKit
import MangaCore

/// Text selection on PDF pages in the image readers, iPhone and iPad
/// (docs/LOOKUP.md "PDF text"). The page on screen is a picture of the PDF
/// page (`LocalPDFRenderer`); the words come from the PDF file itself,
/// through PDFKit, at the point the finger holds.
///
/// A hold on a word selects it, as on book text (`PDFTextHoldLayer`):
/// after 0.45 s, with a tap of feedback. Then the finger's
/// moves extend the selection word by word (hold then drag); when it lifts,
/// a menu offers Copy, Look Up and Share. A touch anywhere else drops it.
///
/// Only a PDF the app already holds whole on the device has words: the
/// `book.pdf` beside the drawn pages (Kavita, OPDS, Calibre and folders),
/// or a `PDFFileSource` file that is a local file. A page without words
/// (a scanned page) says so the first time it's held; with Look Up on, the
/// hold reads the picture instead (OCR), as on a manga page.
@MainActor
@Observable
final class PDFTextSelection {
    /// What a hold found under the finger.
    enum Found {
        /// A word under the finger (`PDFTextHoldLayer` picks it).
        case word
        /// The page has no words at all: a scanned page.
        case pictureOnly
        /// No PDF file to read, or no word under the finger.
        case nothing
    }

    /// The text picked, and its lines as rectangles on screen.
    struct Picked {
        var text: String
        var rects: [CGRect]
        /// The PDF page it's on, and its characters in the page's text
        /// (`PDFPage.string`): a highlight's `section` and `start..<end`.
        var page: Int
        var range: Range<Int>
        var bounds: CGRect { rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) } }
    }

    private(set) var picked: Picked?
    /// The finger is still down: the menu waits for it to lift.
    private(set) var isSelecting = false
    /// The window's safe area when the pick began: the menu keeps clear of
    /// the reader's bars, which float over a full-height page.
    @ObservationIgnored var safeArea = UIEdgeInsets.zero

    /// The highlight whose card (colour, note) is open.
    var openHighlight: UUID?
    /// The words it was opened from, in the window: the Mac's card points at them.
    var openHighlightPlace: CGRect?
    /// The picked words, once Look Up is open on them.
    var lookUp: String?

    @ObservationIgnored private var document: PDFDocument?
    @ObservationIgnored private var opened: String?
    /// Where the hold began, for extending from it.
    @ObservationIgnored private var anchor: (word: PDFSelection, page: PDFPage, point: CGPoint, spot: LookupSession.Spot)?
    /// "No text on this page" is said once a chapter.
    @ObservationIgnored private var toldPictureOnly: String?

    /// What's under a held spot, once the chapter's PDF is open.
    func find(at spot: LookupSession.Spot, in session: ReaderSession) async -> Found {
        guard await document(for: session) != nil, let page = page(for: spot, in: session) else { return .nothing }
        if word(at: spot, in: session) != nil { return .word }
        let hasText = !(page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText ? .nothing : .pictureOnly
    }

    /// Opens the chapter's PDF ahead of a hold, which can't wait for it.
    func prepare(_ session: ReaderSession) async { _ = await document(for: session) }

    /// The word under a spot, from the PDF if it's open.
    func word(at spot: LookupSession.Spot, in session: ReaderSession) -> (word: PDFSelection, page: PDFPage, point: CGPoint)? {
        guard let page = page(for: spot, in: session) else { return nil }
        let point = Self.pagePoint(x: spot.x, y: spot.y, on: page)
        // PDFKit may answer with the nearest word: only one under the finger counts.
        guard let word = Self.word(on: page, at: point, skipsSpace: true), word.bounds(for: page).insetBy(dx: -8, dy: -8).contains(point),
              !(word.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return (word, page, point)
    }

    /// PDFKit's word there, or the nearest one. `skipsSpace` (the Mac): on the
    /// space before a word, that word, as a drag may begin there.
    private static func word(on page: PDFPage, at point: CGPoint, skipsSpace: Bool = false) -> PDFSelection? {
        #if targetEnvironment(macCatalyst)
        // `selectionForWord` stops the app there (macOS 26.6): it calls a
        // method Mac Catalyst doesn't have.
        let index = page.characterIndex(at: point)
        guard index >= 0, let text = page.string, let at = Range(NSRange(location: index, length: 1), in: text),
              let start = text[at.lowerBound...].firstIndex(where: { !$0.isWhitespace }), skipsSpace || start == at.lowerBound else { return nil }
        let words = NLTokenizer(unit: .word)
        words.string = text
        return page.selection(for: NSRange(words.tokenRange(at: start), in: text))
        #else
        page.selectionForWord(at: point)
        #endif
    }

    private func page(for spot: LookupSession.Spot, in session: ReaderSession) -> PDFPage? {
        guard opened == session.chapter.id, let document,
              let index = session.pages.first(where: { $0.url.absoluteString == spot.page })?.index else { return nil }
        return document.page(at: index)
    }

    /// The hold passed on a word: it's picked, and the finger's moves extend it.
    func begin(_ word: PDFSelection, page: PDFPage, point: CGPoint, spot: LookupSession.Spot) {
        // Another pick: the Mac's card is the one before's.
        if lookUp != nil { lookUp = nil }
        // Begun on the space before it (the Mac), the pick starts at the word.
        let box = word.bounds(for: page)
        anchor = (word, page, Platform.isMac && !box.contains(point) ? CGPoint(x: box.minX + 1, y: box.midY) : point, spot)
        isSelecting = true
        show(word, page: page, spot: spot)
    }

    /// The held finger moved to `spot`: the pick runs from the held word to
    /// the word under the finger.
    func extend(to spot: LookupSession.Spot) {
        guard let anchor, spot.page == anchor.spot.page else { return }
        let point = Self.pagePoint(x: spot.x, y: spot.y, on: anchor.page)
        let selection = anchor.word.copy() as! PDFSelection
        if let run = anchor.page.selection(from: anchor.point, to: point) { selection.add(run) }
        if let word = Self.word(on: anchor.page, at: point) { selection.add(word) }
        show(selection, page: anchor.page, spot: anchor.spot)
    }

    /// The finger lifted: the menu shows.
    func finish() { isSelecting = false }

    func clear() {
        anchor = nil
        isSelecting = false
        if picked != nil { picked = nil }
        // The Mac's cards point at words here. A sheet stays when the screen turns.
        guard Platform.isMac else { return }
        if lookUp != nil { lookUp = nil }
        if openHighlight != nil { openHighlight = nil }
    }

    /// True the first time a chapter's picture-only page is held.
    func shouldTellPictureOnly(_ session: ReaderSession) -> Bool {
        guard toldPictureOnly != session.chapter.id else { return false }
        toldPictureOnly = session.chapter.id
        return true
    }

    private func show(_ selection: PDFSelection, page: PDFPage, spot: LookupSession.Spot) {
        guard let text = selection.string, !text.isEmpty, let index = document?.index(for: page) else { return }
        let ranges = (0..<selection.numberOfTextRanges(on: page)).map { selection.range(at: $0, on: page) }
            .filter { $0.location != NSNotFound && $0.length > 0 }
        guard let start = ranges.map(\.location).min(), let end = ranges.map(NSMaxRange).max() else { return }
        let rects = Self.lineBoxes(selection, on: page).map(spot.toScreen)
        picked = Picked(text: text, rects: rects, page: index, range: start..<end)
    }

    /// A selection's lines on its page, in page fractions (top-left origin, as drawn).
    static func lineBoxes(_ selection: PDFSelection, on page: PDFPage) -> [TextBox] {
        let size = displaySize(of: page)
        guard size.width > 0, size.height > 0 else { return [] }
        let transform = page.transform(for: .cropBox)
        return selection.selectionsByLine().map { line in
            let r = line.bounds(for: page).applying(transform).standardized
            // PDF space runs up from the bottom; page fractions run down from the top.
            return TextBox(x: r.minX / size.width, y: 1 - r.maxY / size.height,
                           width: r.width / size.width, height: r.height / size.height)
        }
    }

    /// Where a chapter's highlights are drawn, by page address, once its
    /// PDF is open (`LookupSession.pdfMarks`).
    func marks(_ highlights: [BookHighlight], in session: ReaderSession) -> [String: [PDFHighlightMark]] {
        guard opened == session.chapter.id, let document else { return [:] }
        var marks: [String: [PDFHighlightMark]] = [:]
        for h in highlights where h.isPlaced {
            guard let address = session.pages.first(where: { $0.index == h.section })?.url.absoluteString,
                  let page = document.page(at: h.section),
                  let selection = page.selection(for: NSRange(location: h.start, length: h.end - h.start)) else { continue }
            marks[address, default: []].append(PDFHighlightMark(color: h.color, boxes: Self.lineBoxes(selection, on: page)))
        }
        return marks
    }

    /// The PDF behind the open chapter, opened once it's whole on the
    /// device (off the main thread). Nil when it's locked or not there yet.
    private func document(for session: ReaderSession) async -> PDFDocument? {
        guard opened != session.chapter.id else { return document }
        document = nil
        let chapter = session.chapter.id
        guard await Self.file(for: session) != nil else { return nil }
        opened = chapter
        document = await Self.open(session)
        return document
    }

    /// The open chapter's PDF, or nil when it's locked or not whole on the
    /// device.
    static func open(_ session: ReaderSession) async -> PDFDocument? {
        guard let file = await file(for: session),
              let doc = await Task.detached(priority: .userInitiated, operation: { PDFDocument(url: file) }).value,
              !doc.isLocked || doc.unlock(withPassword: "") else { return nil }
        return doc
    }

    private static func file(for session: ReaderSession) async -> URL? {
        if let page = session.pages.first?.url, page.isFileURL {
            let whole = page.deletingLastPathComponent().appendingPathComponent("book.pdf")
            return FileManager.default.fileExists(atPath: whole.path) ? whole : nil
        }
        guard let source = session.server.unfiltered as? PDFFileSource,
              let url = try? await source.pdfFileRequest(for: session.chapter).url, url.isFileURL else { return nil }
        return url
    }

    /// The page's crop box as drawn: rotation applied, origin at zero.
    static func displaySize(of page: PDFPage) -> CGSize {
        page.bounds(for: .cropBox).applying(page.transform(for: .cropBox)).standardized.size
    }

    /// A point in page fractions (top-left origin, as drawn) in the page's own PDF space.
    static func pagePoint(x: Double, y: Double, on page: PDFPage) -> CGPoint {
        let size = displaySize(of: page)
        let drawn = CGPoint(x: x * size.width, y: (1 - y) * size.height)
        return drawn.applying(page.transform(for: .cropBox).inverted())
    }
}

/// A saved highlight's lines on a PDF page, in page fractions.
struct PDFHighlightMark: Equatable {
    var color: BookHighlightColor
    var boxes: [TextBox]
}

/// The pick on screen: its lines tinted and, once the finger lifts, a
/// small glass menu above them (below near the top): Copy, Highlight (Edit
/// Highlight on words already in one), Look Up and Share, as on book text
/// (`BookSelectionOverlay`).
struct PDFSelectionOverlay: View {
    let selection: PDFTextSelection
    /// "Highlight", or "Edit Highlight" when the pick is inside one.
    let highlightTitle: String
    let onHighlight: (PDFTextSelection.Picked) -> Void
    /// The Mac: a click at this place of the window, with Look Up's card open.
    let lookUpNext: (CGPoint) -> Void
    @State private var menuWidth: CGFloat = 320

    var body: some View {
        GeometryReader { geo in
            if let picked = selection.picked {
                let origin = geo.frame(in: .global).origin
                let rects = picked.rects.map { $0.offsetBy(dx: -origin.x, dy: -origin.y) }
                ZStack(alignment: .topLeading) {
                    ForEach(Array(rects.enumerated()), id: \.offset) { _, rect in
                        Rectangle()
                            .fill(Color.accentColor.opacity(0.3))
                            .frame(width: rect.width, height: rect.height)
                            .position(x: rect.midX, y: rect.midY)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                    if !selection.isSelecting {
                        // A touch anywhere off the menu drops the pick as it
                        // lands and does nothing else (no page turn, no bars);
                        // held on a word, it picks again (`PDFTextHoldLayer`).
                        Color.clear
                            .contentShape(Rectangle())
                            #if targetEnvironment(macCatalyst)
                            // The drag that picked it would clear it at once.
                            .onTapGesture(coordinateSpace: .global) { place in
                                let goesOn = selection.lookUp != nil
                                selection.clear()
                                // Once the card is gone: an open one wouldn't move.
                                if goesOn { Task { lookUpNext(place) } }
                            }
                            #else
                            .gesture(DragGesture(minimumDistance: 0).onChanged { _ in selection.clear() })
                            #endif
                            .accessibilityHidden(true)
                        menu(picked)
                            .fixedSize()
                            .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { menuWidth = $0 }
                            .position(menuCenter(picked.bounds.offsetBy(dx: -origin.x, dy: -origin.y), size: geo.size))
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: selection.isSelecting)
            }
        }
        // Touches go to the page unless there's a menu to tap.
        .allowsHitTesting(selection.picked != nil)
        #if targetEnvironment(macCatalyst)
        .macWordCard(isPresented: asksLookUp, at: selection.picked?.bounds, isInWindow: true) {
            if let lookUp = selection.lookUp { MacFittedCard { BookLookupSheet(text: lookUp) } }
        }
        #else
        .sheet(isPresented: asksLookUp) {
            if let lookUp = selection.lookUp { BookLookupSheet(text: lookUp) }
        }
        #endif
    }

    private var asksLookUp: Binding<Bool> { Binding(get: { selection.lookUp != nil }, set: { if !$0 { selection.lookUp = nil } }) }

    private func menu(_ picked: PDFTextSelection.Picked) -> some View {
        let text = picked.text
        return HStack(spacing: 0) {
            button("Copy", id: "pdf.selection.copy") {
                UIPasteboard.general.string = text
                selection.clear()
            }
            Divider().frame(height: Size.minTarget / 2)
            button(highlightTitle, id: "pdf.selection.highlight") {
                selection.clear()
                onHighlight(picked)
            }
            Divider().frame(height: Size.minTarget / 2)
            button("Look Up", id: "pdf.selection.lookUp") { selection.lookUp = text }
            Divider().frame(height: Size.minTarget / 2)
            ShareLink(item: text) { label("Share") }
                .buttonStyle(.plain)
                .accessibilityIdentifier("pdf.selection.share")
        }
        .font(AppFont.ui(.subheadline, weight: .semibold))
        .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
        .readerPlate(in: Capsule())
        .glassChrome(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("pdf.selection.menu")
    }

    private func button(_ title: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(title) }
            .buttonStyle(.plain)
            .accessibilityIdentifier(id)
    }

    private func label(_ title: String) -> some View {
        Text(title)
            .padding(.horizontal, Space.m)
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
    }

    /// Above the pick, or below it when there's no room; kept on screen,
    /// clear of the top and bottom bars.
    private func menuCenter(_ bounds: CGRect, size: CGSize) -> CGPoint {
        let half = Size.minTarget / 2
        let gap = Space.s + half
        let bar = Space.xs + ReaderBarMetrics.height + Space.s
        let top = selection.safeArea.top + bar, bottom = size.height - selection.safeArea.bottom - bar
        let above = bounds.minY - gap
        let y = above - half > top ? above : bounds.maxY + gap
        let side = menuWidth / 2 + Space.s
        let x = min(max(bounds.midX, side), max(side, size.width - side))
        return CGPoint(x: x, y: min(y, bottom - half))
    }
}

/// The hold on PDF words: the book reader's window long-press
/// (`BookTextHold`), which begins only on a word. A SwiftUI gesture lost the
/// finger after 0.2 s on iPad and on a sideways iPhone, so the pick never
/// came. Its location is in window points, as `lookupSpot` takes them.
struct PDFTextHoldLayer: UIViewRepresentable {
    let session: ReaderSession
    let selection: PDFTextSelection
    let canHold: Bool
    let spot: (CGPoint) -> LookupSession.Spot?

    func makeUIView(context: Context) -> BookTextHold { BookTextHold() }

    func updateUIView(_ view: BookTextHold, context: Context) {
        #if targetEnvironment(macCatalyst)
        view.readingWindow = context.environment[MacReadingWindowModel.self]
        #endif
        let session = session, selection = selection, canHold = canHold, spot = spot
        view.canStart = { [weak view] point in
            guard let view, canHold, let at = spot(view.convert(point, to: nil)) else { return false }
            return selection.word(at: at, in: session) != nil
        }
        view.onPress = { [weak view] point, extend, _ in
            guard let view, let at = spot(view.convert(point, to: nil)) else { return }
            if extend {
                selection.extend(to: at)
            } else if let found = selection.word(at: at, in: session) {
                // The page neither swipes nor closes, and the release isn't a tap.
                session.lookup.holdTouch()
                session.holdConsumesRelease = true
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                selection.safeArea = view.window?.safeAreaInsets ?? .zero
                selection.begin(found.word, page: found.page, point: found.point, spot: at)
            } else {
                selection.clear()
            }
        }
        view.onEnd = {
            selection.finish()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                // Not a new hold that began meanwhile.
                guard !selection.isSelecting else { return }
                session.lookup.releaseTouch()
                session.holdConsumesRelease = false
            }
        }
    }
}
