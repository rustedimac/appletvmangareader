import Foundation
import UniformTypeIdentifiers
import WebKit
import os
import MangaCore

/// Where a book page's pictures, stylesheets and fonts come from, as the
/// web reader loads them. Pages load under the app's own `atobook:` scheme,
/// so every request the page makes comes here and nowhere else:
///
/// - A book on the device (an unpacked EPUB, a downloaded book) reads
///   files from its folder and refuses any path outside it.
/// - A page a server sent (Kavita) fetches from that server, signed in. The
///   host in the request is ignored: Kavita writes protocol-relative links
///   (`//host/api/book/...`), and the address the app was given wins, as in
///   `KavitaClient.resolveResource`.
///
/// Web addresses (`http:`, `https:`) in a book never load
/// (`BookWebRules`).
@MainActor
final class BookWebResources: NSObject {
    static let scheme = "atobook"

    enum Origin {
        case folder(URL)
        case server(URL, MangaServer)
    }

    /// Where the page in this resource loader's web view comes from. Web
    /// views are reused (`BookWebPool`), so it changes with each page.
    var origin: Origin {
        didSet {
            for task in running.values { task.cancel() }
            running = [:]
            htmlPage = nil
        }
    }
    /// A page that isn't well-formed XHTML, served as HTML instead.
    var htmlPage: URL?
    private var running: [ObjectIdentifier: Task<Void, Never>] = [:]

    init(origin: Origin) {
        self.origin = origin
    }

    /// For a document, where it loads from: its own address for a file,
    /// the base for HTML text.
    static func origin(for document: BookDocument, server: MangaServer) -> Origin {
        switch document.source {
        case .file(_, let root):
            return .folder(root)
        case .html(_, let base):
            return base.isFileURL ? .folder(base) : .server(base, server)
        }
    }

    /// The `atobook:` address of a file inside the folder, or of a server
    /// address (`nil` when it's outside the folder).
    func address(of url: URL) -> URL? {
        switch origin {
        case .folder(let root):
            let rootPath = root.standardizedFileURL.resolvingSymlinksInPath().path
            let path = url.standardizedFileURL.resolvingSymlinksInPath().path
            guard path == rootPath || path.hasPrefix(rootPath.hasSuffix("/") ? rootPath : rootPath + "/") else {
                return nil
            }
            var components = URLComponents()
            components.scheme = Self.scheme
            components.host = "book"
            components.path = "/" + path.dropFirst(rootPath.count).drop { $0 == "/" }
            return components.url
        case .server:
            guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
            components.scheme = Self.scheme
            components.port = nil
            // The same host as files: one site, so WebKit keeps the page
            // in its process when a reused web view loads the next one.
            components.host = "book"
            components.fragment = nil
            return components.url
        }
    }

    /// What an `atobook:` request reads: a file in the folder or a server
    /// address. `nil` for anything else.
    func target(of request: URL) -> URL? {
        guard request.scheme == Self.scheme,
              let components = URLComponents(url: request, resolvingAgainstBaseURL: false) else { return nil }
        // The app's own fonts (`BookWebFonts`), whatever the book's origin.
        if components.host == BookWebFonts.host {
            return BookWebFonts.file(String(components.path.drop { $0 == "/" }))
        }
        switch origin {
        case .folder(let root):
            let base = root.standardizedFileURL.resolvingSymlinksInPath()
            let relative = components.path.drop { $0 == "/" }
            let file = base.appendingPathComponent(String(relative)).standardizedFileURL.resolvingSymlinksInPath()
            let basePath = base.path.hasSuffix("/") ? base.path : base.path + "/"
            guard file.path.hasPrefix(basePath) else { return nil }
            return file
        case .server(let base, _):
            guard var out = URLComponents(url: base, resolvingAgainstBaseURL: false) else { return nil }
            out.percentEncodedPath = components.percentEncodedPath
            out.percentEncodedQuery = components.percentEncodedQuery
            out.fragment = nil
            return out.url
        }
    }

    /// A key that matches a picture's address in the page with its address
    /// in `BookImageRef` (path and query).
    static func key(_ url: URL) -> String {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: true)
        let path = components?.percentEncodedPath.removingPercentEncoding ?? url.path
        return path + (components?.percentEncodedQuery.map { "?" + $0 } ?? "")
    }

    private func respond(_ task: WKURLSchemeTask, data: Data, url: URL, mimeType: String?) {
        let asHTML = htmlPage != nil && task.request.url.map(Self.withoutFragment) == htmlPage.map(Self.withoutFragment)
        var type = asHTML ? "text/html" : mimeType ?? Self.mimeType(for: url)
        var data = data
        if type == "text/html" || type == "application/xhtml+xml", let text = String(data: data, encoding: .utf8) {
            data = Data(Self.withoutLookAheads(text).utf8)
            // HTML that doesn't name its encoding would be read as Latin letters.
            // An escape character means ISO-2022-JP, all ASCII too.
            if type == "text/html", !data.contains(0x1B) { type += "; charset=utf-8" }
        }
        let address = task.request.url ?? url
        let response: URLResponse = HTTPURLResponse(url: address, statusCode: 200, httpVersion: "HTTP/1.1",
                                                    headerFields: ["Content-Type": type, "Content-Length": "\(data.count)",
                                                                   "Access-Control-Allow-Origin": "*"])
            ?? URLResponse(url: address, mimeType: type, expectedContentLength: data.count, textEncodingName: nil)
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    /// Content rules block loads but not DNS look-ups, so a book's
    /// `<link rel="dns-prefetch">` or `preconnect` could still make the
    /// device look up a tracking host. Those links come out, and WebKit's
    /// own DNS prefetching for links is turned off for the page.
    static func withoutLookAheads(_ html: String) -> String {
        let link = #"<link\b[^>]*\brel\s*=\s*["'][^"']*\b(?:dns-prefetch|preconnect)\b[^"']*["'][^>]*>(?:\s*</link\s*>)?"#
        var text = html.replacingOccurrences(of: link, with: "", options: [.regularExpression, .caseInsensitive])
        let off = #"<meta http-equiv="x-dns-prefetch-control" content="off"/>"#
        if let head = text.range(of: #"<head\b[^>]*>"#, options: [.regularExpression, .caseInsensitive]) {
            text.insert(contentsOf: off, at: head.upperBound)
        }
        return text
    }

    private static func withoutFragment(_ url: URL) -> String {
        String(url.absoluteString.prefix { $0 != "#" })
    }

    static func mimeType(for url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "xhtml", "xht": return "application/xhtml+xml"
        case "html", "htm": return "text/html"
        case "css": return "text/css"
        case "svg": return "image/svg+xml"
        case "otf": return "font/otf"
        case "ttf": return "font/ttf"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default:
            return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}

extension BookWebResources: @preconcurrency WKURLSchemeHandler {
    func webView(_ webView: WKWebView, start urlSchemeTask: WKURLSchemeTask) {
        let id = ObjectIdentifier(urlSchemeTask as AnyObject)
        guard let url = urlSchemeTask.request.url, let target = target(of: url) else {
            urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
            return
        }
        if url.host == BookWebFonts.host {
            guard let data = try? Data(contentsOf: target, options: .mappedIfSafe) else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            respond(urlSchemeTask, data: data, url: target, mimeType: nil)
            return
        }
        switch origin {
        case .folder:
            // Small files next to the page: read them straight away.
            guard let data = try? Data(contentsOf: target, options: .mappedIfSafe) else {
                urlSchemeTask.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            respond(urlSchemeTask, data: data, url: target, mimeType: nil)
        case .server(_, let server):
            let request = server.authorize(URLRequest(url: target))
            running[id] = Task { [weak self] in
                do {
                    let (data, response) = try await URLSession.shared.data(for: request)
                    guard let self, self.running[id] != nil else { return }
                    self.running[id] = nil
                    if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                        urlSchemeTask.didFailWithError(URLError(.badServerResponse))
                        return
                    }
                    self.respond(urlSchemeTask, data: data, url: target, mimeType: response.mimeType)
                } catch {
                    guard let self, self.running[id] != nil else { return }
                    self.running[id] = nil
                    urlSchemeTask.didFailWithError(error)
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop urlSchemeTask: WKURLSchemeTask) {
        // WebKit no longer wants it; answering a stopped task raises.
        running.removeValue(forKey: ObjectIdentifier(urlSchemeTask as AnyObject))?.cancel()
    }
}

/// Content rules for book pages: nothing on the web loads, so a book can't
/// call out (pictures from a tracking address, fonts from a font service).
@MainActor
enum BookWebRules {
    private static let identifier = "atobook.blockWeb.2"
    /// One rule per scheme: WebKit's url-filter has no `|` alternatives
    /// (a filter with one doesn't compile).
    private static let source = """
    [{"trigger":{"url-filter":"^https?://"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^wss?://"},"action":{"type":"block"}},
     {"trigger":{"url-filter":"^ftp://"},"action":{"type":"block"}}]
    """
    private static var loading: Task<WKContentRuleList?, Never>?
    /// `BookWebProcessUITests`: acts as if the rules couldn't be had.
    static var forceMissing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.arguments.contains("-bookWebRulesMissing")
        #else
        false
        #endif
    }
    private static let log = Logger(subsystem: "com.rustedimac.MangaReader", category: "BookWeb")

    /// The compiled rules, from WebKit's store after the first launch.
    /// `nil` when they can't be had: books then don't open in WebKit at
    /// all (the reader draws them natively), so nothing loads unblocked.
    static func list() async -> WKContentRuleList? {
        if let loading { return await loading.value }
        let task = Task { @MainActor () -> WKContentRuleList? in
            let store: WKContentRuleListStore? = WKContentRuleListStore.default()
            guard let store else {
                Self.log.error("Book web rules: no content rule store")
                return nil
            }
            let stored: WKContentRuleList? = await withCheckedContinuation { continuation in
                store.lookUpContentRuleList(forIdentifier: identifier) { list, _ in continuation.resume(returning: list) }
            }
            if let stored { return stored }
            return await withCheckedContinuation { continuation in
                store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: source) { list, error in
                    if let error { Self.log.error("Book web rules didn't compile: \(error.localizedDescription, privacy: .public)") }
                    continuation.resume(returning: list)
                }
            }
        }
        loading = task
        return await task.value
    }
}
