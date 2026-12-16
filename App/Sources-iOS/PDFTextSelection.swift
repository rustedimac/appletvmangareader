import PDFKit
import SwiftUI
import UIKit
import MangaCore

/// Text selection on PDF pages in the image readers, iPhone and iPad
/// (docs/LOOKUP.md "PDF text"). The page on screen is a picture of the PDF
/// page (`LocalPDFRenderer`); the words come from the PDF file itself,
/// through PDFKit, at the point the finger holds.
///
/// A hold on a word selects it, as a hold on Japanese text opens Look Up:
/// after the Look Up hold time, with a tap of feedback. Then the finger's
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
        /// The word under the finger.
        case word(PDFSelection, PDFPage, CGPoint)
        /// The page has no words at all: a scanned page.
        case pictureOnly
        /// No PDF file to read, or no word under the finger.
        case nothing
    }

    /// The text picked, and its lines as rectangles on screen.
    struct Picked {
        var text: String
        var rects: [CGRect]
        var bounds: CGRect { rects.dropFirst().reduce(rects.first ?? .zero) { $0.union($1) } }
    }

    private(set) var picked: Picked?
    /// The finger is still down: the menu waits for it to lift.
    private(set) var isSelecting = false

    @ObservationIgnored private var document: PDFDocument?
    @ObservationIgnored private var opened: String?
    /// Where the hold began, for extending from it.
    @ObservationIgnored private var anchor: (word: PDFSelection, page: PDFPage, point: CGPoint, spot: LookupSession.Spot)?
    /// "No text on this page" is said once a chapter.
    @ObservationIgnored private var toldPictureOnly: String?

    /// The word under a held spot, if the page has words.
    func find(at spot: LookupSession.Spot, in session: ReaderSession) async -> Found {
        guard let document = await document(for: session),
              let index = session.pages.first(where: { $0.url.absoluteString == spot.page })?.index,
              let page = document.page(at: index) else { return .nothing }
        let point = Self.pagePoint(x: spot.x, y: spot.y, on: page)
        // PDFKit may answer with the nearest word: only one under the finger counts.
        if let word = page.selectionForWord(at: point), word.bounds(for: page).insetBy(dx: -8, dy: -8).contains(point),
           !(word.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .word(word, page, point)
        }
        let hasText = !(page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasText ? .nothing : .pictureOnly
    }

    /// The hold passed on a word: it's picked, and the finger's moves extend it.
    func begin(_ word: PDFSelection, page: PDFPage, point: CGPoint, spot: LookupSession.Spot) {
        anchor = (word, page, point, spot)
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
        if let word = anchor.page.selectionForWord(at: point) { selection.add(word) }
        show(selection, page: anchor.page, spot: anchor.spot)
    }

    /// The finger lifted: the menu shows.
    func finish() { isSelecting = false }

    func clear() {
        anchor = nil
        isSelecting = false
        if picked != nil { picked = nil }
    }

    /// True the first time a chapter's picture-only page is held.
    func shouldTellPictureOnly(_ session: ReaderSession) -> Bool {
        guard toldPictureOnly != session.chapter.id else { return false }
        toldPictureOnly = session.chapter.id
        return true
    }

    private func show(_ selection: PDFSelection, page: PDFPage, spot: LookupSession.Spot) {
        let size = Self.displaySize(of: page)
        guard size.width > 0, size.height > 0, let text = selection.string, !text.isEmpty else { return }
        let transform = page.transform(for: .cropBox)
        let rects = selection.selectionsByLine().map { line -> CGRect in
            let r = line.bounds(for: page).applying(transform).standardized
            // PDF space runs up from the bottom; page fractions run down from the top.
            return spot.toScreen(TextBox(x: r.minX / size.width, y: 1 - r.maxY / size.height,
                                         width: r.width / size.width, height: r.height / size.height))
        }
        picked = Picked(text: text, rects: rects)
    }

    /// The PDF behind the open chapter, opened once it's whole on the
    /// device (off the main thread). Nil when it's locked or not there yet.
    private func document(for session: ReaderSession) async -> PDFDocument? {
        guard opened != session.chapter.id else { return document }
        document = nil
        guard let file = await Self.file(for: session) else { return nil }
        opened = session.chapter.id
        let doc = await Task.detached(priority: .userInitiated) { PDFDocument(url: file) }.value
        if let doc, !doc.isLocked || doc.unlock(withPassword: "") { document = doc }
        return document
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

/// The pick on screen: its lines tinted and, once the finger lifts, a
/// small glass menu above them (below near the top): Copy, Look Up and
/// Share, as on book text (`BookSelectionOverlay`).
struct PDFSelectionOverlay: View {
    let selection: PDFTextSelection
    @State private var lookUp: String?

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
                        menu(picked.text)
                            .fixedSize()
                            .position(menuCenter(picked.bounds.offsetBy(dx: -origin.x, dy: -origin.y), size: geo.size))
                            .transition(.opacity)
                    }
                }
                .animation(.easeOut(duration: 0.15), value: selection.isSelecting)
            }
        }
        // Touches go to the page unless there's a menu to tap.
        .allowsHitTesting(selection.picked != nil)
        .sheet(isPresented: Binding(get: { lookUp != nil }, set: { if !$0 { lookUp = nil } })) {
            if let lookUp { BookLookupSheet(text: lookUp) }
        }
    }

    private func menu(_ text: String) -> some View {
        HStack(spacing: 0) {
            button("Copy", id: "pdf.selection.copy") {
                UIPasteboard.general.string = text
                selection.clear()
            }
            Divider().frame(height: Size.minTarget / 2)
            button("Look Up", id: "pdf.selection.lookUp") { lookUp = text }
            Divider().frame(height: Size.minTarget / 2)
            ShareLink(item: text) { label("Share") }
                .accessibilityIdentifier("pdf.selection.share")
        }
        .font(AppFont.ui(.subheadline, weight: .semibold))
        .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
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

    /// Above the pick, or below it when there's no room; kept on screen.
    private func menuCenter(_ bounds: CGRect, size: CGSize) -> CGPoint {
        let half = Size.minTarget / 2
        let gap = Space.s + half
        let above = bounds.minY - gap
        let y = above - half > Space.xl ? above : bounds.maxY + gap
        let x = min(max(bounds.midX, 120), max(120, size.width - 120))
        return CGPoint(x: x, y: min(y, size.height - Space.xl - half))
    }
}
