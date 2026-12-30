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
///   Set vertically (`vertical-rl`, Book Writing) the columns stack down
///   the page instead, and a screen page is one viewport tall.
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
    /// Lines run down, right to left (Book Writing); the page strip runs
    /// down too.
    private(set) var isVertical = false
    /// The section's own style sets it vertically (Automatic follows it in
    /// a Japanese book).
    private(set) var declaresVertical = false
    /// Arabic and Hebrew: always one column a screen (`css`).
    private(set) var isRightToLeft = false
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
    func load(_ document: BookDocument, settings: BookSettings, script: BookScript, writing: BookWriting,
              viewport: CGSize) async throws {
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
            if broken == true, !Task.isCancelled {
                resources.htmlPage = address
                try await open { $0.load(URLRequest(url: address)) }
            }
        case .html(let html, let base):
            let address = resources.address(of: base)
            try await open { $0.loadHTMLString(BookWebResources.withoutLookAheads(html), baseURL: address) }
        }
        BookOpenTiming.mark("loaded")
        // Cut short: the web view may already show another page.
        try Task.checkCancellation()
        await layout(settings: settings, script: script, writing: writing, viewport: viewport)
        #if DEBUG
        // `BookWebProcessUITests`: a page this many seconds slow to lay out,
        // also when the reader is done with it meanwhile.
        let slow = UserDefaults.standard.double(forKey: "bookWebSlowLayout")
        if slow > 0 {
            await withCheckedContinuation { done in
                DispatchQueue.main.asyncAfter(deadline: .now() + slow) { done.resume() }
            }
        }
        #endif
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
    func layout(settings: BookSettings, script: BookScript, writing: BookWriting, viewport: CGSize) async {
        self.viewport = viewport
        self.settings = settings
        self.script = script
        let fixed = self.fixed
        webView.frame = CGRect(x: fixed?.boxX ?? 0, y: 0, width: box.width, height: box.height)
        webView.backgroundColor = settings.theme.backgroundColor
        webView.scrollView.backgroundColor = settings.theme.backgroundColor
        // The page says whether its style is vertical (`BookWriting`), so
        // Automatic gets both styles to pick from.
        let either = writing.isVertical(declared: true, script: script) != writing.isVertical(declared: false, script: script)
        let result = try? await webView.callAsyncJavaScript(Self.layoutScript, arguments: [
            // A fixed page keeps the book's own style and writing.
            "css": fixed.map { Self.fixedCSS($0, settings: settings) } ?? Self.css(settings, script: script, viewport: viewport, vertical: false),
            "verticalCSS": Self.css(settings, script: script, viewport: viewport, vertical: true),
            "rightToLeftCSS": fixed.map { Self.fixedCSS($0, settings: settings, rightToLeft: true) }
                ?? Self.css(settings, script: script, viewport: viewport, rightToLeft: true),
            "writing": fixed != nil ? "horizontal" : either ? "auto" : writing.isVertical(declared: false, script: script) ? "vertical" : "horizontal",
            "width": Double(box.width),
            "height": Double(box.height),
            "lang": script.languageTag,
            "fixed": fixed != nil,
            "publisher": settings.publisherStyles || fixed != nil,
        ], in: nil, contentWorld: .defaultClient)
        let info = result as? [String: Any] ?? [:]
        isVertical = (info["vertical"] as? NSNumber)?.boolValue ?? false
        declaresVertical = (info["declared"] as? NSNumber)?.boolValue ?? false
        isRightToLeft = (info["rightToLeft"] as? NSNumber)?.boolValue ?? false
        let length = (info["length"] as? NSNumber).map { CGFloat($0.doubleValue) } ?? step
        let empty = (info["empty"] as? NSNumber)?.boolValue ?? false
        pageCount = fixed != nil ? 1 : empty ? 0 : max(1, Int((length / max(1, step) - 0.01).rounded(.up)))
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

    /// One screen page along the page strip: a viewport across, or down
    /// when the section is vertical.
    var step: CGFloat { isVertical ? viewport.height : viewport.width }

    /// The scroll position of a screen page.
    func offset(ofPage page: Int) -> CGPoint {
        let along = CGFloat(max(0, page)) * step
        return isVertical ? CGPoint(x: 0, y: along) : CGPoint(x: along, y: 0)
    }

    /// The page a distance along the strip (as `atoAlong` measures) is on.
    private func page(along: Double) -> Int {
        min(max(0, pageCount - 1), Int((along + 1) / Double(max(1, step))))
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
        let start = offset(ofPage: page)
        webView.scrollView.setContentOffset(start, animated: false)
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.showScript, arguments: [
            "x": Double(start.x), "y": Double(start.y), "width": Double(box.width), "height": Double(box.height),
            "minimum": BookPictureZoom.minimumSide, "fixed": fixed != nil,
        ], in: nil, contentWorld: .defaultClient)
        // A relayout's scroll to the start (`layoutScript`) can reach the
        // scroll view after the offset above: put the page back.
        if abs(webView.scrollView.contentOffset.x - start.x) > 1 || abs(webView.scrollView.contentOffset.y - start.y) > 1 {
            webView.scrollView.setContentOffset(start, animated: false)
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
        webView.scrollView.setContentOffset(offset(ofPage: page), animated: false)
    }

    // MARK: Page style

    static func hex(_ color: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        return String(format: "#%02x%02x%02x", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
    }

    /// The columns of a page. Vertical text fills their height, from one
    /// side margin to the other.
    private static func geometry(_ settings: BookSettings, viewport: CGSize, line: CGFloat, vertical: Bool,
                                 rightToLeft: Bool) -> BookPageGeometry {
        BookPageGeometry.make(viewport: viewport,
                              columns: vertical || rightToLeft ? 1 : settings.columns(width: viewport.width, height: viewport.height),
                              margins: settings.margins, line: line)
    }

    #if targetEnvironment(macCatalyst)
    /// Where the page's text is, for the pointer.
    var textAreas: [CGRect] {
        guard let settings, let script else { return [] }
        let line = BookPageGeometry.readableLine(settings, script: script, vertical: isVertical)
        let geometry = Self.geometry(settings, viewport: viewport, line: line, vertical: isVertical, rightToLeft: isRightToLeft)
        let columns = geometry.origins.map { CGRect(origin: $0, size: geometry.columnSize) }
        guard isVertical else { return columns }
        let side = BookPageGeometry.sideMargin(viewport: viewport, margins: settings.margins)
        return columns.map { CGRect(x: side, y: $0.minY, width: viewport.width - side * 2, height: $0.height) }
    }
    #endif

    static func css(_ settings: BookSettings, script: BookScript, viewport: CGSize, vertical: Bool = false,
                    rightToLeft: Bool = false) -> String {
        let line = BookPageGeometry.readableLine(settings, script: script, vertical: vertical)
        let geometry = geometry(settings, viewport: viewport, line: line, vertical: vertical, rightToLeft: rightToLeft)
        // A few words stretched over a narrow line leave holes between them.
        let isRagged = line < .infinity && !BookLineLength.isJustified(column: geometry.columnSize.width, line: line, script: script)
        let size = CGFloat(settings.fontSize) * BookPageGeometry.textScale
        let left = geometry.origins.first?.x ?? 0
        let top = geometry.origins.first?.y ?? 0
        let gap = geometry.origins.count > 1 ? geometry.origins[1].x - left - geometry.columnSize.width : left * 2
        let bottom = max(0, viewport.height - top - geometry.columnSize.height)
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
        let boldRule = settings.boldText ? "body, body * { font-weight: 700 !important; }" : ""
        // First-line Indent: On leaves alone the paragraphs `layoutScript`
        // marks (centered, a lone picture, or opening with a full-width
        // space) and those in quotes, lists and tables.
        let indentRule = switch settings.firstLineIndent {
        case .automatic: ""
        case .on: "p:not([data-ato-flush], blockquote p, li p, td p) { text-indent: \(BookIndent.em(for: script))em !important; }"
        case .off: "body, body * { text-indent: 0 !important; }"
        }
        let hyphenRule = settings.hyphenation ? "" : "body, body * { -webkit-hyphens: manual !important; hyphens: manual !important; }"
        // Vertical: one column a screen, its lines running down and read
        // right to left. In `vertical-rl` columns stack down the page: a
        // column as tall as the text area plus a gap of the top and bottom
        // margins repeats every viewport height. The text spans the screen
        // between the side margins; the book's own writing modes inside
        // (a sideways table, upright digits) stay.
        let page: String
        if vertical {
            let side = BookPageGeometry.sideMargin(viewport: viewport, margins: settings.margins)
            page = """
            html { margin: 0 !important; padding: 0 !important; width: \(viewport.width)px !important;
                   height: \(viewport.height)px !important; max-height: none !important; overflow: hidden !important;
                   background: \(hex(settings.theme.backgroundColor)) !important;
                   -webkit-text-size-adjust: none !important; text-size-adjust: none !important;
                   writing-mode: vertical-rl !important; -webkit-writing-mode: vertical-rl !important; }
            body { margin: 0 !important; box-sizing: border-box !important;
                   padding: \(top)px \(side)px \(bottom)px \(side)px !important;
                   width: \(viewport.width)px !important; height: auto !important; max-width: none !important;
                   max-height: none !important; min-width: 0 !important; overflow: visible !important;
                   column-width: \(geometry.columnSize.height)px !important; column-gap: \(top + bottom)px !important;
                   column-fill: auto !important; column-count: auto !important;
                   writing-mode: vertical-rl !important; -webkit-writing-mode: vertical-rl !important; }
            """
        } else {
            page = """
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
                   writing-mode: horizontal-tb !important; -webkit-writing-mode: horizontal-tb !important; }
            body * { writing-mode: horizontal-tb !important; -webkit-writing-mode: horizontal-tb !important; }
            """
        }
        // Columns run the way their box's direction says, and pages are
        // counted from the left. In a right-to-left section `html` carries
        // the columns, so `body` and its text keep their own direction; one
        // column a screen, as two would start on the left.
        let direction = rightToLeft ? """
            html { direction: ltr !important; box-sizing: border-box !important;
                   padding: \(top)px \(left)px \(bottom)px \(left)px !important;
                   column-width: \(geometry.columnSize.width)px !important; column-gap: \(gap)px !important;
                   column-fill: auto !important; column-count: auto !important; }
            body { direction: rtl !important; padding: 0 !important; height: auto !important;
                   column-width: auto !important; }
            """ : "html, body { direction: ltr !important; }"
        // One screen is `origins.count` columns: column width plus gap
        // repeats every (viewport width / columns), so one viewport of
        // scroll lands on a column edge.
        return """
        \(BookWebFonts.fontFaces)
        \(quote)
        \(page)
        \(direction)
        body { font-size: \(size)px !important; line-height: \(settings.lineSpacing.multiple) !important;
               font-family: \(family);
               color: \(text) !important; background: transparent !important;
               text-align: \(settings.justified && !isRagged ? "justify" : "start"); \(isRagged ? "/* ato-ragged */" : "")
               -webkit-hyphens: auto; hyphens: auto; overflow-wrap: break-word; }
        h1, h2, h3, h4, h5, h6 { -webkit-hyphens: manual; hyphens: manual; }
        body * { color: inherit !important; background-color: transparent !important; max-width: 100% !important; }
        p, li, blockquote, dd, dt, div { line-height: inherit !important; }
        \(spacingRule)
        \(boldRule)
        \(indentRule)
        \(hyphenRule)
        img, svg, video, picture, canvas, object, iframe { max-width: 100% !important;
               max-height: \(Int(geometry.columnSize.height * 0.96))px !important; height: auto;
               object-fit: contain; break-inside: avoid; filter: brightness(\(settings.pictureBrightness)); }
        svg { height: auto !important; }
        a, a:visited { color: inherit !important; text-decoration: underline; text-decoration-color: \(text)66; }
        table { border-collapse: collapse; }
        td, th { border-color: \(text)55 !important; }
        hr { border: 0 !important; border-top: 1px solid \(text)44 !important; }
        \(BookHighlightColor.allCases.map { color in
            let (r, g, b) = color.rgb
            return "::highlight(ato-hl-\(color.rawValue)) { background-color: rgba(\(r),\(g),\(b),\(settings.theme.isDark ? 0.38 : 0.42)); }"
        }.joined(separator: "\n"))
        \(foundRule)
        #ato-read-layer > div { position: absolute; border-radius: 2px; pointer-events: none;
               mix-blend-mode: \(settings.theme.isDark ? "screen" : "multiply"); }
        #ato-read-layer > [data-ato=read] { background: \(settings.theme.isDark ? "rgba(187,151,232,0.32)" : "rgba(111,69,156,0.22)"); }
        #ato-read-layer > [data-ato=word] { background: \(settings.theme.isDark ? "rgba(187,151,232,0.55)" : "rgba(111,69,156,0.36)"); }
        """
    }

    /// A fixed-layout page: drawn at its own size with the book's own
    /// styles (the reader's text settings don't apply), then moved and
    /// scaled into its place. The page is white unless the book colours
    /// it; around it is the theme's ground.
    static func fixedCSS(_ fixed: BookFixedLayout.Placement, settings: BookSettings, rightToLeft: Bool = false) -> String {
        let ground = hex(settings.theme.backgroundColor)
        return """
        html { margin: 0 !important; padding: 0 !important; overflow: hidden !important;
               width: \(fixed.pageWidth)px !important; height: \(fixed.pageHeight)px !important;
               min-width: 0 !important; max-width: none !important; min-height: 0 !important;
               direction: ltr !important; transform-origin: 0 0 !important;
               transform: translate(\(fixed.x)px, \(fixed.y)px) scale(\(fixed.scale)) !important;
               background: \(ground) !important;
               -webkit-text-size-adjust: none !important; text-size-adjust: none !important; }
        :where(body) { margin: 0; width: 100%; height: 100%; overflow: hidden; background-color: #fff;\(rightToLeft ? " direction: rtl;" : "") }
        \(foundRule)
        """
    }

    /// The word Find went to (`page(ofMatch:)`).
    private static let foundRule = "::highlight(ato-found) { background-color: #ffd60a; color: #000; }"

    /// Where a box starts along the page strip: from the left, or from the
    /// top when the section is vertical. Every script that finds a page
    /// measures with it.
    static let alongScript = """
    const atoAlong = (r) => window.atoVertical ? r.top + window.scrollY : r.left + window.scrollX;

    """

    /// Sets the style, waits for fonts, and measures: the strip's length,
    /// whether there's anything to show, and the page of every `id` and
    /// picture. Pages are viewport-sized slices of the column strip.
    /// `writing` is "horizontal", "vertical", or "auto": vertical when the
    /// section's own style is (read before the reader's style goes on). A
    /// section whose text runs right to left gets `rightToLeftCSS`.
    private static let layoutScript = alongScript + """
    if (window.atoDeclared === undefined) {
        const said = (el) => {
            const mode = el ? getComputedStyle(el).writingMode || '' : '';
            return mode.startsWith('vertical-rl') || mode === 'tb-rl' || mode === 'tb';
        };
        const body = document.body;
        window.atoDeclared = said(document.documentElement) || said(body) || said(body && body.firstElementChild);
        // A picture alone (a cover) has no reading order and fits the
        // screen as in any other book.
        window.atoRightToLeft = !!body && getComputedStyle(body).direction === 'rtl'
            && (fixed || !!body.textContent.trim() || document.images.length > 1);
    }
    const vertical = writing === 'vertical' || (writing === 'auto' && window.atoDeclared);
    window.atoVertical = vertical;
    // What the last run set on headings goes first: it would win over the book's own.
    for (const [h, was] of window.atoHeads || []) h.style.textAlign = was;
    window.atoHeads = null;
    // Publisher Styles off: the book's rules keep only what carries
    // meaning (emphasis, vertical text, furigana, what's hidden, picture
    // sizes); on again, each rule and sheet gets back what it had.
    if (publisher && window.atoStripped) {
        for (const [target, key, was] of window.atoStripped) target[key] = was;
        window.atoStripped = null;
    } else if (!publisher && !window.atoStripped) {
        const stripped = window.atoStripped = [];
        const kept = /^(-webkit-|-epub-)?(font-weight|font-style|font-variant|text-decoration|text-combine|text-emphasis|text-orientation|vertical-align|writing-mode|direction|unicode-bidi|ruby|display|visibility|white-space|list-style|content|counter|width|height|min-|max-)/;
        const strip = (rule) => {
            const dropped = [...rule].filter(name => !kept.test(name));
            if (!dropped.length) return;
            stripped.push([rule, 'cssText', rule.cssText]);
            for (const name of dropped) rule.removeProperty(name);
        };
        const walk = (sheet) => {
            let rules;
            try { rules = sheet.cssRules; } catch (e) {
                stripped.push([sheet, 'disabled', sheet.disabled]);
                sheet.disabled = true;
                return;
            }
            for (const rule of rules || []) {
                if (rule.type === CSSRule.FONT_FACE_RULE) continue;
                if (rule.styleSheet) walk(rule.styleSheet);
                if (rule.style) strip(rule.style);
                if (rule.cssRules) walk(rule);
            }
        };
        for (const sheet of document.styleSheets) {
            if (!sheet.ownerNode || sheet.ownerNode.id !== 'ato-page') walk(sheet);
        }
        for (const el of document.querySelectorAll('html[style], body[style], body [style]')) strip(el.style);
    }
    let style = document.getElementById('ato-page');
    if (!style) {
        style = document.createElement('style');
        style.id = 'ato-page';
        (document.head || document.documentElement).appendChild(style);
    }
    style.textContent = vertical ? verticalCSS : window.atoRightToLeft ? rightToLeftCSS : css;
    // A heading isn't justified: its few words stood far apart. One the book
    // centres stays centred. Nor is any text in narrow columns (`css`).
    if (!fixed) {
        const ragged = style.textContent.includes('ato-ragged') ? ', p, li, blockquote, dd, div' : '';
        const heads = [...document.querySelectorAll('h1, h2, h3, h4, h5, h6' + ragged)]
            .filter(h => getComputedStyle(h).textAlign === 'justify');
        window.atoHeads = heads.map(h => [h, h.style.textAlign]);
        for (const h of heads) h.style.textAlign = 'start';
    }
    // Paragraphs First-line Indent leaves alone (`css`).
    if (style.textContent.includes('data-ato-flush')) {
        const set = window.atoRightToLeft ? /center|left|end/ : /center|right|end/;
        const flush = [...document.querySelectorAll('p')].map(p => [p,
            set.test(getComputedStyle(p).textAlign) || /^[ \\t\\r\\n]*(\\u3000|$)/.test(p.textContent)]);
        for (const [p, isFlush] of flush) p.toggleAttribute('data-ato-flush', isFlush);
    }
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
    let end = document.getElementById('ato-strip-end');
    if (end) end.remove();
    // Vertical text can still be settling (an iPad mini's first pass ran a
    // column over): wait until the strip stops changing, at most a second.
    const strip = () => vertical ? root.scrollHeight : root.scrollWidth;
    // Two frames, or 50 ms where a page off screen gets no frames.
    const frames = () => Promise.race([new Promise(r => requestAnimationFrame(() => requestAnimationFrame(r))),
                                       new Promise(r => setTimeout(r, 50))]);
    const until = Date.now() + 1000;
    for (let was = -1, now = strip(); now !== was && Date.now() < until; now = strip()) {
        was = now;
        await frames();
    }
    const step = vertical ? height : width;
    // Where the content really ends along the strip: its last letter
    // (columns fill in reading order) or a picture past it. Not every
    // line's fragments: the strip (scrollWidth) runs a margin past the last
    // column, white space can spill into an empty column, and WebKit can
    // report a vertical line's fragment one column down.
    let total = step;
    const reach = (r) => {
        if (r.width || r.height) total = Math.max(total, atoAlong(r) + (vertical ? r.height : r.width));
    };
    if (body) {
        const walker = document.createTreeWalker(body, NodeFilter.SHOW_TEXT);
        const texts = [];
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
            if (/\\S/.test(node.nodeValue)) texts.push(node);
        }
        // The last letter that is drawn (a hidden one has no box).
        const range = document.createRange();
        for (let k = texts.length - 1; k >= 0; k--) {
            const i = texts[k].nodeValue.search(/\\S\\s*$/);
            range.setStart(texts[k], i);
            range.setEnd(texts[k], i + 1);
            const boxes = [...range.getClientRects()].filter(r => r.width || r.height);
            if (boxes.length) { boxes.forEach(reach); break; }
        }
        for (const el of body.querySelectorAll('img, svg, video, audio, image, canvas, object, math, table, hr')) {
            reach(el.getBoundingClientRect());
        }
    }
    // Whole screens to scroll through, so the last page isn't pulled back
    // to the strip's end (a lone last column half a screen off).
    const pages = Math.max(1, Math.ceil(total / step - 0.01));
    end = document.createElement('div');
    end.id = 'ato-strip-end';
    end.style.cssText = 'position:absolute;width:1px;height:1px;pointer-events:none;'
        + (vertical ? 'left:0;top:' : 'top:0;left:') + (pages * step - 1) + 'px';
    root.appendChild(end);
    const pageOf = (el) => {
        const r = el.getBoundingClientRect();
        if (r.width === 0 && r.height === 0 && !el.firstChild) {
            const next = el.nextElementSibling || el.parentElement;
            if (next && next !== el) return pageOf(next);
        }
        return Math.max(0, Math.floor((atoAlong(r) + 1) / step));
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
    return { length: total, empty: text.length === 0 && !media, anchors: anchors, images: images,
             sample: text.slice(0, 4000), vertical: vertical, declared: window.atoDeclared,
             rightToLeft: window.atoRightToLeft };
    """

    /// The page holding the element an XPath names (Kavita's
    /// `bookScrollId`), or nil when the path finds nothing here.
    func page(forPath path: String) async -> Int? {
        guard viewport.width > 0,
              let along = try? await webView.callAsyncJavaScript(Self.pathScript,
                                                                 arguments: ["path": path, "wrapped": isWrapped],
                                                                 in: nil, contentWorld: .defaultClient) as? Double,
              along >= 0 else { return nil }
        return page(along: along)
    }

    /// The paragraph at the top of a screen page as Kavita's path
    /// (`BookScrollMark.kavitaPath`): the first text block with any part
    /// on the page, from the nearest element with an id (or the body) down.
    func scrollPath(page: Int) async -> String? {
        guard viewport.width > 0,
              let found = try? await webView.callAsyncJavaScript(Self.placeScript, arguments: [
                  "wrapped": isWrapped,
                  "x": Double(max(0, page)) * Double(step), "width": Double(step),
              ], in: nil, contentWorld: .defaultClient) as? [String: Any],
              let steps = found["steps"] as? [[Any]] else { return nil }
        let pairs = steps.compactMap { step -> (tag: String, index: Int)? in
            guard step.count == 2, let tag = step[0] as? String, let index = (step[1] as? NSNumber)?.intValue else { return nil }
            return (tag, index)
        }
        guard pairs.count == steps.count else { return nil }
        return BookScrollMark.kavitaPath(id: found["id"] as? String, steps: pairs)
    }

    /// A server's page (Kavita's): one `div` around what the book file has
    /// in its `body`.
    private var isWrapped: Bool {
        if case .server = resources.origin { return true }
        return false
    }

    private static let placeScript = alongScript + """
    const root = wrapped ? document.querySelector('body > div') : document.body;
    const left = x, right = x + width;
    const blocks = document.body ? document.body.querySelectorAll('p, h1, h2, h3, h4, h5, h6, li, blockquote, pre, figure, img, table, dt, dd') : [];
    let el = null;
    for (const b of blocks) {
        for (const r of b.getClientRects()) {
            const a = atoAlong(r), length = window.atoVertical ? r.height : r.width;
            if (length > 0 && a + length > left + 1 && a < right - 1) { el = b; break; }
        }
        if (el) break;
    }
    if (!el) return null;
    const steps = [];
    let node = el;
    while (node && node !== root && !node.id) {
        const parent = node.parentElement;
        if (!parent) return null;
        let index = 1;
        for (let s = node.previousElementSibling; s; s = s.previousElementSibling) {
            if (s.tagName === node.tagName) index++;
        }
        steps.unshift([node.tagName.toLowerCase(), index]);
        node = parent;
    }
    if (!node) return null;
    return { id: node === root ? null : node.id, steps: steps };
    """

    /// Steps down from the id or the book's `body`; `local-name()` because a
    /// book file's XHTML has a namespace.
    private static let pathScript = alongScript + """
    let el = null;
    const root = wrapped ? document.querySelector('body > div') : document.body;
    const parts = path.match(/^(?:id\\((["'])(.*?)\\1\\)|\\/\\/body(?:\\[1\\])?)(.*)$/i);
    const start = parts ? (parts[2] ? document.getElementById(parts[2]) : root) : null;
    if (start) try {
        const steps = parts[3].replace(/\\/([a-z][\\w-]*)/gi, (m, tag) => '/*[local-name()="' + tag.toLowerCase() + '"]');
        el = document.evaluate('.' + steps, start, null, XPathResult.FIRST_ORDERED_NODE_TYPE, null).singleNodeValue;
    } catch (e) {}
    if (el && el.nodeType !== 1) el = el.parentElement;
    if (!el) return -1;
    return atoAlong(el.getBoundingClientRect());
    """

    /// The page with the `ordinal`-th match of `query`, found the way
    /// `BookSearch` counts (case ignored, readings in `rt` skipped).
    func page(ofMatch query: String, ordinal: Int) async -> Int? {
        guard viewport.width > 0,
              let along = try? await webView.callAsyncJavaScript(Self.matchScript, arguments: [
                  "pattern": BookSearch.pagePattern(for: query), "ordinal": ordinal, "marks": Platform.isMac,
              ], in: nil, contentWorld: .defaultClient) as? Double, along >= 0 else { return nil }
        return page(along: along)
    }

    /// The elements a paragraph of text sits in.
    private static let textBlocks =
        "h1,h2,h3,h4,h5,h6,[role=heading],p,li,dt,dd,blockquote,pre,figcaption,caption,td,th,div,section,body"

    /// The page's text as one string (so a word split by styling is one
    /// match, as in `BookSearch`), then the n-th match back to its node.
    private static let matchScript = alongScript + """
    const nodes = [], starts = [];
    let all = '', block = null;
    const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    let node;
    while ((node = walker.nextNode())) {
        const parent = node.parentElement;
        if (parent && parent.closest('rt, rp, script, style')) continue;
        // The list keeps paragraphs and lines apart: no match runs across.
        const within = parent && parent.closest('\(textBlocks)');
        const before = node.previousSibling;
        if (within !== block || (before && before.nodeName.toLowerCase() === 'br')) all += '\\u0000';
        block = within;
        nodes.push(node);
        starts.push(all.length);
        all += node.data;
    }
    let seen = 0;
    for (const match of all.matchAll(new RegExp(pattern, 'gi'))) {
        const i = match.index;
        if (seen === ordinal) {
            let n = 0;
            while (n + 1 < nodes.length && starts[n + 1] <= i) n += 1;
            const r = document.createRange();
            r.setStart(nodes[n], i - starts[n]);
            r.setEnd(nodes[n], Math.min(nodes[n].data.length, i - starts[n] + match[0].length));
            if (marks && window.CSS && CSS.highlights) {
                const end = i + match[0].length;
                let last = n;
                while (last + 1 < nodes.length && starts[last + 1] < end) last += 1;
                const word = r.cloneRange();
                word.setEnd(nodes[last], Math.min(nodes[last].data.length, end - starts[last]));
                CSS.highlights.set('ato-found', new Highlight(word));
            }
            return atoAlong(r.getBoundingClientRect());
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
    if (Math.abs(window.scrollX - x) > 1 || Math.abs(window.scrollY - y) > 1) window.scrollTo(x, y);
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
    // and so on: the text nodes between the page's first and last letter,
    // grouped by their block. Furigana (rt) is left out.
    const blocks = [];
    let page = null;
    if (fixed && document.body) {
        // All of a fixed page is on screen. Its corners can't be asked for
        // yet: the size it named goes a moment after the app replaces it.
        page = document.createRange();
        page.selectNodeContents(document.body);
    } else if (window.atoRightToLeft && !window.atoVertical) {
        // The caret at a corner is a line off here: a point beside a line
        // gives its left end, where the line stops.
        const R = atoIndex(), first = atoFirst(R, x), next = atoFirst(R, x + width);
        if (first < next) page = atoRange(R, first, next);
    } else {
        // Text starts top left, or top right when the lines run down.
        const a = window.atoVertical ? document.caretRangeFromPoint(width - 2, 2) : document.caretRangeFromPoint(2, 2);
        const b = window.atoVertical ? document.caretRangeFromPoint(2, height - 2) : document.caretRangeFromPoint(width - 2, height - 2);
        if (a && b) {
            page = document.createRange();
            page.setStart(a.startContainer, a.startOffset);
            page.setEnd(b.endContainer, b.endOffset);
        }
    }
    if (page) {
        const kinds = '\(textBlocks)';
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
    // A fixed page hides what runs past its edges.
    const sheet = fixed ? document.documentElement.getBoundingClientRect() : { left: 0, top: 0, right: width, bottom: height };
    for (const block of blocks) {
        const text = block.text.replace(/\\s+/g, ' ').trim();
        let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity;
        for (const r of block.range.getClientRects()) {
            if (r.width === 0 || r.right <= sheet.left || r.left >= sheet.right || r.bottom <= sheet.top || r.top >= sheet.bottom) continue;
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
            "x": Double(max(0, page)) * Double(step),
        ], in: nil, contentWorld: .defaultClient)
        guard let found = result as? [String: Any], let words = found["words"] as? String,
              let ordinal = (found["ordinal"] as? NSNumber)?.intValue else { return nil }
        return (words, ordinal)
    }

    /// The words from the letter under a point in the web view (as
    /// `readAloudFirstWords`); nil off the text.
    func readAloudWords(at point: CGPoint) async -> (words: String, ordinal: Int)? {
        let result = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.wordsAtScript, arguments: [
            "x": Double(point.x), "y": Double(point.y),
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
              let along = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.markScript, arguments: [
                  "words": words, "ordinal": ordinal, "sentence": sentence,
                  "wordStart": word?.lowerBound ?? -1, "wordLength": word?.count ?? 0,
              ], in: nil, contentWorld: .defaultClient) as? Double, along >= 0 else { return nil }
        return page(along: along)
    }

    /// The characters on a screen page, counted as `readAloudIndex` counts
    /// them (spaces and readings left out), so a place survives a new text
    /// size or screen (book bookmarks).
    func textRange(page: Int) async -> Range<Int>? {
        guard viewport.width > 0,
              let found = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.rangeScript, arguments: [
                  "x": Double(max(0, page)) * Double(step), "width": Double(step),
              ], in: nil, contentWorld: .defaultClient) as? [NSNumber], found.count == 2 else { return nil }
        let start = found[0].intValue, end = found[1].intValue
        return start <= end ? start..<end : nil
    }

    /// The screen page holding character `offset` (as `textRange` counts).
    func page(forTextOffset offset: Int) async -> Int? {
        guard viewport.width > 0,
              let along = try? await webView.callAsyncJavaScript(Self.readAloudIndex + Self.offsetScript, arguments: [
                  "offset": offset,
              ], in: nil, contentWorld: .defaultClient) as? Double, along >= 0 else { return nil }
        return page(along: along)
    }

    func clearReadAloud() {
        webView.callAsyncJavaScript("const marks = document.getElementById('ato-read-layer'); if (marks) marks.remove();",
                                    in: nil, in: .defaultClient, completionHandler: nil)
    }

    /// The page's text with spaces left out, each character's text node and
    /// offset beside it; readings (`rt`) skipped, as in search. Kept on the
    /// page: its text doesn't change when the style does.
    static let readAloudIndex = alongScript + """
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
    // The words from character `at`, and which time they appear.
    const atoWords = (R, at) => {
        const words = R.text.substr(at, 16);
        let ordinal = 0;
        for (let k = R.text.indexOf(words); k >= 0 && k < at; k = R.text.indexOf(words, k + words.length)) ordinal++;
        return { words: words, ordinal: ordinal };
    };
    // The first character at or past `edge` along the page strip
    // (characters run along it in order).
    const atoFirst = (R, edge) => {
        const left = (i) => {
            const rect = atoRange(R, i, i + 1).getClientRects()[0];
            return rect ? atoAlong(rect) : -1;
        };
        let lo = 0, hi = R.text.length;
        while (lo < hi) {
            const mid = (lo + hi) >> 1;
            if (left(mid) + 1 < edge) lo = mid + 1; else hi = mid;
        }
        return lo;
    };

    """

    /// The first character on or after the page's start (`x`, along the
    /// page strip), then the words from there.
    private static let firstWordsScript = """
    const R = atoIndex();
    const n = R.text.length;
    if (!n) return null;
    const first = atoFirst(R, x);
    if (first >= n) return null;
    return atoWords(R, first);
    """

    /// The letter before or after the caret nearest the point, if the
    /// point is on it (or within half a line's gap).
    private static let wordsAtScript = """
    const R = atoIndex();
    const caret = document.caretRangeFromPoint(x, y);
    const first = caret ? R.nodes.indexOf(caret.startContainer) : -1;
    if (first < 0) return null;
    let i = first;
    while (R.nodes[i + 1] === caret.startContainer && R.offsets[i] < caret.startOffset) i++;
    for (const k of [i, i - 1]) {
        if (k < first) continue;
        for (const r of atoRange(R, k, k + 1).getClientRects()) {
            if (x > r.left - 10 && x < r.right + 10 && y > r.top - 10 && y < r.bottom + 10) return atoWords(R, k);
        }
    }
    return null;
    """

    /// The first character at or past each edge of the page.
    private static let rangeScript = """
    const R = atoIndex();
    if (!R.text.length) return null;
    return [atoFirst(R, x), atoFirst(R, x + width)];
    """

    /// Where character `offset` (or the last one) sits along the page strip.
    private static let offsetScript = """
    const R = atoIndex();
    const n = R.text.length;
    if (!n) return -1;
    const i = Math.max(0, Math.min(offset, n - 1));
    const rect = atoRange(R, i, i + 1).getClientRects()[0];
    return rect ? atoAlong(rect) : -1;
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
    return atoAlong(range.getClientRects()[0] || range.getBoundingClientRect());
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
