import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Share Book… (`BookExport`, docs/BOOKS-AND-PDF.md): a book chapter's
/// original EPUB or PDF, written as one file for the share sheet. One test
/// per server type below, each in that server's own test class so it
/// shares its mock server.
final class BookExportTests: XCTestCase {
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("book-export-\(UUID().uuidString)")
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func testFileNames() {
        XCTAssertEqual(BookExport.fileName(series: "Alice", chapter: "Part 1", format: .epub), "Alice – Part 1.epub")
        XCTAssertEqual(BookExport.fileName(series: "Loose Book", chapter: "loose book", format: .pdf), "Loose Book.pdf",
                       "a one-book series isn't named twice")
        XCTAssertEqual(BookExport.fileName(series: "Night/Day: Two", chapter: "Vol\n1", format: .epub),
                       "Night Day Two – Vol 1.epub", "no slashes, colons or line breaks")
        XCTAssertEqual(BookExport.fileName(series: ".hidden", chapter: "", format: .pdf), "hidden.pdf",
                       "a leading dot would hide the file")
        XCTAssertEqual(BookExport.fileName(series: "", chapter: "", format: .epub), "Book.epub")
        let long = BookExport.fileName(series: String(repeating: "あ", count: 300), chapter: "1", format: .epub)
        XCTAssertLessThanOrEqual(long.utf8.count, 205, "under the 255-byte file name limit")
        XCTAssertTrue(long.hasSuffix(".epub"))
    }

    func demo() -> SampleLibraryServer {
        let demo = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                       latency: .zero)
        demo.servesBooks = true
        return demo
    }

    /// The UI test's server: `-downloadsDemoBooks` makes every chapter the
    /// demo EPUB, with no network.
    func testDemoServerSharesItsEPUB() async throws {
        let demo = demo()
        let series = try await demo.seriesDetail("1")
        let chapter = series.chapters[0]
        XCTAssertTrue(BookExport.offers(chapter, on: demo))
        let file = try await BookExport.write(chapter, seriesTitle: series.summary.title, from: demo, into: dir)
        XCTAssertEqual(file.lastPathComponent, BookExport.fileName(series: series.summary.title, chapter: chapter.title, format: .epub))
        XCTAssertEqual(try Data(contentsOf: file), SampleBookFile.epub(title: "Alice's Adventures in Wonderland"))

        demo.servesBooks = false
        let pictures = try await demo.seriesDetail("1").chapters[0]
        XCTAssertFalse(BookExport.offers(pictures, on: demo), "picture chapters have no book file")
        do {
            _ = try await BookExport.write(pictures, seriesTitle: "Demo", from: demo, into: dir)
            XCTFail("no book to share")
        } catch {
            XCTAssertEqual(error as? DownloadError, .bookNotOffered)
        }
    }

    /// A downloaded EPUB is shared from the device: no second download.
    func testDownloadedEPUBIsSharedFromTheDevice() async throws {
        let store = DownloadStore(directory: dir.appendingPathComponent("downloads"))
        let c = Chapter(id: "b1", seriesRef: SeriesRef(serverID: UUID(), seriesID: "alice"), title: "Part 1",
                        number: 1, pageCount: 1, format: .epub)
        store.mutate { $0.enqueue([c], seriesTitle: "Alice", owner: UUID()) }
        let downloader = ChapterDownloader(store: store, pageList: { _ in [] }, fetchPage: { _ in Data() })
        let book = SampleBookFile.epub(title: "Alice's Adventures in Wonderland")
        try await downloader.runBook(c, fetch: { (book, .epub) })
        let kept = try XCTUnwrap(store.offlineBookFile(DownloadKey(c)))
        XCTAssertEqual(kept.lastPathComponent, "book.epub")

        let file = try await BookExport.write(c, seriesTitle: "Alice", from: demo(), downloaded: kept,
                                              into: dir.appendingPathComponent("share"))
        XCTAssertEqual(file.lastPathComponent, "Alice – Part 1.epub")
        XCTAssertEqual(try Data(contentsOf: file), try Data(contentsOf: kept))
        XCTAssertTrue(FileManager.default.fileExists(atPath: kept.path), "the download stays where it was")
    }

    func testTextBooksAndUnfinishedDownloadsHaveNoBookFile() async throws {
        let store = DownloadStore(directory: dir.appendingPathComponent("downloads"))
        let text = Chapter(id: "t1", seriesRef: SeriesRef(serverID: UUID(), seriesID: "notes"), title: "Notes",
                           number: 1, pageCount: 1, format: .text)
        store.mutate { $0.enqueue([text], seriesTitle: "Notes", owner: UUID()) }
        let downloader = ChapterDownloader(store: store, pageList: { _ in [] }, fetchPage: { _ in Data() })
        try await downloader.runBook(text, fetch: { (Data("Plain words.".utf8), .text) })
        XCTAssertNil(store.offlineBookFile(DownloadKey(text)))

        let queued = Chapter(id: "q1", seriesRef: text.seriesRef, title: "Queued", number: 2, pageCount: 1, format: .epub)
        store.mutate { $0.enqueue([queued], seriesTitle: "Notes", owner: UUID()) }
        XCTAssertNil(store.offlineBookFile(DownloadKey(queued)))
    }

    // MARK: Komga

    let komga = ServerConfig(kind: .komga, name: "Komga", baseURL: URL(string: "http://komga.local:25600")!)

    func komgaChapter(_ format: ContentFormat?) -> Chapter {
        Chapter(id: "0SB719FFDC3VK", seriesRef: SeriesRef(serverID: komga.id, seriesID: "0SB719FFDC3VJ"),
                title: "Book 1", number: 1, pageCount: 0, format: format)
    }

    func testKomgaSharesTheBooksOwnFile() async throws {
        let mock = FixtureTransport()
        mock.on("/api/v1/books/0SB719FFDC3VK/file", data: loadFixtureData("two-pages", ext: "pdf"))
        let client = KomgaClient(config: komga, apiKey: "KEY", username: nil, password: nil, categoryScope: nil,
                                 transport: mock)
        XCTAssertTrue(BookExport.offers(komgaChapter(.pdf), on: client))
        XCTAssertTrue(BookExport.offers(komgaChapter(.epub), on: client))
        XCTAssertFalse(BookExport.offers(komgaChapter(nil), on: client), "comic archives and picture EPUBs aren't offered")

        let file = try await BookExport.write(komgaChapter(.pdf), seriesTitle: "Sky Atlas", from: client, into: dir)
        XCTAssertEqual(file.lastPathComponent, "Sky Atlas – Book 1.pdf")
        XCTAssertEqual(try Data(contentsOf: file), loadFixtureData("two-pages", ext: "pdf"))
        let request = try XCTUnwrap(mock.requests.last)
        XCTAssertEqual(request.value(forHTTPHeaderField: "X-API-Key"), "KEY", "the download carries the sign-in")
    }

    /// A sign-in page sent with a 200 isn't handed to Books as an EPUB.
    func testAFileThatIsNotABookIsNotShared() async throws {
        let mock = FixtureTransport()
        mock.on("/api/v1/books/0SB719FFDC3VK/file", data: Data("<html>Sign in</html>".utf8))
        let client = KomgaClient(config: komga, apiKey: "KEY", username: nil, password: nil, categoryScope: nil,
                                 transport: mock)
        do {
            _ = try await BookExport.write(komgaChapter(.epub), seriesTitle: "Sky Atlas", from: client, into: dir)
            XCTFail("not an EPUB")
        } catch {
            guard case MangaError.decoding = error else { return XCTFail("\(error)") }
        }
        let left = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        XCTAssertEqual(left, [], "nothing is left behind")
    }

    func testAMissingBookIsReported() async throws {
        let client = KomgaClient(config: komga, apiKey: "KEY", username: nil, password: nil, categoryScope: nil,
                                 transport: FixtureTransport())
        do {
            _ = try await BookExport.write(komgaChapter(.epub), seriesTitle: "Sky Atlas", from: client, into: dir)
            XCTFail("no file")
        } catch {
            XCTAssertEqual(error as? MangaError, .notFound)
        }
    }
}

extension OPDSClientTests {
    func testShareBookWritesTheCatalogsEPUB() async throws {
        let feed = try OPDSParser.parse(Data(loadFixture("opds1-calibreweb-books", ext: "xml").utf8), contentType: nil,
                                        baseURL: URL(string: "http://stump.local:10801/opds/new")!)
        var entry = feed.entries[0]
        entry.links = entry.links.filter { !$0.href.absoluteString.contains("/cbz") }
        mock.on("/opds/download/12/epub", data: loadFixtureData("book-text", ext: "epub"))
        let c = client()
        let chapter = OPDSClient.chapter(OPDSBook(entry), seriesRef: SeriesRef(serverID: c.config.id, seriesID: "b:x"), number: 1)
        XCTAssertTrue(BookExport.offers(chapter, on: c))
        let file = try await BookExport.write(chapter, seriesTitle: "Stories", from: c,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(file.pathExtension, "epub")
        XCTAssertEqual(try Data(contentsOf: file), loadFixtureData("book-text", ext: "epub"))
        let download = try XCTUnwrap(mock.requests.last { $0.url?.path.contains("download") == true })
        XCTAssertNotNil(download.value(forHTTPHeaderField: "Authorization"), "the download carries the login")
    }
}

extension CalibreClientTests {
    func testShareBookWritesTheLibrarysEPUB() async throws {
        let c = client()
        let page = try await c.series(in: library, page: 1, pageSize: 50)
        let lamp = try await c.seriesDetail(page.items[3].ref.seriesID)
        XCTAssertTrue(BookExport.offers(lamp.chapters[0], on: c))
        let file = try await BookExport.write(lamp.chapters[0], seriesTitle: lamp.summary.title, from: c,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(file.lastPathComponent, "The Lamp Keeper.epub", "the one-book series isn't named twice")
        XCTAssertEqual(try Data(contentsOf: file), loadFixtureData("book-text", ext: "epub"))

        let lantern = try await c.seriesDetail(page.items[0].ref.seriesID)
        XCTAssertFalse(BookExport.offers(lantern.chapters[0], on: c), "a CBZ isn't shared as a book")
    }
}

extension FolderLibraryTests {
    func testShareBookCopiesTheFoldersPDF() async throws {
        try makeTree()
        let c = client()
        let loose = try await c.seriesDetail("f:Manga/Loose Book.pdf")
        let chapter = try XCTUnwrap(loose.chapters.first)
        XCTAssertTrue(BookExport.offers(chapter, on: c))
        let file = try await BookExport.write(chapter, seriesTitle: loose.summary.title, from: c,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(file.pathExtension, "pdf")
        XCTAssertEqual(try Data(contentsOf: file), Data("%PDF-1.4 stand-in".utf8))

        let alpha = try await c.seriesDetail("d:Manga/Alpha")
        XCTAssertFalse(BookExport.offers(alpha.chapters[0], on: c), "a CBZ isn't shared as a book")
    }
}

extension KavitaPDFTests {
    func testShareBookWritesKavitasPDF() async throws {
        XCTAssertTrue(BookExport.offers(chapter(.pdf), on: client))
        XCTAssertTrue(BookExport.offers(chapter(.epub), on: client), "the EPUB comes whole from api/Download/chapter")
        XCTAssertFalse(BookExport.offers(chapter(nil), on: client))
        let file = try await BookExport.write(chapter(.pdf), seriesTitle: "Sky Atlas", from: client,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(file.lastPathComponent, "Sky Atlas – Volume 1.pdf")
        XCTAssertEqual(try Data(contentsOf: file), loadFixtureData("two-pages", ext: "pdf"))
        let pdf = try XCTUnwrap(mock.requests.last { $0.url?.path == "/api/Reader/pdf" })
        XCTAssertEqual(pdf.value(forHTTPHeaderField: "x-api-key"), "KEY")
    }

    /// A Kavita EPUB is read section by section, but Share Book… sends the
    /// chapter's own file from `api/Download/chapter`.
    func testShareBookWritesKavitasEPUB() async throws {
        let epub = loadFixtureData("book-text", ext: "epub")
        mock.on("/api/Download/chapter", data: epub)
        let file = try await BookExport.write(chapter(.epub), seriesTitle: "Sky Atlas", from: client,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(file.lastPathComponent, "Sky Atlas – Volume 1.epub")
        XCTAssertEqual(try Data(contentsOf: file), epub)
        let download = try XCTUnwrap(mock.requests.last { $0.url?.path == "/api/Download/chapter" })
        let query = URLComponents(url: download.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "chapterId" }?.value, "77")
        XCTAssertEqual(download.value(forHTTPHeaderField: "x-api-key"), "KEY", "the download carries the sign-in")
        XCTAssertFalse(mock.requested.contains { $0.path.hasPrefix("/api/Book/") }, "no section-by-section reading")
    }

    /// Kavita answers 400 ("You do not have permission") or 403 to a user
    /// without its Download role. That is said in one line, and it isn't
    /// taken for a failed sign-in (no JWT login, which would replace the
    /// user's refresh token).
    func testKavitaRefusingTheEPUBSaysWhy() async throws {
        for status in [400, 403] {
            let refusing = KavitaDownloadTransport(downloadStatus: status)
            let c = KavitaClient(config: config, apiKey: "KEY", transport: refusing)
            c.archives = LocalArchiveCache(directory: cacheDir)
            let share = cacheDir.appendingPathComponent("share-\(status)")
            do {
                _ = try await BookExport.write(chapter(.epub), seriesTitle: "Sky Atlas", from: c, into: share)
                XCTFail("\(status) is a refusal")
            } catch {
                XCTAssertEqual(error as? DownloadError, .kavitaDownloadNotAllowed, "\(status)")
                XCTAssertTrue(error.localizedDescription.contains("Download role"), error.localizedDescription)
            }
            XCTAssertEqual(refusing.authCalls, 0, "\(status): not a failed sign-in")
            XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: share.path)) ?? [], [],
                           "\(status): nothing left behind")
        }
    }

    /// A Kavita too old for the key header gets the EPUB with a JWT, as
    /// every other call does.
    func testOlderKavitaSharesTheEPUBWithAJWT() async throws {
        let epub = loadFixtureData("book-text", ext: "epub")
        let old = KavitaDownloadTransport(downloadStatus: 200, body: epub, refusesKeyHeader: true)
        let c = KavitaClient(config: config, apiKey: "KEY", transport: old)
        c.archives = LocalArchiveCache(directory: cacheDir)
        let file = try await BookExport.write(chapter(.epub), seriesTitle: "Sky Atlas", from: c,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(try Data(contentsOf: file), epub)
        XCTAssertEqual(old.authCalls, 1)
        XCTAssertEqual(old.lastDownload?.value(forHTTPHeaderField: "Authorization"), "Bearer jwt-1")
    }

    /// Kavita zips a chapter of several files together. That ZIP isn't an
    /// EPUB, so it isn't handed to Books.
    func testAKavitaChapterOfSeveralFilesIsNotSharedAsAnEPUB() async throws {
        let epub = loadFixtureData("book-text", ext: "epub")
        mock.on("/api/Download/chapter", data: StoredZip.make([("Sky Atlas 1.epub", epub), ("Sky Atlas 2.epub", epub)]))
        let share = cacheDir.appendingPathComponent("share")
        do {
            _ = try await BookExport.write(chapter(.epub), seriesTitle: "Sky Atlas", from: client, into: share)
            XCTFail("a ZIP of EPUBs isn't one EPUB")
        } catch {
            guard case MangaError.decoding(let reason) = error else { return XCTFail("\(error)") }
            XCTAssertTrue(reason.contains("several files"), reason)
        }
        XCTAssertEqual((try? FileManager.default.contentsOfDirectory(atPath: share.path)) ?? [], [])
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    /// A PDF the reader already holds whole is copied, not fetched again.
    func testShareBookReusesThePDFTheReaderKept() async throws {
        _ = try await client.pages(for: chapter(.pdf))
        let before = mock.requested.filter { $0.path == "/api/Reader/pdf" }.count
        let file = try await BookExport.write(chapter(.pdf), seriesTitle: "Sky Atlas", from: client,
                                              into: cacheDir.appendingPathComponent("share"))
        XCTAssertEqual(try Data(contentsOf: file), loadFixtureData("two-pages", ext: "pdf"))
        XCTAssertEqual(mock.requested.filter { $0.path == "/api/Reader/pdf" }.count, before)
    }
    #endif
}

/// Kavita's `api/Download/chapter` with a chosen answer. `refusesKeyHeader`
/// plays a Kavita from before auth keys (401 to `x-api-key`).
private final class KavitaDownloadTransport: HTTPTransport, @unchecked Sendable {
    let downloadStatus: Int
    let body: Data
    let refusesKeyHeader: Bool
    private let lock = NSLock()
    private var auth = 0
    private var download: URLRequest?
    var authCalls: Int { lock.withLock { auth } }
    var lastDownload: URLRequest? { lock.withLock { download } }

    init(downloadStatus: Int, body: Data = Data("You do not have permission".utf8), refusesKeyHeader: Bool = false) {
        self.downloadStatus = downloadStatus
        self.body = body
        self.refusesKeyHeader = refusesKeyHeader
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let url = request.url!
        func answer(_ status: Int, _ data: Data) -> (Data, HTTPURLResponse) {
            (data, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
        if url.path == "/api/Plugin/authenticate" {
            lock.withLock { auth += 1 }
            return answer(200, Data(#"{"username":"john","token":"jwt-1","refreshToken":"r","apiKey":"KEY"}"#.utf8))
        }
        if refusesKeyHeader, request.value(forHTTPHeaderField: "x-api-key") != nil { return answer(401, Data()) }
        guard url.path == "/api/Download/chapter" else { return answer(404, Data()) }
        lock.withLock { download = request }
        return answer(downloadStatus, body)
    }
}
