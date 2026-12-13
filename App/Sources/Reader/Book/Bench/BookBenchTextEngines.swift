#if BOOK_BENCH
import UIKit
import MangaCore

/// (a) Today's reader: TextKit 1 lays the section out into one container
/// per column and `BookPageCanvasView` draws the page as a picture.
@MainActor
final class BookBenchNativeEngine: BookBenchEngine {
    let name = "native"
    private var parsed: BookBenchContent.Parsed?
    private var layout: BookSectionLayout?
    private var canvas: BookPageCanvasView?
    private weak var host: UIView?

    var pageCount: Int { layout?.pageCount ?? 0 }

    func open(_ item: EPUBPackage.Item, index: Int, package: EPUBPackage, folder: URL,
              settings: BookSettings, host: UIView) async throws -> BookBenchOpen {
        let start = BookBenchClock.now()
        let parsed = try BookBenchContent.parse(index: index, package: package, item: item)
        let t1 = BookBenchClock.now()
        let layout = BookLayoutEngine.layout(parsed.section, settings: settings, viewport: host.bounds.size,
                                             images: parsed.images)
        let t2 = BookBenchClock.now()
        let canvas = BookPageCanvasView(frame: host.bounds)
        canvas.isUserInteractionEnabled = false
        canvas.contentMode = .redraw
        canvas.backgroundColor = settings.theme.backgroundColor
        canvas.layout = layout
        canvas.page = 0
        host.addSubview(canvas)
        canvas.layer.displayIfNeeded()
        await BookBenchFrames.shared.wait()
        let end = BookBenchClock.now()
        self.parsed = parsed
        self.layout = layout
        self.canvas = canvas
        self.host = host
        return BookBenchOpen(section: index, bytes: parsed.bytes, characters: parsed.characters,
                             pages: layout.pageCount, parse: parsed.parse, images: parsed.imageTime,
                             layout: t2 - t1, draw: end - t2, total: end - start)
    }

    func show(page: Int) async -> Double? {
        guard let canvas else { return nil }
        let start = BookBenchClock.now()
        canvas.page = page
        canvas.setNeedsDisplay()
        canvas.layer.displayIfNeeded()
        return BookBenchClock.now() - start
    }

    func relayout(settings: BookSettings) async {
        guard let parsed, let host, let canvas else { return }
        let fresh = BookLayoutEngine.layout(parsed.section, settings: settings, viewport: host.bounds.size,
                                            images: parsed.images)
        layout = fresh
        canvas.layout = fresh
        canvas.page = 0
        canvas.setNeedsDisplay()
        canvas.layer.displayIfNeeded()
    }

    func close() {
        canvas?.removeFromSuperview()
        canvas = nil
        layout = nil
        parsed = nil
    }
}

/// (b) Real text: the same parsed blocks and attributed text, paginated
/// with TextKit 2 and shown in one read-only `UITextView` per column
/// (selectable on iPhone and iPad). This is the shape plan decision 1
/// asks for; the benchmark version doesn't carry a paragraph's indent
/// across a page break.
@MainActor
final class BookBenchTextKit2Engine: BookBenchEngine {
    let name = "textkit2"
    private var parsed: BookBenchContent.Parsed?
    private var text = NSAttributedString()
    /// Character offset where each column starts, plus the end.
    private var breaks: [Int] = [0, 0]
    private var geometry = BookPageGeometry(columnSize: .zero, origins: [])
    private var columns: [UITextView] = []
    private weak var host: UIView?

    var pageCount: Int {
        let count = max(1, breaks.count - 1)
        let perPage = max(1, geometry.origins.count)
        return (count + perPage - 1) / perPage
    }

    /// Lays `text` out in one endless column and cuts it where a line
    /// would cross the bottom of a column.
    static func paginate(_ text: NSAttributedString, columnSize: CGSize) -> [Int] {
        guard text.length > 0 else { return [0, 0] }
        let content = NSTextContentStorage()
        let manager = NSTextLayoutManager()
        let container = NSTextContainer(size: CGSize(width: columnSize.width, height: 0))
        container.lineFragmentPadding = 0
        manager.textContainer = container
        content.addTextLayoutManager(manager)
        content.textStorage = NSTextStorage(attributedString: text)
        manager.ensureLayout(for: manager.documentRange)
        var breaks = [0]
        var top: CGFloat = 0
        manager.enumerateTextLayoutFragments(from: manager.documentRange.location, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            let base = content.offset(from: manager.documentRange.location, to: fragment.rangeInElement.location)
            for line in fragment.textLineFragments {
                let bounds = line.typographicBounds.offsetBy(dx: frame.minX, dy: frame.minY)
                if bounds.maxY - top > columnSize.height, bounds.minY > top {
                    let offset = base + line.characterRange.location
                    if offset > (breaks.last ?? 0) {
                        breaks.append(offset)
                        top = bounds.minY
                    }
                }
            }
            return true
        }
        breaks.append(text.length)
        return breaks
    }

    private func makeColumns(in host: UIView, settings: BookSettings) {
        columns.forEach { $0.removeFromSuperview() }
        columns = geometry.origins.map { origin in
            let view = UITextView(usingTextLayoutManager: true)
            view.frame = CGRect(origin: origin, size: geometry.columnSize)
            view.backgroundColor = .clear
            view.isScrollEnabled = false
            view.textContainerInset = .zero
            view.textContainer.lineFragmentPadding = 0
            #if os(iOS)
            view.isEditable = false
            view.isSelectable = true
            #else
            view.isSelectable = false
            view.isUserInteractionEnabled = false
            #endif
            host.addSubview(view)
            return view
        }
    }

    private func fill(page: Int) {
        let perPage = max(1, geometry.origins.count)
        for (k, view) in columns.enumerated() {
            let column = page * perPage + k
            if column + 1 < breaks.count, breaks[column + 1] > breaks[column] {
                view.attributedText = text.attributedSubstring(
                    from: NSRange(location: breaks[column], length: breaks[column + 1] - breaks[column]))
            } else {
                view.attributedText = NSAttributedString()
            }
            view.layoutIfNeeded()
        }
    }

    private func build(settings: BookSettings, host: UIView) {
        guard let parsed else { return }
        geometry = BookPageGeometry.make(viewport: host.bounds.size, columns: settings.columns(width: host.bounds.width, height: host.bounds.height))
        text = BookLayoutEngine.attributedText(parsed.section, settings: settings, columnSize: geometry.columnSize,
                                               images: parsed.images).0
        breaks = Self.paginate(text, columnSize: geometry.columnSize)
    }

    func open(_ item: EPUBPackage.Item, index: Int, package: EPUBPackage, folder: URL,
              settings: BookSettings, host: UIView) async throws -> BookBenchOpen {
        let start = BookBenchClock.now()
        let parsed = try BookBenchContent.parse(index: index, package: package, item: item)
        self.parsed = parsed
        self.host = host
        let t1 = BookBenchClock.now()
        build(settings: settings, host: host)
        let t2 = BookBenchClock.now()
        host.backgroundColor = settings.theme.backgroundColor
        makeColumns(in: host, settings: settings)
        fill(page: 0)
        await BookBenchFrames.shared.wait()
        let end = BookBenchClock.now()
        return BookBenchOpen(section: index, bytes: parsed.bytes, characters: parsed.characters,
                             pages: pageCount, parse: parsed.parse, images: parsed.imageTime,
                             layout: t2 - t1, draw: end - t2, total: end - start)
    }

    func show(page: Int) async -> Double? {
        let start = BookBenchClock.now()
        fill(page: page)
        return BookBenchClock.now() - start
    }

    func relayout(settings: BookSettings) async {
        guard let host else { return }
        build(settings: settings, host: host)
        makeColumns(in: host, settings: settings)
        fill(page: 0)
    }

    func close() {
        columns.forEach { $0.removeFromSuperview() }
        columns = []
        text = NSAttributedString()
        breaks = [0, 0]
        parsed = nil
    }
}
#endif
