#if BOOK_BENCH
import UIKit
import MangaCore

/// (a) and (b), the reader's own drawn page: TextKit 1 or 2 cuts the
/// section into columns (`BookColumnText`) and `BookPageCanvasView` draws
/// the page.
@MainActor
final class BookBenchNativeEngine: BookBenchEngine {
    let name: String
    private let textKit2: Bool
    private var parsed: BookBenchContent.Parsed?
    private var layout: BookSectionLayout?
    private var canvas: BookPageCanvasView?
    private weak var host: UIView?

    init(textKit2: Bool) {
        name = textKit2 ? "textkit2" : "native"
        self.textKit2 = textKit2
    }

    var pageCount: Int { layout?.pageCount ?? 0 }

    func open(_ item: EPUBPackage.Item, index: Int, package: EPUBPackage, folder: URL,
              settings: BookSettings, host: UIView) async throws -> BookBenchOpen {
        let start = BookBenchClock.now()
        let parsed = try BookBenchContent.parse(index: index, package: package, item: item)
        let t1 = BookBenchClock.now()
        let layout = BookLayoutEngine.layout(parsed.section, settings: settings, viewport: host.bounds.size,
                                             images: parsed.images, textKit2: textKit2)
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
                                            images: parsed.images, textKit2: textKit2)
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
#endif
