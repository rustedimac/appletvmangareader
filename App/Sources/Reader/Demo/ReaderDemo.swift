import SwiftUI
import UIKit
import CoreText
import MangaCore

/// A self-contained reader for UI tests: launching with `-readerDemo` opens
/// `ReaderView` on a fake three-chapter series whose pages are drawn
/// locally, so XCUITests can drive page turns without a server.
///
/// Extra launch arguments (read through UserDefaults' argument domain):
/// - `-readerDirection leftToRight|rightToLeft`
/// - `-readerLayout single|double`
/// - `-readerMode paged|webtoon` and `-readerWebtoonWidth <0.3...1.0>`
/// - `-readerFit screen|width|height`, `-readerCrop 1`, `-readerZoom <scale>`
/// - `-readerDemoMargins 1`: pages are drawn with white margins (for crop tests)
/// - `-readerSplitWide YES` splits wide pages (single-page layout)
/// - `-readerTapZones lShape|kindle|edge|rightAndLeft|disabled|default` and
///   `-readerTapZoneInvert none|horizontal|vertical|both` (touch screens)
///   `-readerDoubleTap off|center|everywhere` (touch screens)
/// - `-readerDemoLongChapter <n>`: chapter 1 has n pages
/// - `-readerDirectionCueOff 1` turns the opening direction arrow off (the
///   arrow itself only shows under `-uiTesting` with `-readerDirectionCue`)
/// - `-readerProgressStripOff 1` turns the chapter progress bar off
/// - `-readerStartChapter <n>` (1-based) and `-readerStartPage <n>` (0-based)
/// - `-readerPageFaults "1.2=fail3,2.0=hang1,2.list=fail2"`: make pages or
///   a chapter's page list fail (see `DemoPageFaults`), with
///   `-readerAttemptTimeout <seconds>` (default 1.5)
/// - `-readerPreload` turns on chapter preloading (docs/PRELOADING.md),
///   with `-preloadConditions constrained|limited` to fake a slow network
/// - `-readerBook` opens the book reader on `DemoBookServer` instead
/// - `-readerDemoPDF 1`: chapter 1 is a PDF with an outline (Contents tab,
///   chapter buttons; `DemoMangaServer.pdfFileRequest`) and a line of text
///   on each page for search ("lighthouse" on pages 4 and 6)
/// - `-readerDemoJapanese 1`: chapter 1's first two pages carry drawn
///   Japanese text, vertical and horizontal, for Look Up (docs/LOOKUP.md),
///   and the first page a bubble of English ("HELLO");
///   `-readerLookUp 1` turns the Look Up setting on; `-readerLookUpLanguage de`
///   sets its target language
/// - `-readerDemoPageFiles "<path>,<path>"`: chapter 1 shows these image
///   files instead (simulator screenshots of real, freely licensed pages)
/// - `-readerDemoLatency <ms>`: page lists and pages arrive after this delay
/// - `-readerDemoUpNext <title>`: as a list's Start Reading, a series by
///   that name comes after the last chapter (`ReaderUpNext`)
/// - `-readerDemoMoveOnAfter <n>`: with `-readerDemoUpNext`, the list moves
///   on after every n chapters (`ListMoveOn`)
/// - `-readerDemoCover` presents the reader in a full-screen cover, as the
///   app does, over an "Open Reader" button
/// - `-readerDemoDownload <seconds>`: chapter 1 is a PDF whose 120 MB file
///   "downloads" for that long first (`ReaderDownloadCard`)
enum ReaderDemo {
    static var isEnabled: Bool { ProcessInfo.processInfo.arguments.contains("-readerDemo") }

    /// Short timeouts and pauses so UI tests of failing pages stay quick:
    /// two attempts per load, 1.5 s each by default.
    static let retryPolicy: RetryPolicy = {
        let timeout = Double(UserDefaults.standard.string(forKey: "readerAttemptTimeout") ?? "") ?? 1.5
        return RetryPolicy(maxAttempts: 2, attemptTimeout: timeout, initialDelay: 0.2, maxDelay: 0.2)
    }()

    static let server = DemoMangaServer()

    /// `-readerDemoLatency <ms>`: each page list and page request waits this
    /// long, like a LAN server (ChapterOpenSpeedUITests).
    static func networkDelay() async throws {
        let ms = UserDefaults.standard.integer(forKey: "readerDemoLatency")
        if ms > 0 { try await Task.sleep(for: .milliseconds(ms)) }
    }

    /// The shared pipeline's code with a transport that draws demo pages,
    /// and no disk cache, so the demo exercises the real image path.
    /// Chapter preloading is on only with `-readerPreload` (so page-fault
    /// tests keep their exact request counts); its cache starts empty.
    static let pipeline = ImagePipeline(transport: DemoImageTransport(), diskDirectory: nil,
                                        chapterCache: demoChapterCache(), retryPolicy: retryPolicy)

    private static func demoChapterCache() -> ChapterPageCache? {
        guard ProcessInfo.processInfo.arguments.contains("-readerPreload") else { return nil }
        let cache = ChapterPageCache(directory: FileManager.default.temporaryDirectory
            .appendingPathComponent("ReaderDemoChapterPages", isDirectory: true))
        cache.removeAll()
        return cache
    }

    struct RootView: View {
        @Environment(AppModel.self) private var model
        @State private var ready = false
        @State private var coverOpen = false
        /// `-readerDemoUpNext <title>`: the series opened after the last
        /// chapter, as a list's Start Reading does; with
        /// `-readerDemoMoveOnAfter <n>`, after every n chapters.
        @State private var upNextOpened: SeriesSummary?

        private var upNext: ReaderUpNext? {
            guard let title = UserDefaults.standard.string(forKey: "readerDemoUpNext") else { return nil }
            var next = DemoMangaServer.series
            next.ref = SeriesRef(serverID: next.ref.serverID, seriesID: next.ref.seriesID + "-next")
            next.title = title
            return ReaderUpNext(next: { next }, open: { upNextOpened = $0 },
                                moveOnAfter: UserDefaults.standard.integer(forKey: "readerDemoMoveOnAfter"))
        }

        private static var inCover: Bool { ProcessInfo.processInfo.arguments.contains("-readerDemoCover") }

        @ViewBuilder private var reader: some View {
            if ProcessInfo.processInfo.arguments.contains("-readerBook") {
                let parts = DemoBookServer.chapters
                let n = max(1, min(parts.count, UserDefaults.standard.integer(forKey: "readerStartChapter")))
                ReaderView(series: DemoBookServer.series, chapters: parts, start: parts[n - 1], server: DemoBookServer())
            } else {
                let chapters = DemoMangaServer.chapters
                let defaults = UserDefaults.standard
                let n = max(1, min(chapters.count, defaults.integer(forKey: "readerStartChapter")))
                let startPage = defaults.object(forKey: "readerStartPage") as? Int
                    ?? Int(defaults.string(forKey: "readerStartPage") ?? "")
                if let next = upNextOpened {
                    // The list's next series, opened at its first chapter.
                    ReaderView(series: next, chapters: chapters, start: chapters[0],
                               startPage: 0, server: ReaderDemo.server)
                        .environment(\.imagePipeline, ReaderDemo.pipeline)
                } else {
                    ReaderView(series: DemoMangaServer.series, chapters: chapters, start: chapters[n - 1],
                               startPage: startPage ?? 0, server: ReaderDemo.server)
                        .environment(\.imagePipeline, ReaderDemo.pipeline)
                        .environment(\.readerUpNext, upNext)
                }
            }
        }

        var body: some View {
            // A ZStack with a real background, not an empty Group: onAppear
            // never fires on a view with nothing in it.
            ZStack {
                Color.black.ignoresSafeArea()
                if ready, Self.inCover {
                    // The app presents the reader in a full-screen cover;
                    // `-readerDemoCover` does the same, so tests see how
                    // Menu (Back) behaves there.
                    Button("Open Reader") { coverOpen = true }
                        .accessibilityIdentifier("demo.openReader")
                        .fullScreenCover(isPresented: $coverOpen) { reader.readerKnowsAppLook() }
                } else if ready {
                    // Like ReaderHost: Automatic needs the app's look.
                    reader.readerKnowsAppLook()
                }
            }
            // `-uiTestingShortcut profile:<name>`, as in the app.
            .task {
                await UITestingSeed.waitForReading()
                _ = UITestingSeed.shortcut(in: model)
            }
            .onAppear {
                if Self.inCover { coverOpen = true }
                var settings = ReaderSettings.default
                let defaults = UserDefaults.standard
                if let d = defaults.string(forKey: "readerDirection").flatMap(ReadingDirection.init(rawValue:)) {
                    settings.direction = d
                }
                if let l = defaults.string(forKey: "readerLayout").flatMap(PageLayout.init(rawValue:)) {
                    settings.layout = l
                }
                if let m = defaults.string(forKey: "readerMode").flatMap(ReadingMode.init(rawValue:)) {
                    settings.mode = m
                }
                if let w = Double(defaults.string(forKey: "readerWebtoonWidth") ?? "") {
                    settings.webtoonWidth = w
                }
                if let f = defaults.string(forKey: "readerFit").flatMap(PageFit.init(rawValue:)) {
                    settings.fit = f
                }
                if defaults.string(forKey: "readerCrop") == "1" { settings.cropBorders = true }
                if let z = Double(defaults.string(forKey: "readerZoom") ?? "") { settings.zoomScale = z }
                if defaults.string(forKey: "readerHalfPage") == "1" { settings.halfPageZoom = true }
                if defaults.bool(forKey: "readerSplitWide") {
                    settings.splitWidePages = true
                }
                if let t = defaults.string(forKey: "readerTapZones").flatMap(TapZones.init(rawValue:)) {
                    settings.tapZones = t
                }
                if let i = defaults.string(forKey: "readerTapZoneInvert").flatMap(TapZoneInvert.init(rawValue:)) {
                    settings.tapZoneInvert = i
                }
                if defaults.string(forKey: "readerDirectionCueOff") == "1" { settings.showsDirectionCue = false }
                if defaults.string(forKey: "readerProgressStripOff") == "1" { settings.showsProgressStrip = false }
                if let keep = defaults.string(forKey: "readerKeepZoom") { settings.keepZoom = keep == "1" }
                if let natural = defaults.string(forKey: "readerNaturalScrolling") {
                    settings.naturalScrolling = natural == "1"
                }
                if let slide = defaults.string(forKey: "readerBrightnessSlide") { settings.brightnessSlide = slide == "1" }
                if let d = defaults.string(forKey: "readerDoubleTap").flatMap(DoubleTapZoom.init(rawValue:)) {
                    settings.doubleTapZoom = d
                }
                if let lookUp = defaults.string(forKey: "readerLookUp") { settings.lookUp = lookUp == "1" }
                if let language = defaults.string(forKey: "readerLookUpLanguage") { settings.lookUpLanguage = language }
                if let border = defaults.string(forKey: "readerTimerBorder").flatMap(PageTimerBorder.init(rawValue:)) {
                    settings.pageTimerBorder = border
                }
                // The page timer's speed level (`WebtoonAutoScroll.steps`: 1 Very Slow ... 9 Very Fast).
                if let level = Int(defaults.string(forKey: "readerTimerSpeed") ?? "") {
                    model.setAutoScrollLevel(level)
                }
                model.setReaderSettings(settings, for: DemoMangaServer.series.ref)
                ready = true
            }
        }
    }
}

/// Fake backend for the demo reader.
///
/// - Chapter 1: 6 pages with sizes known up front (like Kavita); page 3 is
///   a wide two-page spread.
/// - Chapter 2: 5 pages with sizes unknown until the image loads (like
///   Suwayomi); page 2 turns out to be wide.
/// - Chapter 3: 4 tall pages.
struct DemoMangaServer: MangaServer {
    let config = ServerConfig(id: UUID(uuidString: "00000000-0000-0000-0000-00000000DE30")!,
                              kind: .kavita, name: "Demo", baseURL: URL(string: "demo://server")!)

    static let seriesRef = SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-00000000DE30")!, seriesID: "demo")
    static let series = SeriesSummary(ref: seriesRef, title: "Demo Series", coverURL: nil)

    /// (pixel sizes, whether the server reports them) per chapter.
    /// `-readerDemoLongChapter <n>`: chapter 1 has n pages instead (page
    /// counter and page bar with three- and four-digit counts).
    static let layouts: [(sizes: [PageSize], known: Bool)] = [
        firstChapter,
        ([tall, tall, wide, tall, tall], false),
        ([tall, tall, tall, tall], true),
    ]
    private static var firstChapter: (sizes: [PageSize], known: Bool) {
        if !pageFiles.isEmpty { return (Array(repeating: tall, count: pageFiles.count), false) }
        if longChapter > 0 { return (Array(repeating: tall, count: longChapter), true) }
        if japanese { return ([japanesePage, japanesePage, tall, wide, tall, tall], true) }
        return ([tall, tall, tall, wide, tall, tall], true)
    }
    /// `-readerDemoJapanese 1`: pages with drawn Japanese text (`DemoJapanesePage`).
    static let japanese = UserDefaults.standard.string(forKey: "readerDemoJapanese") == "1"
    static let japanesePage = PageSize(width: 1000, height: 1500)
    /// `-readerDemoPageFiles`: image files shown as chapter 1.
    static let pageFiles: [String] = (UserDefaults.standard.string(forKey: "readerDemoPageFiles") ?? "")
        .split(separator: ",").map { String($0).trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    static let tall = PageSize(width: 400, height: 600)
    static let longChapter = UserDefaults.standard.integer(forKey: "readerDemoLongChapter")
    static let wide = PageSize(width: 800, height: 600)

    static let chapters: [Chapter] = layouts.indices.map { i in
        Chapter(id: "demo-\(i + 1)", seriesRef: seriesRef, title: "Chapter \(i + 1)",
                number: Double(i + 1), pageCount: layouts[i].sizes.count,
                format: i == 0 && (pdf || downloadSeconds > 0) ? .pdf : nil)
    }
    /// `-readerDemoDownload <seconds>`.
    static let downloadSeconds = UserDefaults.standard.double(forKey: "readerDemoDownload")

    /// Reports a 120 MB file arriving over `downloadSeconds`, as
    /// `URLSessionTransport` does while a Kavita PDF downloads.
    static func fakeDownload() async throws {
        let total: Int64 = 120_000_000
        let steps = max(1, Int(downloadSeconds * 5))
        for step in 0...steps {
            DownloadProgress.current?.report(received: total * Int64(step) / Int64(steps), expected: total)
            if step < steps { try await Task.sleep(for: .milliseconds(200)) }
        }
    }
    /// `-readerDemoPDF 1`: chapter 1 reads as a PDF with an outline.
    static let pdf = UserDefaults.standard.string(forKey: "readerDemoPDF") == "1"

    func validate() async throws -> String { "Demo" }
    func categories() async throws -> [MangaCategory] { [] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        Paged(items: [], hasMore: false)
    }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }

    func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        guard let i = Self.chapters.firstIndex(where: { $0.id == chapter.id }) else { throw MangaError.notFound }
        try await ReaderDemo.networkDelay()
        if try await DemoPageFaults.shared.apply(key: "\(i + 1).list") == .empty { return [] }
        if chapter.format == .pdf { try await Self.fakeDownload() }
        let layout = Self.layouts[i]
        return layout.sizes.enumerated().map { p, size in
            var c = URLComponents()
            c.scheme = DemoPageRenderer.scheme
            c.host = "page"
            c.queryItems = [
                URLQueryItem(name: "chapter", value: "\(i + 1)"),
                URLQueryItem(name: "page", value: "\(p)"),
                URLQueryItem(name: "w", value: "\(Int(size.width))"),
                URLQueryItem(name: "h", value: "\(Int(size.height))"),
            ]
            return PageDescriptor(index: p, url: c.url!, size: layout.known ? size : nil)
        }
    }

    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {}
    func markUnread(chapters: [Chapter]) async throws {}
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
}

extension DemoMangaServer: PDFFileSource {
    /// A drawn PDF of chapter 1's page count whose outline is
    /// `DemoMangaServer.outline`, with a line of text on each page
    /// (`pdfText`), written to a temporary file.
    func pdfFileRequest(for chapter: Chapter) async throws -> URLRequest {
        guard Self.pdf, chapter.id == Self.chapters[0].id else { throw MangaError.notFound }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("demo-outline.pdf")
        var box = CGRect(x: 0, y: 0, width: 400, height: 600)
        guard let ctx = CGContext(url as CFURL, mediaBox: &box, nil) else { throw MangaError.notFound }
        let font = CTFontCreateWithName("Helvetica" as CFString, 18, nil)
        for index in Self.layouts[0].sizes.indices {
            ctx.beginPDFPage(nil)
            let text = NSAttributedString(string: Self.pdfText(page: index),
                                          attributes: [NSAttributedString.Key(kCTFontAttributeName as String): font])
            ctx.textPosition = CGPoint(x: 24, y: 540)
            CTLineDraw(CTLineCreateWithAttributedString(text), ctx)
            ctx.endPDFPage()
        }
        func node(_ title: String, _ page: Int, _ children: [[String: Any]] = []) -> [String: Any] {
            var n: [String: Any] = [kCGPDFOutlineTitle as String: title, kCGPDFOutlineDestination as String: page]
            if !children.isEmpty { n[kCGPDFOutlineChildren as String] = children }
            return n
        }
        // One-based pages: Opening 1, The Storm 3 (At Sea 4), Landfall 5.
        let outline: [String: Any] = [kCGPDFOutlineChildren as String: [
            node("Opening", 1), node("The Storm", 3, [node("At Sea", 4)]), node("Landfall", 5),
        ]]
        CGPDFContextSetOutline(ctx, outline as CFDictionary)
        ctx.closePDF()
        return URLRequest(url: url)
    }

    /// The words on a demo PDF page (zero-based): "lighthouse" on pages 4
    /// and 6, for the search tests.
    static func pdfText(page: Int) -> String {
        switch page {
        case 3: return "Page 4. A lighthouse shows through the rain."
        case 5: return "Page 6. The lighthouse keeper waves from the shore."
        default: return "Page \(page + 1). The ship sails on."
        }
    }
}

/// Answers `demo://` image requests with drawn pages.
struct DemoImageTransport: HTTPTransport {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, url.scheme == DemoPageRenderer.scheme else { throw MangaError.notFound }
        try await DemoPageFaults.shared.apply(to: url)
        try await ReaderDemo.networkDelay()
        let data = DemoPageRenderer.pngData(for: url)
        return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

/// Draws demo pages: a colored page with its number in the middle.
enum DemoPageRenderer {
    static let scheme = "demo"

    static func pngData(for url: URL) -> Data {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> Int { Int(items.first { $0.name == name }?.value ?? "") ?? 0 }
        let size = CGSize(width: max(1, value("w")), height: max(1, value("h")))
        let page = value("page")
        let chapter = value("chapter")
        if chapter == 1, DemoMangaServer.pageFiles.indices.contains(page),
           let data = FileManager.default.contents(atPath: DemoMangaServer.pageFiles[page]) {
            return data
        }
        if chapter == 1, DemoMangaServer.japanese, page < DemoJapanesePage.pages.count {
            return DemoJapanesePage.pngData(page: page, size: size)
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        // With -readerDemoMargins the art sits inside white margins: 10% at
        // the sides, 8% at the top and bottom, like a scanned page.
        let margins = UserDefaults.standard.string(forKey: "readerDemoMargins") == "1"
        let art = margins
            ? CGRect(x: size.width * 0.1, y: size.height * 0.08, width: size.width * 0.8, height: size.height * 0.84)
            : CGRect(origin: .zero, size: size)
        return renderer.pngData { ctx in
            let hue = CGFloat((page * 37 + chapter * 101) % 360) / 360
            if margins {
                UIColor.white.setFill()
                ctx.fill(CGRect(origin: .zero, size: size))
            }
            // Darker art on white margins, so the art never reads as paper.
            UIColor(hue: hue, saturation: 0.35, brightness: margins ? 0.6 : 0.9, alpha: 1).setFill()
            ctx.fill(art)
            let text = "\(chapter)·\(page + 1)" as NSString
            let attrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.boldSystemFont(ofSize: size.height / 6),
                .foregroundColor: UIColor.black,
            ]
            let t = text.size(withAttributes: attrs)
            text.draw(at: CGPoint(x: (size.width - t.width) / 2, y: (size.height - t.height) / 2), withAttributes: attrs)
        }
    }
}

/// Test pages with Japanese text drawn in code, for Look Up: a vertical
/// speech bubble (columns read right to left), a horizontal one and a sound
/// effect. The sentences are made up for the tests.
enum DemoJapanesePage {
    struct Bubble {
        var columns: [String]
        var vertical: Bool
        /// The bubble's top-left corner, as fractions of the page.
        var x: CGFloat
        var y: CGFloat
        /// Furigana over (rows) or beside (columns) some characters of the
        /// first line: where it starts, how many characters, the reading.
        var ruby: [(at: Int, count: Int, text: String)] = []
    }

    static let pages: [[Bubble]] = [
        [Bubble(columns: ["明日の材料", "を集めてる"], vertical: true, x: 0.62, y: 0.08),
         Bubble(columns: ["猫が魚を食べている"], vertical: false, x: 0.08, y: 0.62),
         Bubble(columns: ["ゴゴゴ"], vertical: false, x: 0.12, y: 0.86),
         // 結構 before an adjective is the adverb "quite": the card puts
         // that meaning under "In this sentence" (LookupUITests).
         Bubble(columns: ["結構おいしい"], vertical: false, x: 0.04, y: 0.15),
         // Not Japanese: Look Up never reads it, a tap is a tap and a hold
         // bookmarks (LookupUITests).
         Bubble(columns: ["HELLO"], vertical: false, x: 0.08, y: 0.40)],
        [Bubble(columns: ["分かっています"], vertical: true, x: 0.70, y: 0.10),
         Bubble(columns: ["必要な本を", "買っとく"], vertical: false, x: 0.10, y: 0.66),
         // A made-up name: no dictionary has it, so its chip is dashed.
         Bubble(columns: ["ピョンタ！"], vertical: false, x: 0.10, y: 0.12),
         // あつい is 暑い, 熱い or 厚い: the card lists all three.
         Bubble(columns: ["あついね"], vertical: false, x: 0.10, y: 0.27),
         // A real word printed in the wrong place on purpose (学長, head
         // of a school) with the furigana of another (がっこう, 学校): Look
         // Up mends it from the furigana, the way it mends a misread (John,
         // 2026-12-04). A real word, so text recognition can't "correct" it.
         Bubble(columns: ["学長に行く"], vertical: false, x: 0.10, y: 0.44, ruby: [(0, 2, "がっこう")])],
    ]

    /// A drawn panel border per page (fractions of the page): Share Panel
    /// snaps its frame to it (`SharePanelUITests`). Around the horizontal bubble.
    static let panels: [Int: CGRect] = [0: CGRect(x: 0.03, y: 0.53, width: 0.92, height: 0.30)]

    static func pngData(page: Int, size: CGSize) -> Data {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let glyph = size.width * 0.062
        let font = UIFont(name: "HiraginoSans-W6", size: glyph) ?? UIFont.boldSystemFont(ofSize: glyph)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: UIColor.black]
        let cell = glyph * 1.25
        let padding = glyph * 0.7
        return UIGraphicsImageRenderer(size: size, format: format).pngData { context in
            UIColor(hue: page == 0 ? 0.58 : 0.08, saturation: 0.25, brightness: 0.85, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
            if let panel = panels[page] {
                let border = UIBezierPath(rect: CGRect(x: panel.minX * size.width, y: panel.minY * size.height,
                                                       width: panel.width * size.width, height: panel.height * size.height))
                border.lineWidth = size.width * 0.008
                UIColor.black.setStroke()
                border.stroke()
            }
            for bubble in pages[page] {
                let longest = CGFloat(bubble.columns.map(\.count).max() ?? 0)
                let lines = CGFloat(bubble.columns.count)
                let inner = bubble.vertical ? CGSize(width: lines * cell, height: longest * cell)
                                            : CGSize(width: longest * cell, height: lines * cell)
                let origin = CGPoint(x: bubble.x * size.width, y: bubble.y * size.height)
                let frame = CGRect(x: origin.x, y: origin.y, width: inner.width + 2 * padding, height: inner.height + 2 * padding)
                UIColor.white.setFill()
                UIBezierPath(roundedRect: frame, cornerRadius: padding).fill()
                let rubyFont = font.withSize(glyph * 0.42)
                let rubyAttributes: [NSAttributedString.Key: Any] = [.font: rubyFont, .foregroundColor: UIColor.black]
                for note in bubble.ruby {
                    // Set small, centred along its characters, in the padding
                    // above the row or right of the first column.
                    let step = rubyFont.pointSize * 1.05
                    let length = CGFloat(note.text.count) * step
                    let along = CGFloat(note.at) * cell + (CGFloat(note.count) * cell - length) / 2
                    for (n, character) in note.text.enumerated() {
                        let kana = String(character) as NSString
                        let point = bubble.vertical
                            ? CGPoint(x: origin.x + padding + lines * cell, y: origin.y + padding + along + CGFloat(n) * step)
                            : CGPoint(x: origin.x + padding + along + CGFloat(n) * step,
                                      y: origin.y + padding - rubyFont.lineHeight * 1.05)
                        kana.draw(at: point, withAttributes: rubyAttributes)
                    }
                }
                for (line, text) in bubble.columns.enumerated() {
                    for (n, character) in text.enumerated() {
                        let string = String(character) as NSString
                        let glyphSize = string.size(withAttributes: attributes)
                        // Vertical: the first column is the rightmost one.
                        let column = bubble.vertical ? lines - 1 - CGFloat(line) : CGFloat(n)
                        let row = bubble.vertical ? CGFloat(n) : CGFloat(line)
                        let x = origin.x + padding + column * cell + (cell - glyphSize.width) / 2
                        let y = origin.y + padding + row * cell + (cell - glyphSize.height) / 2
                        string.draw(at: CGPoint(x: x, y: y), withAttributes: attributes)
                    }
                }
            }
        }
    }
}

/// Makes demo pages fail, for testing the reader's retries.
///
/// `-readerPageFaults` is a comma-separated list of
/// `<chapter>.<page>=<mode><count>`: chapter 1-based, page 0-based, mode
/// `fail` (HTTP 503) or `hang` (never answers, so the attempt times out),
/// applied to that page's first `count` requests. `1.2=fail3` fails
/// chapter 1's third page three times, then serves it. A page listed with
/// `fail999` never loads. `2.list=fail2` does the same to chapter 2's page
/// list, and `book.2=fail1` or `book.2.page=fail1` to the demo book's third
/// section (`DemoBookServer`). `2.list=empty1` answers with no pages once.
/// `fail2after1` serves the first request and fails the next two. `slow20`
/// answers after 20 seconds.
final class DemoPageFaults: @unchecked Sendable {
    enum Mode { case fail, hang, empty, slow }

    static let shared = DemoPageFaults(spec: UserDefaults.standard.string(forKey: "readerPageFaults") ?? "")

    private let lock = NSLock()
    private var rules: [String: (mode: Mode, requests: Range<Int>)] = [:]
    private var requests: [String: Int] = [:]

    init(spec: String) {
        for entry in spec.split(separator: ",") {
            let parts = entry.split(separator: "=")
            guard parts.count == 2 else { continue }
            let key = parts[0].trimmingCharacters(in: .whitespaces)
            let rule = parts[1].trimmingCharacters(in: .whitespaces)
            let mode: Mode = rule.hasPrefix("hang") ? .hang : rule.hasPrefix("empty") ? .empty
                : rule.hasPrefix("slow") ? .slow : .fail
            let numbers = rule.drop(while: { $0.isLetter }).components(separatedBy: "after").map { Int($0) }
            let start = numbers.count > 1 ? numbers[1] ?? 0 : 0
            rules[key] = (mode, start..<start + (numbers[0] ?? 1))
        }
    }

    /// Throws or hangs if this request should fail; returns otherwise.
    func apply(to url: URL) async throws {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String { items.first { $0.name == name }?.value ?? "" }
        try await apply(key: "\(value("chapter")).\(value("page"))")
    }

    /// The same for a request that isn't a page's image: `2.list` is
    /// chapter 2's page list, `book.2` the demo book's third section and
    /// `book.2.page` its web page. Returns `.empty` for a list that should
    /// come back with no pages.
    @discardableResult
    func apply(key: String) async throws -> Mode? {
        lock.lock()
        let n = requests[key, default: 0]
        requests[key] = n + 1
        let rule = rules[key]
        lock.unlock()
        guard let rule, rule.requests.contains(n) else { return nil }
        switch rule.mode {
        case .fail:
            throw MangaError.http(status: 503, body: "demo fault")
        case .hang:
            try await Task.sleep(nanoseconds: 600_000_000_000)
        case .slow:
            try await Task.sleep(for: .seconds(rule.requests.count))
        case .empty:
            break
        }
        return rule.mode
    }
}
