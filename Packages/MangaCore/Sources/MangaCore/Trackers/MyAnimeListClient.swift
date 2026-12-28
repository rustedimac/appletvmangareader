import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// MyAnimeList's REST API v2 (`https://api.myanimelist.net/v2`), for one
/// token. Token exchange and refresh are in `MyAnimeListAuth`.
public struct MyAnimeListClient: TrackerClient {
    public static let base = "https://api.myanimelist.net/v2"
    public let service = TrackerService.myAnimeList
    let http: TrackerHTTP

    public init(token: String, transport: HTTPTransport = URLSessionTransport()) {
        http = TrackerHTTP(transport: transport, token: token)
    }

    static let mediaFields = "id,title,main_picture,alternative_titles,start_date,media_type,num_chapters,num_volumes"

    public func currentUser() async throws -> TrackerAccount {
        struct U: Decodable { var id: Int; var name: String }
        let u: U = try await get("/users/@me", query: ["fields": "id,name"])
        return TrackerAccount(service: .myAnimeList, userID: u.id, userName: u.name)
    }

    public func search(_ title: String) async throws -> [TrackerMedia] {
        struct R: Decodable { struct Item: Decodable { var node: MALMediaDTO }; var data: [Item] }
        // MAL wants 3 to 64 characters.
        var q = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.count > 64 { q = String(q.prefix(64)) }
        guard q.count >= 3 else { return [] }
        let r: R = try await get("/manga", query: ["q": q, "limit": "25", "fields": Self.mediaFields, "nsfw": "true"])
        return r.data.map(\.node.media)
    }

    public func media(id: Int) async throws -> TrackerMedia {
        let m: MALMediaDTO = try await get("/manga/\(id)", query: ["fields": Self.mediaFields])
        return m.media
    }

    public func entry(mediaID: Int) async throws -> TrackerEntry? {
        struct R: Decodable { var my_list_status: MALListStatusDTO? }
        let r: R = try await get("/manga/\(mediaID)", query: ["fields": "my_list_status"])
        return r.my_list_status?.entry(mediaID: mediaID)
    }

    public func save(_ entry: TrackerEntry) async throws {
        try await patch(entry.mediaID, [
            ("status", Self.statusValue(entry.status)),
            ("is_rereading", entry.status == .rereading ? "true" : "false"),
            ("num_chapters_read", String(entry.progress)),
            ("num_volumes_read", String(entry.progressVolumes)),
        ])
    }

    /// Changes only the fields named.
    func patch(_ mediaID: Int, _ fields: [(String, String)]) async throws {
        var request = URLRequest(url: try url("/manga/\(mediaID)/my_list_status", query: [:]))
        request.httpMethod = "PATCH"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = TrackerHTTP.formBody(fields)
        _ = try await http.send(request)
    }

    // MARK: Status names

    static func statusValue(_ s: TrackerStatus) -> String {
        switch s {
        case .reading, .rereading: return "reading"
        case .planning: return "plan_to_read"
        case .completed: return "completed"
        case .paused: return "on_hold"
        case .dropped: return "dropped"
        }
    }

    static func status(_ value: String?, rereading: Bool) -> TrackerStatus {
        if rereading { return .rereading }
        switch value {
        case "plan_to_read": return .planning
        case "completed": return .completed
        case "on_hold": return .paused
        case "dropped": return .dropped
        default: return .reading
        }
    }

    // MARK: Transport

    func url(_ path: String, query: [String: String]) throws -> URL {
        let encoded = query.sorted { $0.key < $1.key }
            .map { "\(HTTPClient.escape($0.key))=\(HTTPClient.escape($0.value))" }
            .joined(separator: "&")
        guard let url = URL(string: Self.base + path + (encoded.isEmpty ? "" : "?" + encoded)) else {
            throw MangaError.invalidURL(path)
        }
        return url
    }

    func get<T: Decodable>(_ path: String, query: [String: String]) async throws -> T {
        var request = URLRequest(url: try url(path, query: query))
        request.httpMethod = "GET"
        let data = try await http.send(request)
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw MangaError.decoding(String(describing: error))
        }
    }
}

struct MALMediaDTO: Decodable {
    struct Picture: Decodable { var medium: String?; var large: String? }
    struct Alternatives: Decodable { var synonyms: [String]?; var en: String?; var ja: String? }
    var id: Int
    var title: String
    var main_picture: Picture?
    var alternative_titles: Alternatives?
    var start_date: String?
    var media_type: String?
    var num_chapters: Int?
    var num_volumes: Int?

    var media: TrackerMedia {
        let names: [String?] = [alternative_titles?.en, alternative_titles?.ja]
        let candidates: [String] = names.compactMap { $0 } + (alternative_titles?.synonyms ?? [])
        var others: [String] = []
        for t in candidates
        where !t.isEmpty && t != title && !others.contains(t) { others.append(t) }
        // MAL reports 0 for "not known yet".
        func known(_ n: Int?) -> Int? { n.flatMap { $0 > 0 ? $0 : nil } }
        return TrackerMedia(service: .myAnimeList, id: id, title: title, alternativeTitles: others,
                            coverURL: (main_picture?.large ?? main_picture?.medium).flatMap(URL.init(string:)),
                            year: start_date.flatMap { Int($0.prefix(4)) },
                            format: media_type.map(Self.formatName),
                            totalChapters: known(num_chapters), totalVolumes: known(num_volumes))
    }

    static func formatName(_ t: String) -> String {
        switch t {
        case "light_novel": return "Light Novel"
        case "one_shot": return "One Shot"
        case "manhwa": return "Manhwa"
        case "manhua": return "Manhua"
        case "doujinshi": return "Doujinshi"
        default: return t.replacingOccurrences(of: "_", with: " ").capitalized
        }
    }
}

struct MALListStatusDTO: Decodable {
    var status: String?
    var num_chapters_read: Int?
    var num_volumes_read: Int?
    var is_rereading: Bool?

    func entry(mediaID: Int) -> TrackerEntry {
        TrackerEntry(mediaID: mediaID,
                     status: MyAnimeListClient.status(status, rereading: is_rereading ?? false),
                     progress: num_chapters_read ?? 0, progressVolumes: num_volumes_read ?? 0)
    }
}

/// MyAnimeList's token endpoint: the code exchange at the end of sign-in
/// and refreshing. A public client: `client_id` in the body, no secret.
public struct MyAnimeListAuth: Sendable {
    public static let tokenURL = URL(string: "https://myanimelist.net/v1/oauth2/token")!
    let clientID: String
    let redirectURL: URL
    let transport: HTTPTransport

    public init(clientID: String, redirectURL: URL = TrackerConfiguration.defaultRedirectURL,
                transport: HTTPTransport = URLSessionTransport()) {
        self.clientID = clientID
        self.redirectURL = redirectURL
        self.transport = transport
    }

    public func exchange(code: String, verifier: String, now: Date = Date()) async throws -> TrackerToken {
        try await token([("client_id", clientID), ("grant_type", "authorization_code"), ("code", code),
                         ("code_verifier", verifier), ("redirect_uri", redirectURL.absoluteString)], now: now)
    }

    /// A refresh revokes the old refresh token: save the new one at once.
    public func refresh(_ old: TrackerToken, now: Date = Date()) async throws -> TrackerToken {
        guard let refresh = old.refreshToken else { throw TrackerError.signInRequired }
        do {
            return try await token([("client_id", clientID), ("grant_type", "refresh_token"),
                                    ("refresh_token", refresh)], now: now)
        } catch MangaError.http(let status, _) where status == 400 {
            // invalid_grant: the refresh token expired or was revoked.
            throw TrackerError.signInRequired
        }
    }

    private func token(_ form: [(String, String)], now: Date) async throws -> TrackerToken {
        struct R: Decodable { var access_token: String; var refresh_token: String?; var expires_in: Double? }
        var request = URLRequest(url: Self.tokenURL)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = TrackerHTTP.formBody(form)
        let (data, response) = try await transport.send(request)
        try TrackerHTTP.check(response, data: data)
        guard let r = try? JSONDecoder().decode(R.self, from: data), !r.access_token.isEmpty else {
            throw MangaError.decoding("MyAnimeList sent no token")
        }
        return TrackerToken(accessToken: r.access_token, refreshToken: r.refresh_token,
                            expiresAt: r.expires_in.map { now.addingTimeInterval($0) })
    }
}
