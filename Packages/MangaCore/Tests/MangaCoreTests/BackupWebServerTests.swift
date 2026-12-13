import XCTest
#if canImport(Network)
import Network
#endif
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

final class BackupWebServerTests: XCTestCase {
    func request(_ text: String) -> Data { Data(text.replacingOccurrences(of: "\n", with: "\r\n").utf8) }

    func testParseWaitsForTheWholeBody() {
        XCTAssertEqual(BackupHTTP.parse(request("GET /1/ HTTP/1.1\nHost: x\n")), .incomplete)
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: 5\n\nab")), .incomplete)
        guard case .complete(let r) = BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: 5\n\nabcde")) else {
            return XCTFail("expected a complete request")
        }
        XCTAssertEqual(r.method, "POST")
        XCTAssertEqual(r.path, "/1/restore")
        XCTAssertEqual(r.body, Data("abcde".utf8))
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: 999999999\n\n")), .invalid(413))
    }

    func testParseRejectsBadContentLength() {
        // A negative length used to pass the size check and trap in prefix(-1).
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: -1\n\nabc")), .invalid(400))
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: -9223372036854775808\n\n")), .invalid(400))
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: abc\n\nabc")), .invalid(400))
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: 99999999999999999999\n\n")), .invalid(400))
        XCTAssertEqual(BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: \(BackupHTTP.maxBody + 1)\n\n")), .invalid(413))
        guard case .complete(let empty) = BackupHTTP.parse(request("POST /1/restore HTTP/1.1\nContent-Length: 0\n\n")) else {
            return XCTFail("a zero length is a complete request")
        }
        XCTAssertEqual(empty.body, Data())
        guard case .complete(let none) = BackupHTTP.parse(request("GET /1/ HTTP/1.1\nHost: x\n\n")) else {
            return XCTFail("no Content-Length means no body")
        }
        XCTAssertEqual(none.body, Data())
    }

    func testCodesAreLongAndRandom() {
        let codes = (0..<200).map { _ in BackupHTTP.makeCode() }
        XCTAssertEqual(Set(codes).count, codes.count, "codes repeat")
        let allowed = Set("0123456789abcdefghjkmnpqrstvwxyz-")
        for code in codes {
            XCTAssertEqual(code.count, 19, code) // 16 letters in 4 groups
            XCTAssertEqual(code.split(separator: "-").map(\.count), [4, 4, 4, 4], code)
            XCTAssertTrue(code.allSatisfy(allowed.contains), code)
        }
        // Every letter of the alphabet turns up, so none is stuck or biased away.
        XCTAssertEqual(Set(codes.joined().filter { $0 != "-" }).count, 32)
        XCTAssertEqual(BackupHTTP.codeAlphabet.count, 32)
        XCTAssertEqual(256 % BackupHTTP.codeAlphabet.count, 0, "letters must divide 256 evenly")
    }

    func testCodeWorksInRoutes() async {
        let code = BackupHTTP.makeCode()
        let r = BackupHTTP.Request(method: "GET", path: "/\(code)/", headers: [:], body: Data())
        let page = await BackupHTTP.route(r, code: code, export: { Data() }, restore: { _ in .success("") })
        XCTAssertEqual(page.status, 200)
        XCTAssertTrue(String(decoding: page.body, as: UTF8.self).contains("/\(code)/restore"))
    }

    func testWrongPathLimitStopsAfterTooManyMisses() {
        var limit = WrongPathLimit(limit: 3)
        XCTAssertFalse(limit.record(path: "/abcd/", status: 200))
        XCTAssertFalse(limit.record(path: "/favicon.ico", status: 404), "browser icons don't count")
        XCTAssertFalse(limit.record(path: "/apple-touch-icon-precomposed.png", status: 404))
        XCTAssertFalse(limit.record(path: "/robots.txt?x=1", status: 404))
        XCTAssertFalse(limit.record(path: "/abcd/restore", status: 405), "a wrong method under the right code doesn't count")
        XCTAssertFalse(limit.record(path: "/000000/", status: 404))
        XCTAssertFalse(limit.record(path: "/000001/", status: 404))
        XCTAssertEqual(limit.misses, 2)
        XCTAssertTrue(limit.record(path: "/000002/", status: 404))
        XCTAssertTrue(limit.isExceeded)
        XCTAssertTrue(limit.record(path: "/abcd/", status: 200), "stays stopped")
        XCTAssertEqual(WrongPathLimit().limit, BackupHTTP.maxWrongPathRequests)
    }

    func route(_ method: String, _ path: String, body: Data = Data()) async -> BackupHTTP.Response {
        let r = BackupHTTP.Request(method: method, path: path, headers: [:], body: body)
        return await BackupHTTP.route(r, code: "123456", export: { Data("{\"b\":1}".utf8) },
                                      restore: { data in
                                          data == Data("good".utf8) ? .success("2 favorites") : .failure(MangaBackup.BackupError.notABackup)
                                      })
    }

    func testRoutesNeedTheCode() async {
        let wrongCode = await route("GET", "/000000/")
        XCTAssertEqual(wrongCode.status, 404)
        let root = await route("GET", "/")
        XCTAssertEqual(root.status, 404)
        let page = await route("GET", "/123456/")
        XCTAssertEqual(page.status, 200)
        XCTAssertTrue(String(decoding: page.body, as: UTF8.self).contains("/123456/backup.json"))
        let download = await route("GET", "/123456/backup.json")
        XCTAssertEqual(download.body, Data("{\"b\":1}".utf8))
        XCTAssertTrue(download.headers["Content-Disposition"]?.contains("attachment") ?? false)
        let restored = await route("POST", "/123456/restore", body: Data("good".utf8))
        XCTAssertEqual(restored.status, 200)
        let rejected = await route("POST", "/123456/restore", body: Data("bad".utf8))
        XCTAssertEqual(rejected.status, 422)
        let wrongMethod = await route("GET", "/123456/restore")
        XCTAssertEqual(wrongMethod.status, 405)
    }

    #if canImport(Network)
    func testServesOverTheNetwork() async throws {
        let server = BackupWebServer(code: "654321", export: { Data("{\"ok\":true}".utf8) },
                                     restore: { _ in .success("done") })
        let port = try await server.start(preferredPort: 0)
        defer { server.stop() }
        XCTAssertGreaterThan(port, 0)
        let url = URL(string: "http://127.0.0.1:\(port)/654321/backup.json")!
        let (data, response) = try await URLSession.shared.data(from: url)
        XCTAssertEqual((response as? HTTPURLResponse)?.statusCode, 200)
        XCTAssertEqual(data, Data("{\"ok\":true}".utf8))

        var post = URLRequest(url: URL(string: "http://127.0.0.1:\(port)/654321/restore")!)
        post.httpMethod = "POST"
        post.httpBody = Data(repeating: 65, count: 300_000) // spans several reads
        let (answer, _) = try await URLSession.shared.data(for: post)
        XCTAssertEqual(String(decoding: answer, as: UTF8.self), "done")
    }

    /// Slow or half-sent requests can't pile up: past the cap new ones are
    /// refused, and a request not sent in time is dropped.
    func testSlowConnectionsAreCappedAndDropped() async throws {
        let server = LocalHTTPServer(maxConnections: 2, readTimeout: 0.5) { _ in .text(200, "ok") }
        let port = try await server.start(preferredPort: 0)
        defer { server.stop() }
        var slow: [NWConnection] = []
        for _ in 0..<2 {
            let c = NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: port)!, using: .tcp)
            c.start(queue: .global())
            c.send(content: Data("POST /x HTTP/1.1\r\nContent-Length: 100\r\n".utf8), completion: .idempotent)
            slow.append(c)
        }
        defer { slow.forEach { $0.cancel() } }
        func waitFor(_ n: Int) async throws -> Bool {
            for _ in 0..<40 {
                if server.openConnections == n { return true }
                try await Task.sleep(nanoseconds: 25_000_000)
            }
            return false
        }
        let full = try await waitFor(2)
        XCTAssertTrue(full)
        let url = URL(string: "http://127.0.0.1:\(port)/x")!
        do {
            _ = try await URLSession.shared.data(from: url)
            XCTFail("a third connection is refused while two are open")
        } catch {}
        let dropped = try await waitFor(0)
        XCTAssertTrue(dropped, "unfinished requests are dropped after the read timeout")
        let (data, _) = try await URLSession.shared.data(from: url)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), "ok")
    }

    func testServerStopsAfterTooManyWrongPaths() async throws {
        let server = LocalHTTPServer(maxWrongPathRequests: 3) { request in
            request.path.hasPrefix("/right/") ? .text(200, "ok") : .text(404, "Not found")
        }
        let port = try await server.start(preferredPort: 0)
        defer { server.stop() }
        func get(_ path: String) async throws -> Int {
            let (_, response) = try await URLSession.shared.data(from: URL(string: "http://127.0.0.1:\(port)\(path)")!)
            return (response as? HTTPURLResponse)?.statusCode ?? -1
        }
        let page = try await get("/right/")
        XCTAssertEqual(page, 200)
        let icon = try await get("/favicon.ico")
        XCTAssertEqual(icon, 404)
        for guess in ["/aaaa/", "/bbbb/", "/cccc/"] {
            let status = try await get(guess)
            XCTAssertEqual(status, 404)
        }
        // The third miss stops the listener; even the right code no longer answers.
        var stopped = false
        for _ in 0..<20 where !stopped {
            stopped = server.isLockedOut
            if !stopped { try await Task.sleep(nanoseconds: 50_000_000) }
        }
        XCTAssertTrue(stopped)
        do {
            _ = try await get("/right/")
            XCTFail("the server should have stopped")
        } catch {}
    }
    #endif
}
