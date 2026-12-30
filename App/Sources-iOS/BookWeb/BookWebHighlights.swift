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
        """ + Self.redrawScript, arguments: ["list": list], in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// WebKit doesn't draw the page again where a mark was taken away.
    private static let redrawScript = """

        document.body.style.opacity = 0.999;
        requestAnimationFrame(() => requestAnimationFrame(() => { document.body.style.opacity = ''; }));
        """

    /// The word Find went to (`page(ofMatch:)`) is plain again.
    func unmarkFound() {
        webView.callAsyncJavaScript("if (!window.CSS || !CSS.highlights || !CSS.highlights.delete('ato-found')) return;" + Self.redrawScript,
                                    arguments: [:], in: nil, in: .defaultClient, completionHandler: nil)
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

    /// Where the server's highlights are in this page: Kavita sends its
    /// page with each of the user's highlights wrapped in
    /// `<app-epub-highlight data-annotation-id="…">`. Server id to range.
    func serverHighlightPlaces() async -> [Int: Range<Int>] {
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.offsetOfScript + """
        const R = atoIndex();
        const out = {};
        for (const el of document.querySelectorAll('app-epub-highlight[data-annotation-id]')) {
            const id = el.getAttribute('data-annotation-id');
            const s = atoOffset(R, el, 0), e = atoOffset(R, el, el.childNodes.length);
            if (e <= s) continue;
            out[id] = out[id] ? [Math.min(out[id][0], s), Math.max(out[id][1], e)] : [s, e];
        }
        return out;
        """, arguments: [:], in: nil, contentWorld: .defaultClient) as? [String: [NSNumber]]
        var places: [Int: Range<Int>] = [:]
        for (id, pair) in result ?? [:] where pair.count == 2 {
            if let id = Int(id), pair[0].intValue < pair[1].intValue { places[id] = pair[0].intValue..<pair[1].intValue }
        }
        return places
    }

    /// Kavita's XPaths to the blocks a range starts and ends in, counted
    /// from the page Kavita sent (its one wrapping `div` stands for the
    /// book's `body`), or nil when a block isn't in it.
    func serverPaths(start: Int, end: Int) async -> (String, String)? {
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + """
        const R = atoIndex();
        if (start < 0 || end > R.text.length || start >= end) return null;
        const body = document.body;
        const root = body.children.length === 1 && body.firstElementChild.tagName === 'DIV' ? body.firstElementChild : body;
        const path = (node) => {
            let e = node.parentElement;
            while (e && e !== root && getComputedStyle(e).display.startsWith('inline')) e = e.parentElement;
            const parts = [];
            while (e && e !== root) {
                let i = 1;
                for (const s of e.parentElement.children) { if (s === e) break; if (s.tagName === e.tagName) i++; }
                parts.unshift(e.tagName.toLowerCase() + '[' + i + ']');
                e = e.parentElement;
            }
            return e === root && parts.length ? '//body/' + parts.join('/') : null;
        };
        const a = path(R.nodes[start]), b = path(R.nodes[end - 1]);
        return a && b ? [a, b] : null;
        """, arguments: ["start": start, "end": end], in: nil, contentWorld: .defaultClient) as? [String]
        guard let result, result.count == 2 else { return nil }
        return (result[0], result[1])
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
    /// Marks every loaded section's highlights again (after a change).
    func paintHighlights() {
        let all = chapterHighlights
        for case let web as BookWebSection in layouts.values {
            web.paint(all.filter { $0.section == web.section })
        }
        measureHighlights()
    }

    func unmarkFound() {
        for case let web as BookWebSection in layouts.values { web.unmarkFound() }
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

    /// Places the server's highlights on this section's page and sends the
    /// app's own ones there, once the page can name their blocks.
    func settleHighlights(in web: BookWebSection) async {
        guard belongsToActiveProfile else { return }
        let here = chapterHighlights.filter { $0.section == web.section }
        if here.contains(where: { !$0.isPlaced && $0.serverID != nil }) {
            let places = await web.serverHighlightPlaces()
            guard belongsToActiveProfile else { return }
            for var h in here where !h.isPlaced {
                guard let id = h.serverID, let range = places[id] else { continue }
                (h.start, h.end) = (range.lowerBound, range.upperBound)
                model.setBookHighlight(h)
            }
        }
        guard !model.isGuest, let sync = server.unfiltered as? BookHighlightSyncing else { return }
        let chapter = self.chapter
        for unsent in here where unsent.serverID == nil && unsent.isPlaced && !sendingHighlights.contains(unsent.id) {
            sendingHighlights.insert(unsent.id)
            defer { sendingHighlights.remove(unsent.id) }
            // Another run may have sent it since `here` was read.
            guard var h = chapterHighlights.first(where: { $0.id == unsent.id }), h.serverID == nil,
                  let paths = await web.serverPaths(start: h.start, end: h.end) else { continue }
            (h.path, h.endPath) = paths
            guard let id = try? await sync.addBookHighlight(h, chapter: chapter) else { continue }
            guard let now = chapterHighlights.first(where: { $0.id == h.id }) else {
                // Removed while on its way.
                try? await sync.removeBookHighlight(serverID: id)
                continue
            }
            var sent = now
            (sent.serverID, sent.path, sent.endPath) = (id, h.path, h.endPath)
            model.setBookHighlight(sent)
            // A colour or note picked while it was on its way.
            if now.color != h.color || now.note != h.note { try? await sync.updateBookHighlight(sent) }
        }
    }

    /// Highlights the picked text in the last colour used and opens its
    /// card, for a note or another colour.
    func highlightSelection() {
        guard let picked = textSelection, let start = picked.start, let end = picked.end, end > start,
              let web = currentWebSection else { return }
        let highlight = BookHighlight(series: series, chapterID: chapter.id, chapterTitle: chapter.title,
                                      section: web.section, start: start, end: end, text: picked.text,
                                      color: nextHighlightColor)
        model.setBookHighlight(highlight)
        #if targetEnvironment(macCatalyst)
        // Until it has a note. As it is by then: a server may have it.
        let now = { [weak model] in model?.bookHighlights(for: highlight.series.ref, chapterID: highlight.chapterID).first { $0.id == highlight.id } }
        model.offerUndo("Highlighted the text", as: "Highlight", while: { now()?.note }) { [weak self, weak model] in
            if self?.openHighlightID == highlight.id { self?.openHighlightID = nil }
            if let made = now() { model?.removeBookHighlight(made, offersUndo: false) }
        }
        openHighlightPlace = picked.bounds
        #endif
        clearTextSelection()
        openHighlightID = highlight.id
        Task { await settleHighlights(in: web) }
    }

    /// The highlight under a point in `view`'s coordinates.
    func highlight(at point: CGPoint, in view: UIView) -> BookHighlight? {
        guard let web = currentWebSection, !webHighlightBoxes.isEmpty else { return nil }
        let local = view.convert(point, to: web.webView)
        guard let hit = webHighlightBoxes.last(where: { $0.rects.contains { $0.insetBy(dx: -4, dy: -4).contains(local) } })
        else { return nil }
        #if targetEnvironment(macCatalyst)
        // The line that was clicked.
        openHighlightPlace = hit.rects.first { $0.insetBy(dx: -4, dy: -4).contains(local) }.map { view.convert($0, from: web.webView) }
        #endif
        return chapterHighlights.first { $0.id == hit.id }
    }
}
