import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
#if canImport(ImageIO)
import ImageIO
#endif
@testable import MangaCore

/// Covers for PDF and EPUB books in Folder libraries (`BookCovers`). Every
/// book here is made by the test: code-drawn PDF pages and EPUBs whose
/// "pictures" are short strings, never real books.
final class BookCoverTests: XCTestCase {
    var base: URL!

    override func setUpWithError() throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("book-covers-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: base)
    }

    /// Counts what a cover read from the "share".
    final class ReadLog: @unchecked Sendable {
        private let lock = NSLock()
        private var _bytes = 0
        private var _reads = 0
        var bytes: Int { lock.lock(); defer { lock.unlock() }; return _bytes }
        var reads: Int { lock.lock(); defer { lock.unlock() }; return _reads }
        func add(_ n: Int) { lock.lock(); _bytes += n; _reads += 1; lock.unlock() }
    }

    func reader(_ data: Data, log: ReadLog = ReadLog()) -> BookCovers.Reader {
        { range in
            let slice = data.subdata(in: max(0, range.lowerBound)..<min(data.count, range.upperBound))
            log.add(slice.count)
            return slice
        }
    }

    func zip(_ files: [(String, String)]) async throws -> RangedZip {
        let data = DownloadedBookTests.storedZip(files)
        return try await RangedZip.open(size: data.count, read: reader(data))
    }

    static let container = """
    <?xml version="1.0"?>
    <container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
      <rootfiles><rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/></rootfiles>
    </container>
    """

    static func opf(manifest: String, spine: String, metadata: String = "") -> String {
        """
        <?xml version="1.0" encoding="UTF-8"?>
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0" unique-identifier="id">
          <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>Test Book</dc:title>\(metadata)</metadata>
          <manifest>\(manifest)</manifest>
          <spine>\(spine)</spine>
        </package>
        """
    }

    // MARK: EPUB

    func testEPUB3CoverImageProperty() async throws {
        let z = try await zip([
            ("mimetype", "application/epub+zip"),
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: """
                <item id="p1" href="text/p1.xhtml" media-type="application/xhtml+xml"/>
                <item id="a" href="images/a.png" media-type="image/png"/>
                <item id="c" href="images/front%20art.jpg" media-type="image/jpeg" properties="cover-image"/>
                """, spine: #"<itemref idref="p1"/>"#)),
            ("OEBPS/text/p1.xhtml", #"<html><body><img src="../images/a.png"/></body></html>"#),
            ("OEBPS/images/a.png", "picture a"),
            ("OEBPS/images/front art.jpg", "the cover"),
        ])
        let path = try await BookCovers.epubCoverPath(z)
        XCTAssertEqual(path, "OEBPS/images/front art.jpg", "percent escapes are undone")
        let cover = try await BookCovers.epubCover(z)
        XCTAssertEqual(cover, Data("the cover".utf8))
    }

    func testEPUB2MetaCover() async throws {
        let z = try await zip([
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: """
                <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
                <item id="img1" href="pic1.jpg" media-type="image/jpeg"/>
                <item id="front" href="art/f.jpg" media-type="image/jpeg"/>
                """, spine: #"<itemref idref="p1"/>"#, metadata: #"<meta name="cover" content="front"/>"#)),
            ("OEBPS/p1.xhtml", "<html><body><p>Hello</p></body></html>"),
            ("OEBPS/pic1.jpg", "first"),
            ("OEBPS/art/f.jpg", "front"),
        ])
        let path = try await BookCovers.epubCoverPath(z)
        XCTAssertEqual(path, "OEBPS/art/f.jpg")
    }

    func testEPUBItemNamedCover() async throws {
        let z = try await zip([
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: """
                <item id="p1" href="p1.xhtml" media-type="application/xhtml+xml"/>
                <item id="i1" href="a.jpg" media-type="image/jpeg"/>
                <item id="i2" href="Cover.jpg" media-type="image/jpeg"/>
                """, spine: #"<itemref idref="p1"/>"#)),
            ("OEBPS/p1.xhtml", "<html/>"),
            ("OEBPS/a.jpg", "a"),
            ("OEBPS/Cover.jpg", "c"),
        ])
        let path = try await BookCovers.epubCoverPath(z)
        XCTAssertEqual(path, "OEBPS/Cover.jpg")
    }

    func testEPUBFirstPicturePagesFirstPictureThenAnyPicture() async throws {
        // No cover named anywhere: the picture on the first page (an SVG
        // wrapper, as many EPUBs do it), not the first in the manifest.
        let svgPage = """
        <html xmlns="http://www.w3.org/1999/xhtml"><body>
        <svg xmlns:xlink="http://www.w3.org/1999/xlink"><image width="600" height="800" xlink:href="../img/p001.png"/></svg>
        </body></html>
        """
        let z = try await zip([
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: """
                <item id="i0" href="img/logo.png" media-type="image/png"/>
                <item id="i1" href="img/p001.png" media-type="image/png"/>
                <item id="t1" href="text/t1.xhtml" media-type="application/xhtml+xml"/>
                """, spine: #"<itemref idref="t1"/>"#)),
            ("OEBPS/text/t1.xhtml", svgPage),
            ("OEBPS/img/logo.png", "logo"),
            ("OEBPS/img/p001.png", "page one"),
        ])
        let path = try await BookCovers.epubCoverPath(z)
        XCTAssertEqual(path, "OEBPS/img/p001.png")

        // A page with no pictures: the first picture in the manifest.
        let plain = try await zip([
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: """
                <item id="t1" href="t1.xhtml" media-type="application/xhtml+xml"/>
                <item id="s" href="map.svg" media-type="image/svg+xml"/>
                <item id="i1" href="z.png" media-type="image/png"/>
                """, spine: #"<itemref idref="t1"/>"#)),
            ("OEBPS/t1.xhtml", "<html><body>Text only</body></html>"),
            ("OEBPS/map.svg", "<svg/>"),
            ("OEBPS/z.png", "z"),
        ])
        let plainPath = try await BookCovers.epubCoverPath(plain)
        XCTAssertEqual(plainPath, "OEBPS/z.png", "SVG isn't a cover")
    }

    func testEPUBWithoutPackageUsesFirstPictureAndNoPicturesIsNil() async throws {
        let broken = try await zip([("images/b.jpg", "b"), ("images/a.jpg", "a")])
        let path = try await BookCovers.epubCoverPath(broken)
        XCTAssertEqual(path, "images/a.jpg")

        let textOnly = try await zip([
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: #"<item id="t" href="t.xhtml" media-type="application/xhtml+xml"/>"#,
                                           spine: #"<itemref idref="t"/>"#)),
            ("OEBPS/t.xhtml", "<html/>"),
        ])
        let none = try await BookCovers.epubCover(textOnly)
        XCTAssertNil(none)
    }

    func testResolvePaths() {
        XCTAssertEqual(BookCovers.resolve("../img/a.png#x", base: "OEBPS/text"), "OEBPS/img/a.png")
        XCTAssertEqual(BookCovers.resolve("./a.png", base: ""), "a.png")
        XCTAssertEqual(BookCovers.resolve("/root/a.png", base: "OEBPS"), "root/a.png")
        XCTAssertEqual(BookCovers.resolve("a%20b.png", base: "x"), "x/a b.png")
    }

    // MARK: PDF

    #if canImport(CoreGraphics) && canImport(ImageIO)
    /// A code-drawn PDF: page 1 is solid red; with `noisePages`, every
    /// later page carries a 512×512 picture of random bytes (about 1 MB
    /// each, since noise doesn't compress), standing in for scanned pages.
    /// With `noiseFirst` there's no red page before them.
    static func drawnPDF(noisePages: Int = 0, noiseFirst: Bool = false, password: String? = nil) -> Data {
        let data = NSMutableData()
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        var info: [CFString: Any] = [:]
        if let password {
            info[kCGPDFContextUserPassword] = password
            info[kCGPDFContextOwnerPassword] = password
        }
        let consumer = CGDataConsumer(data: data as CFMutableData)!
        let ctx = CGContext(consumer: consumer, mediaBox: &box, info as CFDictionary)!
        if !noiseFirst {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(red: 0.9, green: 0.1, blue: 0.1, alpha: 1)
            ctx.fill(box)
            ctx.endPDFPage()
        }
        var rng = SystemRandomNumberGenerator()
        for _ in 0..<noisePages {
            let side = 512
            var bytes = [UInt8](repeating: 0, count: side * side * 4)
            for i in bytes.indices { bytes[i] = UInt8.random(in: 0...255, using: &rng) }
            let provider = CGDataProvider(data: Data(bytes) as CFData)!
            let image = CGImage(width: side, height: side, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: side * 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
            ctx.beginPDFPage(nil)
            ctx.draw(image, in: box)
            ctx.endPDFPage()
        }
        ctx.closePDF()
        return data as Data
    }

    /// Size and centre colour (0-255 RGB) of an encoded picture, plus the
    /// colour 5 pixels in from its bottom-left corner.
    static func decode(_ data: Data) throws -> (width: Int, height: Int, rgb: [Int], corner: [Int]) {
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let w = image.width, h = image.height
        func pixel(_ x: Int, _ y: Int) throws -> [Int] {
            var pixel = [UInt8](repeating: 0, count: 4)
            let ctx = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            ctx.draw(image, in: CGRect(x: -x, y: -y, width: w, height: h))
            return [Int(pixel[0]), Int(pixel[1]), Int(pixel[2])]
        }
        return (w, h, try pixel(w / 2, h / 2), try pixel(5, 5))
    }

    func testPDFCoverIsPageOneDrawn() async throws {
        let pdf = Self.drawnPDF()
        let cover = try await BookCovers.pdfCover(size: pdf.count, read: reader(pdf))
        let decoded = try Self.decode(try XCTUnwrap(cover))
        XCTAssertEqual(decoded.height, Int(BookCovers.pdfCoverLongSide))
        XCTAssertEqual(Double(decoded.width), 667, accuracy: 1, "the page's 2:3 shape")
        XCTAssertGreaterThan(decoded.rgb[0], 200)
        XCTAssertLessThan(decoded.rgb[1], 60)
        XCTAssertLessThan(decoded.rgb[2], 60)
        // The 200×300-point page is enlarged to fill the picture, not
        // drawn at its own size in the middle of a white one.
        XCTAssertGreaterThan(decoded.corner[0], 200, "page reaches the corner")
        XCTAssertLessThan(decoded.corner[1], 60, "page reaches the corner")
    }

    func testPDFCoverReadsOnlyWhatPageOneNeeds() async throws {
        let pdf = Self.drawnPDF(noisePages: 12)
        XCTAssertGreaterThan(pdf.count, 8_000_000, "the noise pages make a big file")
        let log = ReadLog()
        let cover = try await BookCovers.pdfCover(size: pdf.count, read: reader(pdf, log: log))
        XCTAssertNotNil(cover)
        XCTAssertLessThan(log.bytes, pdf.count / 4, "only the cross-reference table and page 1, not the scans")
    }

    func testPDFCoverGivesUpPastTheReadLimit() async throws {
        let pdf = Self.drawnPDF(noisePages: 2)
        let data = ShareReader(size: pdf.count, limit: 64 * 1024, read: reader(pdf))
        var buffer = [UInt8](repeating: 0, count: 200_000)
        let copied = buffer.withUnsafeMutableBytes { data.copy(into: $0.baseAddress!, position: 0, count: 200_000) }
        XCTAssertEqual(copied, 0, "a read past the limit comes back empty")
    }

    func testShareReaderCopiesAcrossBlocks() throws {
        let bytes = Data((0..<300_000).map { UInt8($0 % 251) })
        let data = ShareReader(size: bytes.count, limit: 1 << 30, read: reader(bytes))
        var buffer = [UInt8](repeating: 0, count: 140_000)
        let start = ShareReader.blockSize - 10_000
        let copied = buffer.withUnsafeMutableBytes { data.copy(into: $0.baseAddress!, position: start, count: 140_000) }
        XCTAssertEqual(copied, 140_000)
        XCTAssertEqual(Data(buffer), bytes.subdata(in: start..<(start + 140_000)))
        var tail = [UInt8](repeating: 0, count: 100)
        let end = tail.withUnsafeMutableBytes { data.copy(into: $0.baseAddress!, position: bytes.count - 40, count: 100) }
        XCTAssertEqual(end, 40, "stops at the end of the file")
    }

    func testShareReaderStandsASizeNoFileHas() {
        let data = ShareReader(size: .max, limit: 1 << 30) { _ in throw URLError(.badServerResponse) }
        var buffer = [UInt8](repeating: 0, count: 1024)
        let copied = buffer.withUnsafeMutableBytes { data.copy(into: $0.baseAddress!, position: .max - 1024, count: 1024) }
        XCTAssertEqual(copied, 0)
    }

    /// The connection drops while page 1 is read: that's the reason, not
    /// a PDF without a cover.
    func testPDFCoverSaysWhyAReadFailed() async throws {
        do {
            _ = try await BookCovers.pdfCover(size: 200_000) { _ in throw URLError(.networkConnectionLost) }
            XCTFail("drawn from nothing")
        } catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost) }

        // The PDF opens, then the picture on page 1 stops halfway: a blank
        // or cut-off page isn't its cover.
        let pdf = Self.drawnPDF(noisePages: 1, noiseFirst: true)
        let whole = reader(pdf)
        do {
            _ = try await BookCovers.pdfCover(size: pdf.count) { range in
                if range.contains(pdf.count / 2) { throw URLError(.networkConnectionLost) }
                return try await whole(range)
            }
            XCTFail("drawn from half a page")
        } catch { XCTAssertEqual((error as? URLError)?.code, .networkConnectionLost) }
    }

    func testPasswordProtectedPDFHasNoCover() async throws {
        let pdf = Self.drawnPDF(password: "secret")
        let cover = try await BookCovers.pdfCover(size: pdf.count, read: reader(pdf))
        XCTAssertNil(cover)
    }

    // MARK: Folder library

    func testFolderPostersForPDFAndEPUBAreMadeOnceAndKept() async throws {
        let root = base.appendingPathComponent("share")
        func write(_ path: String, _ data: Data) throws {
            let url = root.appendingPathComponent(path)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try data.write(to: url)
        }
        try write("Books/Paper.pdf", Self.drawnPDF())
        try write("Books/Story.epub", DownloadedBookTests.storedZip([
            ("META-INF/container.xml", Self.container),
            ("OEBPS/content.opf", Self.opf(manifest: """
                <item id="t" href="t.xhtml" media-type="application/xhtml+xml"/>
                <item id="c" href="c.jpg" media-type="image/jpeg" properties="cover-image"/>
                """, spine: #"<itemref idref="t"/>"#)),
            ("OEBPS/t.xhtml", "<html/>"),
            ("OEBPS/c.jpg", "story cover"),
        ]))
        try write("Books/Series/Vol 1.pdf", Self.drawnPDF())

        let routes = FolderRoutes()
        let store = BookCoverStore(directory: base.appendingPathComponent("covers"), limit: 1 << 20)
        let config = ServerConfig(kind: .folder, name: "Shelf", baseURL: root)
        let client = FolderLibraryClient(config: config, source: LocalFolderSource(root: root),
                                         archives: LocalArchiveCache(directory: base.appendingPathComponent("cache")),
                                         metadataStore: nil, coverStore: store, routes: routes)
        let series = try await client.series(in: MangaCategory(id: "Books", name: "Books"), page: 1, pageSize: 10).items
        XCTAssertEqual(Set(series.map(\.title)), ["Paper", "Story", "Series"])

        for item in series {
            let (data, response) = try await routes.respond(to: URLRequest(url: try XCTUnwrap(item.coverURL)))
            XCTAssertEqual(response.statusCode, 200, item.title)
            if item.title == "Story" {
                XCTAssertEqual(data, Data("story cover".utf8))
            } else {
                XCTAssertGreaterThan(try Self.decode(data).rgb[0], 200, "\(item.title): page 1 drawn")
            }
        }
        store.cache.flush()
        XCTAssertGreaterThan(store.cache.size, 0, "covers are kept on disk")

        // Kept: a second ask (same listing, so same version) is answered
        // from the store, even with the book now unreadable.
        let paper = try XCTUnwrap(series.first { $0.title == "Paper" })
        let pdfURL = root.appendingPathComponent("Books/Paper.pdf")
        let original = try Data(contentsOf: pdfURL)
        let handle = try FileHandle(forWritingTo: pdfURL)
        try handle.write(contentsOf: Data(repeating: 0, count: original.count))
        try handle.close()
        let (again, response) = try await routes.respond(to: URLRequest(url: try XCTUnwrap(paper.coverURL)))
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertGreaterThan(try Self.decode(again).rgb[0], 200)
    }
    #endif
}
