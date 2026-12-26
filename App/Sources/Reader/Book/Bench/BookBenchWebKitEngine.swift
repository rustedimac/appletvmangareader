#if BOOK_BENCH && os(iOS)
import UIKit
import WebKit
import MangaCore

/// (c) A minimal web reader: the section's own XHTML in a `WKWebView`,
/// paged with CSS columns the way Readium and most web-based readers do
/// it. The book's scripts are off; its stylesheets and fonts are on, which
/// is the point of this engine. Same column width, margins, text size and
/// line height as the native page. Apple TV has no WebKit.
@MainActor
final class BookBenchWebKitEngine: NSObject, BookBenchEngine, WKNavigationDelegate {
    let name = "webkit"
    private var webView: WKWebView?
    private var pages = 0
    private var pageWidth: CGFloat = 0
    private var loaded: CheckedContinuation<Void, Error>?
    private var settings = BookSettings.default
    private weak var host: UIView?

    var pageCount: Int { pages }

    private func css(_ settings: BookSettings, viewport: CGSize) -> String {
        let geometry = BookPageGeometry.make(viewport: viewport, columns: settings.columns(width: viewport.width, height: viewport.height))
        let size = CGFloat(settings.fontSize) * BookPageGeometry.textScale
        let left = geometry.origins.first?.x ?? 0
        let top = geometry.origins.first?.y ?? 0
        let gap = geometry.origins.count > 1 ? geometry.origins[1].x - left - geometry.columnSize.width : left * 2
        let bottom = viewport.height - top - geometry.columnSize.height
        func hex(_ color: UIColor) -> String {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "#%02x%02x%02x", Int(r * 255), Int(g * 255), Int(b * 255))
        }
        // One screen = `origins.count` columns: column width + gap repeats
        // every (viewport width / columns), so a scroll by one viewport
        // lands on a column edge.
        return """
        html { margin: 0 !important; padding: 0 !important; height: \(viewport.height)px !important;
               background: \(hex(settings.theme.backgroundColor)) !important;
               -webkit-text-size-adjust: none; }
        body { margin: 0 !important; box-sizing: border-box !important;
               padding: \(top)px \(left)px \(bottom)px \(left)px !important;
               height: \(viewport.height)px !important; width: auto !important; max-width: none !important;
               column-width: \(geometry.columnSize.width)px !important; column-gap: \(gap)px !important;
               column-fill: auto !important;
               font-size: \(size)px !important; line-height: \(settings.lineSpacing.multiple) !important;
               font-family: \(settings.font == .serif ? "ui-serif, 'New York', serif" : "system-ui, sans-serif") !important;
               color: \(hex(settings.pageTextColor)) !important;
               text-align: \(settings.justified ? "justify" : "start"); -webkit-hyphens: auto; hyphens: auto;
               overflow-wrap: break-word; }
        img, svg, video { max-width: 100% !important; max-height: \(geometry.columnSize.height * 0.92)px !important;
               break-inside: avoid; object-fit: contain; }
        """
    }

    /// Applies the page style, forces layout and resolves two animation
    /// frames later (the style is then painted). Returns the content width.
    private func apply(_ css: String) async -> CGFloat {
        guard let webView else { return 0 }
        let script = """
        let style = document.getElementById('mr-bench');
        if (!style) { style = document.createElement('style'); style.id = 'mr-bench';
                      (document.head || document.documentElement).appendChild(style); }
        style.textContent = css;
        // Without a viewport the page is laid out 980 pt wide and shrunk to fit.
        if (!document.querySelector('meta[name=viewport]')) {
            const meta = document.createElement('meta');
            meta.setAttribute('name', 'viewport');
            meta.setAttribute('content', 'width=device-width, initial-scale=1');
            (document.head || document.documentElement).appendChild(meta);
        }
        await new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r)));
        return document.documentElement.scrollWidth;
        """
        let result = try? await webView.callAsyncJavaScript(script, arguments: ["css": css], in: nil,
                                                            contentWorld: .defaultClient)
        return CGFloat((result as? NSNumber)?.doubleValue ?? 0)
    }

    func open(_ item: EPUBPackage.Item, index: Int, package: EPUBPackage, folder: URL,
              settings: BookSettings, host: UIView) async throws -> BookBenchOpen {
        let bytes = ((try? item.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize) ?? 0
        let start = BookBenchClock.now()
        self.settings = settings
        self.host = host
        // One web view for the whole run, as a reader keeps one open: the
        // first open pays for starting the web content process (that's in
        // the first book's "Open the book"), later opens load into it.
        let webView: WKWebView
        if let kept = self.webView {
            webView = kept
            webView.frame = host.bounds
        } else {
            let configuration = WKWebViewConfiguration()
            configuration.defaultWebpagePreferences.allowsContentJavaScript = false
            webView = WKWebView(frame: host.bounds, configuration: configuration)
            webView.navigationDelegate = self
            webView.isOpaque = false
            webView.scrollView.isScrollEnabled = false
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            webView.scrollView.bounces = false
            self.webView = webView
        }
        webView.backgroundColor = settings.theme.backgroundColor
        host.addSubview(webView)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loaded = continuation
            // On a device the two paths must agree on /private/var vs /var, or WebKit
            // refuses the file as outside the sandbox. The one web view reads every book.
            webView.loadFileURL(item.url.resolvingSymlinksInPath(),
                                allowingReadAccessTo: BookBench.folder.resolvingSymlinksInPath())
        }
        let t1 = BookBenchClock.now()
        let width = await apply(css(settings, viewport: host.bounds.size))
        pageWidth = host.bounds.width
        pages = max(1, Int((width / max(1, pageWidth)).rounded(.up)))
        let t2 = BookBenchClock.now()
        await BookBenchFrames.shared.wait()
        let end = BookBenchClock.now()
        let characters = ((try? await webView.callAsyncJavaScript(
            "return document.body ? document.body.innerText.length : 0", arguments: [:], in: nil,
            contentWorld: .defaultClient)) as? NSNumber)?.intValue ?? 0
        // WebKit parses while it loads: `layout` is load + column layout.
        return BookBenchOpen(section: index, bytes: bytes, characters: characters, pages: pages,
                             parse: 0, images: 0, layout: t2 - start, draw: end - t2, total: end - start)
            .with(loadTime: t1 - start)
    }

    func show(page: Int) async -> Double? {
        guard let webView else { return nil }
        // Turn like a web reader: move the scroll position and wait for the
        // web process's next frame; the runner then waits one display
        // frame, as it does for the other engines.
        _ = try? await webView.callAsyncJavaScript("""
            window.scrollTo(x, 0);
            await new Promise(r => requestAnimationFrame(r));
            """, arguments: ["x": Double(CGFloat(page) * pageWidth)], in: nil, contentWorld: .defaultClient)
        return nil
    }

    func relayout(settings: BookSettings) async {
        guard let host else { return }
        self.settings = settings
        let width = await apply(css(settings, viewport: host.bounds.size))
        pages = max(1, Int((width / max(1, pageWidth)).rounded(.up)))
    }

    /// Takes the page off screen and keeps the web view for the next open.
    func close() {
        webView?.removeFromSuperview()
        pages = 0
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded?.resume()
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error)
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loaded?.resume(throwing: error)
        loaded = nil
    }
}

private extension BookBenchOpen {
    /// For WebKit, `parse` carries the load time (fetch + HTML parse +
    /// first style), so the table can show it next to the native parse.
    func with(loadTime: Double) -> BookBenchOpen {
        var copy = self
        copy.parse = loadTime
        copy.layout = max(0, layout - loadTime)
        return copy
    }
}
#endif
