import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// AniList's GraphQL API (`https://graphql.anilist.co`), for one token.
public struct AniListClient: TrackerClient {
    public static let endpoint = URL(string: "https://graphql.anilist.co")!
    public let service = TrackerService.aniList
    let http: TrackerHTTP
    /// The signed-in user's id, needed to read their list entry.
    let userID: Int?

    public init(token: String, userID: Int? = nil, transport: HTTPTransport = URLSessionTransport()) {
        http = TrackerHTTP(transport: transport, token: token)
        self.userID = userID
    }

    // MARK: Queries

    static let mediaFields = """
    id title { romaji english native userPreferred } synonyms coverImage { large } \
    startDate { year } format chapters volumes
    """

    public func currentUser() async throws -> TrackerAccount {
        struct R: Decodable { struct V: Decodable { var id: Int; var name: String }; var Viewer: V }
        let r: R = try await query("query { Viewer { id name } }")
        return TrackerAccount(service: .aniList, userID: r.Viewer.id, userName: r.Viewer.name)
    }

    public func search(_ title: String) async throws -> [TrackerMedia] {
        struct R: Decodable { struct P: Decodable { var media: [MediaDTO] }; var Page: P }
        let q = "query($search: String) { Page(perPage: 25) { media(search: $search, type: MANGA) { \(Self.mediaFields) } } }"
        let r: R = try await query(q, variables: ["search": .string(title)])
        return r.Page.media.map(\.media)
    }

    public func media(id: Int) async throws -> TrackerMedia {
        struct R: Decodable { var Media: MediaDTO }
        let r: R = try await query("query($id: Int) { Media(id: $id, type: MANGA) { \(Self.mediaFields) } }",
                                   variables: ["id": .int(id)])
        return r.Media.media
    }

    public func entry(mediaID: Int) async throws -> TrackerEntry? {
        struct R: Decodable { var MediaList: EntryDTO? }
        let uid: Int
        if let userID { uid = userID } else { uid = try await currentUser().userID }
        do {
            let r: R = try await query(
                "query($mediaId: Int, $userId: Int) { MediaList(mediaId: $mediaId, userId: $userId) { mediaId status progress progressVolumes } }",
                variables: ["mediaId": .int(mediaID), "userId": .int(uid)])
            return r.MediaList?.entry(mediaID: mediaID)
        } catch MangaError.notFound {
            // Not on the list.
            return nil
        }
    }

    public func save(_ entry: TrackerEntry) async throws {
        struct R: Decodable { struct E: Decodable { var id: Int }; var SaveMediaListEntry: E? }
        let _: R = try await query(
            """
            mutation($mediaId: Int, $status: MediaListStatus, $progress: Int, $progressVolumes: Int) { \
            SaveMediaListEntry(mediaId: $mediaId, status: $status, progress: $progress, progressVolumes: $progressVolumes) { id } }
            """,
            variables: ["mediaId": .int(entry.mediaID), "status": .string(Self.statusValue(entry.status)),
                        "progress": .int(entry.progress), "progressVolumes": .int(entry.progressVolumes)])
    }

    // MARK: Status names

    static func statusValue(_ s: TrackerStatus) -> String {
        switch s {
        case .reading: return "CURRENT"
        case .planning: return "PLANNING"
        case .completed: return "COMPLETED"
        case .paused: return "PAUSED"
        case .dropped: return "DROPPED"
        case .rereading: return "REPEATING"
        }
    }

    static func status(_ value: String?) -> TrackerStatus {
        switch value {
        case "PLANNING": return .planning
        case "COMPLETED": return .completed
        case "PAUSED": return .paused
        case "DROPPED": return .dropped
        case "REPEATING": return .rereading
        default: return .reading
        }
    }

    // MARK: Transport

    enum Variable: Encodable {
        case string(String), int(Int), double(Double)
        func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .string(let s): try c.encode(s)
            case .int(let i): try c.encode(i)
            case .double(let d): try c.encode(d)
            }
        }
    }

    struct Body: Encodable { var query: String; var variables: [String: Variable] }
    struct GQLError: Decodable { var message: String?; var status: Int? }
    struct Envelope<D: Decodable>: Decodable { var data: D?; var errors: [GQLError]? }

    func query<T: Decodable>(_ text: String, variables: [String: Variable] = [:]) async throws -> T {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Body(query: text, variables: variables))
        let data: Data
        do {
            data = try await http.send(request)
        } catch MangaError.http(let status, let body) where status == 400 {
            // GraphQL errors come back as 400 with the usual envelope.
            let env = try? JSONDecoder().decode(Envelope<T>.self, from: Data(body.utf8))
            throw Self.mapped(env?.errors?.map { ($0.message ?? "", $0.status) } ?? [], status: status, body: body)
        }
        let env: Envelope<T>
        do { env = try JSONDecoder().decode(Envelope<T>.self, from: data) } catch {
            throw MangaError.decoding(String(describing: error))
        }
        if let errors = env.errors, !errors.isEmpty, env.data == nil {
            throw Self.mapped(errors.map { ($0.message ?? "", $0.status) }, status: 200, body: "")
        }
        guard let value = env.data else { throw MangaError.decoding("AniList sent no data") }
        return value
    }

    static func mapped(_ errors: [(String, Int?)], status: Int, body: String) -> Error {
        if errors.contains(where: { $0.1 == 404 }) { return MangaError.notFound }
        if errors.contains(where: { $0.1 == 401 || $0.0.lowercased().contains("invalid token") }) {
            return TrackerError.signInRequired
        }
        if errors.isEmpty { return MangaError.http(status: status, body: body) }
        return MangaError.graphQL(errors.map(\.0))
    }
}

struct MediaDTO: Decodable {
    struct Title: Decodable { var romaji: String?; var english: String?; var native: String?; var userPreferred: String? }
    struct Cover: Decodable { var large: String? }
    struct Start: Decodable { var year: Int? }
    var id: Int
    var title: Title?
    var synonyms: [String]?
    var coverImage: Cover?
    var startDate: Start?
    var format: String?
    var chapters: Int?
    var volumes: Int?

    var media: TrackerMedia {
        let preferred: String? = title?.userPreferred ?? title?.romaji
        let main: String = preferred ?? title?.english ?? title?.native ?? "#\(id)"
        let names: [String?] = [title?.english, title?.romaji, title?.native]
        let candidates: [String] = names.compactMap { $0 } + (synonyms ?? [])
        var others: [String] = []
        for t in candidates where t != main && !others.contains(t) { others.append(t) }
        return TrackerMedia(service: .aniList, id: id, title: main, alternativeTitles: others,
                            coverURL: coverImage?.large.flatMap(URL.init(string:)), year: startDate?.year,
                            format: format.map(Self.formatName), totalChapters: chapters, totalVolumes: volumes)
    }

    static func formatName(_ f: String) -> String {
        switch f {
        case "MANGA": return "Manga"
        case "NOVEL": return "Light Novel"
        case "ONE_SHOT": return "One Shot"
        default: return f.capitalized
        }
    }
}

struct EntryDTO: Decodable {
    var mediaId: Int?
    var status: String?
    var progress: Int?
    var progressVolumes: Int?

    func entry(mediaID: Int) -> TrackerEntry {
        TrackerEntry(mediaID: mediaId ?? mediaID, status: AniListClient.status(status),
                     progress: progress ?? 0, progressVolumes: progressVolumes ?? 0)
    }
}
