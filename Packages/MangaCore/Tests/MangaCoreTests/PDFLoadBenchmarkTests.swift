import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

#if canImport(CoreGraphics) && canImport(ImageIO)
/// Compares the ways a PDF can reach the reader, on real servers and real
/// PDFs (plan/pdf-loading.md). Skipped unless a server is set:
///
///     PDF_BENCH_KAVITA_URL=http://localhost:5005 PDF_BENCH_KAVITA_KEY=… \
///     PDF_BENCH_KOMGA_URL=http://localhost:25600 PDF_BENCH_KOMGA_USER=… PDF_BENCH_KOMGA_PASSWORD=… \
///     PDF_BENCH_LIBRARY="PDF Bench" PDF_BENCH_OUT=/tmp/pdf-bench.md PDF_BENCH_LIMIT=12 \
///     swift test --filter PDFLoadBenchmarkTests
///
/// `tools/test-servers/pdf_bench.py` puts a folder of PDFs on the test
/// servers and runs this. Never commit the PDFs or the results' titles if
/// they're commercial books.
///
/// For every PDF chapter (smallest first, up to `PDF_BENCH_LIMIT`):
/// - **Kavita page images** (`extractPdf=true`, the old path): Kavita's
///   cache is cleared first (admin key), so it draws every page again.
/// - **Whole download** (`LocalArchiveCache.pdfPages`): what OPDS, Calibre
///   and folders do, and Kavita without byte ranges.
/// - **Read while downloading** (`streamingPDFPages`, #248's Kavita path).
/// - **Komga page images**: Komga draws each page when asked.
///
/// Columns: page list (the reader can lay out), first page (list + page 1
/// drawn or fetched), turn (page 2), jump (middle page), whole file on the
/// device, and bytes fetched by the first page.
final class PDFLoadBenchmarkTests: XCTestCase {
    struct Row {
        var book: String
        var pages: Int
        var megabytes: Double?
        var path: String
        var list: Double
        var first: Double
        var turn: Double
        var jump: Double
        var ready: Double?
        var firstBytes: Int64
    }

    var rows: [Row] = []
    var cacheRoot: URL!

    override func setUp() {
        cacheRoot = FileManager.default.temporaryDirectory.appendingPathComponent("pdf-bench-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: cacheRoot)
    }

    var env: [String: String] { ProcessInfo.processInfo.environment }
    var limit: Int { Int(env["PDF_BENCH_LIMIT"] ?? "") ?? 12 }

    func testCompareLoadingPaths() async throws {
        var ran = false
        if let address = env["PDF_BENCH_KAVITA_URL"], let url = URL(string: address), let key = env["PDF_BENCH_KAVITA_KEY"] {
            try await benchKavita(url: url, key: key)
            ran = true
        }
        if let address = env["PDF_BENCH_KOMGA_URL"], let url = URL(string: address) {
            try await benchKomga(url: url, user: env["PDF_BENCH_KOMGA_USER"], password: env["PDF_BENCH_KOMGA_PASSWORD"])
            ran = true
        }
        guard ran else { throw XCTSkip("Set PDF_BENCH_KAVITA_URL/KEY and/or PDF_BENCH_KOMGA_URL to run the PDF benchmark") }
        let table = Self.table(rows)
        print(table)
        if let out = env["PDF_BENCH_OUT"] { try table.write(toFile: out, atomically: true, encoding: .utf8) }
    }

    // MARK: Kavita

    func benchKavita(url: URL, key: String) async throws {
        let config = ServerConfig(kind: .kavita, name: "Bench Kavita", baseURL: url)
        let lister = KavitaClient(config: config, apiKey: key, transport: URLSessionTransport())
        for chapter in try await pdfChapters(lister).prefix(limit) {
            let name = chapter.title
            // Old path: Kavita draws every page first.
            try await clearKavitaCache(lister)
            var old = chapter
            old.format = nil
            let counter = CountingTransport()
            let oldClient = KavitaClient(config: config, apiKey: key, transport: counter)
            await record(name, "Kavita page images (old)") { try await self.measure(book: name, path: "Kavita page images (old)", counter: counter,
                                          list: { try await oldClient.pages(for: old) },
                                          fetch: { try await counter.send(oldClient.imageRequest($0.url)) },
                                          ready: nil) }
            // Whole download, then drawn on the device.
            try await clearKavitaCache(lister)
            let wholeCounter = CountingTransport()
            let wholeClient = KavitaClient(config: config, apiKey: key, transport: wholeCounter)
            let wholeCache = LocalArchiveCache(directory: cacheRoot.appendingPathComponent(UUID().uuidString))
            var size: Int64 = 0
            await record(name, "Whole download") { try await self.measure(book: name, path: "Whole download", counter: wholeCounter,
                                          list: {
                                              let pages = try await wholeClient.withAuth { client in
                                                  try await wholeCache.pdfPages(for: try wholeClient.pdfDownloadRequest(chapter, client: client),
                                                                                transport: wholeCounter)
                                              }
                                              size = wholeCounter.bytes
                                              return pages
                                          },
                                          fetch: { try await URLSessionTransport().send(URLRequest(url: $0.url)) },
                                          ready: nil) }
            rows[rows.count - 1].ready = rows[rows.count - 1].list
            // Read while downloading (#248).
            try await clearKavitaCache(lister)
            let rangedCounter = CountingTransport()
            let rangedClient = KavitaClient(config: config, apiKey: key, transport: rangedCounter)
            rangedClient.archives = LocalArchiveCache(directory: cacheRoot.appendingPathComponent(UUID().uuidString))
            var folder: URL?
            await record(name, "Read while downloading") { try await self.measure(book: name, path: "Read while downloading", counter: rangedCounter,
                                          list: {
                                              let pages = try await rangedClient.pages(for: chapter)
                                              folder = pages.first?.url.deletingLastPathComponent()
                                              return pages
                                          },
                                          fetch: { try await URLSessionTransport().send(URLRequest(url: $0.url)) },
                                          ready: {
                                              guard let folder else { return }
                                              let whole = folder.appendingPathComponent(LocalPDFRenderer.fileName)
                                              let deadline = Date().addingTimeInterval(600)
                                              while !FileManager.default.fileExists(atPath: whole.path) {
                                                  if Date() > deadline { throw MangaError.decoding("book.pdf never appeared (10 min)") }
                                                  try await Task.sleep(for: .milliseconds(50))
                                              }
                                          }) }
            let fileBytes = size > 0 ? size : rangedCounter.bytes  // the whole download can refuse a big file
            for i in rows.indices.suffix(3) { rows[i].megabytes = Double(fileBytes) / 1_000_000 }
        }
        try await clearKavitaCache(lister)
    }

    func clearKavitaCache(_ client: KavitaClient) async throws {
        struct Empty: Encodable {}
        try? await client.withAuth { try await $0.postIgnoringResponse("api/Server/clear-cache", body: Empty()) }
    }

    // MARK: Komga

    func benchKomga(url: URL, user: String?, password: String?) async throws {
        let config = ServerConfig(kind: .komga, name: "Bench Komga", baseURL: url)
        let counter = CountingTransport()
        let client = KomgaClient(config: config, apiKey: nil, username: user, password: password, transport: counter)
        for chapter in try await pdfChapters(client).prefix(limit) {
            await record(chapter.title, "Komga page images") { try await self.measure(book: chapter.title, path: "Komga page images", counter: counter,
                                          list: { try await client.pages(for: chapter) },
                                          fetch: { try await counter.send(client.imageRequest($0.url)) },
                                          ready: nil) }
        }
    }

    // MARK: Measuring

    /// PDF chapters on `server`, smallest page count first.
    func pdfChapters(_ server: MangaServer) async throws -> [Chapter] {
        var found: [Chapter] = []
        let only = env["PDF_BENCH_LIBRARY"]
        for category in try await server.categories() where only == nil || category.name == only {
            var page = 1
            while true {
                let list = try await server.series(in: category, page: page, pageSize: 100)
                for series in list.items {
                    let detail = try await server.seriesDetail(series.ref.seriesID)
                    found += detail.chapters.filter { $0.format == .pdf }
                }
                guard list.hasMore else { break }
                page += 1
            }
        }
        var seen = Set<String>()
        return found.filter { seen.insert($0.id).inserted }.sorted { $0.pageCount < $1.pageCount }
    }

    /// Adds `body`'s row, or a row naming the error, so one PDF a path
    /// refuses doesn't stop the rest of the benchmark.
    func record(_ book: String, _ path: String, _ body: () async throws -> Row) async {
        do {
            rows.append(try await body())
        } catch {
            rows.append(Row(book: book, pages: 0, path: "\(path): failed (\(error))", list: 0, first: 0, turn: 0,
                            jump: 0, firstBytes: 0))
        }
    }

    func measure(book: String, path: String, counter: CountingTransport,
                 list: () async throws -> [PageDescriptor],
                 fetch: (PageDescriptor) async throws -> (Data, HTTPURLResponse),
                 ready: (() async throws -> Void)?) async throws -> Row {
        let start = Date()
        counter.reset()
        let pages = try await list()
        let listTime = Date().timeIntervalSince(start)
        XCTAssertFalse(pages.isEmpty, "\(book): no pages on \(path)")
        guard let first = pages.first else {
            return Row(book: book, pages: 0, path: path, list: listTime, first: 0, turn: 0, jump: 0, firstBytes: 0)
        }
        let (data, response) = try await fetch(first)
        XCTAssertEqual(response.statusCode, 200, "\(book) page 1 on \(path)")
        XCTAssertGreaterThan(data.count, 100)
        let firstTime = Date().timeIntervalSince(start)
        let firstBytes = counter.bytes
        func time(_ page: PageDescriptor) async throws -> Double {
            let t = Date()
            _ = try await fetch(page)
            return Date().timeIntervalSince(t)
        }
        let turn = pages.count > 1 ? try await time(pages[1]) : 0
        let jump = try await time(pages[pages.count / 2])
        var readyTime: Double?
        if let ready {
            try await ready()
            readyTime = Date().timeIntervalSince(start)
        }
        return Row(book: book, pages: pages.count, path: path, list: listTime, first: firstTime, turn: turn,
                   jump: jump, ready: readyTime, firstBytes: firstBytes)
    }

    static func table(_ rows: [Row]) -> String {
        func s(_ t: Double?) -> String { t.map { String(format: "%.2f", $0) } ?? "-" }
        var lines = ["| PDF | MB | Pages | Path | Page list s | First page s | Turn s | Jump to middle s | Whole file s | MB before first page |",
                     "|---|---|---|---|---|---|---|---|---|---|"]
        for r in rows {
            lines.append("| \(r.book) | \(r.megabytes.map { String(format: "%.0f", $0) } ?? "-") | \(r.pages) | \(r.path) | "
                         + "\(s(r.list)) | \(s(r.first)) | \(s(r.turn)) | \(s(r.jump)) | \(s(r.ready)) | "
                         + String(format: "%.2f", Double(r.firstBytes) / 1_000_000) + " |")
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Counts the bytes a client receives.
final class CountingTransport: HTTPTransport, @unchecked Sendable {
    private let inner = URLSessionTransport()
    private let lock = NSLock()
    private var _bytes: Int64 = 0
    var bytes: Int64 { lock.withLock { _bytes } }
    func reset() { lock.withLock { _bytes = 0 } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await inner.send(request)
        if !(request.url?.isFileURL ?? false) { lock.withLock { _bytes += Int64(data.count) } }
        return (data, response)
    }

    /// Streamed to disk like the app does, counting the file's size.
    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        let response = try await inner.download(request, to: file)
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? nil
        lock.withLock { _bytes += size ?? 0 }
        return response
    }
}
#endif
