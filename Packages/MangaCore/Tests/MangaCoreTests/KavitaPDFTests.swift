import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Kavita PDF chapters: the file is downloaded once and drawn on the
/// device (`KavitaClient.pdfPages(for:)`), never rendered by the server
/// with `extractPdf=true`, which draws every page before answering.
final class KavitaPDFTests: XCTestCase {
    let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    var mock: FixtureTransport!
    var client: KavitaClient!
    var cacheDir: URL!

    override func setUp() {
        mock = FixtureTransport()
        mock.on("/api/Plugin/authenticate",
                data: Data(#"{"username":"john","token":"jwt-1","refreshToken":"r","apiKey":"KEY"}"#.utf8))
        mock.on("/api/Reader/pdf", data: loadFixtureData("two-pages", ext: "pdf"))
        cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("kavita-pdf-\(UUID().uuidString)")
        client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        client.archives = LocalArchiveCache(directory: cacheDir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDir)
    }

    func chapter(_ format: ContentFormat?) -> Chapter {
        Chapter(id: "77", seriesRef: SeriesRef(serverID: config.id, seriesID: "5"), title: "Volume 1",
                number: 1, pageCount: 2, format: format)
    }

    func testPDFChapterDownloadsTheFileInsteadOfServerRenderedPages() async throws {
        do {
            _ = try await client.pages(for: chapter(.pdf))
        } catch {
            // Linux can't read PDFs; the request is what matters here.
            #if canImport(CoreGraphics)
            throw error
            #endif
        }
        let urls = mock.requested.map(\.absoluteString)
        XCTAssertFalse(urls.contains { $0.contains("extractPdf") }, "\(urls)")
        XCTAssertFalse(urls.contains { $0.contains("file-dimensions") }, "\(urls)")
        let pdf = try XCTUnwrap(mock.requests.last { $0.url?.path == "/api/Reader/pdf" })
        let query = URLComponents(url: pdf.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []
        XCTAssertEqual(query.first { $0.name == "chapterId" }?.value, "77")
        // api/Reader/pdf isn't anonymous like the image endpoint: it goes
        // through withAuth (key header; a JWT after a 401).
        XCTAssertEqual(pdf.value(forHTTPHeaderField: "x-api-key"), "KEY")
        XCTAssertEqual(query.first { $0.name == "apiKey" }?.value, "KEY")
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    func testPDFChapterPagesAreDrawnOnTheDeviceAndKept() async throws {
        let pages = try await client.pages(for: chapter(.pdf))
        XCTAssertEqual(pages.map(\.size), [PageSize(width: 600, height: 900), PageSize(width: 900, height: 600)])
        XCTAssertTrue(pages.allSatisfy { $0.url.isFileURL })
        let (data, response) = try await URLSessionTransport().send(URLRequest(url: pages[1].url))
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        // Opening it again uses the kept file: no second download.
        let before = mock.requested.filter { $0.path == "/api/Reader/pdf" }.count
        _ = try await client.pages(for: chapter(.pdf))
        XCTAssertEqual(mock.requested.filter { $0.path == "/api/Reader/pdf" }.count, before)
    }

    /// John 2026-12-05: "Page 5 didn't load. The server doesn't have this
    /// page." The image pipeline reads file URLs itself (offline downloads,
    /// #155) and never reached `LocalPDFRenderer`, so every PDF page not
    /// drawn yet failed as a missing file. The reader's own path must draw it.
    func testImagePipelineDrawsPDFPagesNotDrawnYet() async throws {
        let pages = try await client.pages(for: chapter(.pdf))
        XCTAssertFalse(FileManager.default.fileExists(atPath: pages[1].url.path), "not drawn yet")
        let pipeline = ImagePipeline(transport: mock, diskDirectory: nil, watchesMemoryPressure: false)
        let image = try await pipeline.load(pages[1].url, server: ImageStubServer(), targetSize: nil, scaling: .fit)
        XCTAssertGreaterThan(image.pixelSize.width, image.pixelSize.height, "page 2 is the wide one")
        let first = try await pipeline.load(pages[0].url, server: ImageStubServer(), targetSize: nil, scaling: .fit)
        XCTAssertLessThan(first.pixelSize.width, first.pixelSize.height)
        XCTAssertTrue(FileManager.default.fileExists(atPath: pages[1].url.path), "kept once drawn")
    }

    func testAFileThatIsNotAPDFPageIsStillReportedMissing() async throws {
        let missing = cacheDir.appendingPathComponent("nothing-here/p0004.jpg")
        let pipeline = ImagePipeline(transport: mock, diskDirectory: nil, watchesMemoryPressure: false)
        do {
            _ = try await pipeline.load(missing, server: ImageStubServer(), targetSize: nil, scaling: .fit)
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(error as? MangaError, .notFound)
        }
    }
    #endif

    func testOtherChaptersStillUseKavitaPageImages() async throws {
        mock.on("/api/Reader/file-dimensions", data: Data("[]".utf8))
        let pages = try await client.pages(for: chapter(nil))
        XCTAssertEqual(pages.count, 2)
        XCTAssertTrue(pages[0].url.absoluteString.contains("api/Reader/image"))
        XCTAssertFalse(mock.requested.contains { $0.path == "/api/Reader/pdf" })
    }
}

final class DownloadProgressTests: XCTestCase {
    var cacheDir: URL!

    override func setUp() {
        cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("progress-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDir)
    }

    func testStatusLabelAndFraction() {
        let status = DownloadStatus(received: 34_500_000, expected: 120_000_000)
        XCTAssertEqual(status.label, "34 of 120 MB")
        XCTAssertEqual(status.fraction ?? 0, 0.2875, accuracy: 0.0001)
        XCTAssertTrue(status.isWorthShowing)
        XCTAssertEqual(DownloadStatus(received: 2_340_000, expected: nil).label, "2.3 MB")
        XCTAssertNil(DownloadStatus(received: 2_340_000, expected: nil).fraction)
        XCTAssertEqual(DownloadStatus(received: 900_000, expected: 4_000_000).label, "0.9 of 4.0 MB")
        // A page list's JSON never gets a bar.
        XCTAssertFalse(DownloadStatus(received: 3_000, expected: 3_000).isWorthShowing)
    }

    func testEveryReaderWaitingForTheSameFileHearsItsProgress() async throws {
        let transport = ReportingTransport()
        let archives = LocalArchiveCache(directory: cacheDir)
        let request = URLRequest(url: URL(string: "http://books.test/notes.txt")!)
        let first = Collected(), second = Collected()
        async let a: String = DownloadProgress.$current.withValue(DownloadProgress { first.add($0, $1) }) {
            try await archives.text(for: request, transport: transport)
        }
        try await Task.sleep(for: .milliseconds(100))
        async let b: String = DownloadProgress.$current.withValue(DownloadProgress { second.add($0, $1) }) {
            try await archives.text(for: request, transport: transport)
        }
        let (textA, textB) = try await (a, b)
        XCTAssertEqual(textA, "Hello")
        XCTAssertEqual(textB, "Hello")
        XCTAssertEqual(transport.sends, 1, "one download for both")
        XCTAssertEqual(first.values.last?.0, 10)
        XCTAssertEqual(second.values.last?.0, 10)
        XCTAssertEqual(first.values.first?.0, 5)
    }

    func testClosingTheOnlyReaderStopsTheDownloadAfterTheGrace() async throws {
        let transport = ReportingTransport(hang: true)
        let archives = LocalArchiveCache(directory: cacheDir, abandonGrace: .milliseconds(200))
        let request = URLRequest(url: URL(string: "http://books.test/big.txt")!)
        let reader = Task { try await archives.text(for: request, transport: transport) }
        try await Task.sleep(for: .milliseconds(100))
        let closed = Date()
        reader.cancel()
        _ = try? await reader.value
        XCTAssertLessThan(Date().timeIntervalSince(closed), 0.15, "the reader doesn't wait for the download to stop")
        XCTAssertFalse(transport.wasCancelled, "kept for a retry at first")
        for _ in 0..<100 where !transport.wasCancelled { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(transport.wasCancelled)
    }

    func testARetryWithinTheGracePicksUpTheSameDownload() async throws {
        let transport = ReportingTransport()
        let archives = LocalArchiveCache(directory: cacheDir, abandonGrace: .seconds(5))
        let request = URLRequest(url: URL(string: "http://books.test/notes.txt")!)
        // A first attempt that times out (RetryPolicy cancels it)...
        let first = Task { try await archives.text(for: request, transport: transport) }
        try await Task.sleep(for: .milliseconds(100))
        first.cancel()
        _ = try? await first.value
        // ...and the retry a moment later.
        let collected = Collected()
        let text = try await DownloadProgress.$current.withValue(DownloadProgress { collected.add($0, $1) }) {
            try await archives.text(for: request, transport: transport)
        }
        XCTAssertEqual(text, "Hello")
        XCTAssertEqual(transport.sends, 1)
        XCTAssertFalse(transport.wasCancelled)
        XCTAssertEqual(collected.values.first?.0, 5, "joins with the progress so far")
    }
}

/// Reports 5 of 10 bytes, waits, then 10 of 10, like `URLSessionTransport`
/// does for `DownloadProgress.current`. `hang` waits until cancelled.
private final class ReportingTransport: HTTPTransport, @unchecked Sendable {
    let hang: Bool
    private let lock = NSLock()
    private var _sends = 0
    private var _cancelled = false
    var sends: Int { lock.withLock { _sends } }
    var wasCancelled: Bool { lock.withLock { _cancelled } }

    init(hang: Bool = false) { self.hang = hang }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { _sends += 1 }
        DownloadProgress.current?.report(received: 5, expected: 10)
        do {
            try await Task.sleep(for: .milliseconds(hang ? 30_000 : 400))
        } catch {
            lock.withLock { _cancelled = true }
            throw error
        }
        DownloadProgress.current?.report(received: 10, expected: 10)
        return (Data("Hello".utf8), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

private final class Collected: @unchecked Sendable {
    private let lock = NSLock()
    private var _values: [(Int64, Int64?)] = []
    var values: [(Int64, Int64?)] { lock.withLock { _values } }
    func add(_ received: Int64, _ expected: Int64?) { lock.withLock { _values.append((received, expected)) } }
}
