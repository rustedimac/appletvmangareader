import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// EPUB, PDF and text files read on device (`LocalBookFiles.swift`,
/// `EPUBPackage`, `DownloadedBook`). The EPUB fixtures are stored (not
/// deflated) ZIPs so they unpack on every platform.
final class DownloadedBookTests: XCTestCase {
    var mock: FixtureTransport!
    var cacheDir: URL!
    var archives: LocalArchiveCache!

    override func setUp() {
        mock = FixtureTransport()
        cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("books-\(UUID().uuidString)")
        archives = LocalArchiveCache(directory: cacheDir)
        mock.on("/text.epub", data: loadFixtureData("book-text", ext: "epub"))
        mock.on("/pictures.epub", data: loadFixtureData("book-pictures", ext: "epub"))
        mock.on("/book.pdf", data: loadFixtureData("two-pages", ext: "pdf"))
        mock.on("/notes.txt", data: Data("First part.\n\nSecond part,\nwrapped.\n\n***\n\nThird.".utf8))
        mock.on("/fake.pdf", data: Data("<html>login page</html>".utf8))
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDir)
    }

    func book(_ path: String, _ kind: ContentKind) -> DownloadedBook {
        DownloadedBook(request: URLRequest(url: URL(string: "http://books.test" + path)!), kind: kind,
                       archives: archives, transport: mock)
    }

    func testTextEPUBManifestTOCAndSections() async throws {
        let b = book("/text.epub", .epub)
        let manifest = try await b.manifest(title: "fallback")
        XCTAssertEqual(manifest.title, "The Lamp Keeper")
        XCTAssertEqual(manifest.sectionCount, 2)
        XCTAssertFalse(manifest.isImageOnly)
        // EPUB 3 nav: nested entries, anchors, the landmarks nav ignored.
        XCTAssertEqual(manifest.toc.map(\.title), ["One: The Hill", "Two: The Storm"])
        XCTAssertEqual(manifest.toc.map(\.section), [0, 1])
        XCTAssertEqual(manifest.toc[1].children.map(\.title), ["Night"])
        XCTAssertEqual(manifest.toc[1].children.first?.anchor, "night")

        let first = try await b.section(0)
        let text = first.blocks.map(\.plainText)
        XCTAssertEqual(text.first, "The Hill")
        XCTAssertFalse(text.contains { $0.contains("Head title") }, "the head isn't read as text")
        XCTAssertTrue(text.contains("A keeper climbed the long hill every evening."))
        let image = try XCTUnwrap(first.imageURLs.first)
        XCTAssertTrue(image.isFileURL)
        XCTAssertEqual(image.lastPathComponent, "lamp.png")
        XCTAssertEqual(FileManager.default.contents(atPath: image.path), Data("png lamp".utf8))

        let second = try await b.section(1)
        XCTAssertNotNil(second.blockIndex(forAnchor: "night"))
        // Read once, unpacked once.
        XCTAssertEqual(mock.requested.count, 1)
    }

    func testPictureEPUBReadsAsPages() async throws {
        let b = book("/pictures.epub", .epub)
        let manifest = try await b.manifest(title: "x")
        XCTAssertTrue(manifest.isImageOnly)
        XCTAssertEqual(manifest.toc.map(\.title), ["Page one", "Page two"], "EPUB 2 NCX")
        let pages = try await b.pages()
        XCTAssertEqual(pages.map { $0.url.lastPathComponent }, ["001.jpg", "002.jpg"])
        let (data, _) = try await URLSessionTransport().send(URLRequest(url: pages[1].url))
        XCTAssertEqual(data, Data("jpg 2".utf8))
    }

    func testPlainTextSplitsIntoSections() async throws {
        let b = book("/notes.txt", .text)
        let manifest = try await b.manifest(title: "Notes")
        XCTAssertEqual(manifest.title, "Notes")
        XCTAssertEqual(manifest.sectionCount, 1)
        let section = try await b.section(0)
        XCTAssertEqual(section.blocks.count, 4)
        XCTAssertTrue(section.blocks[1].plainText.hasPrefix("Second part,"))
        XCTAssertEqual(section.blocks[2], .rule)

        let long = (0..<30).map { "Paragraph \($0) " + String(repeating: "x", count: 2_000) }.joined(separator: "\n\n")
        let parts = DownloadedBook.textSections(long, size: 10_000)
        XCTAssertEqual(parts.count, 8, "four paragraphs per part")
        XCTAssertEqual(parts.joined(separator: "\n\n"), long, "nothing lost at the cuts")
    }

    func testNotAPDF() async {
        do {
            _ = try await book("/fake.pdf", .pdf).pages()
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("PDF"), error.localizedDescription)
        }
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    func testPDFPagesAreDrawnOnFirstRead() async throws {
        let pages = try await book("/book.pdf", .pdf).pages()
        XCTAssertEqual(pages.map(\.size), [PageSize(width: 600, height: 900), PageSize(width: 900, height: 600)])
        XCTAssertFalse(FileManager.default.fileExists(atPath: pages[0].url.path), "drawn lazily")
        let (data, response) = try await URLSessionTransport().send(URLRequest(url: pages[0].url))
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        XCTAssertTrue(FileManager.default.fileExists(atPath: pages[0].url.path))
    }
    #endif

    func testUnzipSkipsPathsOutsideTheFolder() throws {
        // A hand-made stored ZIP with "../evil.txt" and "ok/a.txt".
        let zip = Self.storedZip([("../evil.txt", "bad"), ("ok/a.txt", "good"), ("/abs.txt", "bad")])
        let folder = cacheDir.appendingPathComponent("unzip")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try LocalArchiveCache.unzipAll(zip, into: folder)
        XCTAssertEqual(FileManager.default.contents(atPath: folder.appendingPathComponent("ok/a.txt").path), Data("good".utf8))
        XCTAssertFalse(FileManager.default.fileExists(atPath: cacheDir.appendingPathComponent("evil.txt").path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.appendingPathComponent("abs.txt").path))
    }

    /// Whole archives go to disk through `download(_:to:)`, never `send`,
    /// so a big CBZ doesn't sit in memory, and the temporary file is gone
    /// once the pages are unpacked.
    func testArchiveIsDownloadedToDiskNotMemory() async throws {
        let disk = DiskOnlyTransport(body: loadFixtureData("pages-stored", ext: "cbz"))
        let book = DownloadedBook(request: URLRequest(url: URL(string: "http://books.test/big.cbz")!),
                                  kind: .comicArchive, archives: archives, transport: disk)
        let pages = try await book.pages()
        XCTAssertFalse(pages.isEmpty)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pages[0].url.path))
        XCTAssertEqual(disk.files.count, 1)
        XCTAssertFalse(FileManager.default.fileExists(atPath: disk.files[0].path), "the download is removed after unpacking")
    }

    func testBooksAreDownloadedToDiskToo() async throws {
        let disk = DiskOnlyTransport(body: Data("Only part.".utf8))
        let book = DownloadedBook(request: URLRequest(url: URL(string: "http://books.test/a.txt")!),
                                  kind: .text, archives: archives, transport: disk)
        let manifest = try await book.manifest(title: "A")
        XCTAssertEqual(manifest.sectionCount, 1)
    }

    func testTooBigBookIsRefusedAndRemoved() async throws {
        let disk = DiskOnlyTransport(body: Data(), fakeSize: LocalArchiveCache.maxArchiveBytes + 1)
        let book = DownloadedBook(request: URLRequest(url: URL(string: "http://books.test/huge.cbz")!),
                                  kind: .comicArchive, archives: archives, transport: disk)
        do {
            _ = try await book.pages()
            XCTFail("expected too big")
        } catch {
            XCTAssertTrue("\(error)".contains("too big"), "\(error)")
        }
        XCTAssertFalse(FileManager.default.fileExists(atPath: disk.files[0].path))
    }

    /// Wrappers pass `download` through instead of falling back to `send`.
    func testWrappersPassDownloadThrough() async throws {
        let disk = DiskOnlyTransport(body: Data("x".utf8))
        let answered = LockedFlag()
        let wrapped = AnswerReportingTransport(inner: disk, onAnswer: { answered.set() })
        let file = cacheDir.appendingPathComponent("w.bin")
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let response = try await wrapped.download(URLRequest(url: URL(string: "http://books.test/w")!), to: file)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(FileManager.default.contents(atPath: file.path), Data("x".utf8))
        XCTAssertTrue(answered.value)
    }

    func testURLSessionTransportDownloadsFileURLs() async throws {
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let source = cacheDir.appendingPathComponent("src.bin")
        try Data("local".utf8).write(to: source)
        let target = cacheDir.appendingPathComponent("dst.bin")
        let response = try await URLSessionTransport().download(URLRequest(url: source), to: target)
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(FileManager.default.contents(atPath: target.path), Data("local".utf8))
    }

    func testPDFPageURLs() {
        let folder = cacheDir.appendingPathComponent("x")
        let url = LocalPDFRenderer.pageURL(folder: folder, index: 12)
        XCTAssertEqual(url.lastPathComponent, "p0012.jpg")
        XCTAssertNil(LocalPDFRenderer.pageIndex(url), "no PDF in the folder")
        XCTAssertNil(LocalPDFRenderer.renderedPage(at: url))
    }

    /// A minimal stored ZIP (no compression), for path tests.
    static func storedZip(_ files: [(String, String)]) -> Data {
        var out = Data()
        var central = Data()
        func u16(_ data: inout Data, _ values: Int...) {
            for v in values { data.append(contentsOf: [UInt8(v & 0xff), UInt8((v >> 8) & 0xff)]) }
        }
        func u32(_ data: inout Data, _ values: Int...) {
            for v in values { u16(&data, v & 0xffff, (v >> 16) & 0xffff) }
        }
        for (name, text) in files {
            let nameData = Data(name.utf8), body = Data(text.utf8)
            let offset = out.count
            // Local file header.
            u32(&out, 0x04034b50)
            u16(&out, 20, 0, 0, 0, 0)
            u32(&out, 0, body.count, body.count)
            u16(&out, nameData.count, 0)
            out.append(nameData)
            out.append(body)
            // Central directory entry.
            u32(&central, 0x02014b50)
            u16(&central, 20, 20, 0, 0, 0, 0)
            u32(&central, 0, body.count, body.count)
            u16(&central, nameData.count, 0, 0, 0, 0)
            u32(&central, 0, offset)
            central.append(nameData)
        }
        let start = out.count
        out.append(central)
        u32(&out, 0x06054b50)
        u16(&out, 0, 0, files.count, files.count)
        u32(&out, central.count, start)
        u16(&out, 0)
        return out
    }
}

/// Answers only `download(_:to:)`; `send` fails the test. Records where
/// each download went.
final class DiskOnlyTransport: HTTPTransport, @unchecked Sendable {
    let body: Data
    /// When set, the file is made this many bytes long (sparse) instead.
    let fakeSize: Int?
    private let lock = NSLock()
    private var _files: [URL] = []
    var files: [URL] { lock.withLock { _files } }

    init(body: Data, fakeSize: Int? = nil) {
        self.body = body
        self.fakeSize = fakeSize
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        XCTFail("send used for \(request.url?.absoluteString ?? "")")
        throw URLError(.badURL)
    }

    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        lock.withLock { _files.append(file) }
        try body.write(to: file)
        if let fakeSize {
            let handle = try FileHandle(forWritingTo: file)
            try handle.truncate(atOffset: UInt64(fakeSize))
            try handle.close()
        }
        return HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
    }
}

final class LockedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _value = false
    var value: Bool { lock.withLock { _value } }
    func set() { lock.withLock { _value = true } }
}
