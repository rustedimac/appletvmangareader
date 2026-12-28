import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// OPDS fixtures were recorded from real Komga 1.30.2 and Stump servers
/// (loaded with code-drawn test pages, titles invented), except the
/// Calibre-Web one, which is hand-written in Calibre-Web's feed format.
final class OPDSParserTests: XCTestCase {
    let komga = URL(string: "http://komga.local:25600/opds/v1.2/series/0SB719FFDC3VJ")!
    let stump = URL(string: "http://stump.local:10801/opds/v1.2/series/0d6d970f-47f5-41d0-98a1-05b5a1c2992e")!

    func atom(_ name: String, base: URL) throws -> OPDSFeed {
        try OPDSParser.parse(Data(loadFixture(name, ext: "xml").utf8), contentType: "application/atom+xml", baseURL: base)
    }

    func testKomgaSeriesFeedHasPageStreaming() throws {
        let feed = try atom("opds1-komga-series", base: komga)
        XCTAssertEqual(feed.title, "Lantern Courier")
        XCTAssertEqual(feed.publications.count, 2)
        let book = feed.entries[0]
        XCTAssertEqual(book.title, "The First Delivery")
        XCTAssertEqual(book.id, "0SB719FFDC3VK")
        let pse = try XCTUnwrap(book.pseLink)
        XCTAssertEqual(pse.template, "http://komga.local:25600/opds/v1.2/books/0SB719FFDC3VK/pages/{pageNumber}")
        XCTAssertEqual(pse.pseCount, 6)
        XCTAssertEqual(pse.pseLastRead, 3)
        XCTAssertEqual(book.preferredAcquisition?.baseType, "application/zip")
        XCTAssertEqual(book.coverURL?.absoluteString, "http://komga.local:25600/opds/v1.2/books/0SB719FFDC3VK/thumbnail/small")
        XCTAssertNil(feed.entries[1].pseLink?.pseLastRead)
    }

    func testStumpRelativeLinksResolve() throws {
        let feed = try atom("opds1-stump-series", base: stump)
        let pse = try XCTUnwrap(feed.entries.first?.pseLink)
        XCTAssertEqual(pse.template,
                       "http://stump.local:10801/opds/v1.2/books/8d29a722-28da-4c0d-abb3-30f5511f3167/pages/{pageNumber}?zero_based=true")
        XCTAssertEqual(feed.entries.first?.coverURL?.absoluteString,
                       "http://stump.local:10801/opds/v1.2/books/8d29a722-28da-4c0d-abb3-30f5511f3167/thumbnail")
        let root = try atom("opds1-stump-root", base: URL(string: "http://stump.local:10801/opds/v1.2/catalog")!)
        XCTAssertEqual(root.navigationEntries.map(\.title),
                       ["Keep reading", "All series", "Latest series", "All libraries", "All books", "Latest books"])
        XCTAssertEqual(root.navigationEntries[1].navigationURL?.absoluteString, "http://stump.local:10801/opds/v1.2/series")
        XCTAssertEqual(root.searchLink?.href.absoluteString, "http://stump.local:10801/opds/v1.2/search")
    }

    func testCatalogControlsAreNotFoldersOrSeries() throws {
        let base = URL(string: "http://codex.local:9810/opds/v1.2/f/1/1")!
        let feed = try atom("opds1-codex-like-folder", base: base)
        XCTAssertEqual(feed.entries.count, 6)
        XCTAssertEqual(feed.entries.filter(\.isCatalogUtility).map(\.title),
                       ["⌂ Start of catalog", "➠ Order By Date", "➠ Order By Name"])
        XCTAssertEqual(feed.navigationEntries.map(\.title), ["Lantern Harbor", "Paper Comet"])
        XCTAssertEqual(feed.publications.map(\.title), ["Moss & Gears #1"])
        let client = OPDSClient(config: ServerConfig(kind: .opds, name: "Test", baseURL: base), username: nil, password: nil,
                                transport: MockOPDSTransport())
        XCTAssertEqual(feed.entries.compactMap { client.summary($0, category: nil) }.map(\.title),
                       ["Lantern Harbor", "Paper Comet", "Moss & Gears #1"])
        // Real titles that happen to use symbols elsewhere still count.
        XCTAssertFalse(OPDSEntry(id: "a", title: "Stars → Sea",
                                 links: [OPDSLink(href: base, rel: "subsection", type: "application/atom+xml")]).isCatalogUtility)
    }

    func testCalibreWebAcquisitionOnlyFeed() throws {
        let feed = try atom("opds1-calibreweb-books", base: URL(string: "http://books.local:8083/opds/new")!)
        XCTAssertEqual(feed.publications.count, 2)
        let book = feed.entries[0]
        XCTAssertNil(book.pseLink)
        XCTAssertEqual(book.authors, ["Aiko Example"])
        XCTAssertEqual(book.categories, ["Comics"])
        XCTAssertEqual(book.summary, "A lighthouse keeper & her cat.")
        // CBZ is preferred over EPUB for reading pages.
        XCTAssertEqual(book.preferredAcquisition?.href.absoluteString, "http://books.local:8083/opds/download/12/cbz/")
        XCTAssertEqual(feed.entries[1].preferredAcquisition?.baseType, "application/pdf")
        XCTAssertEqual(feed.nextURL?.absoluteString, "http://books.local:8083/opds/new?offset=2")
        XCTAssertEqual(feed.searchLink?.baseType, "application/opensearchdescription+xml")
    }

    func testOPDS2PublicationsAndGroups() throws {
        let series = try OPDSParser.parse(Data(loadFixture("opds2-komga-series").utf8), contentType: "application/opds+json",
                                          baseURL: URL(string: "http://komga.local:25600/opds/v2/series/0SB719FFDC3VJ")!)
        let book = try XCTUnwrap(series.publications.first)
        XCTAssertEqual(book.title, "The First Delivery")
        XCTAssertEqual(book.numberOfPages, 6)
        XCTAssertEqual(book.divinaManifest?.absoluteString, "http://komga.local:25600/opds/v2/books/0SB719FFDC3VK/manifest")
        XCTAssertEqual(book.preferredAcquisition?.baseType, "application/vnd.comicbook+zip")
        XCTAssertEqual(book.coverURL?.absoluteString, "http://komga.local:25600/opds/v2/books/0SB719FFDC3VK/thumbnail")
        XCTAssertEqual(book.authors, ["Aiko Example", "Ren Sample"])
        let search = try XCTUnwrap(series.searchLink)
        XCTAssertEqual(search.template, "http://komga.local:25600/opds/v2/search{?query}")

        let root = try OPDSParser.parse(Data(loadFixture("opds2-komga-root").utf8), contentType: nil,
                                        baseURL: URL(string: "http://komga.local:25600/opds/v2/catalog")!)
        XCTAssertTrue(root.groups.map(\.title).contains("Keep Reading"))
        XCTAssertTrue(root.groups.contains { $0.title == "Libraries" && $0.entries.map(\.title) == ["Manga", "Comics"] })
        XCTAssertEqual(root.topLevel.map(\.title), ["Recommended", "Browse"])
    }

    func testOpenSearchTemplateResolvesRelative() {
        let data = Data(loadFixture("opds1-stump-opensearch", ext: "xml").utf8)
        let template = OPDSParser.openSearchTemplate(data, baseURL: URL(string: "http://stump.local:10801/opds/v1.2/search")!)
        XCTAssertEqual(template, "http://stump.local:10801/opds/v1.2/search/feed?search={searchTerms}")
        let komga = OPDSParser.openSearchTemplate(Data(loadFixture("opds1-komga-opensearch", ext: "xml").utf8),
                                                  baseURL: URL(string: "http://komga.local:25600/opds/v1.2/search")!)
        XCTAssertEqual(komga, "http://komga.local:25600/opds/v1.2/series?search={searchTerms}")
    }

    func testSearchTemplates() {
        XCTAssertEqual(OPDSClient.fillSearch("http://h/s?q={searchTerms}&p={startPage?}", "a%20b"), "http://h/s?q=a%20b&p=")
        XCTAssertEqual(OPDSClient.fillSearch("http://h/opds/v2/search{?query}", "x"), "http://h/opds/v2/search?query=x")
        XCTAssertEqual(OPDSClient.fillSearch("http://h/search?lang=en{?query}", "x"), "http://h/search?lang=en&query=x")
    }

    func testFormatSniffing() {
        XCTAssertEqual(OPDSParser.format(contentType: nil, data: Data("  <?xml version=\"1.0\"?><feed/>".utf8)), .atom)
        XCTAssertEqual(OPDSParser.format(contentType: nil, data: Data("{\"metadata\":{}}".utf8)), .json)
        XCTAssertNil(OPDSParser.format(contentType: nil, data: Data("<!doctype html><html></html>".utf8)))
        XCTAssertThrowsError(try OPDSParser.parse(Data("<html></html>".utf8), contentType: "text/html", baseURL: komga))
    }

    func testContentKinds() {
        XCTAssertEqual(ContentKind(mediaType: "application/x-cbz", url: nil), .comicArchive)
        XCTAssertEqual(ContentKind(mediaType: "", url: URL(string: "http://h/a.cbz")), .comicArchive)
        XCTAssertEqual(ContentKind(mediaType: "application/epub+zip", url: nil), .epub)
        XCTAssertEqual(ContentKind(mediaType: "application/octet-stream", url: URL(string: "http://h/a.pdf")), .pdf)
        // CBR/RAR opens through libarchive (`LibArchive`).
        XCTAssertEqual(ContentKind(mediaType: "application/x-cbr", url: nil), .comicArchive)
        XCTAssertEqual(ContentKind(mediaType: "application/octet-stream", url: URL(string: "http://h/a.cb7")), .comicArchive)
        XCTAssertEqual(ContentKind(mediaType: "application/x-mobipocket-ebook", url: nil), .other)
        XCTAssertEqual(ContentKind(mediaType: "text/plain", url: nil), .text)
        XCTAssertEqual(ContentKind(mediaType: "", url: URL(string: "http://h/a.txt")), .text)
    }
}

final class OPDSClientTests: XCTestCase {
    let base = URL(string: "http://stump.local:10801")!
    var mock: FixtureTransport!
    var cacheDir: URL!

    override func setUp() {
        mock = FixtureTransport()
        cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("opds-tests-\(UUID().uuidString)")
        let p = "/opds/v1.2/"
        // Most specific first.
        mock.on(p + "catalog", fixture: "opds1-stump-root")
        mock.on(p + "keep-reading", fixture: "opds1-stump-keep-reading")
        mock.on(p + "series/latest", fixture: "opds1-stump-series-latest")
        mock.on(p + "series/0d6d970f", fixture: "opds1-stump-series")
        mock.on(p + "series", fixture: "opds1-stump-series-list", exact: true)
        mock.on(p + "libraries/281ab025", fixture: "opds1-stump-library-281a")
        mock.on(p + "libraries/886eb9c6", fixture: "opds1-stump-library-886e")
        mock.on(p + "libraries", fixture: "opds1-stump-libraries", exact: true)
        mock.on(p + "books/latest", fixture: "opds1-stump-books-latest")
        mock.on(p + "books", fixture: "opds1-stump-books", exact: true)
        mock.on(p + "search/feed", fixture: "opds1-stump-books")
        mock.on(p + "search", fixture: "opds1-stump-opensearch", exact: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDir)
    }

    func client(_ url: URL? = nil, user: String? = "reader", scope: Set<String>? = nil) -> OPDSClient {
        OPDSClient(config: ServerConfig(kind: .opds, name: "Stump", baseURL: url ?? base), username: user,
                   password: user.map { _ in "pw" }, categoryScope: scope,
                   archives: LocalArchiveCache(directory: cacheDir), transport: mock)
    }

    func testFindsTheCatalogFromJustTheHost() async throws {
        let message = try await client().validate()
        XCTAssertEqual(message, "Connected to Stump OPDS catalog (6 sections)")
        let paths = mock.requested.map(\.path)
        XCTAssertEqual(paths.first, "", "the address itself is tried first")
        XCTAssertTrue(paths.contains("/opds/v1.2/catalog"))
        let auth = mock.requests.last?.value(forHTTPHeaderField: "Authorization")
        XCTAssertEqual(auth, "Basic " + Data("reader:pw".utf8).base64EncodedString())
    }

    func testWrongLoginStopsTheSearch() async {
        mock.status401 = true
        do {
            _ = try await client().validate()
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MangaError, .unauthorized)
        }
        XCTAssertEqual(mock.requests.count, 1, "a 401 means the catalog is there; don't keep probing")
    }

    func testSectionsExpandFoldersOfFolders() async throws {
        let sections = try await client().categories()
        // "Keep reading" is empty, so it's left out; "All libraries" holds
        // libraries of series, so its libraries become sections.
        XCTAssertEqual(sections.map(\.name),
                       ["All series", "Latest series", "All libraries › Comics", "All libraries › Manga", "All books", "Latest books"])
        XCTAssertEqual(sections[0].id, "http://stump.local:10801/opds/v1.2/series")
        let scoped = try await client(scope: [sections[0].id]).categories()
        XCTAssertEqual(scoped.map(\.name), ["All series"])
    }

    func testFolderSeriesListsItsBooksAsChapters() async throws {
        let c = client()
        let sections = try await c.categories()
        let page = try await c.series(in: sections[0], page: 1, pageSize: 20)
        XCTAssertEqual(page.items.map(\.title), ["Lantern Courier", "Paper Moon Post", "Harbor Lights"])
        XCTAssertEqual(page.items[0].libraryID, sections[0].id)

        let detail = try await c.seriesDetail(page.items[0].ref.seriesID)
        XCTAssertEqual(detail.summary.title, "Lantern Courier")
        XCTAssertEqual(detail.chapters.map(\.title), ["Lantern Courier v01", "Lantern Courier v02"])
        XCTAssertEqual(detail.chapters.map(\.pageCount), [6, 5])
        XCTAssertEqual(detail.summary.coverURL?.absoluteString,
                       "http://stump.local:10801/opds/v1.2/books/8d29a722-28da-4c0d-abb3-30f5511f3167/thumbnail")

        let pages = try await c.pages(for: detail.chapters[0])
        XCTAssertEqual(pages.count, 6)
        XCTAssertEqual(pages[0].url.absoluteString,
                       "http://stump.local:10801/opds/v1.2/books/8d29a722-28da-4c0d-abb3-30f5511f3167/pages/0?zero_based=true")
        XCTAssertEqual(pages[5].url.absoluteString,
                       "http://stump.local:10801/opds/v1.2/books/8d29a722-28da-4c0d-abb3-30f5511f3167/pages/5?zero_based=true")
    }

    func testBookEntriesAreOneChapterSeries() async throws {
        let c = client()
        let books = try await c.series(in: MangaCategory(id: "http://stump.local:10801/opds/v1.2/books", name: "All books"),
                                       page: 1, pageSize: 20)
        XCTAssertEqual(books.items.count, 4)
        let first = try XCTUnwrap(books.items.first)
        XCTAssertTrue(first.ref.seriesID.hasPrefix("b:"))
        let detail = try await c.seriesDetail(first.ref.seriesID)
        XCTAssertEqual(detail.chapters.count, 1)
        XCTAssertEqual(detail.chapters[0].title, first.title)
        XCTAssertGreaterThan(detail.chapters[0].pageCount, 0)
        // The id carries everything, so it works without the catalog.
        let pages = try await client().pages(for: detail.chapters[0])
        XCTAssertEqual(pages.count, detail.chapters[0].pageCount)
        // Its tile too, after a relaunch.
        let later = client()
        let chapter = try await later.seriesDetail(first.ref.seriesID).chapters[0]
        let tile = await later.chapterCoverURL(for: chapter)
        XCTAssertEqual(tile, try XCTUnwrap(first.coverURL))
    }

    func testHomeRowsComeFromNamedSections() async throws {
        let c = client()
        let added = try await c.feed(.newlyAdded, limit: 10)
        XCTAssertEqual(added.map(\.title), ["Harbor Lights", "Lantern Courier", "Paper Moon Post"])
        let updated = try await c.feed(.recentlyUpdated, limit: 2)
        XCTAssertEqual(updated.map(\.title), ["Harbor Lights 001", "Lantern Courier v01"])
        let reading = try await c.feed(.continueReading, limit: 10)
        XCTAssertEqual(reading, [], "Keep reading is empty")
    }

    func testCategoryMatchingForHomeRows() {
        let names = ["Keep Reading", "On Deck", "All series", "Latest series", "Latest books", "All libraries › Manga"]
        let cats = names.map { MangaCategory(id: $0, name: $0) }
        XCTAssertEqual(OPDSClient.category(for: .continueReading, in: cats)?.name, "Keep Reading")
        XCTAssertEqual(OPDSClient.category(for: .newlyAdded, in: cats)?.name, "Latest series")
        XCTAssertEqual(OPDSClient.category(for: .recentlyUpdated, in: cats)?.name, "Latest books")
        let calibre = ["Recently added Books", "Hot Books", "Authors"].map { MangaCategory(id: $0, name: $0) }
        XCTAssertEqual(OPDSClient.category(for: .newlyAdded, in: calibre)?.name, "Recently added Books")
        XCTAssertNil(OPDSClient.category(for: .recentlyUpdated, in: calibre), "used once only")
    }

    func testSearchUsesOpenSearch() async throws {
        let results = try await client().search("lantern courier")
        XCTAssertEqual(results.count, 4)
        let url = try XCTUnwrap(mock.requested.last { $0.path.hasSuffix("search/feed") })
        XCTAssertEqual(url.absoluteString, "http://stump.local:10801/opds/v1.2/search/feed?search=lantern%20courier")
    }

    /// A search result doesn't say which section it's from, so with a
    /// Hidden or a Blurred and Locked section none are listed. Other levels
    /// leave search alone.
    func testSearchWithAHiddenSectionListsNothing() async throws {
        let sections = try await client().categories()
        func found(_ level: ContentLevel) async throws -> [SeriesSummary] {
            let filter = ContentFilter().withCategories([sections[3].id: level])
            return try await ContentFilteredServer.wrapping(client(), filter: filter).search("lantern courier")
        }
        for level in [ContentLevel.hidden, .blurred] {
            let none = try await found(level)
            XCTAssertEqual(none, [], "\(level)")
        }
        for level in [ContentLevel.offHome, .coverBlurred] {
            let all = try await found(level)
            XCTAssertEqual(all.count, 4, "\(level)")
        }
    }

    func testCBZOnlyBooksDownloadAndUnpack() async throws {
        mock.on("/opds/new", fixture: "opds1-calibreweb-books")
        mock.on("/opds/download/12/cbz", data: Data(loadFixtureData("pages-stored", ext: "cbz")))
        let c = client(URL(string: "http://stump.local:10801/opds/new")!)
        let items = try await c.series(in: MangaCategory(id: "http://stump.local:10801/opds/new", name: "New"), page: 1, pageSize: 20)
        let detail = try await c.seriesDetail(items.items[0].ref.seriesID)
        XCTAssertEqual(detail.synopsis, "A lighthouse keeper & her cat.")
        XCTAssertEqual(detail.authors, ["Aiko Example"])
        let pages = try await c.pages(for: detail.chapters[0])
        XCTAssertEqual(pages.map { $0.url.lastPathComponent }, ["0000.png", "0001.png"])
        XCTAssertTrue(pages[0].url.isFileURL)
        // Served by URLSessionTransport like any other image.
        let (data, response) = try await URLSessionTransport().send(URLRequest(url: pages[0].url))
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "data a.png")
        // A second open uses the unpacked copy.
        let downloads = mock.requested.filter { $0.path.contains("download") }.count
        _ = try await c.pages(for: detail.chapters[0])
        XCTAssertEqual(mock.requested.filter { $0.path.contains("download") }.count, downloads)

        // A PDF-only book is downloaded and drawn page by page.
        mock.on("/opds/download/7/pdf", data: loadFixtureData("two-pages", ext: "pdf"))
        let pdf = try await c.seriesDetail(items.items[1].ref.seriesID)
        XCTAssertEqual(pdf.chapters[0].format, .pdf)
        XCTAssertEqual(items.items[1].format, .pdf)
        XCTAssertNil(detail.chapters[0].format, "a CBZ reads as pages")
        #if canImport(CoreGraphics) && canImport(ImageIO)
        let pdfPages = try await c.pages(for: pdf.chapters[0])
        XCTAssertEqual(pdfPages.count, 2)
        XCTAssertEqual(pdfPages[0].size, PageSize(width: 600, height: 900))
        XCTAssertEqual(pdfPages[1].size, PageSize(width: 900, height: 600))
        let (jpeg, ok) = try await URLSessionTransport().send(URLRequest(url: pdfPages[1].url))
        XCTAssertEqual(ok.statusCode, 200)
        XCTAssertEqual(Array(jpeg.prefix(2)), [0xFF, 0xD8], "a JPEG")
        XCTAssertTrue(FileManager.default.fileExists(atPath: pdfPages[1].url.path), "kept once drawn")
        #else
        do {
            _ = try await c.pages(for: pdf.chapters[0])
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("PDF"), error.localizedDescription)
        }
        #endif
    }

    func testEPUBBooksOpenInTheBookReader() async throws {
        mock.on("/opds/new", fixture: "opds1-calibreweb-books")
        // Book 12 also has a CBZ; make an EPUB-only entry from it.
        let feed = try OPDSParser.parse(Data(loadFixture("opds1-calibreweb-books", ext: "xml").utf8), contentType: nil,
                                        baseURL: URL(string: "http://stump.local:10801/opds/new")!)
        var entry = feed.entries[0]
        entry.links = entry.links.filter { !$0.href.absoluteString.contains("/cbz") }
        let book = OPDSBook(entry)
        XCTAssertEqual(book.format, .epub)
        mock.on("/opds/download/12/epub", data: loadFixtureData("book-text", ext: "epub"))
        let c = client()
        let chapter = OPDSClient.chapter(book, seriesRef: SeriesRef(serverID: c.config.id, seriesID: "b:x"), number: 1)
        XCTAssertEqual(chapter.format, .epub)
        let manifest = try await c.bookManifest(for: chapter)
        XCTAssertEqual(manifest.title, "Alice's Adventures in Wonderland")
        XCTAssertEqual(manifest.sectionCount, 2)
        XCTAssertFalse(manifest.isImageOnly)
        let section = try await c.bookSection(0, of: chapter)
        XCTAssertEqual(section.blocks.first?.plainText, "Down the Rabbit-Hole")
        let auth = try XCTUnwrap(mock.requests.last { $0.url?.path.contains("download") == true })
        XCTAssertNotNil(auth.value(forHTTPHeaderField: "Authorization"), "downloads carry the login")
        XCTAssertEqual(mock.requested.filter { $0.path.contains("download") }.count, 1, "downloaded once")
        do {
            _ = try await c.pages(for: chapter)
            XCTFail("a text EPUB has no pages")
        } catch {}
    }

    /// Stump advertises an OPDS-PSE page stream for EPUBs too, but its
    /// "pages" are the book's XHTML files, so every page after the cover
    /// failed with "The page isn't an image the TV can show". An EPUB opens
    /// from its file instead, whatever else the entry offers.
    func testEPUBWithAPageStreamStillOpensFromItsFile() async throws {
        let feed = try OPDSParser.parse(Data(loadFixture("opds1-stump-series", ext: "xml").utf8), contentType: nil,
                                        baseURL: URL(string: "http://stump.local:10801/opds/v1.2/series/0d6d970f")!)
        var entry = feed.entries[0]
        XCTAssertNotNil(entry.pseLink)
        entry.links = entry.links.map { link in
            guard (link.rel ?? "").hasPrefix("http://opds-spec.org/acquisition") else { return link }
            var epub = link
            epub.type = "application/epub+zip"
            epub.href = URL(string: "http://stump.local:10801/opds/v1.2/books/8d29/file/Frankenstein.epub")!
            return epub
        }
        let book = OPDSBook(entry)
        XCTAssertNotNil(book.stream, "the stream is still known")
        XCTAssertEqual(book.format, .epub, "an EPUB opens in the book reader, not the page stream")

        let c = client()
        let chapter = OPDSClient.chapter(book, seriesRef: SeriesRef(serverID: c.config.id, seriesID: "b:x"), number: 1)
        XCTAssertEqual(chapter.format, .epub)

        // A text EPUB: the book reader gets sections, pages(for:) refuses
        // and never touches the page stream.
        mock.on("/opds/v1.2/books/8d29/file", data: loadFixtureData("book-text", ext: "epub"))
        let manifest = try await c.bookManifest(for: chapter)
        XCTAssertEqual(manifest.sectionCount, 2)
        do {
            _ = try await c.pages(for: chapter)
            XCTFail("a text EPUB has no pages")
        } catch {}
        XCTAssertFalse(mock.requested.contains { $0.path.contains("/pages/") }, "the PSE stream isn't used")
    }

    func testPictureEPUBWithAPageStreamReadsItsOwnPictures() async throws {
        let feed = try OPDSParser.parse(Data(loadFixture("opds1-stump-series", ext: "xml").utf8), contentType: nil,
                                        baseURL: URL(string: "http://stump.local:10801/opds/v1.2/series/0d6d970f")!)
        var entry = feed.entries[0]
        entry.links = entry.links.map { link in
            guard (link.rel ?? "").hasPrefix("http://opds-spec.org/acquisition") else { return link }
            var epub = link
            epub.type = "application/epub+zip"
            epub.href = URL(string: "http://stump.local:10801/opds/v1.2/books/8d29/file/Pictures.epub")!
            return epub
        }
        let book = OPDSBook(entry)
        mock.on("/opds/v1.2/books/8d29/file", data: loadFixtureData("book-pictures", ext: "epub"))
        let c = client()
        let chapter = OPDSClient.chapter(book, seriesRef: SeriesRef(serverID: c.config.id, seriesID: "b:x"), number: 1)
        let pages = try await c.pages(for: chapter)
        XCTAssertFalse(pages.isEmpty)
        XCTAssertTrue(pages.allSatisfy(\.url.isFileURL), "pictures come from the downloaded EPUB")
    }

    func testPagingFollowsNextLinks() async throws {
        mock.on("/opds/new", fixture: "opds1-calibreweb-books")
        let c = client()
        let category = MangaCategory(id: "http://stump.local:10801/opds/new", name: "New")
        let first = try await c.series(in: category, page: 1, pageSize: 20)
        XCTAssertTrue(first.hasMore)
        _ = try await c.series(in: category, page: 2, pageSize: 20)
        XCTAssertEqual(mock.requested.last?.absoluteString, "http://stump.local:10801/opds/new?offset=2")
    }

    func testProgressIsLocalOnly() async throws {
        let chapter = Chapter(id: "c:x", seriesRef: SeriesRef(serverID: UUID(), seriesID: "f:x"), title: "x", number: 1, pageCount: 3)
        try await client().saveProgress(chapter: chapter, libraryID: nil, page: 1, completed: false)
        XCTAssertTrue(mock.requests.isEmpty)
        XCTAssertFalse(ServerKind.opds.canSyncProgress)
    }

    func testKomgaLastReadBecomesProgress() throws {
        let feed = try OPDSParser.parse(Data(loadFixture("opds1-komga-series", ext: "xml").utf8), contentType: nil,
                                        baseURL: URL(string: "http://komga.local:25600/opds/v1.2/series/x")!)
        let chapter = OPDSClient.chapter(OPDSBook(feed.entries[0]), seriesRef: SeriesRef(serverID: UUID(), seriesID: "f:x"), number: 1)
        XCTAssertEqual(chapter.pageCount, 6)
        XCTAssertEqual(chapter.lastPageRead, 2)
        XCTAssertFalse(chapter.isRead)
        // Ids are stable no matter what progress the feed reports.
        var other = feed.entries[0]
        other.links = other.links.map { var l = $0; l.pseLastRead = nil; return l }
        XCTAssertEqual(OPDSBook(other).chapterID, chapter.id)
    }

    func testDraftForOPDS() {
        var d = ServerDraft(kind: .opds, address: "books.local:8083/opds?lang=en")
        XCTAssertTrue(d.isValid, "no login needed")
        XCTAssertNil(d.credential)
        XCTAssertEqual(d.resolvedURL?.absoluteString, "http://books.local:8083/opds?lang=en")
        d.username = "reader"
        XCTAssertFalse(d.isValid)
        d.password = "pw"
        XCTAssertEqual(d.credential, ServerCredential(username: "reader", password: "pw"))
        XCTAssertTrue(ServerKind.userAddable.contains(.opds))
        XCTAssertEqual(ServerKind.opds.categoryNoun, "Sections")
    }
}

/// What an OPDS server lists keeps its ids, because favorites, progress and section levels are saved by them.
final class OPDSIDTests: XCTestCase {
    let home = URL(string: "http://stump.local:10801")!
    let away = URL(string: "https://stump.example.com")!
    let books = MangaCategory(id: "http://stump.local:10801/opds/v1.2/books", name: "All books")
    var mock: FixtureTransport!
    var cacheDir: URL!
    lazy var config = ServerConfig(kind: .opds, name: "Stump", baseURL: home, alternateURLs: [away])

    override func setUp() {
        mock = FixtureTransport()
        cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("opds-ids-\(UUID().uuidString)")
        let p = "/opds/v1.2/"
        mock.on(p + "catalog", fixture: "opds1-stump-root")
        mock.on(p + "series/0d6d970f", fixture: "opds1-stump-series")
        mock.on(p + "series", fixture: "opds1-stump-series-list", exact: true)
        mock.on(p + "books", fixture: "opds1-stump-books", exact: true)
        mock.on(p + "search", fixture: "opds1-stump-opensearch", exact: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: cacheDir) }

    /// `chapters` by the series they were saved under.
    func client(_ config: ServerConfig? = nil, saved ids: [String] = [], chapters: [String: [String]] = [:]) -> OPDSClient {
        let config = config ?? self.config
        let c = OPDSClient(config: config, username: nil, password: nil, archives: LocalArchiveCache(directory: cacheDir),
                           transport: FailoverTransport(inner: mock, config: config, router: ServerAddressRouter()))
        c.savedIDs = { series in series.map { chapters[$0] ?? [] } ?? ids }
        return c
    }

    func ids(_ c: OPDSClient) async throws -> [String] {
        let sections = try await c.categories()
        let series = try await c.series(in: XCTUnwrap(sections.first { $0.name == "All series" }), page: 1, pageSize: 20).items
        let books = try await c.series(in: XCTUnwrap(sections.first { $0.name == "All books" }), page: 1, pageSize: 20).items
        let chapters = try await c.seriesDetail(series[0].ref.seriesID).chapters
        return sections.map(\.id) + (series + books).map(\.ref.seriesID) + chapters.map(\.id)
    }

    func testIDsAreTheSameFromEveryAddress() async throws {
        let atHome = try await ids(client())
        mock.down = ["stump.local"]
        let remote = try await ids(client())
        XCTAssertEqual(remote, atHome)
        XCTAssertEqual(atHome.first, "http://stump.local:10801/opds/v1.2/series", "as it was with one address")
    }

    func testASectionsLevelHoldsFromEveryAddress() async throws {
        let filter = ContentFilter().withCategories(["http://stump.local:10801/opds/v1.2/series": .hidden])
        mock.down = ["stump.local"]
        let names = try await ContentFilteredServer.wrapping(client(), filter: filter).categories().map(\.name)
        XCTAssertEqual(names, ["All books"])
    }

    /// The addresses end in the same folders, and the catalog lists itself.
    func testTheCatalogItselfIsNoSectionFromAnyAddress() async throws {
        let root = #"{"metadata":{"title":"Shelf"},"navigation":[{"title":"Start","href":"catalog"},{"title":"Manga","href":"manga"}]}"#
        let manga = #"{"metadata":{"title":"Manga"},"publications":[{"metadata":{"title":"Moss"},"links":"# +
            #"[{"rel":"http://opds-spec.org/acquisition","href":"moss.cbz","type":"application/vnd.comicbook+zip"}],"images":[{"href":"moss.jpg"}]}]}"#
        for prefix in ["", "/shelf"] {
            mock.on(prefix + "/opds/v2/catalog", data: Data(root.utf8))
            mock.on(prefix + "/opds/v2/manga", data: Data(manga.utf8))
        }
        let both = ServerConfig(kind: .opds, name: "Shelf", baseURL: home.appendingPathComponent("opds/v2/catalog"),
                                alternateURLs: [away.appendingPathComponent("shelf/opds/v2/catalog")])
        func listed(_ c: OPDSClient) async throws -> ([MangaCategory], [SeriesRef]) {
            let sections = try await c.categories()
            return (sections, try await c.series(in: XCTUnwrap(sections.first), page: 1, pageSize: 20).items.map(\.ref))
        }
        let atHome = try await listed(client(both))
        mock.down = ["stump.local"]
        let remote = try await listed(client(both))
        XCTAssertEqual(atHome.0.map(\.id), ["http://stump.local:10801/opds/v2/manga"])
        XCTAssertEqual(atHome.1.count, 1)
        XCTAssertEqual(remote.0, atHome.0)
        XCTAssertEqual(remote.1, atHome.1)
    }

    /// Ids saved while the second address answered.
    func testWhatWasSavedUnderAnotherAddressIsFound() async throws {
        let section = "https://stump.example.com/opds/v1.2/series"
        let series = "f:" + section + "/0d6d970f-47f5-41d0-98a1-05b5a1c2992e"
        let chapter = "c:eyJhdXRob3JzIjpbXSwiY291bnQiOjYsImZpbGUiOiJodHRwczpcL1wvc3R1bXAuZXhhbXBsZS5jb21cL29wZHNcL3YxLjJcL2Jvb2tzXC84ZDI5YTcyMi0yOGRhLTRjMGQtYWJiMy0zMGY1NTExZjMxNjdcL2ZpbGVcL1Rlc3QlMjBQYXR0ZXJuJTIwQWxwaGElMjB2MDEuY2J6IiwiZmlsZVR5cGUiOiJhcHBsaWNhdGlvblwvemlwIiwic3RyZWFtIjoiaHR0cHM6XC9cL3N0dW1wLmV4YW1wbGUuY29tXC9vcGRzXC92MS4yXC9ib29rc1wvOGQyOWE3MjItMjhkYS00YzBkLWFiYjMtMzBmNTUxMWYzMTY3XC9wYWdlc1wve3BhZ2VOdW1iZXJ9P3plcm9fYmFzZWQ9dHJ1ZSIsInRpdGxlIjoiIn0"
        let c = client(saved: [series, section], chapters: [series: [chapter]])
        let first = try await c.categories()[0]
        XCTAssertEqual(first.id, section)
        let listed = try await c.series(in: first, page: 1, pageSize: 20).items[0]
        XCTAssertEqual(listed.ref.seriesID, series)
        let detail = try await c.seriesDetail(listed.ref.seriesID)
        XCTAssertEqual(detail.chapters.first?.id, chapter)
        XCTAssertEqual(mock.requested.last?.host, "stump.local", "opened through the address in use")

        // The same series saved from the main address too: each keeps the chapters it was read by.
        let other = "f:http://stump.local:10801/opds/v1.2/series/0d6d970f-47f5-41d0-98a1-05b5a1c2992e"
        let own = try await c.seriesDetail(other)
        XCTAssertNotEqual(own.chapters.first?.id, chapter)
        XCTAssertEqual(own.chapters.count, detail.chapters.count)
    }

    func testABookKeepsTheIDItWasSavedUnder() async throws {
        let before = try await client().series(in: books, page: 1, pageSize: 20).items
        let chapter = try await client().seriesDetail(before[0].ref.seriesID).chapters[0]
        let xml = loadFixture("opds1-stump-books", ext: "xml")
            .replacingOccurrences(of: "0.2 MiB - cbz", with: "A courier crosses the harbor.")
            .replacingOccurrences(of: #"pse:count="6""#, with: #"pse:count="6" pse:lastRead="4""#)
        mock = FixtureTransport()
        mock.on("/opds/v1.2/catalog", fixture: "opds1-stump-root")
        mock.on("/opds/v1.2/books", data: Data(xml.utf8), exact: true)
        mock.on("/opds/v1.2/search/feed", data: Data(xml.utf8))
        mock.on("/opds/v1.2/search", fixture: "opds1-stump-opensearch", exact: true)
        let c = client(saved: [before[0].ref.seriesID])
        let after = try await c.series(in: books, page: 1, pageSize: 20).items
        XCTAssertEqual(after.map(\.ref.seriesID), before.map(\.ref.seriesID))
        let found = try await c.search("courier")
        XCTAssertEqual(found.first?.ref, before[0].ref)
        let detail = try await c.seriesDetail(after[0].ref.seriesID)
        XCTAssertEqual(detail.synopsis, "A courier crosses the harbor.", "shown as the server has it now")
        XCTAssertEqual(detail.chapters[0].lastPageRead, 3)
        XCTAssertEqual(detail.chapters[0].id, chapter.id)
    }

    /// The file was renamed and has two more pages: the same book at the same place, read from today's links.
    func testABookKeepsItsPlaceWhenItsFileChanges() async throws {
        let before = try await client().series(in: books, page: 1, pageSize: 20).items[0]
        let chapter = try await client().seriesDetail(before.ref.seriesID).chapters[0]
        let xml = loadFixture("opds1-stump-books", ext: "xml")
            .replacingOccurrences(of: #"pse:count="6""#, with: #"pse:count="8""#)
            .replacingOccurrences(of: ".cbz\"", with: "-fixed.cbz\"")
        XCTAssertNotEqual(xml, loadFixture("opds1-stump-books", ext: "xml"))
        mock = FixtureTransport()
        mock.on("/opds/v1.2/books", data: Data(xml.utf8), exact: true)
        let c = client(saved: [before.ref.seriesID])
        _ = try await c.series(in: books, page: 1, pageSize: 20)
        let now = try await c.seriesDetail(before.ref.seriesID).chapters[0]
        XCTAssertEqual(now.id, chapter.id)
        XCTAssertEqual(now.pageCount, 8)
        let pages = try await c.pages(for: now)
        XCTAssertEqual(pages.count, 8)
        let file = try await c.bookFile(for: now).request.url?.absoluteString ?? ""
        XCTAssertTrue(file.hasSuffix("-fixed.cbz"), file)
    }

    /// Share Book… sends the file by its name now.
    func testAListedBookIsSharedFromItsFileNow() async throws {
        let first = loadFixture("opds1-stump-books", ext: "xml").replacingOccurrences(of: ".cbz\"", with: ".epub\"")
            .replacingOccurrences(of: "application/zip", with: "application/epub+zip")
        mock = FixtureTransport()
        mock.on("/opds/v1.2/books", data: Data(first.utf8), exact: true)
        let before = try await client().series(in: books, page: 1, pageSize: 20).items[0]
        mock = FixtureTransport()
        mock.on("/opds/v1.2/books", data: Data(first.replacingOccurrences(of: ".epub\"", with: "-fixed.epub\"").utf8), exact: true)
        let c = client(saved: [before.ref.seriesID])
        _ = try await c.series(in: books, page: 1, pageSize: 20)
        let chapter = try await c.seriesDetail(before.ref.seriesID).chapters[0]
        let file = try await c.originalBookFile(for: chapter).request.url?.absoluteString ?? ""
        XCTAssertTrue(file.hasSuffix("-fixed.epub"), file)
    }

    /// Its level was set while one address answered and its tick while the other did.
    func testASectionPickedAtTheOtherAddressStaysPicked() async throws {
        let level = "http://stump.local:10801/opds/v1.2/series", tick = "https://stump.example.com/opds/v1.2/series"
        let scoped = OPDSClient(config: config, username: nil, password: nil, categoryScope: [tick],
                                archives: LocalArchiveCache(directory: cacheDir),
                                transport: FailoverTransport(inner: mock, config: config, router: ServerAddressRouter()))
        scoped.savedIDs = { $0 == nil ? [level, tick] : [] }
        let sections = try await scoped.categories()
        XCTAssertEqual(sections.map(\.id), [level])
        XCTAssertEqual(scoped.asListed([tick, "https://elsewhere.example.com/x"], in: sections), [level, "https://elsewhere.example.com/x"])

        // What is saved from it shows too, whichever id its section had.
        var s = AppState.initial()
        let me = s.profiles[0].id
        s.addServer(config)
        s.setSelectedCategories([tick], profile: me, server: config.id)
        for (id, section) in [("1", level), ("2", tick), ("3", "http://stump.local:10801/opds/v1.2/books")] {
            s.setFavorite(SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: id), title: id, coverURL: nil, libraryID: section),
                          true, profile: me, now: Date(timeIntervalSince1970: Double(id)!))
        }
        XCTAssertEqual(s.visibleFavorites(profile: me).map(\.series.title), ["2", "1"])

        // So do the section's level and Not Tracked.
        let saved = s.visibleFavorites(profile: me).map(\.series)
        var rules = ContentRules()
        rules.setLevel(.hidden, category: level, server: config.id)
        s.setContentRules(rules)
        XCTAssertEqual(ContentVisibility.visible(saved, filter: { s.contentFilter(profile: me, server: $0) }, gates: [:], upTo: .blurred), [])
        rules.setLevel(.blurred, category: level, server: config.id)
        rules.setLevel(.hidden, category: tick, server: config.id)
        s.setContentRules(rules)
        XCTAssertEqual(saved.map { s.contentFilter(profile: me, server: config.id).categoryLevel(of: $0) }, [.hidden, .hidden], "the strictest")
        rules.setUntracked(true, category: level, server: config.id)
        s.setContentRules(rules)
        XCTAssertEqual(saved.map(s.isUntracked), [true, true])

        // Settings lists it once: its rules move to that id, so its switches work.
        rules = ContentRules()
        rules.setLevel(.blurred, category: level, server: config.id)
        rules.setLevel(.hidden, category: tick, server: config.id)
        rules.setUntracked(true, category: tick, server: config.id)
        rules.setAdult(true, category: tick, server: config.id)
        rules.setServerUntracked(true, server: config.id)
        rules.renameCategories(server: config.id) { scoped.asListed([$0], in: sections).first ?? $0 }
        XCTAssertEqual(rules.levels(server: config.id), [level: .hidden])
        XCTAssertEqual(rules.adultCategoryIDs(server: config.id), [level])
        XCTAssertTrue(rules.isUntracked(category: level, server: config.id))
        XCTAssertTrue(rules.isServerUntracked(config.id))
        rules.setUntracked(false, category: level, server: config.id)
        rules.setServerUntracked(false, server: config.id)
        XCTAssertEqual(rules.untrackedCategoryIDs(server: config.id), [])
    }

    /// Nothing is matched by title, and an id that can't be read matches nothing.
    func testAnotherBookWithTheSameTitleIsNotTheSavedOne() async throws {
        let xml = loadFixture("opds1-stump-books", ext: "xml").replacingOccurrences(of: "Lantern Courier v02", with: "Lantern Courier v01")
        mock = FixtureTransport()
        mock.on("/opds/v1.2/books", data: Data(xml.utf8), exact: true)
        let plain = try await client().series(in: books, page: 1, pageSize: 20).items
        let again = try await client(saved: [plain[0].ref.seriesID, "b:not-a-book"]).series(in: books, page: 1, pageSize: 20).items
        XCTAssertEqual(again.map(\.ref.seriesID), plain.map(\.ref.seriesID))
        XCTAssertNotEqual(again[0].ref, again[1].ref)
    }

    func testSavedIDsPutTheLastReadAndTheStrictestFirst() throws {
        var s = AppState.initial()
        let me = s.profiles[0].id
        s.addServer(config)
        func ref(_ id: String) -> SeriesRef { SeriesRef(serverID: config.id, seriesID: id) }
        func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }
        s.recordProgress(ref("f:old"), chapterID: "c:1", page: 0, completed: true, profile: me, now: day(1))
        s.recordProgress(ref("f:new"), chapterID: "c:2", page: 0, completed: false, profile: me, now: day(2))
        s.setFavorite(SeriesSummary(ref: ref("b:fav"), title: "T", coverURL: nil), true, profile: me)
        s.setFavorite(SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "f:elsewhere"), title: "T", coverURL: nil), true, profile: me)
        // Adult under the profile's age limit is Hidden: stricter than Blurred.
        var rules = ContentRules(filter: ContentFilter(maxAgeRating: .teen))
        rules.setLevel(.coverBlurred, category: "http://a", server: config.id)
        rules.setAdult(true, category: "http://b", server: config.id)
        s.setContentRules(rules)
        s.setSelectedCategories(["http://a", "http://c"], profile: me, server: config.id)
        let ids = s.savedIDs(server: config.id, profile: me)
        XCTAssertEqual(ids.filter { !$0.hasPrefix("http") }, ["f:new", "f:old", "b:fav"])
        var seen = Set<String>()
        XCTAssertEqual(ids.filter { $0.hasPrefix("http") && seen.insert($0).inserted }, ["http://b", "http://a", "http://c"])
        XCTAssertEqual(s.savedIDs(server: config.id, profile: UUID()).filter { !$0.hasPrefix("http") }, [], "another profile's stay its own")
    }

    func testSavedChapterIDsAreTheSeriesOwn() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        func ref(_ id: String) -> SeriesRef { SeriesRef(serverID: config.id, seriesID: id) }
        func day(_ n: Double) -> Date { Date(timeIntervalSince1970: n * 86_400) }
        let series = SeriesSummary(ref: ref("f:1"), title: "T", coverURL: nil)
        s.recordProgress(series.ref, chapterID: "c:1", page: 0, completed: true, profile: me)
        s.recordProgress(series.ref, chapterID: "c:2", page: 3, completed: false, profile: me)
        s.recordProgress(ref("f:2"), chapterID: "c:other", page: 0, completed: true, profile: me)
        // A new chapter that is on the favorite already.
        s.setFavorite(series, true, profile: me, now: day(1))
        let new = Chapter(id: "c:3", seriesRef: series.ref, title: "3", number: 3, pageCount: 1, updatedAt: day(2))
        let old = Chapter(id: "c:2", seriesRef: series.ref, title: "2", number: 2, pageCount: 1, updatedAt: day(0))
        s.updateFavorite(from: SeriesDetail(summary: series, synopsis: nil, authors: [], genres: [], status: nil, chapters: [old, new]),
                         profile: me, now: day(3))
        XCTAssertEqual(s.savedChapterIDs(series.ref, profile: me), ["c:2", "c:1", "c:3"])
    }
}

final class ZipArchiveTests: XCTestCase {
    func testStoredArchive() throws {
        let zip = try ZipArchive(data: loadFixtureData("pages-stored", ext: "cbz"))
        XCTAssertEqual(zip.imageEntries.map(\.path), ["a.png", "b.png"])
        XCTAssertEqual(String(decoding: try zip.extract(zip.imageEntries[1]), as: UTF8.self), "data b.png")
    }

    func testDeflatedArchiveSkipsJunkAndSortsNaturally() throws {
        let zip = try ZipArchive(data: loadFixtureData("pages-deflated", ext: "cbz"))
        XCTAssertEqual(zip.imageEntries.map(\.path), ["ch1/1.jpg", "ch1/2.jpg", "ch1/10.jpg"])
        #if canImport(Compression)
        let text = String(decoding: try zip.extract(zip.imageEntries[2]), as: UTF8.self)
        XCTAssertTrue(text.hasPrefix("page ch1/10.jpg page ch1/10.jpg"))
        #endif
    }

    func testNotAZip() {
        XCTAssertThrowsError(try ZipArchive(data: Data("hello".utf8))) { error in
            XCTAssertEqual(error as? ZipArchive.ZipError, .notAZip)
        }
    }
}

func loadFixtureData(_ name: String, ext: String) -> Data {
    guard let url = Bundle.module.url(forResource: name, withExtension: ext, subdirectory: "Fixtures"),
          let data = try? Data(contentsOf: url) else {
        fatalError("Missing fixture \(name).\(ext)")
    }
    return data
}

/// Serves fixture files by URL path (prefix match, or exact). Anything else
/// is a 404. Records every request.
final class FixtureTransport: HTTPTransport, @unchecked Sendable {
    private struct Route { var path: String; var exact: Bool; var data: Data }
    private let lock = NSLock()
    private var routes: [Route] = []
    private(set) var requests: [URLRequest] = []
    var status401 = false
    /// Hosts where nothing answers.
    var down: Set<String> = []

    var requested: [URL] { lock.withLock { requests.compactMap(\.url) } }

    func on(_ path: String, fixture: String, exact: Bool = false) {
        let ext = fixture.hasPrefix("opds2") ? "json" : "xml"
        on(path, data: Data(loadFixture(fixture, ext: ext).utf8), exact: exact)
    }

    func on(_ path: String, data: Data, exact: Bool = false) {
        lock.withLock { routes.append(Route(path: path, exact: exact, data: data)) }
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        if down.contains(url.host ?? "") { throw URLError(.cannotConnectToHost) }
        let route: Route? = lock.withLock {
            requests.append(request)
            return routes.first { $0.exact ? url.path == $0.path : url.path.hasPrefix($0.path) }
        }
        if status401 { return (Data(), HTTPURLResponse(url: url, statusCode: 401, httpVersion: nil, headerFields: nil)!) }
        guard let route else {
            return (Data("<html>not found</html>".utf8), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
        }
        return (route.data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

/// The UI-test mock has to stay in step with the real client.
final class MockOPDSTransportTests: XCTestCase {
    func testClientBrowsesTheMock() async throws {
        let client = OPDSClient(config: ServerConfig(kind: .opds, name: "Test OPDS", baseURL: URL(string: "http://opds.test")!),
                                username: nil, password: nil, transport: MockOPDSTransport())
        let hello = try await client.validate()
        XCTAssertEqual(hello, "Connected to Test Catalog (2 sections)")
        let sections = try await client.categories()
        XCTAssertEqual(sections.map(\.name), ["Latest series", "All books"])
        let added = try await client.feed(.newlyAdded, limit: 10)
        XCTAssertEqual(added.map(\.title), ["Lantern Courier", "Paper Moon Post"])
        let detail = try await client.seriesDetail(added[0].ref.seriesID)
        XCTAssertEqual(detail.chapters.map(\.title), ["Lantern Courier 1", "Lantern Courier 2"])
        let pages = try await client.pages(for: detail.chapters[0])
        XCTAssertEqual(pages.map { $0.url.path }.last, "/opds/v1.2/books/lc1/pages/5")
        let found = try await client.search("paper")
        XCTAssertEqual(found.map(\.title), ["Paper Moon Post 1"])
    }

    /// Kavita's pse:lastRead is its zero-based page; Komga's counts from one.
    func testLastReadFollowsTheServersCounting() {
        let book = try! JSONDecoder().decode(OPDSBook.self, from: Data(#"{"title":"B","count":20,"lastRead":6,"authors":[]}"#.utf8))
        let ref = SeriesRef(serverID: UUID(), seriesID: "b:x")
        XCTAssertEqual(OPDSClient.chapter(book, seriesRef: ref, number: 1).lastPageRead, 5)
        XCTAssertEqual(OPDSClient.chapter(book, seriesRef: ref, number: 1, lastReadFromZero: true).lastPageRead, 6)
        let kavita = ServerConfig(kind: .opds, name: "K", baseURL: URL(string: "http://k.example:5000/api/opds/abc")!)
        XCTAssertTrue(OPDSClient(config: kavita, username: nil, password: nil, transport: MockTransport()).lastReadCountsFromZero)
    }

    /// A tile is the cover the feed names, never a page.
    func testAChaptersTileIsTheFeedsCover() async throws {
        let mock = MockTransport()
        mock.on("GET", "/series/7", body: """
        <feed xmlns="http://www.w3.org/2005/Atom" xmlns:pse="http://vaemendis.net/opds-pse/ns"><title>Fixture</title>
        <entry><id>1</id><title>Volume 1</title>
        <link rel="http://opds-spec.org/image/thumbnail" type="image/jpeg" href="/api/image/chapter-cover?chapterId=9&amp;apiKey=k"/>
        <link rel="http://vaemendis.net/opds-pse/stream" type="image/jpeg" href="/api/opds/k/image?chapterId=9&amp;pageNumber={pageNumber}" pse:count="20" pse:lastRead="6"/></entry>
        <entry><id>2</id><title>Volume 2</title>
        <link rel="http://vaemendis.net/opds-pse/stream" type="image/jpeg" href="/api/opds/k/image?chapterId=10&amp;pageNumber={pageNumber}" pse:count="20"/></entry></feed>
        """)
        let client = OPDSClient(config: ServerConfig(kind: .opds, name: "K", baseURL: URL(string: "http://k.example:5000/api/opds/k")!),
                                username: nil, password: nil, transport: mock)
        let chapters = try await client.seriesDetail("f:http://k.example:5000/api/opds/k/series/7").chapters
        let tile = await client.chapterCoverURL(for: chapters[0]), without = await client.chapterCoverURL(for: chapters[1])
        XCTAssertEqual(tile?.absoluteString, "http://k.example:5000/api/image/chapter-cover?chapterId=9&apiKey=k")
        XCTAssertNil(without, "no cover: the plain tile, never a page")

        let page = "http://k.example:5000/api/opds/k/image?chapterId=9&pageNumber=3"
        let pages = try await client.pages(for: chapters[0])
        XCTAssertEqual(pages[3].url.absoluteString, page, "the address it's kept under")
        XCTAssertEqual(OfflineServer(base: client) { _ in nil }.imageRequest(pages[3].url).url?.absoluteString, page + "&saveProgress=false")
    }

    /// The reader, a page loaded ahead and a download ask alike, and what is kept is found.
    func testNoPageOfKavitasFeedSavesThePlace() async throws {
        let transport = ImageTransport()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("opds-pages-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let pipeline = ImagePipeline(transport: transport, diskDirectory: directory)
        let client = OPDSClient(config: ServerConfig(kind: .opds, name: "K", baseURL: URL(string: "http://k/api/opds/key")!),
                                username: nil, password: nil, transport: transport)
        let urls = (0..<3).map { URL(string: "http://k/api/opds/key/image?chapterId=9&pageNumber=\($0)")! }
        for url in urls { transport.serve(url.absoluteString + "&saveProgress=false", data: makePNG(width: 20, height: 30)) }
        _ = try await pipeline.load(urls[0], server: client, targetSize: nil)
        try await pipeline.preloadPage(urls[1], server: client, thumbnailSize: nil)
        _ = try await pipeline.downloadPage(urls[2], server: client)
        XCTAssertEqual(transport.requests.compactMap(\.url?.absoluteString), urls.map { $0.absoluteString + "&saveProgress=false" })
        _ = try await pipeline.downloadPage(urls[0], server: client)
        XCTAssertEqual(transport.requests.count, 3)
    }

    func testWithoutSavingPlace() {
        func asked(_ text: String) -> String { OPDSClient.withoutSavingPlace(URL(string: text)!).absoluteString }
        XCTAssertEqual(asked("http://k/base/api/opds/k/image?a=%2B1&pageNumber=3"), "http://k/base/api/opds/k/image?a=%2B1&pageNumber=3&saveProgress=false")
        XCTAssertEqual(asked("http://s/api/v1/manga/4/chapter/7/page/3?opds=true&updateProgress=true"),
                       "http://s/api/v1/manga/4/chapter/7/page/3?opds=true&updateProgress=false")
        for same in ["http://k/api/opds/key/series/7?pageNumber=2", "http://k/api/image/chapter-cover?chapterId=9&apiKey=k",
                     "http://komga/opds/v1.2/books/1/pages/3?zero_based=true&convert=jpeg", "http://stump/opds/v1.2/books/1/pages/3?zero_based=true",
                     "http://codex/opds/bin/c/1/3/page.jpg"] {
            XCTAssertEqual(asked(same), same)
        }
    }

    func testPageNumbersPastTheirLimits() async throws {
        let json = #"{"title":"B","stream":"http://s.example/p/{pageNumber}","count":9223372036854775807,"lastRead":-9223372036854775808,"authors":[]}"#
        let book = try JSONDecoder().decode(OPDSBook.self, from: Data(json.utf8))
        let chapter = OPDSClient.chapter(book, seriesRef: SeriesRef(serverID: UUID(), seriesID: "b:x"), number: 1)
        XCTAssertEqual(chapter.lastPageRead, 0)
        XCTAssertFalse(chapter.isRead)
        XCTAssertEqual(chapter.pageCount, Chapter.pageLimit)
        let client = OPDSClient(config: ServerConfig(kind: .opds, name: "O", baseURL: URL(string: "http://s.example")!),
                                username: nil, password: nil, transport: MockTransport())
        let pages = try await client.pages(for: chapter)
        XCTAssertEqual(pages.count, Chapter.pageLimit)
    }
}
