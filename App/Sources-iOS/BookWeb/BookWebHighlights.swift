import UIKit
import WebKit
import MangaCore

/// A highlight's line boxes on the page in view, in the web view's
/// coordinates, for a tap on it.
struct BookHighlightBoxes: Equatable {
    var id: UUID
    var rects: [CGRect]
}

extension BookWebSection {
    /// Marks this section's highlights with CSS Custom Highlights, one per
    /// colour (`::highlight(ato-hl-<colour>)` in the page style). The marks
    /// sit on the text, so they follow it through every new layout.
    func paint(_ highlights: [BookHighlight]) {
        let list: [[String: Any]] = highlights.map { ["start": $0.start, "end": $0.end, "color": $0.color.rawValue] }
        let colors = BookHighlightColor.allCases.map { "'\($0.rawValue)'" }.joined(separator: ", ")
        webView.callAsyncJavaScript(Self.readAloudIndex + """
        if (!window.CSS || !CSS.highlights) return;
        const R = atoIndex();
        for (const c of [\(colors)]) CSS.highlights.delete('ato-hl-' + c);
        const groups = {};
        for (const h of list) {
            if (h.start >= h.end || h.end > R.text.length) continue;
            (groups[h.color] = groups[h.color] || []).push(atoRange(R, h.start, h.end));
        }
        for (const c in groups) CSS.highlights.set('ato-hl-' + c, new Highlight(...groups[c]));
        """, arguments: ["list": list], in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// Where each highlight's lines are on the page in view (none when
    /// it's on another page).
    func boxes(of highlights: [BookHighlight]) async -> [BookHighlightBoxes] {
        guard !highlights.isEmpty else { return [] }
        let list: [[String: Any]] = highlights.map { ["start": $0.start, "end": $0.end] }
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.boxesScript, arguments: [
            "list": list, "width": Double(viewport.width), "height": Double(viewport.height),
        ], in: nil, contentWorld: .defaultClient)
        let found = result as? [[[String: Any]]] ?? []
        func number(_ box: [String: Any], _ key: String) -> CGFloat {
            (box[key] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
        }
        return zip(highlights, found).compactMap { highlight, boxes in
            let rects = boxes.map {
                CGRect(x: number($0, "x"), y: number($0, "y"), width: number($0, "width"), height: number($0, "height"))
            }
            return rects.isEmpty ? nil : BookHighlightBoxes(id: highlight.id, rects: rects)
        }
    }

    private static let boxesScript = """
    const R = atoIndex();
    const out = [];
    for (const h of list) {
        const rects = [];
        if (h.start < h.end && h.end <= R.text.length) {
            for (const r of atoRange(R, h.start, h.end).getClientRects()) {
                if (r.width === 0 || r.right <= 0 || r.left >= width || r.bottom <= 0 || r.top >= height) continue;
                rects.push({ x: r.left, y: r.top, width: r.width, height: r.height });
            }
        }
        out.push(rects);
    }
    return out;
    """
}

/// Highlights in the book reader (iPhone and iPad): Highlight in the
/// menu over picked text marks it; a tap on a mark opens its card
/// (colour, note, Copy, Remove). docs/BOOKS-AND-PDF.md, "Highlights".
extension BookReaderSession {
    /// This chapter's highlights, in reading order.
    var chapterHighlights: [BookHighlight] { model.bookHighlights(for: series.ref, chapterID: chapter.id) }

    /// The highlight whose card is open.
    var openHighlight: BookHighlight? {
        guard let id = openHighlightID else { return nil }
        return chapterHighlights.first { $0.id == id }
    }

    /// Marks every loaded section's highlights again (after a change).
    func paintHighlights() {
        let all = chapterHighlights
        for case let web as BookWebSection in layouts.values {
            web.paint(all.filter { $0.section == web.section })
        }
        measureHighlights()
    }

    /// Finds the highlights on the page in view, for taps.
    func measureHighlights() {
        guard let web = currentWebSection else {
            webHighlightBoxes = []
            return
        }
        let here = chapterHighlights.filter { $0.section == web.section }
        let token = webShowToken
        Task { [weak self] in
            let boxes = await web.boxes(of: here)
            guard let self, token == self.webShowToken else { return }
            self.webHighlightBoxes = boxes
        }
    }

    /// Highlights the picked text in the last colour used and opens its
    /// card, for a note or another colour.
    func highlightSelection() {
        guard let picked = textSelection, let start = picked.start, let end = picked.end, end > start,
              let web = currentWebSection else { return }
        let color = chapterHighlights.max { $0.createdAt < $1.createdAt }?.color ?? .yellow
        let highlight = BookHighlight(series: series, chapterID: chapter.id, chapterTitle: chapter.title,
                                      section: web.section, start: start, end: end, text: picked.text, color: color)
        model.setBookHighlight(highlight)
        clearTextSelection()
        openHighlightID = highlight.id
    }

    /// The highlight under a point in `view`'s coordinates.
    func highlight(at point: CGPoint, in view: UIView) -> BookHighlight? {
        guard let web = currentWebSection, !webHighlightBoxes.isEmpty else { return nil }
        let local = view.convert(point, to: web.webView)
        guard let hit = webHighlightBoxes.last(where: { $0.rects.contains { $0.insetBy(dx: -4, dy: -4).contains(local) } })
        else { return nil }
        return chapterHighlights.first { $0.id == hit.id }
    }
}
