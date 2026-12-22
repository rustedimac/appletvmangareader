import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// The built-in Books library (`BooksLibrary`, `BooksStore`): what a file
/// handed to the app is, where its copy goes, which files are refused, and
/// that the Folder reader shows the result. Books are written by the test
/// (titles invented), plus the public-domain `Fixtures/book-text.epub`.
final class BooksLibraryTests: XCTestCase {
    var base: URL!
    var root: URL!
    var incoming: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("books-\(UUID().uuidString)", isDirectory: true)
        root = base.appendingPathComponent("Books", isDirectory: true)
        incoming = base.appendingPathComponent("Incoming", isDirectory: true)
        try FileManager.default.createDirectory(at: incoming, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: base)
    }

    var store: BooksStore { BooksStore(root: root) }

    /// Writes a file another app would hand over and returns its URL.
    func incomingFile(_ name: String, _ data: Data) throws -> URL {
        let url = incoming.appendingPathComponent(UUID().uuidString, isDirectory: true).appendingPathComponent(name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
        return url
    }

    /// A small EPUB with `metadata` in its package and optional extra
    /// files (encryption.xml, rights.xml).
    func epub(title: String = "Test Book", metadata: String = "", extra: [(path: String, data: Data)] = []) -> Data {
        let container = """
        <?xml version="1.0"?>
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
        <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """
        let opf = """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
        <dc:identifier id="id">urn:uuid:\(UUID().uuidString)</dc:identifier><dc:title>\(title)</dc:title><dc:language>en</dc:language>
        \(metadata)
        </metadata>
        <manifest><item id="t" href="text.xhtml" media-type="application/xhtml+xml"/></manifest>
        <spine><itemref idref="t"/></spine>
        </package>
        """
        let page = "<html xmlns=\"http://www.w3.org/1999/xhtml\"><body><p>Words.</p></body></html>"
        var files: [(path: String, data: Data)] = [
            ("mimetype", Data("application/epub+zip".utf8)),
            ("META-INF/container.xml", Data(container.utf8)),
            ("OEBPS/content.opf", Data(opf.utf8)),
            ("OEBPS/text.xhtml", Data(page.utf8)),
        ]
        files += extra
        return StoredZip.make(files)
    }

    func encryption(_ algorithm: String, _ uri: String) -> (path: String, data: Data) {
        ("META-INF/encryption.xml", Data("""
        <encryption xmlns="urn:oasis:names:tc:opendocument:xmlns:container" xmlns:enc="http://www.w3.org/2001/04/xmlenc#">
        <enc:EncryptedData><enc:EncryptionMethod Algorithm="\(algorithm)"/>
        <enc:CipherData><enc:CipherReference URI="\(uri)"/></enc:CipherData></enc:EncryptedData>
        </encryption>
        """.utf8))
    }

    /// A small comic archive. `pageWidth` changes the bytes, so two archives
    /// with no ComicInfo aren't taken for the same book.
    func cbz(series: String?, pageWidth: Int = 4) -> Data {
        var files: [(path: String, data: Data)] = [("001.png", makePNG(width: pageWidth, height: 6)), ("002.png", makePNG(width: pageWidth, height: 6))]
        if let series {
            files.append(("ComicInfo.xml", Data("<?xml version=\"1.0\"?><ComicInfo><Series>\(series)</Series><Number>1</Number></ComicInfo>".utf8)))
        }
        return StoredZip.make(files)
    }

    func listing(_ folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).filter { !$0.hasPrefix(".") }.sorted()
    }

    // MARK: Where books go

    func testEPUBWithCalibreSeriesGoesInItsSeriesFolder() throws {
        let file = try incomingFile("download (3).epub", epub(title: "The Second Tide", metadata: """
            <meta name="calibre:series" content="Moonlit Harbor"/><meta name="calibre:series_index" content="2.0"/>
            """))
        let result = try store.importBook(at: file)
        XCTAssertTrue(result.isNew)
        XCTAssertEqual(result.book.path, "Moonlit Harbor/Vol. 2 - The Second Tide.epub")
        XCTAssertEqual(result.book.title, "The Second Tide")
        XCTAssertEqual(result.book.series, "Moonlit Harbor")
        XCTAssertEqual(result.book.seriesID, "d:Moonlit Harbor")
        XCTAssertEqual(result.book.chapterID, "f:Moonlit Harbor/Vol. 2 - The Second Tide.epub")
        XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the original stays where it was")
        XCTAssertTrue(FileManager.default.fileExists(atPath: root.appendingPathComponent(result.book.path).path))
    }

    func testEPUB3SeriesCollectionWinsAndASetIsNotASeries() throws {
        let series = try store.importBook(at: incomingFile("a.epub", epub(title: "Lanterns", metadata: """
            <meta property="belongs-to-collection" id="c1">Paper Lanterns</meta>
            <meta refines="#c1" property="collection-type">series</meta>
            <meta refines="#c1" property="group-position">1.5</meta>
            <meta name="calibre:series" content="Something Else"/>
            """)))
        XCTAssertEqual(series.book.path, "Paper Lanterns/Vol. 1.5 - Lanterns.epub")

        let set = try store.importBook(at: incomingFile("b.epub", epub(title: "Boxed", metadata: """
            <meta property="belongs-to-collection" id="s1">Collected Works</meta>
            <meta refines="#s1" property="collection-type">set</meta>
            """)))
        XCTAssertNil(set.book.series)
        XCTAssertEqual(set.book.path, "Boxed.epub", "a set isn't a series, so the book is a series of one")
        XCTAssertEqual(set.book.seriesID, "f:Boxed.epub")
    }

    func testTitleThatAlreadyHasTheNumberIsLeftAlone() throws {
        let result = try store.importBook(at: incomingFile("x.epub", epub(title: "Moonlit Harbor Vol. 3", metadata: """
            <meta name="calibre:series" content="Moonlit Harbor"/><meta name="calibre:series_index" content="3"/>
            """)))
        XCTAssertEqual(result.book.path, "Moonlit Harbor/Moonlit Harbor Vol. 3.epub")
    }

    func testFixtureEPUBWithoutASeriesIsASeriesOfOne() throws {
        let fixture = try XCTUnwrap(Bundle.module.url(forResource: "book-text", withExtension: "epub", subdirectory: "Fixtures"))
        let result = try store.importBook(at: incomingFile("book-text.epub", Data(contentsOf: fixture)))
        XCTAssertEqual(result.book.title, "Alice's Adventures in Wonderland")
        XCTAssertEqual(result.book.path, "Alice's Adventures in Wonderland.epub")
        XCTAssertNil(result.book.series)
    }

    func testComicArchiveGoesInItsComicInfoSeries() throws {
        let tagged = try store.importBook(at: incomingFile("Harbor Comics 01.cbz", cbz(series: "Harbor Comics")))
        XCTAssertEqual(tagged.book.path, "Harbor Comics/Harbor Comics 01.cbz")
        XCTAssertEqual(tagged.book.series, "Harbor Comics")

        let plain = try store.importBook(at: incomingFile("Sketches.zip", cbz(series: nil)))
        XCTAssertEqual(plain.book.path, "Sketches.zip", "no ComicInfo: a series of one, extension kept")

        let renamed = try store.importBook(at: incomingFile("Doodles.bin", cbz(series: nil, pageWidth: 5)))
        XCTAssertEqual(renamed.book.path, "Doodles.cbz", "the contents decide the extension")
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    func testPDFIsASeriesOfOne() throws {
        let result = try store.importBook(at: incomingFile("Field Notes.pdf", makePDF(width: 200, height: 300)))
        XCTAssertEqual(result.book.path, "Field Notes.pdf")
        XCTAssertEqual(result.book.seriesID, "f:Field Notes.pdf")
        XCTAssertEqual(result.book.chapterID, "f:Field Notes.pdf")
    }

    func testPasswordLockedPDFIsRefused() throws {
        let file = try incomingFile("Locked.pdf", BookCoverTests.drawnPDF(password: "secret"))
        XCTAssertThrowsError(try store.importBook(at: file)) { error in
            XCTAssertEqual(error as? BookImportError, .passwordLocked)
        }
        XCTAssertEqual(listing(root), [], "nothing is copied")
    }

    func testSameNameDifferentBookGetsANumber() throws {
        let first = try store.importBook(at: incomingFile("Notes.pdf", makePDF(width: 200, height: 300)))
        let second = try store.importBook(at: incomingFile("Notes.pdf", makePDF(width: 300, height: 200)))
        XCTAssertEqual(first.book.path, "Notes.pdf")
        XCTAssertEqual(second.book.path, "Notes (2).pdf")
    }
    #endif

    // MARK: What's refused

    func testCopyProtectedEPUBIsRefused() throws {
        let file = try incomingFile("Locked.epub", epub(extra: [
            encryption("http://www.w3.org/2001/04/xmlenc#aes256-cbc", "OEBPS/text.xhtml"),
        ]))
        XCTAssertThrowsError(try store.importBook(at: file)) { error in
            XCTAssertEqual(error as? BookImportError, .copyProtected)
            XCTAssertEqual((error as? LocalizedError)?.errorDescription,
                           "This book is copy-protected, so \(AppName.written) can't open it.")
        }
        XCTAssertEqual(listing(root), [])

        let adobe = try incomingFile("Adobe.epub", epub(extra: [("META-INF/rights.xml", Data("<rights/>".utf8))]))
        XCTAssertThrowsError(try store.importBook(at: adobe)) { error in
            XCTAssertEqual(error as? BookImportError, .copyProtected)
        }
    }

    func testObfuscatedFontsAreNotCopyProtection() throws {
        let file = try incomingFile("Fonts.epub", epub(title: "Fonts", extra: [
            encryption(EPUBDetails.fontObfuscation, "OEBPS/font.otf"),
            ("OEBPS/font.otf", Data("font".utf8)),
        ]))
        XCTAssertEqual(try store.importBook(at: file).book.path, "Fonts.epub")
    }

    func testFilesThatAreNotBooksAreRefused() throws {
        let text = try incomingFile("notes.epub", Data("just some text".utf8))
        XCTAssertThrowsError(try store.importBook(at: text)) { error in
            XCTAssertEqual(error as? BookImportError, .notABook)
        }
        let emptyZip = try incomingFile("nothing.cbz", StoredZip.make([("readme.txt", Data("hi".utf8))]))
        XCTAssertThrowsError(try store.importBook(at: emptyZip)) { error in
            XCTAssertEqual(error as? BookImportError, .notABook, "a ZIP with no pages and no EPUB package")
        }
        // A 7z signature with nothing readable after it.
        let sevenZip = try incomingFile("packed.cb7", Data([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C, 0, 4]) + Data(repeating: 0, count: 64))
        XCTAssertThrowsError(try store.importBook(at: sevenZip)) { error in
            XCTAssertEqual(error as? BookImportError, .unreadableArchive)
        }
        XCTAssertEqual(listing(root), [])
    }

    /// The CB7s people have are LZMA2 or LZMA; one with a password or
    /// packed with BZip2 can't be read.
    func testCB7GoesInUnlessItsPagesCannotBeRead() throws {
        for name in ["cb7-lzma2", "cb7-lzma"] {
            let book = try store.importBook(at: incomingFile("\(name).cb7", libarchiveFixture(name))).book
            XCTAssertEqual(book.path, "Test/\(name).cb7", "in its ComicInfo series")
        }
        for name in ["cb7-password", "cb7-password-names", "cb7-bzip2"] {
            let file = try incomingFile("\(name).cb7", libarchiveFixture(name))
            XCTAssertThrowsError(try store.importBook(at: file), name) { error in
                XCTAssertEqual(error as? BookImportError, .unreadableArchive, name)
            }
        }
        XCTAssertEqual(listing(root), ["Test"])
    }

    private func libarchiveFixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: "cb7", subdirectory: "Fixtures/libarchive"))
        return try Data(contentsOf: url)
    }

    // MARK: Twice, deleting, removing

    func testTheSameBookIsNotCopiedTwice() throws {
        let data = epub(title: "Once", metadata: "<meta name=\"calibre:series\" content=\"Only\"/>")
        let first = try store.importBook(at: incomingFile("once.epub", data))
        let again = try store.importBook(at: incomingFile("renamed copy.epub", data))
        XCTAssertFalse(again.isNew)
        XCTAssertEqual(again.book, first.book)
        XCTAssertEqual(listing(root.appendingPathComponent("Only")), ["Once.epub"])
        XCTAssertEqual(store.books().count, 1)
    }

    func testDeletingTheLastBookOfASeriesRemovesItsFolder() throws {
        let meta = "<meta name=\"calibre:series\" content=\"Pair\"/>"
        let one = try store.importBook(at: incomingFile("1.epub", epub(title: "One", metadata: meta)))
        let two = try store.importBook(at: incomingFile("2.epub", epub(title: "Two", metadata: meta)))
        XCTAssertFalse(try store.deleteBook(chapterID: one.book.chapterID), "the series still has a book")
        XCTAssertEqual(listing(root.appendingPathComponent("Pair")), ["Two.epub"])
        XCTAssertTrue(try store.deleteBook(chapterID: two.book.chapterID))
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.appendingPathComponent("Pair").path))
        XCTAssertEqual(store.books(), [])

        let again = try store.importBook(at: incomingFile("1.epub", epub(title: "One", metadata: meta)))
        XCTAssertTrue(again.isNew, "a deleted book can come back")
    }

    func testRemoveAllDeletesTheFolder() throws {
        _ = try store.importBook(at: incomingFile("a.epub", epub(title: "A")))
        try store.removeAll()
        XCTAssertFalse(FileManager.default.fileExists(atPath: root.path))
        XCTAssertEqual(store.books(), [])
    }

    func testNamesTheFolderReaderShows() {
        XCTAssertEqual(BooksStore.safeName(".hidden/part: two", fallback: "Book"), "hidden-part- two")
        XCTAssertEqual(BooksStore.safeName("  \n ", fallback: "Book"), "Book")
        XCTAssertEqual(BooksStore.safeName("@eaDir", fallback: "Series"), "Series")
        XCTAssertEqual(BooksStore.safeName(String(repeating: "a", count: 300), fallback: "Book").count, 120)
    }

    // MARK: The library

    func testFolderReaderShowsBooksAsOneLibrary() async throws {
        let meta = "<meta name=\"calibre:series\" content=\"Moonlit Harbor\"/><meta name=\"calibre:series_index\" content=\"1\"/>"
        let volume = try store.importBook(at: incomingFile("v1.epub", epub(title: "First Light", metadata: meta)))
        let single = try store.importBook(at: incomingFile("Sketches.cbz", cbz(series: nil)))
        let client = FolderLibraryClient(config: BooksLibrary.config, source: LocalFolderSource(root: root),
                                         archives: LocalArchiveCache(directory: base.appendingPathComponent("cache")),
                                         metadataStore: nil, coverStore: nil, routes: FolderRoutes())
        let categories = try await client.categories()
        XCTAssertEqual(categories.map(\.name), ["Books"])
        let series = try await client.series(in: XCTUnwrap(categories.first), page: 1, pageSize: 50).items
        XCTAssertEqual(Set(series.map(\.ref.seriesID)), [volume.book.seriesID, single.book.seriesID])
        let detail = try await client.seriesDetail(volume.book.seriesID)
        XCTAssertEqual(detail.chapters.map(\.id), [volume.book.chapterID])
    }

    func testInstallingBooksAddsItOnce() {
        var state = AppState()
        XCTAssertFalse(state.hasBooksLibrary)
        XCTAssertTrue(state.installBooksLibraryIfNeeded())
        XCTAssertFalse(state.installBooksLibraryIfNeeded())
        let books = state.servers.filter { $0.id == BooksLibrary.serverID }
        XCTAssertEqual(books.map(\.kind), [.folder])
        XCTAssertEqual(books.map(\.name), ["Books"])
    }

    /// Books stays on the device its books were opened on: it doesn't go
    /// to iCloud sync, and a record of it from elsewhere doesn't add it.
    func testBooksStaysOffSync() {
        var state = AppState()
        state.installBooksLibraryIfNeeded()
        state.addServer(ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!))
        let servers = SyncMapper.payloads(from: state).filter { $0.value.kind == .server }
        XCTAssertEqual(servers.count, 1)
        let key = SyncRecord.key(.server, BooksLibrary.serverID.uuidString)
        XCTAssertNil(servers[key])

        let record = SyncRecord(key: key, kind: .server, payload: SyncMapper.encode(BooksLibrary.config),
                                modifiedAt: Date(), deviceID: "t")
        var other = AppState()
        SyncMapper.apply(SyncPatch(records: [record]), to: &other)
        XCTAssertFalse(other.hasBooksLibrary)
    }

    #if !os(iOS)
    /// Apple TV (and the Mac the tests run on) has no Books folder: Books,
    /// should it reach one, says why it's empty.
    func testBooksElsewhereSayWhere() async {
        let source = FolderSources.make(config: BooksLibrary.config, credential: nil, transport: MockTransport())
        XCTAssertNil(LocalFolderAccess.resolve(BooksLibrary.config))
        do {
            _ = try await source.list("")
            XCTFail("expected the reason")
        } catch {
            XCTAssertEqual(error as? FolderError, FolderError(BooksLibrary.elsewhereReason))
        }
    }
    #endif
}
