import UIKit
import WebKit
import MangaCore

/// Keeps a few book web views alive between pages and between books.
/// Making a `WKWebView` starts a web content process, which took seconds
/// on a busy simulator (the open-time budget, `BookOpenSpeedUITests`);
/// reusing one loads the next page straight away. One is made ahead
/// shortly after launch, so even the first book opens into a warm view.
/// Idle web views wait inside the window, invisible: WebKit runs a web
/// view that is in no window at background priority, and on CI the
/// warm-up then took 9 s and the first open another 9 s.
@MainActor
final class BookWebPool {
    static let shared = BookWebPool()

    struct Entry {
        let webView: WKWebView
        let resources: BookWebResources
    }

    /// Idle web views kept for reuse: the three pages a reader holds.
    private static let keep = 3
    private var idle: [Entry] = []
    private var owned: [ObjectIdentifier: BookWebResources] = [:]
    private let warmWatcher = WarmWatcher()

    /// Tells when the web view made ahead has loaded its empty page.
    private final class WarmWatcher: NSObject, WKNavigationDelegate {
        var onFinish: (() -> Void)?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { onFinish?() }
    }

    /// A web view ready to load a page.
    func take() async -> Entry {
        if let entry = idle.popLast() { return entry }
        return await make()
    }

    /// Makes one web view ahead and loads an empty page, so its process is
    /// running before the first book opens.
    func prewarm() async {
        guard idle.isEmpty else { return }
        let started = CACurrentMediaTime()
        let entry = await make()
        warmWatcher.onFinish = { [weak self] in
            entry.webView.navigationDelegate = nil
            self?.warmWatcher.onFinish = nil
            // `BookOpenSpeedUITests` waits for this before timing opens.
            if let path = PageTurnTiming.logPath {
                PageTurnTiming.append(String(format: "book-web-warm ms=%.1f\n", (CACurrentMediaTime() - started) * 1000),
                                      to: path)
            }
        }
        entry.webView.navigationDelegate = warmWatcher
        park(entry.webView)
        entry.webView.loadHTMLString(Self.warmPage,
                                     baseURL: URL(string: "\(BookWebResources.scheme)://book/"))
        idle.append(entry)
    }

    /// What the web view made ahead loads: a little text set the way book
    /// pages are (columns, both system faces, justified and hyphenated), so
    /// WebKit's fonts, hyphenation and text layout are ready too. An empty
    /// page left the first book open at 6 s on CI against 0.4 s after.
    private static let warmPage = """
    <!DOCTYPE html><html lang="en"><head><meta charset="utf-8"/>
    <meta name="viewport" content="width=device-width, initial-scale=1"/>
    <style>
    body { margin: 0; padding: 40px; height: 600px; column-width: 300px; column-gap: 40px; column-fill: auto;
           font-family: ui-serif, 'New York', serif; font-size: 17px; line-height: 1.4;
           text-align: justify; -webkit-hyphens: auto; hyphens: auto; overflow-wrap: break-word; }
    p.sans { font-family: system-ui, -apple-system, sans-serif; font-weight: 600; }
    </style></head><body>
    <h1>Warming</h1>
    <p>Reading begins with a page of ordinary text, set in columns, justified and hyphenated, with <i>italic</i>
    and <b>bold</b> words, so that the first real chapter finds everything it needs already prepared.</p>
    <p class="sans">Characteristically, extraordinarily, incomprehensibilities: long words to hyphenate.</p>
    <p>\u{201C}Quotation marks,\u{201D} dashes \u{2014} and ellipses\u{2026} are drawn as well.</p>
    </body></html>
    """

    /// A page is done with its web view: it goes back for the next page.
    func give(_ webView: WKWebView) {
        (webView.navigationDelegate as? BookWebSection)?.cancel()
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.removeFromSuperview()
        webView.alpha = 0
        let id = ObjectIdentifier(webView)
        guard let resources = owned[id] else { return }
        if idle.count < Self.keep, !idle.contains(where: { $0.webView === webView }) {
            idle.append(Entry(webView: webView, resources: resources))
            park(webView)
        } else if !idle.contains(where: { $0.webView === webView }) {
            owned[id] = nil
        }
    }

    /// The same for a page that may be let go twice: a load cut short ends
    /// later, when its web view may already show another page.
    func give(_ page: BookWebSection) {
        guard page.webView.navigationDelegate === page else { return }
        give(page.webView)
    }

    /// Puts an idle web view at the back of the window, fully transparent
    /// and out of touch and VoiceOver, so its process keeps running at
    /// full speed. The reader's stage takes it from there when a page
    /// needs it.
    private func park(_ webView: WKWebView) {
        guard let window = Self.window else { return }
        webView.alpha = 0
        webView.frame = window.bounds
        window.insertSubview(webView, at: 0)
    }

    private static var window: UIWindow? {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        return windows.first(where: \.isKeyWindow) ?? windows.first
    }

    private func make() async -> Entry {
        let rules = await BookWebRules.list()
        let resources = BookWebResources(origin: .folder(FileManager.default.temporaryDirectory))
        let configuration = WKWebViewConfiguration()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = false
        configuration.setURLSchemeHandler(resources, forURLScheme: BookWebResources.scheme)
        configuration.suppressesIncrementalRendering = true
        configuration.dataDetectorTypes = []
        configuration.allowsInlineMediaPlayback = true
        if let rules { configuration.userContentController.add(rules) }
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.isOpaque = false
        webView.scrollView.isScrollEnabled = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.scrollView.bounces = false
        webView.scrollView.showsHorizontalScrollIndicator = false
        webView.scrollView.showsVerticalScrollIndicator = false
        // Taps, swipes and holds belong to the reader around the page.
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        owned[ObjectIdentifier(webView)] = resources
        return Entry(webView: webView, resources: resources)
    }
}
