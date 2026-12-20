import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Reading a remote file in pieces (`RangedFile`) and PDFs that open while
/// they download (`RangedPDF`, `LocalArchiveCache.streamingPDFPages`).
final class RangedFileTests: XCTestCase {
    var dir: URL!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("ranged-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    static func bytes(_ count: Int) -> Data { Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ 7) }) }

    func testContentRangeTotal() {
        XCTAssertEqual(RangedFile.contentRangeTotal("bytes 0-131071/207449570"), 207_449_570)
        XCTAssertNil(RangedFile.contentRangeTotal("bytes 0-10/*"))
    }

    func testReadsOnlyThePiecesAskedForThenFillsTheRest() async throws {
        let source = Self.bytes(3 * 1024 * 1024 + 777)
        let server = RangeServer(source)
        let request = URLRequest(url: URL(string: "http://books.test/big.pdf")!)
        guard case .ranged(let file) = try await RangedFile.open(request, transport: server, file: dir.appendingPathComponent("f")) else {
            return XCTFail("expected a ranged file")
        }
        XCTAssertEqual(file.length, Int64(source.count))
        XCTAssertEqual(server.served, RangedFile.blockSize, "only the first block so far")
        // The end of the file, like a PDF's index.
        let tail = try await file.read(offset: Int64(source.count - 100), count: 100)
        XCTAssertEqual(tail, source.suffix(100))
        XCTAssertLessThan(server.served, source.count / 2)
        XCTAssertFalse(file.isComplete)
        let requestsBefore = server.requests
        _ = try await file.read(offset: Int64(source.count - 50), count: 50)
        XCTAssertEqual(server.requests, requestsBefore, "held pieces aren't fetched again")
        try await file.fillAll()
        XCTAssertTrue(file.isComplete)
        XCTAssertEqual(try Data(contentsOf: file.file), source)
    }

    func testConcurrentReadsOfOnePieceShareOneRequest() async throws {
        let source = Self.bytes(2 * 1024 * 1024)
        let server = RangeServer(source, delay: .milliseconds(100))
        let request = URLRequest(url: URL(string: "http://books.test/a.pdf")!)
        guard case .ranged(let file) = try await RangedFile.open(request, transport: server, file: dir.appendingPathComponent("f")) else {
            return XCTFail("expected a ranged file")
        }
        let before = server.requests
        async let a = file.read(offset: 1_500_000, count: 1000)
        async let b = file.read(offset: 1_500_500, count: 1000)
        let (x, y) = try await (a, b)
        XCTAssertEqual(x, source[1_500_000..<1_501_000])
        XCTAssertEqual(y, source[1_500_500..<1_501_500])
        XCTAssertEqual(server.requests - before, 1)
    }

    func testAServerWithoutRangesSendsTheWholeFile() async throws {
        let source = Self.bytes(300_000)
        let server = RangeServer(source, ranges: false)
        let request = URLRequest(url: URL(string: "http://books.test/a.pdf")!)
        guard case .whole(let data) = try await RangedFile.open(request, transport: server, file: dir.appendingPathComponent("f")) else {
            return XCTFail("expected the whole file")
        }
        XCTAssertEqual(data, source)
    }

    #if canImport(CoreGraphics) && canImport(ImageIO)
    func testAPDFOpensFromItsPiecesAndBecomesTheKeptFile() async throws {
        let pdf = loadFixtureData("two-pages", ext: "pdf")
        let server = RangeServer(pdf)
        let archives = LocalArchiveCache(directory: dir)
        let request = URLRequest(url: URL(string: "http://books.test/book.pdf")!)
        let pages = try await archives.streamingPDFPages(for: request, transport: server)
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(pages[0].size, PageSize(width: 600, height: 900))
        XCTAssertNil(pages[1].size, "other sizes come as pages draw")
        let (data, response) = try await URLSessionTransport().send(URLRequest(url: pages[1].url))
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(Array(data.prefix(2)), [0xFF, 0xD8])
        // The rest downloads behind; then it's an ordinary kept PDF.
        let whole = pages[0].url.deletingLastPathComponent().appendingPathComponent("book.pdf")
        for _ in 0..<100 where !FileManager.default.fileExists(atPath: whole.path) {
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertEqual(try Data(contentsOf: whole), pdf)
        let again = try await archives.streamingPDFPages(for: request, transport: server)
        XCTAssertEqual(again.count, 2)
        XCTAssertEqual(again[1].size, PageSize(width: 900, height: 600), "all sizes once it's whole")
    }
    #endif
}

/// Serves `source` with byte ranges (206 + Content-Range), or always whole.
final class RangeServer: HTTPTransport, @unchecked Sendable {
    let source: Data
    let ranges: Bool
    let delay: Duration
    private let lock = NSLock()
    private var _requests = 0
    private var _served = 0
    var requests: Int { lock.withLock { _requests } }
    var served: Int { lock.withLock { _served } }

    init(_ source: Data, ranges: Bool = true, delay: Duration = .zero) {
        self.source = source
        self.ranges = ranges
        self.delay = delay
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        if delay > .zero { try await Task.sleep(for: delay) }
        let url = request.url!
        guard ranges, let header = request.value(forHTTPHeaderField: "Range"), header.hasPrefix("bytes=") else {
            lock.withLock { _requests += 1; _served += source.count }
            return (source, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        let parts = header.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
        // "bytes=-N" is the last N bytes.
        let start = parts[0] ?? max(0, source.count - parts[1]!)
        let end = parts[0] == nil ? source.count - 1 : min(parts[1]!, source.count - 1)
        let body = source[start...end]
        lock.withLock { _requests += 1; _served += body.count }
        let headers = ["Content-Range": "bytes \(start)-\(end)/\(source.count)", "Accept-Ranges": "bytes"]
        return (Data(body), HTTPURLResponse(url: url, statusCode: 206, httpVersion: nil, headerFields: headers)!)
    }
}
