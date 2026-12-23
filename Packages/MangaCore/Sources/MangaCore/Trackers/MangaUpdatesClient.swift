import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// MangaUpdates' REST API v1 (`https://api.mangaupdates.com/v1`), for one
/// session token. There is no OAuth: `signIn` trades a user name and
/// password for the token, and the password isn't kept.
///
/// A series sits on one of the person's lists; the list's type is its
/// status. Totals stay nil: `latest_chapter` is the newest release, not the
/// last chapter, so a series is never marked Completed from here.
public struct MangaUpdatesClient: TrackerClient {
    public static let base = "https://api.mangaupdates.com/v1"
    /// Their usage policy asks apps to say who they are and where to reach
    /// them, in every request.
    static let userAgent = "AtoReader (+https://github.com/rustedimac/ato-reader-downloads)"
    public let service = TrackerService.mangaUpdates
    let http: TrackerHTTP
    /// Waits out the five seconds they ask for between two list changes.
    let pause: @Sendable () async throws -> Void

    public init(token: String, transport: HTTPTransport = URLSessionTransport(),
                pause: @escaping @Sendable () async throws -> Void = { try await Task.sleep(for: .seconds(5)) }) {
        http = TrackerHTTP(transport: transport, token: token)
        self.pause = pause
    }

    public static func signIn(userName: String, password: String,
                              transport: HTTPTransport = URLSessionTransport()) async throws -> TrackerToken {
        struct R: Decodable { struct Context: Decodable { var session_token: String }; var context: Context }
        var request = try Self.request("PUT", "/account/login", body: ["username": userName, "password": password])
        request.timeoutInterval = 30
        let (data, response) = try await transport.send(request)
        do { try TrackerHTTP.check(response, data: data) } catch TrackerError.signInRequired {
            throw TrackerError.signInFailed("Check the user name and password.")
        }
        guard let r = try? JSONDecoder().decode(R.self, from: data), !r.context.session_token.isEmpty else {
            throw MangaError.decoding("MangaUpdates sent no token")
        }
        return TrackerToken(accessToken: r.context.session_token)
    }

    public func currentUser() async throws -> TrackerAccount {
        struct U: Decodable { var user_id: Int; var username: String }
        let u: U = try await decode(Self.request("GET", "/account/profile"))
        return TrackerAccount(service: .mangaUpdates, userID: u.user_id, userName: u.username)
    }

    public func search(_ title: String) async throws -> [TrackerMedia] {
        let q = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        let r: MangaUpdatesSearchDTO = try await decode(Self.request("POST", "/series/search", body: ["search": q, "perpage": 25]))
        return r.results.map(\.media)
    }

    /// The main title of the series that carries exactly this Korean name,
    /// for searching a tracker that doesn't know the name. The search is
    /// open to anyone, so no account goes with it.
    static func mainTitle(ofKorean title: String, transport: HTTPTransport) async throws -> String? {
        var ask = try request("POST", "/series/search", body: ["search": title, "perpage": 5])
        // The matches already found wait for this answer.
        ask.timeoutInterval = 8
        let (data, response) = try await transport.send(ask)
        try TrackerHTTP.check(response, data: data)
        let hits = try JSONDecoder().decode(MangaUpdatesSearchDTO.self, from: data).results.map(\.media)
        // "Blue (AUTHOR Name)", "Harbor (Novel)": their own way to tell
        // same names apart, which no other service has.
        return hits.first { $0.isNamed(title) }?.title
            .replacingOccurrences(of: #"\s*\([^()]*\)$"#, with: "", options: .regularExpression)
    }

    public func media(id: Int) async throws -> TrackerMedia {
        let s: MangaUpdatesSeriesDTO = try await decode(Self.request("GET", "/series/\(id)"))
        return s.media
    }

    public func entry(mediaID: Int) async throws -> TrackerEntry? {
        try await listItem(mediaID)?.entry(mediaID: mediaID)
    }

    /// A series whose status stays the same stays on the list it is on,
    /// which may be one the person made.
    public func save(_ entry: TrackerEntry) async throws {
        let current = try await listItem(entry.mediaID)
        let list = current.flatMap { $0.status == entry.status ? $0.list_id : nil } ?? Self.listID(entry.status)
        let item: [String: Any] = ["series": ["id": entry.mediaID], "list_id": list,
                                   "status": ["chapter": entry.progress, "volume": entry.progressVolumes]]
        if current == nil {
            try await change("/lists/series", item)
            // Adding may leave the chapter and volume at the start.
            guard entry.progress > 0 || entry.progressVolumes > 0 else { return }
            try await pause()
        }
        try await change("/lists/series/update", item)
    }

    /// One change to a list. Another within five seconds is refused (412):
    /// sent once more after a pause.
    private func change(_ path: String, _ item: [String: Any]) async throws {
        let request = try Self.request("POST", path, body: [item])
        do { _ = try await http.send(request) } catch MangaError.http(status: 412, _) {
            try await pause()
            _ = try await http.send(request)
        }
    }

    // MARK: Lists

    /// The five lists every account has.
    static func listID(_ s: TrackerStatus) -> Int {
        switch s {
        case .reading, .rereading: return 0
        case .planning: return 1
        case .completed: return 2
        case .dropped: return 3
        case .paused: return 4
        }
    }

    private func listItem(_ id: Int) async throws -> MangaUpdatesListItemDTO? {
        do { return try await decode(Self.request("GET", "/lists/series/\(id)")) } catch MangaError.notFound { return nil }
    }

    // MARK: Transport

    private static func request(_ method: String, _ path: String, body: Any? = nil) throws -> URLRequest {
        guard let url = URL(string: base + path) else { throw MangaError.invalidURL(path) }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return request
    }

    private func decode<T: Decodable>(_ request: URLRequest) async throws -> T {
        let data = try await http.send(request)
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw MangaError.decoding(String(describing: error))
        }
    }
}

struct MangaUpdatesSearchDTO: Decodable {
    /// `hit_title`: the name that matched, in the language it was typed in.
    struct Hit: Decodable {
        var hit_title: String?
        var record: MangaUpdatesSeriesDTO

        var media: TrackerMedia {
            var media = record.media
            if let hit_title, !hit_title.isEmpty, !media.isNamed(hit_title) { media.alternativeTitles.insert(hit_title, at: 0) }
            return media
        }
    }

    var results: [Hit]
}

struct MangaUpdatesSeriesDTO: Decodable {
    struct Name: Decodable { var title: String }
    struct Picture: Decodable { struct Address: Decodable { var original: String?; var thumb: String? }; var url: Address? }
    var series_id: Int
    var title: String
    var associated: [Name]?
    var image: Picture?
    var type: String?
    var year: String?

    var media: TrackerMedia {
        TrackerMedia(service: .mangaUpdates, id: series_id, title: title,
                     alternativeTitles: (associated ?? []).map(\.title).filter { !$0.isEmpty && $0 != title },
                     coverURL: (image?.url?.original ?? image?.url?.thumb).flatMap(URL.init(string:)),
                     // "2003", or "2003-2005" for some.
                     year: year.flatMap { Int($0.prefix(4)) }, format: type)
    }
}

struct MangaUpdatesListItemDTO: Decodable {
    struct Progress: Decodable { var volume: Int?; var chapter: Int? }
    var list_id: Int
    var list_type: String?
    var progress: Progress?

    private enum CodingKeys: String, CodingKey { case list_id, list_type, progress = "status" }

    var status: TrackerStatus {
        switch list_type {
        case "wish": return .planning
        case "complete": return .completed
        case "unfinished": return .dropped
        case "hold": return .paused
        case "read": return .reading
        default: return TrackerStatus.allCases.first { MangaUpdatesClient.listID($0) == list_id } ?? .reading
        }
    }

    func entry(mediaID: Int) -> TrackerEntry {
        TrackerEntry(mediaID: mediaID, status: status, progress: progress?.chapter ?? 0,
                     progressVolumes: progress?.volume ?? 0)
    }
}
