import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Kitsu's JSON:API (`https://kitsu.io/api/edge`), for one token
/// (`KitsuAuth`). A series sits in the person's library as an entry with a
/// status, the chapters read and a rating; volumes read aren't kept there.
///
/// A token Kitsu no longer takes isn't refused: it answers as if nobody
/// were signed in, so no user and a 403 on a change mean "sign in again".
public struct KitsuClient: TrackerClient {
    public static let base = "https://kitsu.io/api/edge"
    static let contentType = "application/vnd.api+json"
    public let service = TrackerService.kitsu
    let http: TrackerHTTP
    let userID: Int?

    public init(token: String, userID: Int? = nil, transport: HTTPTransport = URLSessionTransport()) {
        http = TrackerHTTP(transport: transport, token: token)
        self.userID = userID
    }

    public func currentUser() async throws -> TrackerAccount {
        struct U: Decodable { var name: String }
        let r: KitsuList<U> = try await get("/users", ["filter[self]": "true"])
        guard let user = r.data.first, let id = Int(user.id) else { throw TrackerError.signInRequired }
        return TrackerAccount(service: .kitsu, userID: id, userName: user.attributes.name)
    }

    public func search(_ title: String) async throws -> [TrackerMedia] {
        let q = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return [] }
        // 20 is their most.
        let r: KitsuList<KitsuMangaDTO> = try await get("/manga", ["filter[text]": q, "page[limit]": "20"])
        return r.data.compactMap(\.media)
    }

    public func media(id: Int) async throws -> TrackerMedia {
        struct R: Decodable { var data: KitsuResource<KitsuMangaDTO> }
        let r: R = try await get("/manga/\(id)", [:])
        guard let media = r.data.media else { throw MangaError.notFound }
        return media
    }

    public func entry(mediaID: Int) async throws -> TrackerEntry? {
        try await libraryEntry(mediaID)?.attributes.entry(mediaID: mediaID)
    }

    public func save(_ entry: TrackerEntry) async throws {
        try await write(["status": Self.statusValue(entry.status), "progress": entry.progress], mediaID: entry.mediaID)
    }

    public func stars(mediaID: Int) async throws -> Int? {
        SeriesRating.stars(try await libraryEntry(mediaID)?.attributes.ratingTwenty, outOf: 20)
    }

    /// A series that isn't in the library yet goes on Reading.
    public func saveStars(_ stars: Int, mediaID: Int) async throws {
        try await write(["ratingTwenty": stars * 4], mediaID: mediaID)
    }

    // MARK: Library

    private func user() async throws -> Int {
        if let userID { return userID }
        return try await currentUser().userID
    }

    private func libraryEntry(_ mediaID: Int) async throws -> KitsuResource<KitsuEntryDTO>? {
        let r: KitsuList<KitsuEntryDTO> = try await get("/library-entries", [
            "filter[userId]": String(try await user()), "filter[mangaId]": String(mediaID),
        ])
        return r.data.first
    }

    /// Changes only the fields named, adding the series when it isn't there.
    private func write(_ fields: [String: Any], mediaID: Int) async throws {
        var data: [String: Any] = ["type": "libraryEntries", "attributes": fields]
        var request: URLRequest
        if let current = try await libraryEntry(mediaID) {
            data["id"] = current.id
            request = URLRequest(url: try url("/library-entries/\(current.id)", [:]))
            request.httpMethod = "PATCH"
        } else {
            data["attributes"] = ["status": Self.statusValue(.reading)].merging(fields) { $1 }
            data["relationships"] = [
                "user": ["data": ["type": "users", "id": String(try await user())]],
                "media": ["data": ["type": "manga", "id": String(mediaID)]],
            ]
            request = URLRequest(url: try url("/library-entries", [:]))
            request.httpMethod = "POST"
        }
        request.setValue(Self.contentType, forHTTPHeaderField: "Accept")
        request.setValue(Self.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["data": data])
        do { _ = try await http.send(request) } catch MangaError.http(status: 403, _) {
            throw TrackerError.signInRequired
        }
    }

    // MARK: Status names

    static func statusValue(_ s: TrackerStatus) -> String {
        switch s {
        case .reading, .rereading: return "current"
        case .planning: return "planned"
        case .completed: return "completed"
        case .paused: return "on_hold"
        case .dropped: return "dropped"
        }
    }

    // MARK: Transport

    private func url(_ path: String, _ query: [String: String]) throws -> URL {
        let encoded = String(decoding: TrackerHTTP.formBody(query.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }), as: UTF8.self)
        guard let url = URL(string: Self.base + path + (encoded.isEmpty ? "" : "?" + encoded)) else {
            throw MangaError.invalidURL(path)
        }
        return url
    }

    private func get<T: Decodable>(_ path: String, _ query: [String: String]) async throws -> T {
        var request = URLRequest(url: try url(path, query))
        // Anything else is a 406.
        request.setValue(Self.contentType, forHTTPHeaderField: "Accept")
        let data = try await http.send(request)
        do { return try JSONDecoder().decode(T.self, from: data) } catch {
            throw MangaError.decoding(String(describing: error))
        }
    }
}

struct KitsuResource<Attributes: Decodable>: Decodable {
    var id: String
    var attributes: Attributes
}

struct KitsuList<Attributes: Decodable>: Decodable {
    var data: [KitsuResource<Attributes>]
}

struct KitsuMangaDTO: Decodable {
    struct Picture: Decodable { var medium: String?; var original: String? }
    var canonicalTitle: String?
    /// By language, some null.
    var titles: [String: String?]?
    var abbreviatedTitles: [String?]?
    var posterImage: Picture?
    var startDate: String?
    var mangaType: String?
    var chapterCount: Int?
    var volumeCount: Int?

    static func formatName(_ t: String) -> String {
        switch t {
        case "oneshot": return "One Shot"
        case "doujin": return "Doujinshi"
        case "oel": return "OEL"
        default: return t.capitalized
        }
    }
}

extension KitsuResource where Attributes == KitsuMangaDTO {
    var media: TrackerMedia? {
        let a = attributes
        let names = (a.titles ?? [:]).sorted { $0.key < $1.key }.compactMap(\.value)
        guard let id = Int(id), let title = a.canonicalTitle ?? names.first else { return nil }
        var others: [String] = []
        for t in names + (a.abbreviatedTitles ?? []).compactMap({ $0 })
        where !t.isEmpty && t != title && !others.contains(t) { others.append(t) }
        return TrackerMedia(service: .kitsu, id: id, title: title, alternativeTitles: others,
                            coverURL: (a.posterImage?.medium ?? a.posterImage?.original).flatMap(URL.init(string:)),
                            year: a.startDate.flatMap { Int($0.prefix(4)) }, format: a.mangaType.map(KitsuMangaDTO.formatName),
                            // Some say 0 for "not known".
                            totalChapters: a.chapterCount.flatMap { $0 > 0 ? $0 : nil },
                            totalVolumes: a.volumeCount.flatMap { $0 > 0 ? $0 : nil })
    }
}

struct KitsuEntryDTO: Decodable {
    var status: String?
    var progress: Int?
    /// Reading it again: the status stays "current".
    var reconsuming: Bool?
    /// 2 to 20, nil without a rating.
    var ratingTwenty: Double?

    func entry(mediaID: Int) -> TrackerEntry {
        let status = TrackerStatus.allCases.first { KitsuClient.statusValue($0) == self.status } ?? .reading
        return TrackerEntry(mediaID: mediaID, status: status == .reading && reconsuming == true ? .rereading : status,
                            progress: progress ?? 0)
    }
}

/// Kitsu's token address: an email or profile name with the password, then
/// a refresh token about every 30 days. Apps can't be registered there, so
/// there is no client id. (kitsu.app shows apps a browser check instead.)
public struct KitsuAuth: Sendable {
    static let tokenURL = URL(string: "https://kitsu.io/api/oauth/token")!
    let transport: HTTPTransport

    public init(transport: HTTPTransport = URLSessionTransport()) {
        self.transport = transport
    }

    public func signIn(userName: String, password: String, now: Date = Date()) async throws -> TrackerToken {
        do {
            return try await token([("grant_type", "password"), ("username", userName), ("password", password)], now: now)
        } catch TrackerError.signInRequired {
            throw TrackerError.signInFailed("Check the email and password.")
        }
    }

    public func refresh(_ old: TrackerToken, now: Date = Date()) async throws -> TrackerToken {
        guard let refresh = old.refreshToken else { throw TrackerError.signInRequired }
        return try await token([("grant_type", "refresh_token"), ("refresh_token", refresh)], now: now)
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
        // 400 invalid_grant: a wrong password, or a refresh token that ended.
        guard response.statusCode != 400 else { throw TrackerError.signInRequired }
        try TrackerHTTP.check(response, data: data)
        guard let r = try? JSONDecoder().decode(R.self, from: data), !r.access_token.isEmpty else {
            throw MangaError.decoding("Kitsu sent no token")
        }
        return TrackerToken(accessToken: r.access_token, refreshToken: r.refresh_token,
                            expiresAt: r.expires_in.map { now.addingTimeInterval($0) })
    }
}
