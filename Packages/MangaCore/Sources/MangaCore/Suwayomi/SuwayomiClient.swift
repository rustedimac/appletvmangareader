import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for Suwayomi-Server's GraphQL API (`/api/graphql`). Only library
/// content is used: browsing sources and downloading are out of scope.
///
/// Auth (see docs/PROGRESS_SYNC.md): none, HTTP basic auth, or, for servers
/// in `UI_LOGIN` mode, the `login` mutation and Bearer tokens. Tokens are
/// refreshed, or the client logs in again, when the server answers 401,
/// for pages and covers too (`MangaServer.withImageRequest`).
public final class SuwayomiClient: MangaServer, @unchecked Sendable {
    public let config: ServerConfig
    let transport: HTTPTransport
    let username: String?
    let password: String?
    let loginMode: SuwayomiLoginMode
    let authHeader: String?
    private let tokens = SuwayomiTokens()
    /// Category ids to show ("0" is Default); nil shows the whole library.
    public let categoryScope: Set<String>?
    /// The last library grid category, shared by its pages.
    let gridCache = SuwayomiGridCache()

    /// Suwayomi's built-in category for manga not put in any other.
    public static let defaultCategoryID = "0"

    public init(config: ServerConfig, username: String?, password: String?,
                loginMode: SuwayomiLoginMode? = nil, categoryScope: Set<String>? = nil, transport: HTTPTransport) {
        self.config = config
        self.transport = transport
        self.categoryScope = categoryScope
        let user = username?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.username = user?.isEmpty == false ? user : nil
        self.password = password
        self.loginMode = loginMode ?? .basic
        if let user = self.username, self.loginMode == .basic {
            let raw = "\(user):\(password ?? "")"
            authHeader = "Basic " + Data(raw.utf8).base64EncodedString()
        } else {
            authHeader = nil
        }
    }

    /// Headers for the current login: basic auth, or the Bearer token.
    var authHeaders: [String: String] {
        if let authHeader { return ["Authorization": authHeader] }
        if let token = tokens.accessToken { return ["Authorization": "Bearer \(token)"] }
        return [:]
    }

    var http: HTTPClient {
        HTTPClient(baseURL: config.baseURL, transport: transport, defaultHeaders: authHeaders)
    }

    // MARK: GraphQL plumbing

    func graphQL<T: Decodable>(_ query: String, variables: [String: JSONValue] = [:], as type: T.Type = T.self) async throws -> T {
        guard loginMode == .token, username != nil else {
            return try await rawGraphQL(query, variables: variables, client: http)
        }
        if tokens.accessToken == nil { try await signIn() }
        do {
            return try await rawGraphQL(query, variables: variables, client: http)
        } catch let error as MangaError where error.isAuthFailure {
            try await renewToken()
            return try await rawGraphQL(query, variables: variables, client: http)
        }
    }

    func rawGraphQL<T: Decodable>(_ query: String, variables: [String: JSONValue], client: HTTPClient) async throws -> T {
        // Partial answers count: one failing field (a source that's down,
        // say) doesn't fail the whole list.
        try await client.graphQL(query, variables: variables, allowsPartial: true)
    }

    // MARK: Login (UI_LOGIN)

    struct LoginResponse: Decodable {
        struct Payload: Decodable { var accessToken: String; var refreshToken: String }
        var login: Payload
    }

    /// Logs in with the `login` mutation and keeps the tokens.
    func signIn() async throws {
        guard let username else { throw MangaError.missingCredential }
        let anonymous = HTTPClient(baseURL: config.baseURL, transport: transport)
        let r: LoginResponse = try await rawGraphQL(
            "mutation($u: String!, $p: String!) { login(input: {username: $u, password: $p}) { accessToken refreshToken } }",
            variables: ["u": .string(username), "p": .string(password ?? "")], client: anonymous)
        tokens.set(access: r.login.accessToken, refresh: r.login.refreshToken)
    }

    /// New access token from the refresh token, or a fresh login.
    func renewToken() async throws {
        struct Response: Decodable {
            struct Payload: Decodable { var accessToken: String }
            var refreshToken: Payload
        }
        if let refresh = tokens.refreshToken {
            let anonymous = HTTPClient(baseURL: config.baseURL, transport: transport)
            if let r: Response = try? await rawGraphQL(
                "mutation($t: String!) { refreshToken(input: {refreshToken: $t}) { accessToken } }",
                variables: ["t": .string(refresh)], client: anonymous) {
                tokens.set(access: r.refreshToken.accessToken, refresh: refresh)
                return
            }
        }
        // The old tokens stay until then: another request may have just
        // renewed them, and this sign-in may fail.
        try await signIn()
    }

    /// For a page or cover this server refused: makes sure there's a newer
    /// login than the one it carried. False when signing in doesn't help.
    // shortcut: pages refused together each renew it (six at most); share
    // one renewal if a server ever limits sign-ins.
    func renewLogin(refused request: URLRequest) async throws -> Bool {
        guard loginMode == .token, username != nil, request.url.map(config.isOwnAddress) == true else { return false }
        // Another request may have renewed it meanwhile.
        guard request.value(forHTTPHeaderField: "Authorization") == authHeaders["Authorization"] else { return true }
        do { try await renewToken() } catch MangaError.graphQL { return false }  // a wrong password
        return true
    }

    /// Works out how a server takes this username and password: the
    /// `login` mutation when it answers it, else basic auth.
    public static func detectLoginMode(config: ServerConfig, username: String, password: String,
                                       transport: HTTPTransport) async -> SuwayomiLoginMode {
        let probe = SuwayomiClient(config: config, username: username, password: password,
                                   loginMode: .token, transport: transport)
        do {
            try await probe.signIn()
            return .token
        } catch {
            return .basic
        }
    }

    /// The signed-in user on servers with user accounts (Suwayomi preview
    /// builds), or nil when the server has a single shared progress. Only
    /// a `login` sign-in maps to a user; every other mode is user 1.
    public func currentUser() async -> String? {
        guard loginMode == .token, username != nil else { return nil }
        struct Response: Decodable {
            struct User: Decodable { var username: String? }
            var user: User?
        }
        guard let r: Response = try? await graphQL("query { user { username } }") else { return nil }
        return r.user?.username
    }

    // MARK: MangaServer

    public func validate() async throws -> String {
        struct Response: Decodable {
            struct About: Decodable { var name: String?; var version: String? }
            var aboutServer: About
        }
        let r: Response = try await graphQL("query { aboutServer { name version } }")
        return "Connected to \(r.aboutServer.name ?? "Suwayomi") \(r.aboutServer.version ?? "")"
            .trimmingCharacters(in: .whitespaces)
    }

    public func categories() async throws -> [MangaCategory] {
        struct Response: Decodable {
            struct Category: Decodable { var id: Int; var name: String; var order: Int? }
            var categories: Nodes<Category>
        }
        let r: Response = try await graphQL("query { categories { nodes { id name order } } }")
        return r.categories.nodes
            .sorted { ($0.order ?? 0, $0.id) < ($1.order ?? 0, $1.id) }
            .map { MangaCategory(id: String($0.id), name: $0.name, order: $0.order ?? 0) }
            .filter { categoryScope?.contains($0.id) ?? true }
    }

    /// How to limit manga queries to the selected categories: `.all` when
    /// there's no limit, `.nothing` when nothing is selected, otherwise a
    /// `MangaFilter` literal.
    /// Default (id 0) has no rows in Suwayomi's category table, so it's
    /// matched as "no category".
    enum ScopeFilter: Equatable { case all, nothing, filter(String) }

    var scopeFilter: ScopeFilter {
        guard let scope = categoryScope else { return .all }
        let ids = scope.filter { $0 != Self.defaultCategoryID }.compactMap(Int.init).sorted()
        let includesDefault = scope.contains(Self.defaultCategoryID)
        var parts: [String] = []
        if !ids.isEmpty { parts.append("{categoryId: {in: [\(ids.map(String.init).joined(separator: ", "))]}}") }
        if includesDefault { parts.append("{categoryId: {isNull: true}}") }
        switch parts.count {
        case 0: return .nothing
        case 1: return .filter(parts[0])
        default: return .filter("{or: [\(parts.joined(separator: ", "))]}")
        }
    }

    /// Ids of library manga in the selected categories, for queries that
    /// can't filter by category themselves (chapters).
    func scopedMangaIDs() async throws -> [Int]? {
        switch scopeFilter {
        case .all: return nil
        case .nothing: return []
        case .filter(let filter):
            struct Response: Decodable {
                struct Manga: Decodable { var id: Int }
                var mangas: Nodes<Manga>
            }
            let r: Response = try await graphQL("query { mangas(condition: {inLibrary: true}, filter: \(filter)) { nodes { id } } }")
            var seen = Set<Int>()
            return r.mangas.nodes.map(\.id).filter { seen.insert($0).inserted }
        }
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: .default)
    }

    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        switch feed {
        case .newlyAdded:
            let filter: String
            switch scopeFilter {
            case .nothing: return []
            case .all: filter = ""
            case .filter(let f): filter = ", filter: \(f)"
            }
            struct Response: Decodable { var mangas: Nodes<SuwayomiGridManga> }
            let r: Response = try await graphQL(
                "query($first: Int!) { mangas(condition: {inLibrary: true}\(filter), orderBy: IN_LIBRARY_AT, orderByType: DESC, first: $first) { nodes { \(Self.listFields) inLibraryAt } } }",
                variables: ["first": .int(limit)]
            )
            return Array(r.mangas.nodes.map { m -> SeriesSummary in
                var series = summary(m)
                series.feedDate = Self.date(m.inLibraryAt)
                return series
            }.scoped(to: categoryScope).prefix(limit))
        case .recentlyUpdated:
            return try await chapterFeed(orderBy: "FETCHED_AT", limit: limit, requireRead: false)
        case .continueReading:
            return try await chapterFeed(orderBy: "LAST_READ_AT", limit: limit, requireRead: true)
        }
    }

    /// Builds a series list from the most recent chapters by some ordering,
    /// one entry per series.
    func chapterFeed(orderBy: String, limit: Int, requireRead: Bool) async throws -> [SeriesSummary] {
        struct Response: Decodable {
            struct ChapterNode: Decodable {
                var lastReadAt: FlexibleNumber?
                var fetchedAt: FlexibleNumber?
                var manga: SuwayomiGridManga
            }
            var chapters: Nodes<ChapterNode>
        }
        let mangaIDs = try await scopedMangaIDs()
        if mangaIDs?.isEmpty == true { return [] }
        var variables: [String: JSONValue] = ["first": .int(limit * 10)]
        var declarations = "$first: Int!"
        var filter = "inLibrary: {equalTo: true}"
        if let mangaIDs {
            variables["ids"] = .array(mangaIDs.map { .int($0) })
            declarations += ", $ids: [Int!]"
            filter += ", mangaId: {in: $ids}"
        }
        // Marking chapters unread stamps them as just read: unread ones on their first page are left out.
        // shortcut: so is a new series put down on its first page; ask this device's own progress if that is missed.
        if requireRead { filter += ", not: {isRead: {equalTo: false}, lastPageRead: {equalTo: 0}}" }
        let r: Response = try await graphQL(
            "query(\(declarations)) { chapters(filter: {\(filter)}, orderBy: \(orderBy), orderByType: DESC, first: $first) { nodes { lastReadAt fetchedAt manga { \(Self.listFields) } } } }",
            variables: variables
        )
        var seen = Set<Int>()
        var result: [SeriesSummary] = []
        for node in r.chapters.nodes {
            if requireRead && (node.lastReadAt?.value ?? 0) <= 0 { continue }
            var series = summary(node.manga)
            // Continue Reading skips series with every chapter read, so
            // they don't take the row's places (the app drops them too,
            // `BrowsePreferences.filterContinueReading`).
            if requireRead && series.isFinished { continue }
            series.feedDate = Self.date(requireRead ? node.lastReadAt : node.fetchedAt)
            guard ProfileServerSettings(selectedCategoryIDs: categoryScope).includes(series),
                  seen.insert(node.manga.manga.id).inserted else { continue }
            result.append(series)
            if result.count >= limit { break }
        }
        return result
    }

    /// Titles, then series by a matching author or artist, then series
    /// with a matching genre (`SearchMatch`), one query each. Genre
    /// matches are checked here because Suwayomi keeps genres as one
    /// joined string ("rom" must not find "Chromatic"). A server whose
    /// filter lacks the author or genre fields still answers with its
    /// title matches.
    public func search(_ query: String) async throws -> [SeriesSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        let scope: String?
        switch scopeFilter {
        case .nothing: return []
        case .all: scope = nil
        case .filter(let f): scope = f
        }
        async let titleTask = searchQuery("{title: {includesInsensitive: $q}}", scope: scope, query: trimmed)
        async let authorTask = searchQuery("{or: [{author: {includesInsensitive: $q}}, {artist: {includesInsensitive: $q}}]}",
                                           scope: scope, query: trimmed)
        // A genre name needs more than one character (`SearchMatch.genreMatches`).
        async let genreTask: [SuwayomiSearchManga] = SearchMatch.fold(trimmed).count < 2 ? []
            : searchQuery("{genre: {includesInsensitive: $q}}", scope: scope, query: trimmed)
        let titles = try await titleTask.map { summary($0.grid) }
        func byTitle(_ list: [SuwayomiSearchManga]) -> [SeriesSummary] {
            list.map { summary($0.grid) }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        }
        let byAuthor = byTitle(((try? await authorTask) ?? []).filter {
            [$0.author, $0.artist].contains { $0.map { SearchMatch.nameMatches($0, query: trimmed) } ?? false }
        })
        let byGenre = byTitle(((try? await genreTask) ?? []).filter {
            ($0.grid.genre ?? []).contains { SearchMatch.genreMatches($0, query: trimmed) }
        })
        return SearchMatch.merge(titles, byAuthor, byGenre).scoped(to: categoryScope)
    }

    /// Up to 60 library manga matching `match` (with `$q`), within the
    /// category scope.
    private func searchQuery(_ match: String, scope: String?, query: String) async throws -> [SuwayomiSearchManga] {
        struct Response: Decodable { var mangas: Nodes<SuwayomiSearchManga> }
        let filter = scope.map { "{and: [\(match), \($0)]}" } ?? match
        let r: Response = try await graphQL(
            "query($q: String!) { mangas(condition: {inLibrary: true}, filter: \(filter), first: 60) { nodes { \(Self.listFields) author artist genre } } }",
            variables: ["q": .string(query)]
        )
        return r.mangas.nodes
    }

    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        struct Response: Decodable {
            struct Manga: Decodable {
                var id: Int
                var title: String
                var description: String?
                var author: String?
                var artist: String?
                var genre: [String]?
                var status: String?
                var thumbnailUrl: String?
                var unreadCount: Int?
                var categories: Nodes<SuwayomiMangaDTO.CategoryRef>?
                var source: Source?
                var inLibraryAt: FlexibleNumber?
                var chapters: Nodes<SuwayomiChapterDTO>
            }
            struct Source: Decodable { var displayName: String?; var name: String? }
            var manga: Manga
        }
        guard let id = Int(seriesID) else { throw MangaError.notFound }
        let r: Response = try await graphQL(
            "query($id: Int!) { manga(id: $id) { id title description author artist genre status thumbnailUrl unreadCount inLibraryAt categories { nodes { id name } } source { displayName name } chapters { nodes { \(SuwayomiChapterDTO.fields) } } } }",
            variables: ["id": .int(id)]
        )
        let m = r.manga
        let ref = SeriesRef(serverID: config.id, seriesID: String(m.id))
        let authors = [m.author, m.artist].compactMap { $0 }.filter { !$0.isEmpty }
        var uniqueAuthors: [String] = []
        for a in authors where !uniqueAuthors.contains(a) { uniqueAuthors.append(a) }
        var detail = SeriesDetail(
            summary: SeriesSummary(ref: ref, title: m.title, coverURL: resolve(m.thumbnailUrl), unreadCount: m.unreadCount,
                                   categoryIDs: Self.categoryIDs(m.categories)),
            synopsis: m.description,
            authors: uniqueAuthors,
            genres: GenreVocabulary.chipOrder(m.genre ?? []),
            status: m.status.map { $0.capitalized },
            chapters: Self.chapters(from: m.chapters.nodes, seriesRef: ref)
        )
        let placement = Self.placement(categories: m.categories, source: m.source?.displayName ?? m.source?.name)
        detail.placement = placement.isEmpty ? nil : placement
        detail.serverAddedAt = Self.date(m.inLibraryAt)
        if let artist = m.artist, !artist.isEmpty {
            detail.writers = [m.author].compactMap { $0 }.filter { !$0.isEmpty }
            detail.artists = [artist]
        }
        return detail
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        struct Response: Decodable {
            struct Payload: Decodable { var pages: [String] }
            var fetchChapterPages: Payload
        }
        guard let id = Int(chapter.id) else { throw MangaError.notFound }
        let r: Response = try await graphQL(
            "mutation($id: Int!) { fetchChapterPages(input: {chapterId: $id}) { pages } }",
            variables: ["id": .int(id)]
        )
        return r.fetchChapterPages.pages.enumerated().compactMap { index, path in
            resolve(path).map { PageDescriptor(index: index, url: $0) }
        }
    }

    /// Straight from its address, so the reader's place stays: with KOReader
    /// sync on, `fetchChapterPages` can change it. Only a chapter on
    /// Suwayomi's own disk; it would fetch the rest from the source site.
    public func page(_ index: Int, of chapter: Chapter) async throws -> PageDescriptor? {
        guard chapter.isDownloaded == true, let order = chapter.sourceOrder else { return nil }
        return resolve("/api/v1/manga/\(chapter.seriesRef.seriesID)/chapter/\(order)/page/\(index)").map { PageDescriptor(index: index, url: $0) }
    }

    /// The first page of a chapter on Suwayomi's own disk, kept as a small
    /// tile (`ImagePipeline.tileFragment`). Nil for the rest: Suwayomi
    /// would have to fetch those from the source site. The id keeps a saved
    /// tile from standing in for another chapter once Suwayomi renumbers
    /// `sourceOrder`.
    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        guard chapter.isDownloaded == true, let index = chapter.sourceOrder else { return nil }
        return resolve("/api/v1/manga/\(chapter.seriesRef.seriesID)/chapter/\(index)/page/0#\(ImagePipeline.tileFragment)\(chapter.id)")
    }

    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        struct Response: Decodable {
            struct Payload: Decodable { var clientMutationId: String? }
            var updateChapter: Payload
        }
        guard let id = Int(chapter.id) else { throw MangaError.notFound }
        let _: Response = try await graphQL(
            "mutation($id: Int!, $page: Int!, $read: Boolean!) { updateChapter(input: {id: $id, patch: {lastPageRead: $page, isRead: $read}}) { clientMutationId } }",
            variables: ["id": .int(id), "page": .int(max(0, page)), "read": .bool(completed)]
        )
    }

    public func markUnread(chapters: [Chapter]) async throws {
        guard !chapters.isEmpty else { return }
        let ids = try chapters.map { chapter -> JSONValue in
            guard let id = Int(chapter.id) else { throw MangaError.notFound }
            return .int(id)
        }
        try await updateChaptersUnread(ids)
    }

    public func markSeriesUnread(_ seriesID: String) async throws {
        struct Response: Decodable {
            struct Manga: Decodable { var chapters: Nodes<ChapterID> }
            struct ChapterID: Decodable { var id: Int }
            var manga: Manga
        }
        guard let id = Int(seriesID) else { throw MangaError.notFound }
        let r: Response = try await graphQL("query($id: Int!) { manga(id: $id) { chapters { nodes { id } } } }",
                                            variables: ["id": .int(id)])
        let ids = r.manga.chapters.nodes.map { JSONValue.int($0.id) }
        guard !ids.isEmpty else { return }
        try await updateChaptersUnread(ids)
    }

    public func markRead(chapters: [Chapter], libraryID: String?) async throws {
        guard !chapters.isEmpty else { return }
        let ids = try chapters.map { chapter -> JSONValue in
            guard let id = Int(chapter.id) else { throw MangaError.notFound }
            return .int(id)
        }
        struct Response: Decodable {
            struct Payload: Decodable { var clientMutationId: String? }
            var updateChapters: Payload
        }
        let _: Response = try await graphQL(
            "mutation($ids: [Int!]!) { updateChapters(input: {ids: $ids, patch: {isRead: true}}) { clientMutationId } }",
            variables: ["ids": .array(ids)]
        )
    }

    func updateChaptersUnread(_ ids: [JSONValue]) async throws {
        struct Response: Decodable {
            struct Payload: Decodable { var clientMutationId: String? }
            var updateChapters: Payload
        }
        let _: Response = try await graphQL(
            "mutation($ids: [Int!]!) { updateChapters(input: {ids: $ids, patch: {isRead: false, lastPageRead: 0}}) { clientMutationId } }",
            variables: ["ids": .array(ids)]
        )
    }

    public func authorize(_ request: URLRequest) -> URLRequest {
        // A thumbnail URL the server gives can name any host: the login
        // goes only to this server's own addresses.
        guard request.url.map(config.isOwnAddress) == true else { return request }
        var r = request
        for (key, value) in authHeaders { r.setValue(value, forHTTPHeaderField: key) }
        return r
    }

    // MARK: Helpers

    /// Suwayomi returns server-relative paths like `/api/v1/manga/1/thumbnail`.
    /// Join them to the base URL, keeping any reverse-proxy path prefix.
    func resolve(_ path: String?) -> URL? {
        guard let path, !path.isEmpty else { return nil }
        if let absolute = URL(string: path), absolute.scheme != nil { return absolute }
        var base = config.baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        return URL(string: base + (path.hasPrefix("/") ? path : "/" + path))
    }

    func summary(_ m: SuwayomiMangaDTO) -> SeriesSummary {
        var s = SeriesSummary(ref: SeriesRef(serverID: config.id, seriesID: String(m.id)), title: m.title,
                              coverURL: resolve(m.thumbnailUrl), unreadCount: m.unreadCount,
                              categoryIDs: Self.categoryIDs(m.categories))
        s.authors = m.authors
        if let artist = m.artist?.trimmingCharacters(in: .whitespacesAndNewlines), !artist.isEmpty {
            s.writers = [m.author].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            s.artists = [artist]
        }
        return s
    }

    /// Category names (Default when the manga is in none) and the source.
    /// Nil `categories` means the server didn't send them.
    static func placement(categories: Nodes<SuwayomiMangaDTO.CategoryRef>?, source: String?) -> SeriesPlacement {
        let names: [String]
        if let nodes = categories?.nodes {
            names = nodes.isEmpty ? ["Default"] : nodes.compactMap(\.name)
        } else {
            names = []
        }
        // Suwayomi's local folder source isn't worth naming.
        let from = source.flatMap { $0.caseInsensitiveCompare("Local source") == .orderedSame ? nil : $0 }
        return SeriesPlacement(categories: names, source: from)
    }

    /// Suwayomi sends epoch seconds (some fields in milliseconds); 0 is "never".
    static func date(_ value: FlexibleNumber?) -> Date? {
        guard let v = value?.value, v > 0 else { return nil }
        return Date(timeIntervalSince1970: v > 100_000_000_000 ? v / 1000 : v)
    }

    /// Home rows and search ask for the chapter count too, for poster
    /// captions. `chapters { totalCount }` is in every Suwayomi GraphQL
    /// schema, unlike the grid's sort fields.
    static let listFields = SuwayomiMangaDTO.fields + " chapters { totalCount }"

    func summary(_ m: SuwayomiGridManga) -> SeriesSummary {
        var s = summary(m.manga)
        s.chapterCount = m.chapterCount
        s.serverAddedAt = m.date(for: .recentlyAdded)
        s.latestChapterAt = m.date(for: .recentlyUpdated)
        return s
    }

    /// A manga in no category is in Default.
    static func categoryIDs(_ nodes: Nodes<SuwayomiMangaDTO.CategoryRef>?) -> [String]? {
        guard let nodes else { return nil }
        let ids = nodes.nodes.map { String($0.id) }
        return ids.isEmpty ? [defaultCategoryID] : ids
    }

    /// Orders chapters oldest to newest. Suwayomi's `sourceOrder` follows
    /// the source's list; we check the chapter numbers to pick the direction.
    static func chapters(from nodes: [SuwayomiChapterDTO], seriesRef: SeriesRef) -> [Chapter] {
        let sorted = ChapterOrdering.readingOrder(nodes) {
            ChapterOrdering.Item(sourceOrder: $0.sourceOrder, number: $0.chapterNumber, name: $0.name ?? "", id: $0.id)
        }
        return sorted.enumerated().map { index, c in
            let pageCount = max(0, c.pageCount ?? 0)
            return Chapter(
                id: String(c.id),
                seriesRef: seriesRef,
                volumeID: nil,
                title: c.name ?? "Chapter \(c.chapterNumber.map { String(format: "%g", $0) } ?? String(index + 1))",
                number: Double(index + 1),
                pageCount: pageCount,
                lastPageRead: max(0, c.lastPageRead ?? 0),
                isRead: c.isRead ?? false,
                updatedAt: (c.uploadDate?.value).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 > 1e11 ? $0 / 1000 : $0) : nil },
                lastReadAt: (c.lastReadAt?.value).flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0 > 1e11 ? $0 / 1000 : $0) : nil },
                group: c.scanlator,
                // Suwayomi sends -1 for "no number".
                chapterNumber: c.chapterNumber.flatMap { $0 >= 0 ? $0 : nil },
                // Sources write it in the name ("Vol.2 Ch.11").
                volume: c.name.flatMap { FolderChapterName($0).volume },
                sourceOrder: c.sourceOrder,
                isDownloaded: c.isDownloaded,
                addedAt: date(c.fetchedAt)
            )
        }
    }
}

struct SuwayomiMangaDTO: Decodable {
    static let fields = "id title thumbnailUrl unreadCount inLibrary author artist categories { nodes { id } }"
    struct CategoryRef: Decodable { var id: Int; var name: String? }
    var id: Int
    var title: String
    var thumbnailUrl: String?
    var unreadCount: Int?
    var inLibrary: Bool?
    var author: String?
    var artist: String?
    var categories: Nodes<CategoryRef>?

    /// Author, then the artist when it's someone else.
    var authors: [String] {
        var seen = Set<String>()
        return [author, artist].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}

struct SuwayomiChapterDTO: Decodable {
    static let fields = "id name chapterNumber scanlator sourceOrder isRead lastPageRead lastReadAt pageCount uploadDate fetchedAt isDownloaded"
    var id: Int
    var name: String?
    var chapterNumber: Double?
    /// The release group (MangaDex: the scanlation team, or "Uploaded by
    /// <user>" when none is credited).
    var scanlator: String?
    var sourceOrder: Int?
    var isRead: Bool?
    var lastPageRead: Int?
    var lastReadAt: FlexibleNumber?
    var pageCount: Int?
    var uploadDate: FlexibleNumber?
    var isDownloaded: Bool?
    /// When Suwayomi found the chapter, in seconds.
    var fetchedAt: FlexibleNumber?
}

/// Access and refresh tokens for `UI_LOGIN` servers. Read synchronously by
/// `authorize(_:)` for image requests, so it's a lock, not an actor.
final class SuwayomiTokens: @unchecked Sendable {
    private let lock = NSLock()
    private var access: String?
    private var refresh: String?

    var accessToken: String? { lock.withLock { access } }
    var refreshToken: String? { lock.withLock { refresh } }

    func set(access: String, refresh: String) {
        lock.withLock { self.access = access; self.refresh = refresh }
    }
}

struct Nodes<T: Decodable>: Decodable {
    var nodes: [T]
}

struct GraphQLRequest: Encodable {
    var query: String
    var variables: [String: JSONValue]
}

struct GraphQLResponse<T: Decodable>: Decodable {
    struct GraphQLError: Decodable { var message: String }
    var data: T?
    var errors: [GraphQLError]?
}

extension HTTPClient {
    /// Posts to `api/graphql` (Suwayomi, Stump). With `allowsPartial`, an
    /// answer that has errors but whose data still decodes is returned.
    func graphQL<T: Decodable>(_ query: String, variables: [String: JSONValue], allowsPartial: Bool) async throws -> T {
        let body = GraphQLRequest(query: query, variables: variables)
        let request = try request("POST", "api/graphql", body: Self.encoder.encode(body))
        let response = try Self.decode(GraphQLResponse<T>.self, from: try await send(request))
        if let errors = response.errors, !errors.isEmpty {
            let messages = errors.map(\.message)
            if messages.contains(where: { $0.localizedCaseInsensitiveContains("unauthorized") }) {
                throw MangaError.unauthorized
            }
            if allowsPartial, let value = response.data { return value }
            throw MangaError.graphQL(messages)
        }
        guard let value = response.data else { throw MangaError.decoding("GraphQL response had no data") }
        return value
    }
}

public enum JSONValue: Encodable, Hashable, Sendable {
    case int(Int)
    case double(Double)
    case string(String)
    case bool(Bool)
    case array([JSONValue])
    case object([String: JSONValue])
    case null

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .int(let v): try c.encode(v)
        case .double(let v): try c.encode(v)
        case .string(let v): try c.encode(v)
        case .bool(let v): try c.encode(v)
        case .array(let v): try c.encode(v)
        case .object(let v): try c.encode(v)
        case .null: try c.encodeNil()
        }
    }
}

/// Suwayomi encodes 64-bit timestamps as `LongString` (a JSON string), but
/// accept plain numbers too.
struct FlexibleNumber: Decodable, Hashable {
    var value: Double

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let d = try? c.decode(Double.self) {
            value = d
        } else if let s = try? c.decode(String.self), let d = Double(s) {
            value = d
        } else {
            value = 0
        }
    }
}
