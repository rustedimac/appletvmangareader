import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum MangaError: Error, LocalizedError, Equatable, Sendable {
    case invalidURL(String)
    case http(status: Int, body: String)
    case unauthorized
    case decoding(String)
    case graphQL([String])
    case missingCredential
    case notFound
    /// None of a server's addresses answered (`FailoverTransport`).
    case unreachable(server: String, addresses: Int)
    /// Content filters are on and this kind of server can't tell which
    /// series they hide, so it shows nothing (fails closed).
    case contentFilterUnsupported

    public var errorDescription: String? {
        switch self {
        case .invalidURL(let s): return "Invalid URL: \(s)"
        case .http(let status, let body):
            let snippet = body.prefix(200)
            return "Server returned HTTP \(status). \(snippet)"
        case .unauthorized: return "The server rejected the login. Check the API key or password."
        case .decoding(let s): return "Unexpected response from the server: \(s)"
        case .graphQL(let messages): return messages.joined(separator: "\n")
        case .missingCredential: return "This server needs a login for the current profile."
        case .notFound: return "Not found."
        case .unreachable(let server, let addresses):
            return "Couldn't reach \(server) at any of its \(addresses) addresses. Check that the server is running, and that the \(DeviceName.current) is on the same network for a home address."
        case .contentFilterUnsupported:
            return "This kind of server can't apply this profile's content filters, so its series stay hidden while the filters are on."
        }
    }
}

extension MangaError {
    /// The server turned the login down (or it expired).
    var isAuthFailure: Bool { self == .unauthorized }
}

/// Abstracts the network so clients can be unit-tested with canned responses.
public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
    /// Saves the response body at `file` instead of holding it in memory
    /// (whole-book downloads can be bigger than an Apple TV's memory).
    /// Whatever the status, the body is at `file` afterwards.
    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse
}

extension HTTPTransport {
    /// Through `send`, so in memory: fine for test doubles and small files.
    /// Wrappers forward to their inner transport's `download` instead.
    public func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        let (data, response) = try await send(request)
        try data.write(to: file)
        return response
    }
}

public struct URLSessionTransport: HTTPTransport {
    let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    #if !canImport(FoundationNetworking)
    /// Keeps server answers in memory only, not in the system's web cache
    /// on disk. Call before any request.
    public static func keepAnswersOffDisk() {
        URLCache.shared.removeAllCachedResponses()
        URLCache.shared = URLCache(memoryCapacity: 4_000_000, diskCapacity: 0)
    }
    #endif

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        // Pages unpacked from a downloaded archive (`LocalArchiveCache`),
        // or PDF pages drawn the first time they're read.
        if let url = request.url, url.isFileURL {
            guard let data = try await Self.fileContents(url) else {
                return (Data(), HTTPURLResponse(url: url, statusCode: 404, httpVersion: nil, headerFields: nil)!)
            }
            return (data, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
        }
        // Files inside a Folder server (covers, pages on a share).
        if request.url?.scheme == FolderURL.scheme { return try await FolderRoutes.shared.respond(to: request) }
        let (data, response) = try await data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw MangaError.http(status: -1, body: "Not an HTTP response")
        }
        return (data, http)
    }

    /// Streams the body to disk (`URLSession.download`), reporting progress
    /// to `DownloadProgress.current` like `send` does.
    public func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        guard let url = request.url, !url.isFileURL, url.scheme != FolderURL.scheme else {
            let (data, response) = try await send(request)
            try data.write(to: file)
            return response
        }
        #if canImport(FoundationNetworking)
        let (data, response) = try await send(request)
        try data.write(to: file)
        return response
        #else
        let progress = DownloadProgress.current
        let watcher = progress.map(TaskProgressWatcher.init)
        defer { watcher?.stop() }
        let (temporary, response) = try await session.download(for: request, delegate: watcher)
        watcher?.stop()
        let fm = FileManager.default
        try? fm.removeItem(at: file)
        try fm.moveItem(at: temporary, to: file)
        guard let http = response as? HTTPURLResponse else {
            throw MangaError.http(status: -1, body: "Not an HTTP response")
        }
        if let progress {
            let size = (try? fm.attributesOfItem(atPath: file.path)[.size] as? Int64) ?? nil
            if let size { progress.report(received: size, expected: size) }
        }
        return http
        #endif
    }

    /// A file's bytes, or the PDF page it names drawn now. Drawing happens
    /// on a dispatch queue: a PDF still downloading (`RangedPDF`) makes
    /// CoreGraphics wait on the network, which must not hold up Swift
    /// concurrency's few threads.
    private static func fileContents(_ url: URL) async throws -> Data? {
        if let data = FileManager.default.contents(atPath: url.path) { return data }
        return await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(returning: LocalPDFRenderer.renderedPage(at: url))
            }
        }
    }

    /// With a `DownloadProgress` set for this task, reports bytes as they
    /// arrive (a whole-file book download can take a while).
    private func data(for request: URLRequest) async throws -> (Data, URLResponse) {
        #if canImport(FoundationNetworking)
        return try await session.data(for: request)
        #else
        guard let progress = DownloadProgress.current else { return try await session.data(for: request) }
        let watcher = TaskProgressWatcher(progress)
        defer { watcher.stop() }
        let (data, response) = try await session.data(for: request, delegate: watcher)
        watcher.stop()
        progress.report(received: Int64(data.count), expected: Int64(data.count))
        return (data, response)
        #endif
    }
}

/// Small JSON-over-HTTP helper shared by the Kavita and Suwayomi clients.
public struct HTTPClient: Sendable {
    public let baseURL: URL
    public let transport: HTTPTransport
    /// Headers added to every request (auth, etc).
    public var defaultHeaders: [String: String]

    public init(baseURL: URL, transport: HTTPTransport, defaultHeaders: [String: String] = [:]) {
        self.baseURL = baseURL
        self.transport = transport
        self.defaultHeaders = defaultHeaders
    }

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            if let number = try? container.decode(Double.self) {
                // Suwayomi uses epoch seconds or millis as strings/numbers.
                return Date(timeIntervalSince1970: number > 1e11 ? number / 1000 : number)
            }
            let string = try container.decode(String.self)
            // A date this build can't read counts as "long ago", never
            // fails the whole reply (one odd series would empty a list).
            return DateParsing.parse(string) ?? .distantPast
        }
        return d
    }()

    public static let encoder: JSONEncoder = JSONEncoder()

    /// Builds a URL from a path relative to the base URL (keeps any base path
    /// such as a reverse-proxy prefix) and query items.
    public func url(_ path: String, query: [String: String?] = [:]) throws -> URL {
        var trimmedBase = baseURL.absoluteString
        while trimmedBase.hasSuffix("/") { trimmedBase.removeLast() }
        let trimmedPath = path.hasPrefix("/") ? String(path.dropFirst()) : path
        guard var components = URLComponents(string: trimmedBase + "/" + trimmedPath) else {
            throw MangaError.invalidURL(path)
        }
        // Encode strictly (URLComponents leaves "+" and friends alone, which
        // servers then decode as a space).
        let encoded = query
            .compactMap { key, value in value.map { (key, $0) } }
            .sorted { $0.0 < $1.0 }
            .map { "\(Self.escape($0.0))=\(Self.escape($0.1))" }
        if !encoded.isEmpty {
            let existing = components.percentEncodedQuery.map { [$0] } ?? []
            components.percentEncodedQuery = (existing + encoded).joined(separator: "&")
        }
        guard let url = components.url else { throw MangaError.invalidURL(path) }
        return url
    }

    static let queryAllowed: CharacterSet = {
        var set = CharacterSet.alphanumerics
        set.insert(charactersIn: "-._~")
        return set
    }()

    static func escape(_ s: String) -> String {
        s.addingPercentEncoding(withAllowedCharacters: queryAllowed) ?? s
    }

    public func request(_ method: String, _ path: String, query: [String: String?] = [:], body: Data? = nil) throws -> URLRequest {
        var request = URLRequest(url: try url(path, query: query))
        request.httpMethod = method
        request.timeoutInterval = 30
        for (key, value) in defaultHeaders { request.setValue(value, forHTTPHeaderField: key) }
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    @discardableResult
    public func send(_ request: URLRequest) async throws -> Data {
        try await sendReturningResponse(request).0
    }

    /// `send`, also returning the response for its headers (Kavita's
    /// `Pagination` header carries list totals).
    public func sendReturningResponse(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300: return (data, response)
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: response.statusCode, body: String(decoding: data, as: UTF8.self))
        }
    }

    public func get<T: Decodable>(_ path: String, query: [String: String?] = [:], as type: T.Type = T.self) async throws -> T {
        let data = try await send(try request("GET", path, query: query))
        return try Self.decode(T.self, from: data)
    }

    public func post<T: Decodable, B: Encodable>(_ path: String, query: [String: String?] = [:], body: B, as type: T.Type = T.self) async throws -> T {
        let data = try await send(try request("POST", path, query: query, body: Self.encoder.encode(body)))
        return try Self.decode(T.self, from: data)
    }

    public func postIgnoringResponse<B: Encodable>(_ path: String, query: [String: String?] = [:], body: B) async throws {
        try await send(try request("POST", path, query: query, body: Self.encoder.encode(body)))
    }

    public static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        do {
            return try decoder.decode(T.self, from: data)
        } catch {
            throw MangaError.decoding(String(describing: error))
        }
    }
}

enum DateParsing {
    private static let isoWithFraction: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    /// Kavita returns .NET style timestamps without a zone, often with 7
    /// fractional digits, e.g. "2024-05-01T12:34:56.1234567".
    private static let naiveFormats: [String] = [
        "yyyy-MM-dd'T'HH:mm:ss.SSSSSSS",
        "yyyy-MM-dd'T'HH:mm:ss.SSSSSS",
        "yyyy-MM-dd'T'HH:mm:ss.SSS",
        "yyyy-MM-dd'T'HH:mm:ss",
    ]

    static func parse(_ string: String) -> Date? { parse(string, naiveZone: TimeZone(identifier: "UTC")!) }

    /// `naiveZone`: the zone of a time sent without one, for a server known
    /// to send its own clock time.
    static func parse(_ string: String, naiveZone: TimeZone) -> Date? {
        if let d = isoWithFraction.date(from: string) ?? iso.date(from: string) { return d }
        if let number = Double(string) {
            return Date(timeIntervalSince1970: number > 1e11 ? number / 1000 : number)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = naiveZone
        for format in naiveFormats {
            formatter.dateFormat = format
            if let d = formatter.date(from: string) { return d }
        }
        return nil
    }
}

/// Calls `onAnswer` whenever the server answers a request, whatever the
/// status: proof that it can be reached, which clears a "Can't connect"
/// (`ServerHealth`). Files read from disk don't count.
public struct AnswerReportingTransport: HTTPTransport {
    let inner: HTTPTransport
    let onAnswer: @Sendable () -> Void

    public init(inner: HTTPTransport, onAnswer: @escaping @Sendable () -> Void) {
        self.inner = inner
        self.onAnswer = onAnswer
    }

    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let result = try await inner.send(request)
        if request.url?.isFileURL != true { onAnswer() }
        return result
    }

    public func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        let response = try await inner.download(request, to: file)
        if request.url?.isFileURL != true { onAnswer() }
        return response
    }
}
