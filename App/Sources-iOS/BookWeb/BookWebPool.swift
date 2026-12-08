import UIKit
import WebKit
import MangaCore

/// Keeps a few book web views alive between pages and between books.
/// Making a `WKWebView` starts a web content process, which took seconds
/// on a busy simulator (the open-time budget, `BookOpenSpeedUITests`);
/// reusing one loads the next page straight away. One is made ahead
/// shortly after launch, so even the first book opens into a warm view.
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
        entry.webView.loadHTMLString("<!DOCTYPE html><html><body></body></html>",
                                     baseURL: URL(string: "\(BookWebResources.scheme)://book/"))
        idle.append(entry)
    }

    /// A page is done with its web view: it goes back for the next page.
    func give(_ webView: WKWebView) {
        webView.stopLoading()
        webView.navigationDelegate = nil
        webView.removeFromSuperview()
        webView.alpha = 0
        let id = ObjectIdentifier(webView)
        guard let resources = owned[id] else { return }
        if idle.count < Self.keep, !idle.contains(where: { $0.webView === webView }) {
            idle.append(Entry(webView: webView, resources: resources))
        } else if !idle.contains(where: { $0.webView === webView }) {
            owned[id] = nil
        }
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
