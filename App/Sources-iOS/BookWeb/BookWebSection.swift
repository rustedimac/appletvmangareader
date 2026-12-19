import UIKit
import WebKit
import MangaCore

/// One section of a book drawn by WebKit: the page's own XHTML with its
/// stylesheets, fonts, pictures, ruby, tables, SVG and MathML, cut into
/// screen pages with CSS columns. iPhone and iPad read books this way
/// (docs/BOOKS-AND-PDF.md, "Book engine"); Apple TV has no WebKit and
/// uses `BookSectionLayout`.
///
/// - The book's scripts never run. The app's own script (in its own
///   content world) sets the page style and measures the pages.
/// - Everything the page loads comes through `BookWebResources`; web
///   addresses are blocked (`BookWebRules`) and links don't navigate.
/// - The reader's settings win over the book's styles where they must
///   (text size, line spacing, colours, margins), as `!important` rules.
///   The book keeps its fonts, ruby, emphasis, tables and pictures.
/// - A screen page is one viewport wide: turning sets the scroll position.
@MainActor
final class BookWebSection: NSObject, BookPages {
    let section: Int
    let webView: WKWebView
    let resources: BookWebResources
    private(set) var pageCount = 0
    private(set) var viewport: CGSize = .zero
    /// The settings the pages were last cut for.
    private(set) var settings: BookSettings?
    /// The script the fonts were picked for.
    private(set) var script: BookScript?
    /// The start of the page's text, for telling its script.
    private(set) var sampleText = ""
    /// Screen page of each element `id` (TOC and link targets).
    private var anchorPages: [String: Int] = [:]
    /// Screen page of each picture, by `BookWebResources.key`.
    private var imagePages: [String: Int] = [:]
    /// The pictures on the page in view, where they are on screen
    /// (`BookWebPicture`); measured each time a page is shown.
    private(set) var pictures: [BookWebPicture] = []
    /// The links on the page in view (`BookWebLink`), measured with it.
    private(set) var links: [BookWebLink] = []
    /// Set for a fixed-layout page (`BookFixedLayout`): the page keeps the
    /// size it was designed at, scaled to fit its place on screen (the
    /// whole screen, or one half of a spread), and is one screen page.
    /// The reader sets it before each layout.
    var fixed: BookFixedLayout.Placement?
    /// The part of the screen this page's web view covers.
    var box: CGSize { fixed.map { CGSize(width: $0.boxWidth, height: $0.boxHeight) } ?? viewport }
    /// The page's text, block by block, for VoiceOver.
    private(set) var blocks: [BookWebBlock] = []
    /// Audio and video on the page in view (`BookWebMedia`), measured with it.
    private(set) var media: [BookWebMedia] = []
    private var loaded: CheckedContinuation<Void, Error>?
    /// This page's navigation; a reused web view may still report on the
    /// one before it.
    private var navigation: WKNavigation?
    /// Called when WebKit's page process ends after the page loaded (iOS
    /// may end it while the app is in the background), so the reader can
    /// load the page again instead of showing a blank one.
    var onProcessEnded: ((BookWebSection) -> Void)?
    #if DEBUG
    private var backgroundKill: NSObjectProtocol?
    #endif

    /// A web view from `BookWebPool`, its loader pointed at `origin`.
    init(section: Int, entry: BookWebPool.Entry, origin: BookWebResources.Origin, background: UIColor) {
        self.section = section
        self.resources = entry.resources
        webView = entry.webView
        super.init()
        resources.origin = origin
        webView.navigationDelegate = self
        webView.backgroundColor = background
        webView.scrollView.backgroundColor = background
        webView.scrollView.setContentOffset(.zero, animated: false)
        #if DEBUG
        // `BookWebProcessUITests`: ends the page process when the app goes
        // to the background, as iOS may do to save memory.
        if ProcessInfo.processInfo.arguments.contains("-bookWebKillInBackground") {
            backgroundKill = NotificationCenter.default.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak webView] _ in
                MainActor.assumeIsolated {
                    let kill = NSSelectorFromString("_killWebContentProcess")
                    if let webView, webView.superview != nil, webView.responds(to: kill) { webView.perform(kill) }
                }
            }
        }
        #endif
    }

    // MARK: Loading and layout

    /// Loads the document and cuts it into pages for this screen size.
    func load(_ document: BookDocument, settings: BookSettings, script: BookScript, viewport: CGSize) async throws {
        self.viewport = viewport
        webView.frame = CGRect(origin: .zero, size: viewport)
        switch document.source {
        case .file(let url, _):
            guard let address = resources.address(of: url) else { throw MangaError.notFound }
            resources.htmlPage = nil
            try await open { $0.load(URLRequest(url: address)) }
            // A chapter that isn't well-formed XHTML (a bare `&nbsp;`, an
            // unclosed `<br>`) stops at WebKit's error box; read as HTML it
            // shows in full, as the native renderer showed it.
            let broken = try? await webView.callAsyncJavaScript("return !!document.querySelector('parsererror')",
                                                               in: nil, contentWorld: .defaultClient) as? Bool
            if broken == true {
                resources.htmlPage = address
                try await open { $0.load(URLRequest(url: address)) }
            }
        case .html(let html, let base):
            let address = resources.address(of: base)
            try await open { $0.loadHTMLString(BookWebResources.withoutLookAheads(html), baseURL: address) }
        }
        BookOpenTiming.mark("loaded")
        await layout(settings: settings, script: script, viewport: viewport)
        BookOpenTiming.mark("measured")
    }

    /// Starts a navigation and waits for it to finish.
    private func open(_ start: (WKWebView) -> WKNavigation?) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            loaded = continuation
            navigation = start(webView)
        }
    }

    /// The reader is done with this page before it finished loading: the
    /// load ends instead of waiting for a web view that went back to the
    /// pool (`BookWebPool.give`).
    func cancel() {
        loaded?.resume(throwing: CancellationError())
        loaded = nil
    }

    /// Applies the reader's style for `settings` and measures the pages.
    func layout(settings: BookSettings, script: BookScript, viewport: CGSize) async {
        self.viewport = viewport
        self.settings = settings
        self.script = script
        let fixed = self.fixed
        webView.frame = CGRect(x: fixed?.boxX ?? 0, y: 0, width: box.width, height: box.height)
        webView.backgroundColor = settings.theme.backgroundColor
        webView.scrollView.backgroundColor = settings.theme.backgroundColor
        let result = try? await webView.callAsyncJavaScript(Self.layoutScript, arguments: [
            "css": fixed.map { Self.fixedCSS($0, settings: settings) } ?? Self.css(settings, script: script, viewport: viewport),
            "width": Double(box.width),
            "lang": script.languageTag,
            "fixed": fixed != nil,
        ], in: nil, contentWorld: .defaultClient)
        let info = result as? [String: Any] ?? [:]
        let width = (info["width"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? viewport.width
        let empty = (info["empty"] as? NSNumber)?.boolValue ?? false
        pageCount = fixed != nil ? 1 : empty ? 0 : max(1, Int((width / max(1, viewport.width) - 0.01).rounded(.up)))
        // WebKit may have zoomed to the page's own viewport before the
        // app's style replaced it.
        if fixed != nil, webView.scrollView.zoomScale != 1 { webView.scrollView.setZoomScale(1, animated: false) }
        anchorPages = (info["anchors"] as? [String: NSNumber])?.mapValues(\.intValue) ?? [:]
        var pictures: [String: Int] = [:]
        for case (let src, let page as NSNumber) in (info["images"] as? [String: Any]) ?? [:] {
            if let url = URL(string: src) { pictures[BookWebResources.key(url)] = page.intValue }
        }
        imagePages = pictures
        sampleText = info["sample"] as? String ?? ""
    }

    // MARK: BookPages

    func page(forAnchor anchor: String) -> Int? {
        anchorPages[anchor].map { min($0, max(0, pageCount - 1)) }
    }

    func page(forImage url: URL) -> Int? {
        guard let address = resources.address(of: url) else { return nil }
        return imagePages[BookWebResources.key(address)].map { min($0, max(0, pageCount - 1)) }
    }

    /// Shows a screen page. The scroll view moves at once; the page's own
    /// scroll position follows in the script, which also reads the page's
    /// text blocks for VoiceOver (`BookWebBlock`).
    func show(page: Int) async {
        let x = CGFloat(max(0, page)) * viewport.width
        webView.scrollView.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        let result = try? await webView.callAsyncJavaScript(Self.showScript, arguments: [
            "x": Double(x), "width": Double(box.width), "height": Double(box.height),
            "minimum": BookPictureZoom.minimumSide,
        ], in: nil, contentWorld: .defaultClient)
        // A relayout's scroll to the start (`layoutScript`) can reach the
        // scroll view after the offset above: put the page back.
        if abs(webView.scrollView.contentOffset.x - x) > 1 {
            webView.scrollView.setContentOffset(CGPoint(x: x, y: 0), animated: false)
        }
        let info = result as? [String: Any] ?? [:]
        pictures = ((info["pictures"] as? [[String: Any]]) ?? []).compactMap(BookWebPicture.init)
        if let fixed {
            // A fixed page zooms as a whole, like a manga page: the
            // picture viewer lifts the page itself (`BookPictureViewer`).
            pictures = [BookWebPicture([
                "x": fixed.x, "y": fixed.y, "width": fixed.pageWidth * fixed.scale,
                "height": fixed.pageHeight * fixed.scale, "alt": "Page",
            ])].compactMap { $0 }
        }
        links = ((info["links"] as? [[String: Any]]) ?? []).compactMap(BookWebLink.init)
        blocks = ((info["blocks"] as? [[String: Any]]) ?? []).compactMap(BookWebBlock.init)
        media = ((info["media"] as? [[String: Any]]) ?? []).compactMap(BookWebMedia.init)
    }

    func show(pageNow page: Int) {
        webView.scrollView.setContentOffset(CGPoint(x: CGFloat(max(0, page)) * viewport.width, y: 0), animated: false)
    }

    // MARK: Page style

    static func css(_ settings: BookSettings, script: BookScript, viewport: CGSize) -> String {
        let geometry = BookPageGeometry.make(viewport: viewport, columns: settings.columns(width: viewport.width, height: viewport.height))
        let size = CGFloat(settings.fontSize) * BookPageGeometry.textScale
        let left = geometry.origins.first?.x ?? 0
        let top = geometry.origins.first?.y ?? 0
        let gap = geometry.origins.count > 1 ? geometry.origins[1].x - left - geometry.columnSize.width : left * 2
        let bottom = max(0, viewport.height - top - geometry.columnSize.height)
        func hex(_ color: UIColor) -> String {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            color.getRed(&r, green: &g, blue: &b, alpha: &a)
            return String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
        }
        let rgb = settings.resolvedTextRGB
        let text = String(format: "#%02x%02x%02x", Int((rgb.0 * 255).rounded()), Int((rgb.1 * 255).rounded()),
                          Int((rgb.2 * 255).rounded()))
        let family = BookWebFonts.family(for: script, settings: settings)
        let quote = BookWebFonts.quoteFamily(for: script).map { "blockquote { font-family: \($0), inherit; }" } ?? ""
        // Character and Word Spacing on top of the book's own; Normal
        // leaves the book's spacing alone (a heading set wide stays so).
        var spacing = ""
        if settings.characterSpacing != .normal { spacing += "letter-spacing: \(settings.characterSpacing.letterEm)em !important; " }
        if settings.wordSpacing != .normal { spacing += "word-spacing: \(settings.wordSpacing.wordEm)em !important; " }
        let spacingRule = spacing.isEmpty ? "" : "body, body * { \(spacing)}"
        // One screen is `origins.count` columns: column width plus gap
        // repeats every (viewport width / columns), so one viewport of
        // scroll lands on a column edge. Pages read across in this
        // version, whatever the book's writing mode.
        return """
        \(BookWebFonts.fontFaces)
        \(quote)
        html { margin: 0 !important; padding: 0 !important; height: \(viewport.height)px !important;
               width: auto !important; max-width: none !important; overflow: hidden !important;
               background: \(hex(settings.theme.backgroundColor)) !important;
               -webkit-text-size-adjust: none !important; text-size-adjust: none !important;
               writing-mode: horizontal-tb !important; -webkit-writing-mode: horizontal-tb !important; }
        body { margin: 0 !important; box-sizing: border-box !important;
               padding: \(top)px \(left)px \(bottom)px \(left)px !important;
               height: \(viewport.height)px !important; width: auto !important; max-width: none !important;
               min-height: 0 !important; overflow: visible !important;
               column-width: \(geometry.columnSize.width)px !important; column-gap: \(gap)px !important;
               column-fill: auto !important; column-count: auto !important;
               font-size: \(size)px !important; line-height: \(settings.lineSpacing.multiple) !important;
               font-family: \(family);
               color: \(text) !important; background: transparent !important;
               writing-mode: horizontal-tb !important; -webkit-writing-mode: horizontal-tb !important;
               text-align: \(settings.justified ? "justify" : "start");
               -webkit-hyphens: auto; hyphens: auto; overflow-wrap: break-word; }
        body * { color: inherit !important; background-color: transparent !important;
                 writing-mode: horizontal-tb !important; -webkit-writing-mode: horizontal-tb !important;
                 max-width: 100% !important; }
        p, li, blockquote, dd, dt, div { line-height: inherit !important; }
        \(spacingRule)
        img, svg, video, picture, canvas, object, iframe { max-width: 100% !important;
               max-height: \(Int(geometry.columnSize.height * 0.96))px !important; height: auto;
               object-fit: contain; break-inside: avoid; filter: brightness(\(settings.pictureBrightness)); }
        svg { height: auto !important; }
        a, a:visited { color: inherit !important; text-decoration: underline; text-decoration-color: \(text)66; }
        table { border-collapse: collapse; }
        td, th { border-color: \(text)55 !important; }
        hr { border: 0 !important; border-top: 1px solid \(text)44 !important; }
        #ato-read-layer > div { position: absolute; border-radius: 2px; pointer-events: none;
               mix-blend-mode: \(settings.theme == .dark ? "screen" : "multiply"); }
        #ato-read-layer > [data-ato=read] { background: \(settings.theme == .dark ? "rgba(187,151,232,0.32)" : "rgba(111,69,156,0.22)"); }
        #ato-read-layer > [data-ato=word] { background: \(settings.theme == .dark ? "rgba(187,151,232,0.55)" : "rgba(111,69,156,0.36)"); }
        """
    }

    /// A fixed-layout page: drawn at its own size with the book's own
    /// styles (the reader's text settings don't apply), then moved and
    /// scaled into its place. The page is white unless the book colours
    /// it; around it is the theme's ground.
    static func fixedCSS(_ fixed: BookFixedLayout.Placement, settings: BookSettings) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        settings.theme.backgroundColor.getRed(&r, green: &g, blue: &b, alpha: &a)
        let ground = String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
        return """
        html { margin: 0 !important; padding: 0 !important; overflow: hidden !important;
               width: \(fixed.pageWidth)px !important; height: \(fixed.pageHeight)px !important;
               min-width: 0 !important; max-width: none !important; min-height: 0 !important;
               transform-origin: 0 0 !important;
               transform: translate(\(fixed.x)px, \(fixed.y)px) scale(\(fixed.scale)) !important;
               background: \(ground) !important;
               -webkit-text-size-adjust: none !important; text-size-adjust: none !important; }
        :where(body) { margin: 0; width: 100%; height: 100%; overflow: hidden; background-color: #fff; }
        """
    }

    /// Sets the style, waits for fonts, and measures: the content width,
    /// whether there's anything to show, and the page of every `id` and
    /// picture. Pages are viewport-wide slices of the column strip.
    private static let layoutScript = """
    let style = document.getElementById('ato-page');
    if (!style) {
        style = document.createElement('style');
        style.id = 'ato-page';
        (document.head || document.documentElement).appendChild(style);
    }
    style.textContent = css;
    // Characters Chinese, Japanese and Korean share take the book's
    // regional form; a page that names its language keeps it.
    if (!document.documentElement.getAttribute('lang') && !document.documentElement.getAttribute('xml:lang')) {
        document.documentElement.setAttribute('lang', lang);
    }
    // A fixed page names its own size in its viewport; the app scales
    // it instead (its style above), so the web view itself never zooms.
    let meta = document.querySelector('meta[name=viewport]');
    if (!meta || fixed) {
        if (!meta) {
            meta = document.createElement('meta');
            meta.setAttribute('name', 'viewport');
            (document.head || document.documentElement).appendChild(meta);
        }
        meta.setAttribute('content', 'width=device-width, initial-scale=1');
    }
    // The book's fonts, at most a second: a font that never arrives
    // mustn't hold the page back.
    try {
        await Promise.race([document.fonts.ready, new Promise(r => setTimeout(r, 1000))]);
    } catch (e) {}
    window.scrollTo(0, 0);
    // Read Aloud's marks would stretch the strip: they go, and come back
    // with the next sentence.
    const marks = document.getElementById('ato-read-layer');
    if (marks) marks.remove();
    const root = document.documentElement;
    const body = document.body;
    const total = Math.max(root.scrollWidth, body ? body.scrollWidth : 0);
    const pageOf = (el) => {
        const r = el.getBoundingClientRect();
        if (r.width === 0 && r.height === 0 && !el.firstChild) {
            const next = el.nextElementSibling || el.parentElement;
            if (next && next !== el) return pageOf(next);
        }
        return Math.max(0, Math.floor((r.left + window.scrollX + 1) / width));
    };
    const anchors = {};
    let n = 0;
    for (const el of document.querySelectorAll('[id]')) {
        if (n++ > 6000) break;
        anchors[el.id] = pageOf(el);
    }
    const images = {};
    for (const el of document.querySelectorAll('img, image')) {
        const src = el.currentSrc || el.src || (el.href && el.href.baseVal) || '';
        if (src && !(src in images)) images[src] = pageOf(el);
    }
    const text = body ? (body.innerText || '').trim() : '';
    const media = body ? body.querySelector('img, svg, video, audio, image, canvas, object, math, table') : null;
    return { width: total, empty: text.length === 0 && !media, anchors: anchors, images: images,
             sample: text.slice(0, 4000) };
    """

    /// The page holding the element an XPath names (Kavita's
    /// `bookScrollId`), or nil when the path finds nothing here.
    func page(forPath path: String) async -> Int? {
        guard viewport.width > 0,
              let x = try? await webView.callAsyncJavaScript(Self.pathScript, arguments: ["path": path],
                                                             in: nil, contentWorld: .defaultClient) as? Double,
              x >= 0 else { return nil }
        return min(max(0, pageCount - 1), Int((x + 1) / Double(viewport.width)))
    }

    private static let pathScript = """
    let el = null;
    try {
        el = document.evaluate(path, document, null, XPathResult.FIRST_ORDERED_NODE_TYPE, null).singleNodeValue;
    } catch (e) {}
    if (el && el.nodeType !== 1) el = el.parentElement;
    if (!el) return -1;
    const r = el.getBoundingClientRect();
    return r.left + window.scrollX;
    """

    /// The page with the `ordinal`-th match of `query`, found the way
    /// `BookSearch` counts (case ignored, readings in `rt` skipped).
    func page(ofMatch query: String, ordinal: Int) async -> Int? {
        guard viewport.width > 0,
              let x = try? await webView.callAsyncJavaScript(Self.matchScript, arguments: [
                  "query": query, "ordinal": ordinal,
              ], in: nil, contentWorld: .defaultClient) as? Double, x >= 0 else { return nil }
        return min(max(0, pageCount - 1), Int(x / Double(viewport.width)))
    }

    /// The page's text as one string (so a word split by styling is one
    /// match, as in `BookSearch`), then the n-th match back to its node.
    private static let matchScript = """
    const nodes = [], starts = [];
    let all = '';
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let node;
    while ((node = walker.nextNode())) {
        const parent = node.parentElement;
        if (parent && parent.closest('rt, rp, script, style')) continue;
        nodes.push(node);
        starts.push(all.length);
        all += node.data;
    }
    const text = all.toLowerCase(), q = query.toLowerCase();
    let seen = 0;
    for (let i = text.indexOf(q); i >= 0; i = text.indexOf(q, i + q.length)) {
        if (seen === ordinal) {
            let n = 0;
            while (n + 1 < nodes.length && starts[n + 1] <= i) n += 1;
            const r = document.createRange();
            r.setStart(nodes[n], i - starts[n]);
            r.setEnd(nodes[n], Math.min(nodes[n].data.length, i - starts[n] + q.length));
            return r.getBoundingClientRect().left + window.scrollX;
        }
        seen += 1;
    }
    return -1;
    """

    /// Moves to a page and returns its text blocks, its links, and its
    /// pictures, each with its place in the book's order (`order`) and
    /// where it's drawn in the viewport (for a picture letterboxed by
    /// `object-fit: contain`, the picture itself, not its box), its address and its description. Pictures smaller than
    /// `minimum` on both sides are left out (ornaments).
    private static let showScript = """
    if (Math.abs(window.scrollX - x) > 1) window.scrollTo(x, 0);
    const pictures = [];
    // Pictures, links and text blocks in the book's order, for VoiceOver.
    const ordered = [];
    const seen = new Set();
    const add = (el, src, alt) => {
        const r = el.getBoundingClientRect();
        let left = r.left, top = r.top, w = r.width, h = r.height;
        if (el.tagName && el.tagName.toLowerCase() === 'img' && el.naturalWidth > 0 && el.naturalHeight > 0) {
            const scale = Math.min(w / el.naturalWidth, h / el.naturalHeight);
            const cw = el.naturalWidth * scale, ch = el.naturalHeight * scale;
            left += (w - cw) / 2; top += (h - ch) / 2; w = cw; h = ch;
        }
        if (w < minimum || h < minimum) return;
        if (left + w <= 0 || left >= width || top + h <= 0 || top >= height) return;
        const picture = { x: left, y: top, width: w, height: h, src: src || '', alt: alt || '',
                          naturalWidth: el.naturalWidth || 0, naturalHeight: el.naturalHeight || 0 };
        pictures.push(picture);
        ordered.push([el, picture]);
    };
    for (const el of document.querySelectorAll('img, svg')) {
        if (seen.has(el)) continue;
        if (el.tagName.toLowerCase() === 'img') {
            add(el, el.currentSrc || el.src, el.getAttribute('alt'));
        } else {
            // An svg inside another svg is part of it.
            if (el.parentElement && el.parentElement.closest('svg')) continue;
            const image = el.querySelector('image');
            let src = '';
            if (image) {
                const href = image.getAttribute('href') || image.getAttribute('xlink:href') || '';
                try { src = href ? new URL(href, document.baseURI).href : ''; } catch (e) {}
            }
            const title = el.querySelector('title');
            add(el, src, el.getAttribute('aria-label') || (title ? title.textContent : ''));
        }
        seen.add(el);
    }
    // Links on the page, with every line box they cover. A link to an
    // `id` that is a footnote reference (`epub:type="noteref"`, or a short
    // superscript like "1" or "*") brings the note's own text along.
    const links = [];
    for (const el of document.querySelectorAll('a[href], a[kavita-page]')) {
        if (links.length >= 300) break;
        const rects = [];
        for (const r of el.getClientRects()) {
            if (r.width === 0 || r.right <= 0 || r.left >= width || r.bottom <= 0 || r.top >= height) continue;
            rects.push({ x: r.left, y: r.top, width: r.width, height: r.height });
        }
        if (rects.length === 0) continue;
        const raw = el.getAttribute('href') || '';
        const types = (el.getAttributeNS('http://www.idpf.org/2007/ops', 'type') || el.getAttribute('epub:type') || '')
            + ' ' + (el.getAttribute('role') || '');
        const label = (el.textContent || '').trim();
        const note = /noteref/.test(types)
            || (raw.indexOf('#') >= 0 && label.length > 0 && label.length <= 4 && !!(el.closest('sup') || el.querySelector('sup')));
        let noteText = '';
        if (note && raw.startsWith('#')) {
            let target = null;
            try { target = document.getElementById(decodeURIComponent(raw.slice(1))); } catch (e) {}
            if (target && !(target.textContent || '').trim()) target = target.parentElement;
            if (target) noteText = (target.innerText || target.textContent || '').trim().slice(0, 4000);
        }
        const link = { rects: rects, href: raw, address: el.href || '', page: el.getAttribute('kavita-page') || '',
                       part: el.getAttribute('kavita-part') || '', note: note, noteText: noteText,
                       label: label.slice(0, 200) };
        links.push(link);
        ordered.push([el, link]);
    }
    // Audio and video, played in the system player on a tap: the first
    // source in a format it plays.
    const media = [];
    for (const el of document.querySelectorAll('video, audio')) {
        const r = el.getBoundingClientRect();
        if (r.width === 0 || r.right <= 0 || r.left >= width || r.bottom <= 0 || r.top >= height) continue;
        const source = [...el.querySelectorAll('source[src]')].find(s => !/webm|ogg|opus/i.test((s.type || '') + s.src));
        const src = el.getAttribute('src') ? el.src : (source ? source.src : '');
        if (!src) continue;
        media.push({ x: r.left, y: r.top, width: r.width, height: r.height, src: src,
                     video: el.tagName.toLowerCase() === 'video',
                     label: el.getAttribute('aria-label') || el.getAttribute('title') || '' });
    }

    // The text on the page, one block per paragraph, heading, list item
    // and so on: the text nodes between the page's first and last caret,
    // grouped by their block. Furigana (rt) is left out.
    const blocks = [];
    const a = document.caretRangeFromPoint(2, 2);
    const b = document.caretRangeFromPoint(width - 2, height - 2);
    if (a && b) {
        const page = document.createRange();
        page.setStart(a.startContainer, a.startOffset);
        page.setEnd(b.endContainer, b.endOffset);
        const kinds = 'h1,h2,h3,h4,h5,h6,[role=heading],p,li,dt,dd,blockquote,pre,figcaption,caption,td,th,div,section,body';
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        let current = null;
        for (let node = walker.nextNode(); node && blocks.length < 200; node = walker.nextNode()) {
            if (page.collapsed || !page.intersectsNode(node)) continue;
            const parent = node.parentElement;
            if (!parent || parent.closest('rt, rp, script, style')) continue;
            const start = node === page.startContainer ? page.startOffset : 0;
            const end = node === page.endContainer ? page.endOffset : node.length;
            if (end <= start) continue;
            const el = parent.closest(kinds);
            if (!current || current.el !== el) {
                if (!node.data.slice(start, end).trim()) continue;
                current = { el: el, text: '', range: document.createRange() };
                current.range.setStart(node, start);
                blocks.push(current);
            }
            current.text += node.data.slice(start, end);
            current.range.setEnd(node, end);
        }
    }
    const shown = [];
    for (const block of blocks) {
        const text = block.text.replace(/\\s+/g, ' ').trim();
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (const r of block.range.getClientRects()) {
            if (r.width === 0 || r.right <= 0 || r.left >= width || r.bottom <= 0 || r.top >= height) continue;
            x0 = Math.min(x0, r.left); y0 = Math.min(y0, r.top); x1 = Math.max(x1, r.right); y1 = Math.max(y1, r.bottom);
        }
        if (!text || x0 === Infinity) continue;
        const tag = block.el.tagName.toLowerCase();
        const heading = /^h[1-6]$/.test(tag) || block.el.getAttribute('role') === 'heading';
        const item = { text: text, x: x0, y: y0, width: x1 - x0, height: y1 - y0, heading: heading };
        shown.push(item);
        ordered.push([block.el, item]);
    }
    // A block before what's inside it; otherwise the book's order.
    ordered.sort((p, q) => p[0] === q[0] ? 0 : (p[0].compareDocumentPosition(q[0]) & Node.DOCUMENT_POSITION_FOLLOWING ? -1 : 1));
    ordered.forEach((pair, index) => { pair[1].order = index; });
    return { pictures: pictures, links: links, blocks: shown, media: media };
    """
}

// MARK: - Read Aloud

extension BookWebSection {
    /// The first words on a screen page (16 characters, spaces left out)
    /// and which time they appear in the page's text, so Read Aloud can
    /// find the sentence they're in (`ReadAloudText`).
    func readAloudFirstWords(page: Int) async -> (words: String, ordinal: Int)? {
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.firstWordsScript, arguments: [
            "x": Double(max(0, page)) * Double(viewport.width),
        ], in: nil, contentWorld: .defaultClient)
        guard let found = result as? [String: Any], let words = found["words"] as? String,
              let ordinal = (found["ordinal"] as? NSNumber)?.intValue else { return nil }
        return (words, ordinal)
    }

    /// Marks the sentence Read Aloud is reading (the `ordinal`-th time its
    /// spaceless text appears) when `sentence`, and `word` in it, and
    /// returns the screen page the word (or the sentence) starts on.
    func markReadAloud(_ words: String, ordinal: Int, sentence: Bool = true, word: Range<Int>? = nil) async -> Int? {
        guard viewport.width > 0,
              let x = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.markScript, arguments: [
                  "words": words, "ordinal": ordinal, "sentence": sentence,
                  "wordStart": word?.lowerBound ?? -1, "wordLength": word?.count ?? 0,
              ], in: nil, contentWorld: .defaultClient) as? Double, x >= 0 else { return nil }
        return min(max(0, pageCount - 1), Int((x + 1) / Double(viewport.width)))
    }

    /// The characters on a screen page, counted as `readAloudIndex` counts
    /// them (spaces and readings left out), so a place survives a new text
    /// size or screen (book bookmarks).
    func textRange(page: Int) async -> Range<Int>? {
        guard viewport.width > 0,
              let found = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.rangeScript, arguments: [
                  "x": Double(max(0, page)) * Double(viewport.width), "width": Double(viewport.width),
              ], in: nil, contentWorld: .defaultClient) as? [NSNumber], found.count == 2 else { return nil }
        let start = found[0].intValue, end = found[1].intValue
        return start <= end ? start..<end : nil
    }

    /// The screen page holding character `offset` (as `textRange` counts).
    func page(forTextOffset offset: Int) async -> Int? {
        guard viewport.width > 0,
              let x = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.offsetScript, arguments: [
                  "offset": offset,
              ], in: nil, contentWorld: .defaultClient) as? Double, x >= 0 else { return nil }
        return min(max(0, pageCount - 1), Int((x + 1) / Double(viewport.width)))
    }

    func clearReadAloud() {
        webView.callAsyncJavaScript("const marks = document.getElementById('ato-read-layer'); if (marks) marks.remove();",
                                    in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// The page's text with spaces left out, each character's text node and
    /// offset beside it; readings (`rt`) skipped, as in search. Kept on the
    /// page: its text doesn't change when the style does.
    private static let readAloudIndex = """
    const atoIndex = () => {
        if (window.atoRead) return window.atoRead;
        const nodes = [], offsets = [];
        let text = '';
        const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
        let node;
        while ((node = walker.nextNode())) {
            const parent = node.parentElement;
            if (parent && parent.closest('rt, rp, script, style')) continue;
            const data = node.data;
            for (let k = 0; k < data.length; k++) {
                if (/\\s/.test(data[k])) continue;
                text += data[k];
                nodes.push(node);
                offsets.push(k);
            }
        }
        window.atoRead = { text: text, nodes: nodes, offsets: offsets };
        return window.atoRead;
    };
    // Marks drawn as boxes over the text, in a layer outside the book's
    // columns, not with CSS highlights: WebKit left bits of a removed
    // highlight painted across column breaks (John, 2026-12-15).
    const atoPaint = (name, range) => {
        let layer = document.getElementById('ato-read-layer');
        if (!layer) {
            layer = document.createElement('div');
            layer.id = 'ato-read-layer';
            layer.setAttribute('aria-hidden', 'true');
            layer.style.cssText = 'position:absolute;left:0;top:0;width:0;height:0;pointer-events:none;z-index:2147483647;';
            document.documentElement.appendChild(layer);
        }
        for (const old of layer.querySelectorAll('[data-ato="' + name + '"]')) old.remove();
        if (!range) return;
        for (const r of range.getClientRects()) {
            if (r.width < 1 || r.height < 1) continue;
            const box = document.createElement('div');
            box.dataset.ato = name;
            box.style.left = (r.left + window.scrollX) + 'px';
            box.style.top = (r.top + window.scrollY) + 'px';
            box.style.width = r.width + 'px';
            box.style.height = r.height + 'px';
            layer.appendChild(box);
        }
    };
    const atoRange = (R, start, end) => {
        const r = document.createRange();
        r.setStart(R.nodes[start], R.offsets[start]);
        r.setEnd(R.nodes[end - 1], R.offsets[end - 1] + 1);
        return r;
    };

    """

    /// The first character on or after the page's left edge (characters
    /// run along the page strip in order), then the words from there.
    private static let firstWordsScript = """
    const R = atoIndex();
    const n = R.text.length;
    if (!n) return null;
    const left = (i) => {
        const rect = atoRange(R, i, i + 1).getClientRects()[0];
        return rect ? rect.left + window.scrollX : -1;
    };
    let lo = 0, hi = n;
    while (lo < hi) {
        const mid = (lo + hi) >> 1;
        if (left(mid) + 1 < x) lo = mid + 1; else hi = mid;
    }
    if (lo >= n) return null;
    const words = R.text.substr(lo, 16);
    let ordinal = 0;
    for (let at = R.text.indexOf(words); at >= 0 && at < lo; at = R.text.indexOf(words, at + words.length)) ordinal++;
    return { words: words, ordinal: ordinal };
    """

    /// The first character at or past each edge of the page.
    private static let rangeScript = """
    const R = atoIndex();
    const n = R.text.length;
    if (!n) return null;
    const left = (i) => {
        const rect = atoRange(R, i, i + 1).getClientRects()[0];
        return rect ? rect.left + window.scrollX : -1;
    };
    const first = (edge) => {
        let lo = 0, hi = n;
        while (lo < hi) {
            const mid = (lo + hi) >> 1;
            if (left(mid) + 1 < edge) lo = mid + 1; else hi = mid;
        }
        return lo;
    };
    return [first(x), first(x + width)];
    """

    /// Where character `offset` (or the last one) sits along the page strip.
    private static let offsetScript = """
    const R = atoIndex();
    const n = R.text.length;
    if (!n) return -1;
    const i = Math.max(0, Math.min(offset, n - 1));
    const rect = atoRange(R, i, i + 1).getClientRects()[0];
    return rect ? rect.left + window.scrollX : -1;
    """

    /// Marks the n-th match (the last one if the page has fewer), and the
    /// word in it, and returns where the word (or the match) starts along
    /// the page strip.
    private static let markScript = """
    const R = atoIndex();
    let found = -1, seen = 0;
    for (let at = R.text.indexOf(words); at >= 0; at = R.text.indexOf(words, at + words.length)) {
        found = at;
        if (seen++ === ordinal) break;
    }
    if (found < 0 || !words.length) { atoPaint('read', null); atoPaint('word', null); return -1; }
    let range = atoRange(R, found, found + words.length);
    atoPaint('read', sentence ? range : null);
    if (wordLength > 0 && wordStart >= 0 && wordStart + wordLength <= words.length) {
        range = atoRange(R, found + wordStart, found + wordStart + wordLength);
        atoPaint('word', range);
    } else {
        atoPaint('word', null);
    }
    const rect = range.getClientRects()[0] || range.getBoundingClientRect();
    return rect.left + window.scrollX;
    """
}

extension BookWebSection: @preconcurrency WKNavigationDelegate {
    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        // Only the section itself loads; a link or a redirect never takes
        // the page anywhere.
        let scheme = navigationAction.request.url?.scheme
        let allowed = navigationAction.navigationType == .other
            && (scheme == BookWebResources.scheme || scheme == "about")
        decisionHandler(allowed ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard navigation === self.navigation else { return }
        loaded?.resume()
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard navigation === self.navigation else { return }
        loaded?.resume(throwing: error)
        loaded = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard navigation === self.navigation else { return }
        loaded?.resume(throwing: error)
        loaded = nil
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        if let loaded {
            loaded.resume(throwing: MangaError.decoding("The page stopped loading."))
            self.loaded = nil
        } else {
            onProcessEnded?(self)
        }
    }
}
