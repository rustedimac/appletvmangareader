import XCTest
@testable import MangaCore

/// EPUB and text downloads (docs/DOWNLOADS.md §7): the book file goes in
/// the chapter folder with its manifest, the chapter is complete only when
/// the file opens as a book, and the book reader reads it from the device.
final class BookDownloadTests: XCTestCase {
    let serverID = UUID()
    let alice = UUID()
    var dir: URL!
    var store: DownloadStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("books-\(UUID().uuidString)")
        store = DownloadStore(directory: dir)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    func chapter(_ n: Int, format: ContentFormat = .epub) -> Chapter {
        Chapter(id: "b\(n)", seriesRef: SeriesRef(serverID: serverID, seriesID: "alice"), title: "Part \(n)",
                number: Double(n), pageCount: 1, format: format)
    }

    func run(_ c: Chapter, _ data: Data, _ kind: ContentKind) async throws {
        store.mutate { $0.enqueue([c], seriesTitle: "Alice", owner: alice) }
        let downloader = ChapterDownloader(store: store, pageList: { _ in [] }, fetchPage: { _ in Data() })
        try await downloader.runBook(c, fetch: { (data, kind) })
    }

    /// A copy-protected EPUB doesn't count as downloaded, and the error says
    /// why instead of "didn't download properly".
    func testACopyProtectedBookSaysSo() async throws {
        let c = chapter(11)
        let zip = try ZipArchive(data: SampleBookFile.epub(title: "Alice"))
        var files = try zip.entries.map { (path: $0.path, data: try zip.extract($0)) }
        files.append((path: "META-INF/encryption.xml", data: Data("""
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
        <enc:EncryptedData><enc:EncryptionMethod Algorithm="http://www.w3.org/2001/04/xmlenc#aes256-cbc"/>
        <enc:CipherData><enc:CipherReference URI="OEBPS/s1.xhtml"/></enc:CipherData></enc:EncryptedData>
        </encryption>
        """.utf8)))
        do {
            try await run(c, StoredZip.make(files), .epub)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? BookImportError, .copyProtected)
        }
        XCTAssertNotEqual(store.index[DownloadKey(c)]?.state, .complete)
        XCTAssertNil(store.offlineBook(DownloadKey(c)))
    }

    func testEPUBDownloadCompletesAndReadsOffline() async throws {
        let c = chapter(1)
        try await run(c, SampleBookFile.epub(title: "Alice's Adventures in Wonderland"), .epub)
        let key = DownloadKey(c)
        XCTAssertEqual(store.index[key]?.state, .complete)
        XCTAssertGreaterThan(store.index[key]?.bytes ?? 0, 0)
        XCTAssertEqual(store.manifest(key)?.book, DownloadedBookFile(file: "book.epub", kind: "epub", folder: "book"))
        let folder = store.chapterDirectory(key)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent("book.epub").path))

        let book = try XCTUnwrap(store.offlineBook(key))
        let manifest = book.manifest(title: "Part 1")
        XCTAssertEqual(manifest.title, "Alice's Adventures in Wonderland")
        XCTAssertEqual(manifest.sectionCount, 2)
        XCTAssertEqual(manifest.toc.map(\.title), ["Down the Rabbit-Hole", "The Pool of Tears"])
        XCTAssertNil(store.offlinePages(key), "A text EPUB doesn't read as pages")
    }

    func testTextDownload() async throws {
        let c = chapter(2, format: .text)
        try await run(c, Data("CHAPTER IV. THE RABBIT SENDS IN A LITTLE BILL\n\nIt was the White Rabbit.".utf8), .text)
        let book = try XCTUnwrap(store.offlineBook(DownloadKey(c)))
        XCTAssertEqual(book.manifest(title: "Part 2").sectionCount, 1)
        XCTAssertEqual(book.manifest(title: "Part 2").title, "Part 2")
        XCTAssertNoThrow(try book.section(0))
        XCTAssertThrowsError(try book.section(1))
    }

    /// A login page or a damaged EPUB never counts as downloaded.
    func testFileThatIsNotABookIsNotComplete() async {
        let c = chapter(3)
        do {
            try await run(c, Data("<html>Please sign in</html>".utf8), .epub)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? DownloadError, .bookDidNotParse)
        }
        XCTAssertNotEqual(store.index[DownloadKey(c)]?.state, .complete)
        XCTAssertNil(store.offlineBook(DownloadKey(c)))
        // An empty text file either.
        let t = chapter(4, format: .text)
        do { try await run(t, Data("   \n".utf8), .text); XCTFail("should fail") } catch {
            XCTAssertEqual(error as? DownloadError, .bookDidNotParse)
        }
    }

    /// A picture-book EPUB reads as pages from its unpacked folder.
    func testPictureEPUBReadsAsPages() async throws {
        let c = chapter(5)
        try await run(c, loadFixtureData("book-pictures", ext: "epub"), .epub)
        let pages = try XCTUnwrap(store.offlinePages(DownloadKey(c)))
        XCTAssertFalse(pages.isEmpty)
        XCTAssertTrue(pages.allSatisfy(\.url.isFileURL))
        XCTAssertEqual(pages.map(\.index), Array(0..<pages.count))
    }

    /// A damaged list of downloads finds a book again too; one whose files
    /// don't open is fetched again.
    func testBooksOutliveADamagedIndex() async throws {
        let c = chapter(9), broken = chapter(10)
        for each in [c, broken] { try await run(each, SampleBookFile.epub(title: "Alice"), .epub) }
        try FileManager.default.removeItem(at: store.chapterDirectory(DownloadKey(broken)).appendingPathComponent("book"))
        try Data("not json".utf8).write(to: dir.appendingPathComponent("index.json"))
        let next = DownloadStore(directory: dir, recoveringFor: alice)
        XCTAssertNotNil(next.offlineBook(DownloadKey(c)))
        XCTAssertEqual(next.index[DownloadKey(c)]?.fraction, 1)
        XCTAssertEqual(next.index[DownloadKey(broken)]?.state, .queued)
    }

    func testMissingUnpackedFolderIsNotReadable() async throws {
        let c = chapter(6)
        try await run(c, SampleBookFile.epub(title: "Alice"), .epub)
        try FileManager.default.removeItem(at: store.chapterDirectory(DownloadKey(c)).appendingPathComponent("book"))
        XCTAssertNil(store.offlineBook(DownloadKey(c)))
    }

    func testOfflineBookServerReadsFromTheDevice() async throws {
        let c = chapter(7)
        try await run(c, SampleBookFile.epub(title: "Alice"), .epub)
        let store = self.store!
        let base = RecordingServer(config: ServerConfig(id: serverID, kind: .opds, name: "O", baseURL: URL(string: "http://stub")!))
        let offline = OfflineBookServer(base: base) { store.offlineBook(DownloadKey($0)) }
        let manifest = try await offline.bookManifest(for: c)
        XCTAssertEqual(manifest.sectionCount, 2)
        let section = try await offline.bookSection(1, of: c)
        XCTAssertEqual(section.index, 1)
        // Not downloaded, and the server can't read books itself.
        do { _ = try await offline.bookManifest(for: chapter(8)); XCTFail("should fail") } catch {}
        try await offline.saveProgress(chapter: c, libraryID: nil, page: 1, completed: false)
        XCTAssertEqual(base.saved, ["b7:1"])
    }

    func testDemoServerHandsOutBooksOnlyWhenAsked() async throws {
        let demo = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                       latency: .zero)
        let first = try await demo.seriesDetail("1").chapters[0]
        XCTAssertNil(first.format)
        do { _ = try await demo.bookFile(for: first); XCTFail("no books") } catch {
            XCTAssertEqual(error as? DownloadError, .bookNotOffered)
        }
        demo.servesBooks = true
        let book = try await demo.seriesDetail("1").chapters[0]
        XCTAssertEqual(book.format, .epub)
        let file = try await demo.bookFile(for: book)
        XCTAssertEqual(file.request.url?.absoluteString, "https://demo.invalid/book/1-1.epub")
        XCTAssertEqual(file.fileName, "book.epub")
    }

    /// The download runs outside the client's own requests, which find the address by themselves.
    func testABookDownloadUsesTheAddressInUse() async throws {
        let home = URL(string: "http://books.home:25600")!, away = URL(string: "https://books.example.com")!
        defer { ServerAddressRouter.shared.reset(store: InMemoryKeyValueStore()) }
        func config(_ kind: ServerKind) throws -> ServerConfig {
            let config = ServerConfig(kind: kind, name: "B", baseURL: home, alternateURLs: [away])
            let store = InMemoryKeyValueStore()
            store.set(try JSONEncoder().encode([config.id.uuidString: away.absoluteString]), forKey: ServerAddressRouter.storeKey)
            ServerAddressRouter.shared.reset(store: store)
            return config
        }
        let komga = KomgaClient(config: try config(.komga), apiKey: "k", username: nil, password: nil, transport: MockTransport())
        let fromKomga = try await komga.bookFile(for: chapter(1)).request
        XCTAssertEqual(fromKomga.url?.absoluteString, "https://books.example.com/api/v1/books/b1/file")
        XCTAssertEqual(fromKomga.value(forHTTPHeaderField: "X-API-Key"), "k")

        let stump = StumpClient(config: try config(.stump), apiKey: "k", username: nil, password: nil, transport: MockTransport())
        let fromStump = try await stump.bookFile(for: chapter(3)).request
        XCTAssertEqual(fromStump.url?.absoluteString, "https://books.example.com/api/v2/media/b3/file")
        XCTAssertEqual(fromStump.value(forHTTPHeaderField: "Authorization"), "Bearer k")

        let opds = OPDSClient(config: try config(.opds), username: "reader", password: "pw", transport: MockTransport())
        let link = OPDSLink(href: home.appendingPathComponent("get/7.epub"), rel: "http://opds-spec.org/acquisition", type: "application/epub+zip")
        var book = chapter(2)
        book.id = OPDSBook(OPDSEntry(id: "7", title: "Alice", links: [link])).chapterID
        let fromOPDS = try await opds.bookFile(for: book).request
        XCTAssertEqual(fromOPDS.url?.absoluteString, "https://books.example.com/get/7.epub")
        XCTAssertNotNil(fromOPDS.value(forHTTPHeaderField: "Authorization"))
    }

    func testStoredZipRoundTrips() throws {
        let zip = StoredZip.make([("a.txt", Data("hello".utf8)), ("dir/b.txt", Data("world".utf8))])
        let archive = try ZipArchive(data: zip)
        XCTAssertEqual(archive.entries.map(\.path), ["a.txt", "dir/b.txt"])
        XCTAssertEqual(try archive.extract(archive.entries[1]), Data("world".utf8))
    }
}
