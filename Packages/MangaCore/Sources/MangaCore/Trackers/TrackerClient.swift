import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// One signed-in tracker account. Implementations: `AniListClient`,
/// `MyAnimeListClient`, `MangaUpdatesClient`, `KitsuClient`, `HardcoverClient`. Tests use `MockTransport`.
public protocol TrackerClient: Sendable {
    var service: TrackerService { get }
    /// Who the token belongs to (also the check that it still works).
    func currentUser() async throws -> TrackerAccount
    /// Series matching a title, best first.
    func search(_ title: String) async throws -> [TrackerMedia]
    func media(id: Int) async throws -> TrackerMedia
    /// The series on the person's list, or nil when it isn't there.
    func entry(mediaID: Int) async throws -> TrackerEntry?
    func save(_ entry: TrackerEntry) async throws
    /// Moves the entry up to `target`. Returns what was written, if
    /// anything.
    @discardableResult
    func push(_ target: TrackerProgress.Target, mediaID: Int, totalChapters: Int?, totalVolumes: Int?) async throws -> TrackerEntry?
    /// The person's score there as 1 to 5 stars, nil without one.
    func stars(mediaID: Int) async throws -> Int?
    func saveStars(_ stars: Int, mediaID: Int) async throws
}

public extension TrackerClient {
    /// `search`, and for a Korean title no match carries, also a search by
    /// the main title MangaUpdates has for it (few entries elsewhere list
    /// their Korean names). Those matches come first.
    func searchByAnyName(_ title: String, transport: HTTPTransport = URLSessionTransport()) async throws -> [TrackerMedia] {
        let found = try await search(title)
        guard service != .mangaUpdates, KoreanText.hasHangul(title), !found.contains(where: { $0.isNamed(title) }),
              let main = try? await MangaUpdatesClient.mainTitle(ofKorean: title, transport: transport),
              let more = try? await search(main) else { return found }
        // The one of exactly that title first: services put others before a
        // short one.
        return more.filter { $0.isNamed(main) } + more.filter { !$0.isNamed(main) } + found.filter { !more.contains($0) }
    }

    /// Reads the entry, applies `TrackerProgress.update` and writes only
    /// when something goes up. Returns what was written, if anything.
    @discardableResult
    func push(_ target: TrackerProgress.Target, mediaID: Int, totalChapters: Int?, totalVolumes: Int?) async throws -> TrackerEntry? {
        let current = try await entry(mediaID: mediaID)
        guard let next = TrackerProgress.update(current: current, mediaID: mediaID, target: target,
                                                totalChapters: totalChapters, totalVolumes: totalVolumes) else {
            return nil
        }
        try await save(next)
        return next
    }
}

/// The HTTP part the trackers share: bearer token, error mapping.
struct TrackerHTTP: Sendable {
    let transport: HTTPTransport
    let token: String

    func send(_ request: URLRequest) async throws -> Data {
        var r = request
        r.timeoutInterval = 30
        r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if r.value(forHTTPHeaderField: "Accept") == nil { r.setValue("application/json", forHTTPHeaderField: "Accept") }
        let (data, response) = try await transport.send(r)
        try Self.check(response, data: data)
        return data
    }

    static func check(_ response: HTTPURLResponse, data: Data) throws {
        switch response.statusCode {
        case 200..<300: return
        case 401: throw TrackerError.signInRequired
        case 429:
            let retry = (response.value(forHTTPHeaderField: "Retry-After")).flatMap(Double.init)
            throw TrackerError.rateLimited(retryAfter: retry)
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: response.statusCode, body: String(decoding: data.prefix(500), as: UTF8.self))
        }
    }

    static func formBody(_ items: [(String, String)]) -> Data {
        Data(items.map { "\(HTTPClient.escape($0.0))=\(HTTPClient.escape($0.1))" }.joined(separator: "&").utf8)
    }
}
