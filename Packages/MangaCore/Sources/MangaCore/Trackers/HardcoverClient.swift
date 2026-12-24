import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Hardcover's GraphQL API (`https://api.hardcover.app/v1/graphql`), for
/// one token. It tracks books, not chapters: a series is linked to one
/// book, and each finished volume marks the book at that place in the
/// linked book's series as read (`TrackerProgress.Target.books`).
public struct HardcoverClient: TrackerClient {
    public static let endpoint = URL(string: "https://api.hardcover.app/v1/graphql")!
    /// Asked for by their docs, on every request.
    static let userAgent = MangaUpdatesClient.userAgent
    public let service = TrackerService.hardcover
    let http: TrackerHTTP
    /// The signed-in user's id, needed to read their books.
    let userID: Int?

    public init(token: String, userID: Int? = nil, transport: HTTPTransport = URLSessionTransport()) {
        http = TrackerHTTP(transport: transport, token: token)
        self.userID = userID
    }

    public func currentUser() async throws -> TrackerAccount {
        struct R: Decodable { struct Me: Decodable { var id: Int; var username: String? }; var me: [Me] }
        let r: R = try await query("query { me { id username } }")
        guard let me = r.me.first else { throw TrackerError.signInRequired }
        return TrackerAccount(service: .hardcover, userID: me.id, userName: me.username ?? "Hardcover")
    }

    public func search(_ title: String) async throws -> [TrackerMedia] {
        struct R: Decodable {
            struct Search: Decodable { var results: Results }
            struct Results: Decodable { var hits: [Hit]? }
            struct Hit: Decodable { var document: HardcoverBookDTO }
            var search: Search
        }
        let r: R = try await query("query($q: String!) { search(query: $q, query_type: \"Book\", per_page: 25) { results } }",
                                   variables: ["q": .string(title)])
        return (r.search.results.hits ?? []).compactMap(\.document.media)
    }

    public func media(id: Int) async throws -> TrackerMedia {
        struct R: Decodable { struct Book: Decodable { var id: Int; var title: String? }; var books: [Book] }
        let r: R = try await query("query($id: Int!) { books(where: {id: {_eq: $id}}) { id title } }",
                                   variables: ["id": .int(id)])
        guard let book = r.books.first else { throw MangaError.notFound }
        return TrackerMedia(service: .hardcover, id: book.id, title: book.title ?? "#\(book.id)")
    }

    public func entry(mediaID: Int) async throws -> TrackerEntry? {
        try await userBook(mediaID).map { TrackerEntry(mediaID: mediaID, status: Self.status($0.status_id)) }
    }

    /// Sets the book's status, adding it to the library when needed.
    /// Hardcover starts and finishes the read (with today's date) itself.
    public func save(_ entry: TrackerEntry) async throws {
        try await write(entry.status, bookID: entry.mediaID, over: userBook(entry.mediaID))
    }

    private func write(_ newStatus: TrackerStatus, bookID: Int, over known: UserBook?) async throws {
        struct Result: Decodable { var error: String? }
        let status = AniListClient.Variable.int(Self.statusID(newStatus))
        let error: String?
        if let known {
            struct R: Decodable { var update_user_book: Result? }
            let r: R = try await query("mutation($id: Int!, $status: Int!) { update_user_book(id: $id, object: {status_id: $status}) { error } }",
                                       variables: ["id": .int(known.id), "status": status])
            error = r.update_user_book?.error
        } else {
            struct R: Decodable { var insert_user_book: Result? }
            let r: R = try await query("mutation($book: Int!, $status: Int!) { insert_user_book(object: {book_id: $book, status_id: $status}) { error } }",
                                       variables: ["book": .int(bookID), "status": status])
            error = r.insert_user_book?.error
        }
        if let error, !error.isEmpty { throw MangaError.graphQL([error]) }
    }

    /// Marks each finished book read. One the person paused, dropped or
    /// already read stays as it is; a volume Hardcover doesn't have is
    /// skipped.
    @discardableResult
    public func push(_ target: TrackerProgress.Target, mediaID: Int, totalChapters: Int?, totalVolumes: Int?) async throws -> TrackerEntry? {
        var written: TrackerEntry?
        for place in target.books ?? [] {
            guard let id = try await book(at: place, inSeriesOf: mediaID) else { continue }
            let known = try await userBook(id)
            switch known.map({ Self.status($0.status_id) }) {
            case .completed, .paused, .dropped: continue
            case nil, .planning, .reading, .rereading: break
            }
            try await write(.completed, bookID: id, over: known)
            written = TrackerEntry(mediaID: id, status: .completed)
        }
        return written
    }

    // MARK: Books

    private struct UserBook: Decodable { var id: Int; var status_id: Int? }

    private func userBook(_ bookID: Int) async throws -> UserBook? {
        struct R: Decodable { var user_books: [UserBook] }
        let uid: Int
        if let userID { uid = userID } else { uid = try await currentUser().userID }
        let r: R = try await query("query($user: Int!, $book: Int!) { user_books(where: {user_id: {_eq: $user}, book_id: {_eq: $book}}, limit: 1) { id status_id } }",
                                   variables: ["user": .int(uid), "book": .int(bookID)])
        return r.user_books.first
    }

    /// The book at `place` (a volume number) in the linked book's series;
    /// the linked book itself for 0 or when it's in no series. Nil when the
    /// series has nothing at that place.
    func book(at place: Double, inSeriesOf linked: Int) async throws -> Int? {
        guard place > 0 else { return linked }
        struct Place: Decodable { var series_id: Int; var position: Double? }
        struct Linked: Decodable { struct Book: Decodable { var book_series: [Place] }; var books: [Book] }
        let r: Linked = try await query("query($id: Int!) { books(where: {id: {_eq: $id}}) { book_series(order_by: {featured: desc}) { series_id position } } }",
                                        variables: ["id": .int(linked)])
        guard let series = r.books.first?.book_series.first(where: { $0.position != nil }) else { return linked }
        if series.position == place { return linked }
        struct Found: Decodable { struct Book: Decodable { var book_id: Int }; var book_series: [Book] }
        let found: Found = try await query("query($series: Int!, $place: float8!) { book_series(where: {series_id: {_eq: $series}, position: {_eq: $place}}, order_by: {book: {users_count: desc}}, limit: 1) { book_id } }",
                                           variables: ["series": .int(series.series_id), "place": .double(place)])
        return found.book_series.first?.book_id
    }

    // MARK: Statuses

    /// 1 Want to Read, 2 Currently Reading, 3 Read, 4 Paused, 5 Did Not
    /// Finish, 6 Ignored.
    static func status(_ id: Int?) -> TrackerStatus {
        switch id {
        case 1: return .planning
        case 3: return .completed
        case 4: return .paused
        case 5, 6: return .dropped
        default: return .reading
        }
    }

    static func statusID(_ status: TrackerStatus) -> Int {
        switch status {
        case .planning: return 1
        case .reading, .rereading: return 2
        case .completed: return 3
        case .paused: return 4
        case .dropped: return 5
        }
    }

    /// Hardcover takes 10 requests at once, then about one a second, and a
    /// few volumes finished together need more: waits when told to.
    private func sendPaced(_ request: URLRequest) async throws -> Data {
        for _ in 0..<3 {
            do { return try await http.send(request) } catch TrackerError.rateLimited(let wait?) where wait <= 5 {
                try await Task.sleep(for: .seconds(wait))
            }
        }
        return try await http.send(request)
    }

    private struct Failure: Decodable { struct E: Decodable { var message: String? }; var errors: [E]? }

    func query<T: Decodable>(_ text: String, variables: [String: AniListClient.Variable] = [:]) async throws -> T {
        var request = URLRequest(url: Self.endpoint)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(Self.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONEncoder().encode(AniListClient.Body(query: text, variables: variables))
        let data = try await sendPaced(request)
        if let errors = (try? JSONDecoder().decode(Failure.self, from: data))?.errors, !errors.isEmpty {
            throw MangaError.graphQL(errors.compactMap(\.message))
        }
        guard let value = (try? JSONDecoder().decode(AniListClient.Envelope<T>.self, from: data))?.data else {
            throw MangaError.decoding("Hardcover sent no data")
        }
        return value
    }
}

/// A book in Hardcover's search results.
struct HardcoverBookDTO: Decodable {
    struct Image: Decodable { var url: String? }
    struct Place: Decodable {
        struct Series: Decodable { var name: String? }
        var position: Double?
        var series: Series?
    }
    /// Sent as text.
    var id: String
    var title: String?
    var author_names: [String]?
    var release_year: Int?
    var image: Image?
    var featured_series: Place?

    var media: TrackerMedia? {
        guard let id = Int(id) else { return nil }
        let place = featured_series.flatMap { p in
            p.series?.name.map { name in p.position.map { "\(name) #\($0.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))))" } ?? name }
        }
        return TrackerMedia(service: .hardcover, id: id, title: title ?? "#\(id)", alternativeTitles: place.map { [$0] } ?? [],
                            coverURL: image?.url.flatMap(URL.init(string:)), year: release_year,
                            format: author_names?.first)
    }
}

/// Hardcover's sign-in: the device authorization grant (RFC 8628), on
/// every platform. The person opens a page, on their phone for the Apple
/// TV, and allows the code the app shows; the app asks for the token
/// meanwhile. A public client: no secret, no redirect.
public struct HardcoverAuth: Sendable {
    /// A code to allow on Hardcover.
    public struct Code: Decodable, Equatable, Sendable {
        public var device_code: String
        public var user_code: String
        /// The page to type the code on.
        public var verification_uri: URL
        /// The same page with the code filled in.
        public var verification_uri_complete: URL?
        public var expires_in: Double
        /// Seconds between two tries.
        public var interval: Double?

        public var page: URL { verification_uri_complete ?? verification_uri }
    }

    static let base = "https://api.hardcover.app/oauth2"
    static let scope = "read:catalog read:library read:me write:library"
    let clientID: String
    let transport: HTTPTransport

    public init(clientID: String, transport: HTTPTransport = URLSessionTransport()) {
        self.clientID = clientID
        self.transport = transport
    }

    public func begin() async throws -> Code {
        let (data, response) = try await post("device", [("client_id", clientID), ("scope", Self.scope)])
        try TrackerHTTP.check(response, data: data)
        guard let code = try? JSONDecoder().decode(Code.self, from: data) else {
            throw MangaError.decoding("Hardcover sent no code")
        }
        return code
    }

    /// Asks until the code is allowed. `sleep` waits that many seconds
    /// (tests don't). No connection for a moment (the app went to the
    /// background while the page is open) is tried again until the code
    /// runs out.
    public func token(for code: Code, sleep: @Sendable (Double) async throws -> Void = { try await Task.sleep(for: .seconds($0)) }) async throws -> TrackerToken {
        var wait = code.interval ?? 5
        let end = Date().addingTimeInterval(code.expires_in)
        while Date() < end {
            try await sleep(wait)
            guard let (data, response) = try? await post("token", [
                ("client_id", clientID), ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
                ("device_code", code.device_code)]) else {
                try Task.checkCancellation()
                continue
            }
            switch Self.error(data) {
            case nil: return try Self.token(data, response, now: Date())
            case "authorization_pending": continue
            case "slow_down": wait += 5
            case "access_denied": throw TrackerError.signInFailed("Access wasn't allowed.")
            default: throw TrackerError.signInFailed("The code ran out. Start again.")
            }
        }
        throw TrackerError.signInFailed("The code ran out. Start again.")
    }

    /// A refresh replaces both tokens, and using an old refresh token again
    /// signs the person out: save the new one at once.
    public func refresh(_ old: TrackerToken, now: Date = Date()) async throws -> TrackerToken {
        guard let refresh = old.refreshToken else { throw TrackerError.signInRequired }
        let (data, response) = try await post("token", [("client_id", clientID), ("grant_type", "refresh_token"),
                                                        ("refresh_token", refresh)])
        if Self.error(data) == "invalid_grant" { throw TrackerError.signInRequired }
        return try Self.token(data, response, now: now)
    }

    private static func error(_ data: Data) -> String? {
        struct E: Decodable { var error: String }
        return (try? JSONDecoder().decode(E.self, from: data))?.error
    }

    private static func token(_ data: Data, _ response: HTTPURLResponse, now: Date) throws -> TrackerToken {
        struct R: Decodable { var access_token: String; var refresh_token: String?; var expires_in: Double? }
        try TrackerHTTP.check(response, data: data)
        guard let r = try? JSONDecoder().decode(R.self, from: data), !r.access_token.isEmpty else {
            throw MangaError.decoding("Hardcover sent no token")
        }
        return TrackerToken(accessToken: r.access_token, refreshToken: r.refresh_token,
                            expiresAt: r.expires_in.map { now.addingTimeInterval($0) })
    }

    private func post(_ path: String, _ form: [(String, String)]) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: URL(string: "\(Self.base)/\(path)")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(HardcoverClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = TrackerHTTP.formBody(form)
        return try await transport.send(request)
    }
}
