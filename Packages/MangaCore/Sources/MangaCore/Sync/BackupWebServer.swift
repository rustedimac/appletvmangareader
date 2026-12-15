import Foundation
#if canImport(Network)
import Network
#endif
#if canImport(Security)
import Security
#endif

/// The tiny HTTP side of "Back Up over Wi-Fi". tvOS has no Files app or
/// AirDrop, so while the backup screen is open the Apple TV serves a page
/// at `http://<tv-address>:<port>/<code>/` that any phone or computer on the
/// same network can open to download the backup or upload one to restore.
/// The code is random per session (`makeCode`); anything else gets a 404,
/// and too many 404s stop the server (`WrongPathLimit`).
public enum BackupHTTP {
    public struct Request: Equatable, Sendable {
        public var method: String
        public var path: String
        public var headers: [String: String]
        public var body: Data
    }

    public struct Response: Equatable, Sendable {
        public var status: Int
        public var contentType: String
        public var body: Data
        public var headers: [String: String] = [:]

        public init(status: Int, contentType: String, body: Data, headers: [String: String] = [:]) {
            self.status = status
            self.contentType = contentType
            self.body = body
            self.headers = headers
        }

        static func text(_ status: Int, _ text: String) -> Response {
            Response(status: status, contentType: "text/plain; charset=utf-8", body: Data(text.utf8))
        }

        public var serialized: Data {
            let reason = [200: "OK", 400: "Bad Request", 404: "Not Found", 405: "Method Not Allowed",
                          413: "Payload Too Large", 422: "Unprocessable Entity"][status] ?? "OK"
            var head = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n"
            head += "Connection: close\r\nCache-Control: no-store\r\n"
            for (k, v) in headers.sorted(by: { $0.key < $1.key }) { head += "\(k): \(v)\r\n" }
            head += "\r\n"
            return Data(head.utf8) + body
        }
    }

    public static let maxBody = 8 * 1024 * 1024

    public enum ParseResult: Equatable {
        case incomplete
        case complete(Request)
        case invalid(Int)
    }

    /// Parses an HTTP/1.1 request once all of it has arrived.
    public static func parse(_ data: Data) -> ParseResult {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else {
            return data.count > 64 * 1024 ? .invalid(400) : .incomplete
        }
        let head = String(decoding: data[data.startIndex..<end.lowerBound], as: UTF8.self)
        var lines = head.components(separatedBy: "\r\n")
        let parts = lines.removeFirst().split(separator: " ")
        guard parts.count >= 2 else { return .invalid(400) }
        var headers: [String: String] = [:]
        for line in lines {
            guard let colon = line.firstIndex(of: ":") else { continue }
            headers[line[..<colon].lowercased()] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        // A missing header means no body. Anything else must be a plain
        // number in 0...maxBody: a negative length would trap in prefix(_:).
        guard let length = Int(headers["content-length"] ?? "0"), length >= 0 else { return .invalid(400) }
        guard length <= maxBody else { return .invalid(413) }
        let body = data[end.upperBound...]
        guard body.count >= length else { return .incomplete }
        return .complete(Request(method: String(parts[0]), path: String(parts[1]), headers: headers,
                                 body: Data(body.prefix(length))))
    }

    /// Routes a request for the session `code`.
    public static func route(_ request: Request, code: String,
                             export: () async -> Data,
                             restore: (Data) async -> Result<String, Error>) async -> Response {
        let path = request.path.split(separator: "?").first.map(String.init) ?? request.path
        let base = "/\(code)/"
        guard path == "/\(code)" || path.hasPrefix(base) else { return .text(404, "Not found") }
        let rest = path == "/\(code)" ? "" : String(path.dropFirst(base.count))
        switch (request.method, rest) {
        case ("GET", ""):
            return Response(status: 200, contentType: "text/html; charset=utf-8", body: Data(page(code: code).utf8))
        case ("GET", "backup.json"):
            let stamp = ISO8601DateFormatter().string(from: Date()).prefix(10)
            return Response(status: 200, contentType: "application/json", body: await export(),
                            headers: ["Content-Disposition": "attachment; filename=\"manga-reader-backup-\(stamp).json\""])
        case ("POST", "restore"):
            switch await restore(request.body) {
            case .success(let message): return .text(200, message)
            case .failure(let error): return .text(422, error.localizedDescription)
            }
        case (_, "backup.json"), (_, "restore"), (_, ""):
            return .text(405, "Method not allowed")
        default:
            return .text(404, "Not found")
        }
    }

    static func page(code: String) -> String {
        """
        <!doctype html>
        <html lang="en"><head><meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1">
        <title>ato。Reader backup</title>
        <style>
        body{font:17px -apple-system,system-ui,sans-serif;max-width:560px;margin:40px auto;padding:0 16px;color:#1d1d1f;background:#fff}
        @media (prefers-color-scheme:dark){body{color:#f5f5f7;background:#111}}
        h1{font-size:26px}h2{font-size:19px;margin-top:32px}
        a.button,button{display:inline-block;font:inherit;padding:12px 20px;border-radius:10px;border:0;background:#0a84ff;color:#fff;text-decoration:none;cursor:pointer}
        p.small{opacity:.7;font-size:15px}#result{margin-top:16px;white-space:pre-wrap}
        </style></head><body>
        <h1 aria-label="Ato Reader backup">ato。Reader backup</h1>
        <p>Profiles, servers (without logins), favorites, reading progress and reader settings from your Apple TV.</p>
        <h2>Back up</h2>
        <p><a class="button" href="/\(code)/backup.json" download>Download backup</a></p>
        <h2>Restore</h2>
        <p class="small">Merges into what's on the Apple TV: nothing is deleted, the furthest reading position wins, and settings take the backup's values.</p>
        <p><input type="file" id="file" accept="application/json,.json"></p>
        <p><button id="restore">Restore this backup</button></p>
        <div id="result"></div>
        <script>
        document.getElementById('restore').onclick = async () => {
          const out = document.getElementById('result');
          const f = document.getElementById('file').files[0];
          if (!f) { out.textContent = 'Choose a backup file first.'; return; }
          out.textContent = 'Restoring…';
          try {
            const r = await fetch('/\(code)/restore', {method: 'POST', headers: {'Content-Type': 'application/json'}, body: await f.text()});
            out.textContent = (r.ok ? 'Restored: ' : 'Not restored: ') + await r.text();
          } catch (e) { out.textContent = 'The Apple TV didn\\'t answer. Keep the backup screen open and try again.'; }
        };
        </script>
        <p class="small">This page works only while the backup screen is open on the Apple TV.</p>
        </body></html>
        """
    }

    /// Letters for session codes: Crockford's base 32 in lowercase, which
    /// leaves out i, l, o and u so nothing reads as 1 or 0 or another letter
    /// when typed from the TV screen. 32 letters divide 256 evenly, so every
    /// letter is equally likely and each carries 5 bits.
    static let codeAlphabet = Array("0123456789abcdefghjkmnpqrstvwxyz")

    /// A random code for one session: 16 letters (80 bits) from the system's
    /// secure random source, in groups of four for reading off the screen,
    /// such as `k7m2-p9qx-4hdt-wn3e`. Guards backup, phone setup and tracker
    /// sign-in, which are served over plain HTTP on the local network.
    public static func makeCode() -> String {
        let letters = randomBytes(16).map { codeAlphabet[Int($0) % codeAlphabet.count] }
        return stride(from: 0, to: letters.count, by: 4)
            .map { String(letters[$0..<min($0 + 4, letters.count)]) }
            .joined(separator: "-")
    }

    static func randomBytes(_ count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        #if canImport(Security)
        if SecRandomCopyBytes(kSecRandomDefault, count, &bytes) == errSecSuccess { return bytes }
        #endif
        // Linux, or SecRandomCopyBytes failed: the system generator is also a
        // cryptographically secure source on every platform Swift runs on.
        var generator = SystemRandomNumberGenerator()
        for i in bytes.indices { bytes[i] = generator.next() }
        return bytes
    }

    /// Wrong-path requests a session server answers before it stops. A phone
    /// that scans the QR code makes none; a browser's icon requests are not
    /// counted (see `WrongPathLimit.isBrowserAsset`).
    public static let maxWrongPathRequests = 20
}

/// Counts requests that miss the session code (404s) and says when to stop
/// serving, so the code can't be guessed by trying paths one after another.
public struct WrongPathLimit: Sendable {
    public let limit: Int
    public private(set) var misses = 0

    public init(limit: Int = BackupHTTP.maxWrongPathRequests) {
        self.limit = limit
    }

    public var isExceeded: Bool { misses >= limit }

    /// Records one answered request. Returns true once the server should stop.
    public mutating func record(path: String, status: Int) -> Bool {
        if status == 404, !Self.isBrowserAsset(path) { misses += 1 }
        return isExceeded
    }

    /// Paths browsers ask for on their own when a page opens.
    static func isBrowserAsset(_ path: String) -> Bool {
        let path = path.split(separator: "?").first.map(String.init) ?? path
        return path == "/favicon.ico" || path == "/robots.txt" || path.hasPrefix("/apple-touch-icon")
    }
}

#if canImport(Network)
/// Serves `BackupHTTP` on the local network while it's running.
public final class BackupWebServer: @unchecked Sendable {
    public let code: String
    private let server: LocalHTTPServer

    public init(code: String = BackupHTTP.makeCode(),
                export: @escaping @Sendable () async -> Data,
                restore: @escaping @Sendable (Data) async -> Result<String, Error>) {
        self.code = code
        self.server = LocalHTTPServer { request in
            await BackupHTTP.route(request, code: code, export: { await export() }, restore: { await restore($0) })
        }
    }

    /// Starts listening and returns the port. Tries `preferredPort` first so
    /// the address stays the same between visits.
    public func start(preferredPort: UInt16 = 8790) async throws -> UInt16 {
        try await server.start(preferredPort: preferredPort)
    }

    public func stop() {
        server.stop()
    }

    /// True once too many wrong-path requests stopped the page.
    public var isLockedOut: Bool { server.isLockedOut }

    /// Called once, on a background queue, if too many wrong-path requests
    /// stop the page. Set it before `start`.
    public var onLockout: (@Sendable () -> Void)? {
        get { server.onLockout }
        set { server.onLockout = newValue }
    }
}

/// A minimal HTTP/1.1 server for pages the Apple TV serves to phones on the
/// same network (Wi-Fi backup, phone setup). One request per connection.
public final class LocalHTTPServer: @unchecked Sendable {
    public typealias Handler = @Sendable (BackupHTTP.Request) async -> BackupHTTP.Response
    let handler: Handler
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "LocalHTTPServer")
    /// Only touched on `queue`.
    private var wrongPaths: WrongPathLimit
    /// Connections open now, and those still sending their request. Only
    /// touched on `queue`. A device on the Wi-Fi opening many slow uploads
    /// (8 MB each) would otherwise run the app out of memory.
    private var open: Set<ObjectIdentifier> = []
    private var reading: Set<ObjectIdentifier> = []
    let maxConnections: Int
    let readTimeout: TimeInterval
    /// Called once, on a background queue, when too many wrong-path
    /// requests stopped the server.
    public var onLockout: (@Sendable () -> Void)?

    public init(maxWrongPathRequests: Int = BackupHTTP.maxWrongPathRequests, maxConnections: Int = 8,
                readTimeout: TimeInterval = 30, handler: @escaping Handler) {
        self.handler = handler
        self.maxConnections = maxConnections
        self.readTimeout = readTimeout
        self.wrongPaths = WrongPathLimit(limit: maxWrongPathRequests)
    }

    /// True once too many wrong-path requests stopped the server.
    public var isLockedOut: Bool { queue.sync { wrongPaths.isExceeded } }

    var openConnections: Int { queue.sync { open.count } }

    /// Starts listening and returns the port. Tries `preferredPort` first
    /// (0 picks any free port).
    public func start(preferredPort: UInt16) async throws -> UInt16 {
        do {
            return try await listen(on: NWEndpoint.Port(rawValue: preferredPort) ?? .any)
        } catch {
            return try await listen(on: .any)
        }
    }

    private func listen(on port: NWEndpoint.Port) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let listener = try NWListener(using: params, on: port)
        self.listener = listener
        listener.newConnectionHandler = { [weak self] connection in self?.handle(connection) }
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<UInt16, Error>) in
            var resumed = false
            listener.stateUpdateHandler = { state in
                guard !resumed else { return }
                switch state {
                case .ready:
                    resumed = true
                    continuation.resume(returning: listener.port?.rawValue ?? 0)
                case .failed(let error):
                    resumed = true
                    listener.cancel()
                    continuation.resume(throwing: error)
                case .cancelled:
                    resumed = true
                    continuation.resume(throwing: CancellationError())
                default:
                    break
                }
            }
            listener.start(queue: queue)
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handle(_ connection: NWConnection) {
        // newConnectionHandler runs on `queue`.
        guard !wrongPaths.isExceeded, open.count < maxConnections else { connection.cancel(); return }
        let id = ObjectIdentifier(connection)
        open.insert(id)
        reading.insert(id)
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed: self?.open.remove(id); self?.reading.remove(id)
            default: break
            }
        }
        // A request not fully sent in time is dropped. Waiting on the
        // handler (the TV asking before a restore) doesn't count.
        queue.asyncAfter(deadline: .now() + readTimeout) { [weak self] in
            if self?.reading.contains(id) == true { connection.cancel() }
        }
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            switch BackupHTTP.parse(buffer) {
            case .incomplete:
                if isComplete || error != nil { connection.cancel() } else { self.receive(connection, buffer: buffer) }
            case .invalid(let status):
                self.reading.remove(ObjectIdentifier(connection))
                self.send(.text(status, "Bad request"), on: connection)
            case .complete(let request):
                self.reading.remove(ObjectIdentifier(connection))
                let handler = self.handler
                Task {
                    let response = await handler(request)
                    self.queue.async {
                        self.send(response, on: connection)
                        self.count(path: request.path, status: response.status)
                    }
                }
            }
        }
    }

    /// Runs on `queue`. Stops listening once the wrong-path limit is hit, so
    /// the session code can't be found by trying paths.
    private func count(path: String, status: Int) {
        let wasExceeded = wrongPaths.isExceeded
        guard wrongPaths.record(path: path, status: status), !wasExceeded else { return }
        listener?.cancel()
        listener = nil
        onLockout?()
    }

    private func send(_ response: BackupHTTP.Response, on connection: NWConnection) {
        connection.send(content: response.serialized, completion: .contentProcessed { _ in connection.cancel() })
    }
}
#endif

/// The device's IPv4 addresses on Wi-Fi/Ethernet, best first.
public enum LocalNetworkAddress {
    public static func ipv4() -> [String] {
        var result: [(name: String, address: String)] = []
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let first = ifaddr else { return [] }
        defer { freeifaddrs(ifaddr) }
        for ptr in sequence(first: first, next: { $0.pointee.ifa_next }) {
            let flags = Int32(ptr.pointee.ifa_flags)
            guard let addr = ptr.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET),
                  flags & IFF_UP != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0
            else { continue }
            let address = String(cString: host)
            guard !address.hasPrefix("169.254.") else { continue }
            result.append((String(cString: ptr.pointee.ifa_name), address))
        }
        // en0 (Ethernet or Wi-Fi) first, then other en*, then the rest.
        return result.sorted { rank($0.name) < rank($1.name) }.map(\.address)
    }

    static func rank(_ name: String) -> Int {
        name == "en0" ? 0 : name.hasPrefix("en") ? 1 : 2
    }
}
