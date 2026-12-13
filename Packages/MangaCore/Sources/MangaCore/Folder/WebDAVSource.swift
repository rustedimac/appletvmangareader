import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
#if canImport(FoundationXML)
import FoundationXML
#endif

/// A WebDAV share (Synology/QNAP/TrueNAS WebDAV, Nextcloud, Apache
/// mod_dav, nginx dav, rclone serve webdav…). Folders are listed with
/// `PROPFIND` (Depth: 1), files read with `GET`, parts of files with a
/// `Range` header (for covers and ComicInfo.xml inside a CBZ).
///
/// The login, when there is one, is handled by the transport
/// (`PasswordAuthTransport`: Basic or Digest).
public struct WebDAVSource: FolderSource {
    public let baseURL: URL
    let transport: HTTPTransport

    public init(baseURL: URL, transport: HTTPTransport) {
        // A collection URL ends in "/"; some servers redirect otherwise,
        // and a redirected PROPFIND may come back as a GET.
        var url = baseURL
        if !url.absoluteString.hasSuffix("/") { url = URL(string: url.absoluteString + "/") ?? url }
        self.baseURL = url
        self.transport = transport
    }

    /// The URL of `path` under the share, each component percent-encoded.
    func url(for path: String, directory: Bool) throws -> URL {
        guard let parts = FolderPath.components(path) else { throw MangaError.notFound }
        let encoded = parts.map { $0.addingPercentEncoding(withAllowedCharacters: Self.pathAllowed) ?? $0 }
        var text = baseURL.absoluteString + encoded.joined(separator: "/")
        if directory, !parts.isEmpty { text += "/" }
        guard let url = URL(string: text) else { throw MangaError.invalidURL(text) }
        return url
    }

    static let pathAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#;[]@!$&'()*+,=")
        return set
    }()

    static let propfindBody = """
    <?xml version="1.0" encoding="utf-8"?>
    <d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getcontentlength/><d:getlastmodified/></d:prop></d:propfind>
    """

    public func list(_ path: String) async throws -> [FolderEntry] {
        let url = try url(for: path, directory: true)
        var request = URLRequest(url: url)
        request.httpMethod = "PROPFIND"
        request.setValue("1", forHTTPHeaderField: "Depth")
        request.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.propfindBody.utf8)
        request.timeoutInterval = 30
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 207, 200: break
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        case 405, 501:
            throw FolderError("The address answers, but not as a WebDAV share. Turn on WebDAV on the NAS and use its WebDAV address (often port 5005 or 5006 on Synology).")
        default: throw MangaError.http(status: response.statusCode, body: String(decoding: data.prefix(300), as: UTF8.self))
        }
        let responses = try WebDAVMultistatus.parse(data)
        let requestedPath = Self.decodedPath(url)
        var entries: [FolderEntry] = []
        var seen = Set<String>()
        for item in responses {
            // Some servers send spaces and other characters unescaped.
            guard let hrefURL = URL(string: item.href, relativeTo: url)
                    ?? item.href.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed)
                        .flatMap({ URL(string: $0, relativeTo: url) }) else { continue }
            let itemPath = Self.decodedPath(hrefURL)
            // The folder itself is in the answer too.
            if Self.trimmed(itemPath) == Self.trimmed(requestedPath) { continue }
            let name = FolderPath.name(Self.trimmed(itemPath))
            guard !name.isEmpty, seen.insert(name).inserted else { continue }
            entries.append(FolderEntry(name: name, path: FolderPath.join(path, name), isDirectory: item.isCollection,
                                       size: item.contentLength, modified: item.lastModified))
        }
        return entries
    }

    public func read(_ path: String, range: Range<Int>?) async throws -> Data {
        var request = URLRequest(url: try url(for: path, directory: false))
        request.timeoutInterval = range == nil ? 300 : 60
        if let range {
            guard !range.isEmpty else { return Data() }
            request.setValue("bytes=\(range.lowerBound)-\(range.upperBound - 1)", forHTTPHeaderField: "Range")
        }
        let (data, response) = try await transport.send(request)
        switch response.statusCode {
        case 206:
            return data
        case 200:
            // The server ignored the range and sent the whole file.
            guard let range else { return data }
            let lower = min(range.lowerBound, data.count), upper = min(range.upperBound, data.count)
            return data.subdata(in: (data.startIndex + lower)..<(data.startIndex + upper))
        case 416: return Data()
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: response.statusCode, body: "")
        }
    }

    /// A download task straight to `file` (`HTTPTransport.download`), so
    /// the book never sits in memory.
    public func download(_ path: String, to file: URL) async throws {
        var request = URLRequest(url: try url(for: path, directory: false))
        request.timeoutInterval = 60
        let response = try await transport.download(request, to: file)
        switch response.statusCode {
        case 200..<300: return
        case 401, 403: try? FileManager.default.removeItem(at: file); throw MangaError.unauthorized
        case 404: try? FileManager.default.removeItem(at: file); throw MangaError.notFound
        default: try? FileManager.default.removeItem(at: file); throw MangaError.http(status: response.statusCode, body: "")
        }
    }

    public func size(of path: String) async throws -> Int {
        var request = URLRequest(url: try url(for: path, directory: false))
        request.httpMethod = "HEAD"
        request.timeoutInterval = 30
        let (_, response) = try await transport.send(request)
        switch response.statusCode {
        case 200..<300:
            if let text = response.value(forHTTPHeaderField: "Content-Length"), let size = Int(text) { return size }
            return try await read(path, range: nil).count
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: response.statusCode, body: "")
        }
    }

    static func decodedPath(_ url: URL) -> String {
        let raw = url.absoluteURL.path
        return raw.removingPercentEncoding ?? raw
    }

    static func trimmed(_ path: String) -> String {
        path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }
}

/// The `response` elements of a WebDAV `multistatus` answer.
struct WebDAVMultistatus {
    struct Response: Equatable {
        var href = ""
        var isCollection = false
        var contentLength: Int?
        var lastModified: Date?
    }

    static func parse(_ data: Data) throws -> [Response] {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = true
        parser.delegate = delegate
        guard parser.parse() else {
            throw FolderError("The share's folder listing couldn't be read.")
        }
        return delegate.responses
    }

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "GMT")
        f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return f
    }()

    final class Delegate: NSObject, XMLParserDelegate {
        var responses: [Response] = []
        var current: Response?
        var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            let local = Self.local(name)
            text = ""
            if local == "response" { current = Response() }
            if local == "collection" { current?.isCollection = true }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
            switch Self.local(name) {
            case "href":
                if current?.href.isEmpty == true { current?.href = value }
            case "getcontentlength":
                current?.contentLength = Int(value)
            case "getlastmodified":
                current?.lastModified = WebDAVMultistatus.dateFormatter.date(from: value)
            case "response":
                if let current { responses.append(current) }
                current = nil
            default:
                break
            }
            text = ""
        }

        /// "D:href" → "href" when a parser leaves the prefix on.
        static func local(_ name: String) -> String {
            name.split(separator: ":").last.map { String($0).lowercased() } ?? name.lowercased()
        }
    }
}
