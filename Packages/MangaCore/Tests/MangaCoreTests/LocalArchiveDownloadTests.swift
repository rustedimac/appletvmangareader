import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Whole-book downloads go to disk through `HTTPTransport.download`, so a
/// book bigger than memory (a 706 MB PDF) still opens, and the wrappers
/// around a server's transport pass that through.
final class LocalArchiveDownloadTests: XCTestCase {
    var cacheDir: URL!

    override func setUp() {
        cacheDir = FileManager.default.temporaryDirectory.appendingPathComponent("download-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheDir)
    }

    func testTextBookIsSavedThroughDownloadNotSend() async throws {
        let transport = DiskTransport(body: Data("Hello".utf8))
        let archives = LocalArchiveCache(directory: cacheDir)
        let text = try await archives.text(for: URLRequest(url: URL(string: "http://books.test/a.txt")!), transport: transport)
        XCTAssertEqual(text, "Hello")
        XCTAssertEqual(transport.downloads, 1)
        XCTAssertEqual(transport.sends, 0)
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: cacheDir.path).filter { $0.hasPrefix(".download-") }
        XCTAssertEqual(leftovers, [], "the downloaded file is moved into the book's folder")
    }

    func testFailedDownloadLeavesNoFileBehind() async throws {
        let transport = DiskTransport(body: Data("nope".utf8), status: 404)
        let archives = LocalArchiveCache(directory: cacheDir)
        do {
            _ = try await archives.text(for: URLRequest(url: URL(string: "http://books.test/b.txt")!), transport: transport)
            XCTFail("expected notFound")
        } catch MangaError.notFound {}
        let files = (try? FileManager.default.contentsOfDirectory(atPath: cacheDir.path)) ?? []
        XCTAssertEqual(files.filter { $0.hasPrefix(".download-") }, [])
    }

    func testWrappersPassDownloadsThrough() async throws {
        let inner = DiskTransport(body: Data("x".utf8))
        let file = cacheDir.appendingPathComponent("f")
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        let request = URLRequest(url: URL(string: "http://books.test/c.txt")!)
        _ = try await AnswerReportingTransport(inner: inner, onAnswer: {}).download(request, to: file)
        let config = ServerConfig(kind: .opds, name: "OPDS", baseURL: URL(string: "http://books.test")!)
        _ = try await FailoverTransport(inner: inner, config: config).download(request, to: file)
        _ = try await PasswordAuthTransport(inner: inner, auth: PasswordAuth(username: "u", password: "p"), origins: [URL(string: "http://books.test")!])
            .download(request, to: file)
        XCTAssertEqual(inner.downloads, 3)
        XCTAssertEqual(inner.sends, 0)
        XCTAssertEqual(try Data(contentsOf: file), Data("x".utf8))
    }
}

/// Answers `download` by writing `body` to the file, and counts both calls.
private final class DiskTransport: HTTPTransport, @unchecked Sendable {
    let body: Data
    let status: Int
    private let lock = NSLock()
    private var _sends = 0, _downloads = 0
    var sends: Int { lock.withLock { _sends } }
    var downloads: Int { lock.withLock { _downloads } }

    init(body: Data, status: Int = 200) {
        self.body = body
        self.status = status
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        lock.withLock { _sends += 1 }
        return (body, HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
    }

    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        lock.withLock { _downloads += 1 }
        try body.write(to: file)
        return HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!
    }
}
