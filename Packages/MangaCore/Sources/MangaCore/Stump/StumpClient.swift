import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for Stump's GraphQL API (`/api/graphql`), verified against Stump
/// 0.1.14 and 0.1.16. Covers, pages and files are plain REST addresses.
///
/// Login is an API key (Stump → Settings → API Keys) sent as a Bearer
/// token, or a username and password: the app signs in for an access token,
/// keeps it in memory only, and signs in again when the server answers 401.
///
/// Mapping: Stump libraries are categories, series are series, and each
/// book is a `Chapter`. Progress belongs to the Stump user.
public final class StumpClient: MangaServer, @unchecked Sendable {
    public let config: ServerConfig
    let transport: HTTPTransport
    /// Library ids to show; nil shows every library.
    public let categoryScope: Set<String>?
    private let apiKey: String
    private let username: String
    private let password: String
    private let tokens = SuwayomiTokens()

    public init(config: ServerConfig, apiKey: String?, username: String?, password: String?,
                categoryScope: Set<String>? = nil, transport: HTTPTransport) {
        self.config = config
        self.transport = CookielessTransport(inner: transport)
        self.categoryScope = categoryScope
        self.apiKey = apiKey?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.username = username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.password = password ?? ""
    }

    // MARK: Login

    private var authHeaders: [String: String] {
        let token = apiKey.isEmpty ? tokens.accessToken : apiKey
        return token.map { ["Authorization": "Bearer \($0)"] } ?? [:]
    }

    var http: HTTPClient { HTTPClient(baseURL: config.baseURL, transport: transport, defaultHeaders: authHeaders) }

    private func signIn() async throws {
        struct Reply: Decodable { var accessToken: String }
        guard !username.isEmpty else { throw MangaError.missingCredential }
        let anonymous = HTTPClient(baseURL: config.baseURL, transport: transport)
        let reply: Reply = try await anonymous.post("api/v2/auth/login", query: ["generate_token": "true"],
                                                    body: ["username": username, "password": password])
        tokens.set(access: reply.accessToken, refresh: "")
    }

    /// Runs `work` signed in, and once more with a new token when a
    /// password login's token has expired.
    private func signedIn<T>(_ work: (HTTPClient) async throws -> T) async throws -> T {
        guard apiKey.isEmpty else { return try await work(http) }
        if tokens.accessToken == nil { try await signIn() }
        do {
            return try await work(http)
        } catch let error as MangaError where error.isAuthFailure {
            try await signIn()
            return try await work(http)
        }
    }

    /// For a page, cover or book file this server refused: makes sure there's
    /// a newer login than the one it carried. False when signing in doesn't help.
    func renewLogin(refused request: URLRequest) async throws -> Bool {
        guard apiKey.isEmpty, !username.isEmpty, request.url.map(config.isOwnAddress) == true else { return false }
        // Another request may have renewed it meanwhile.
        guard request.value(forHTTPHeaderField: "Authorization") == authHeaders["Authorization"] else { return true }
        do { try await signIn() } catch MangaError.unauthorized { return false }  // a wrong password
        return true
    }

    /// Any call renews a password login that ran out; a key never does.
    func checkLogin() async throws {
        if apiKey.isEmpty { _ = try await categories() }
    }

    /// Any error fails the whole call: a content filter must not read a
    /// book whose genres failed to load as one with no genres.
    func graphQL<T: Decodable>(_ query: String, variables: [String: JSONValue] = [:], as type: T.Type = T.self) async throws -> T {
        try await signedIn { try await $0.graphQL(query, variables: variables, allowsPartial: false) }
    }

    public func authorize(_ request: URLRequest) -> URLRequest {
        // Only send the login to this server: same scheme, host and port.
        guard request.url.map(config.isOwnAddress) == true else { return request }
        var request = request
        request.httpShouldHandleCookies = false
        for (key, value) in authHeaders { request.setValue(value, forHTTPHeaderField: key) }
        return request
    }

    public func validate() async throws -> String {
        struct Me: Decodable { struct User: Decodable { var username: String }; var me: User }
        struct Version: Decodable { var semver: String? }
        let me: Me = try await graphQL("{ me { username } }")
        let version: Version? = try? await http.post("api/v2/version", body: [String: String]())
        return "Signed in to Stump\(version?.semver.map { " \($0)" } ?? "") as \(me.me.username)"
    }

    // MARK: Libraries and series

    public func categories() async throws -> [MangaCategory] {
        struct Reply: Decodable { var libraries: StumpPage<StumpLibrary> }
        let reply: Reply = try await graphQL(
            "{ libraries(orderBy: [], pagination: {none: {unpaginated: true}}) { nodes { id name } } }")
        return reply.libraries.nodes
            .compactMap { library in library.id.map { ($0, library.name ?? "") } }
            .sorted { $0.1.localizedStandardCompare($1.1) == .orderedAscending }
            .enumerated()
            .map { index, library in MangaCategory(id: library.0, name: library.1, order: index) }
            .filter { categoryScope?.contains($0.id) ?? true }
    }

    /// What a poster needs. Series metadata is usually empty in Stump (it
    /// comes from `series.json`), so the authors are the first book's.
    static let summaryFields = """
        id resolvedName libraryId createdAt updatedAt mediaCount unreadCount \
        library { name config { defaultReadingDir defaultReadingMode } } \
        media(take: 1) { metadata { writers pencillers } }
        """

    /// `page` starts at 1.
    func seriesPage(_ filter: JSONValue, order: String = "NAME", direction: String = "ASC", page: Int, pageSize: Int,
                    fields: String = summaryFields) async throws -> StumpPage<StumpSeries> {
        struct Reply: Decodable { var series: StumpPage<StumpSeries> }
        let reply: Reply = try await graphQL("""
            query($filter: SeriesFilterInput!, $page: Int!, $size: Int!) { series(filter: $filter, \
            orderBy: [{series: {field: \(order), direction: \(direction)}}], \
            pagination: {offset: {page: $page, pageSize: $size}}) { nodes { \(fields) } \
            pageInfo { ... on OffsetPaginationInfo { totalPages totalItems } } } }
            """, variables: ["filter": filter, "page": .int(max(1, page)), "size": .int(pageSize)])
        return reply.series
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: .default, filter: .empty)
    }

    /// Stump can't filter series by genre, and its publishers sit on the
    /// books, which it doesn't filter series by either.
    public var libraryFilterSupport: LibraryFilterSupport { [.status, .readProgress] }

    public var filtersTitles: Bool { true }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                       filter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        // Stump has no last-read order, so that one stays by title.
        let dir = sort.ascending ? "ASC" : "DESC"
        let (order, direction) = switch sort.field {
        case .titleAscending: ("NAME", dir)
        case .recentlyAdded: ("CREATED_AT", dir)
        case .recentlyUpdated: ("UPDATED_AT", dir)
        default: ("NAME", "ASC")
        }
        let result = try await seriesPage(Self.condition(library: category.id, filter: filter), order: order,
                                          direction: direction, page: page, pageSize: pageSize)
        let hasMore = result.pageInfo?.totalPages.map { page < $0 } ?? (result.nodes.count >= pageSize)
        return Paged(items: result.nodes.map(summary), hasMore: hasMore)
    }

    static func condition(library: String, filter: LibraryFilter) -> JSONValue {
        var parts: [String: JSONValue] = ["libraryId": .object(["eq": .string(library)])]
        if !filter.statuses.isEmpty {
            // `like` ignores case; Stump keeps the text `series.json` has.
            let names = filter.statuses.flatMap(\.stumpValues).sorted().map(JSONValue.string)
            parts["metadata"] = .object(["status": .object(["likeAnyOf": .array(names)])])
        }
        let read: [String]
        switch filter.readProgress {
        case .any: read = []
        case .unread: read = ["NOT_STARTED"]
        case .inProgress: read = ["READING"]
        case .unfinished: read = ["NOT_STARTED", "READING"]
        case .read: read = ["FINISHED"]
        }
        if !read.isEmpty { parts["readingStatus"] = .object(["isAnyOf": .array(read.map(JSONValue.string))]) }
        if !filter.titleWords.isEmpty { parts["_and"] = .array(filter.titleWords.map { .object(titled($0)) }) }
        return .object(parts)
    }

    /// Series with `words` in the folder's name or the title.
    private static func titled(_ words: String) -> [String: JSONValue] {
        let contains = JSONValue.object(["contains": .string(words)])
        return ["_or": .array([.object(["name": contains]), .object(["metadata": .object(["title": contains])])])]
    }

    public func seriesCount(in category: MangaCategory) async throws -> Int? {
        try await seriesPage(Self.condition(library: category.id, filter: .empty), page: 1, pageSize: 1, fields: "id")
            .pageInfo?.totalItems
    }

    /// `{libraryId: {anyOf: […]}}` for the selected libraries.
    private var scopeParts: [String: JSONValue] {
        guard let categoryScope else { return [:] }
        return ["libraryId": .object(["anyOf": .array(categoryScope.sorted().map(JSONValue.string))])]
    }

    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        if categoryScope?.isEmpty == true { return [] }
        switch feed {
        case .continueReading:
            // Books in progress, most recently read first, one row per series.
            struct Reply: Decodable { var keepReading: StumpPage<StumpMedia> }
            let reply: Reply = try await graphQL("""
                query($size: Int!) { keepReading(pagination: {offset: {page: 1, pageSize: $size}}) { \
                nodes { readProgress { updatedAt } series { \(Self.summaryFields) } } } }
                """, variables: ["size": .int(limit * 2)])
            return Array(reply.keepReading.nodes.compactMap { book -> SeriesSummary? in
                guard var s = book.series.map(summary) else { return nil }
                s.feedDate = book.readProgress?.updatedAt
                return s
            }.scoped(to: categoryScope).prefix(limit))
        case .newlyAdded, .recentlyUpdated:
            let added = feed == .newlyAdded
            let result = try await seriesPage(.object(scopeParts), order: added ? "CREATED_AT" : "UPDATED_AT",
                                              direction: "DESC", page: 1, pageSize: limit)
            return result.nodes.map { dto in
                var s = summary(dto)
                s.feedDate = added ? dto.createdAt : dto.updatedAt ?? dto.createdAt
                return s
            }
        }
    }

    /// Series by title, then series with a book by that writer or artist.
    public func search(_ query: String) async throws -> [SeriesSummary] {
        struct Reply: Decodable { var series: StumpPage<StumpSeries>; var media: StumpPage<StumpMedia> }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, categoryScope?.isEmpty != true else { return [] }
        let contains = JSONValue.object(["contains": .string(trimmed)])
        var byTitle = scopeParts
        byTitle.merge(Self.titled(trimmed)) { $1 }
        var byPerson: [String: JSONValue] = ["metadata": .object(["_or": .array([
            .object(["writers": contains]), .object(["pencillers": contains]),
        ])])]
        if categoryScope != nil { byPerson["series"] = .object(scopeParts) }
        let reply: Reply = try await graphQL("""
            query($titles: SeriesFilterInput!, $people: MediaFilterInput!) { \
            series(filter: $titles, orderBy: [{series: {field: NAME, direction: ASC}}], \
            pagination: {offset: {page: 1, pageSize: 50}}) { nodes { \(Self.summaryFields) } } \
            media(filter: $people, orderBy: [{media: {field: NAME, direction: ASC}}], \
            pagination: {offset: {page: 1, pageSize: 200}}) { nodes { series { \(Self.summaryFields) } } } }
            """, variables: ["titles": .object(byTitle), "people": .object(byPerson)])
        return (reply.series.nodes + reply.media.nodes.compactMap(\.series)).map(summary).scoped(to: categoryScope)
    }

    public func chapterCount(seriesID: String) async throws -> SeriesCount {
        struct Reply: Decodable { var seriesById: StumpSeries? }
        let reply: Reply = try await graphQL("query($id: ID!) { seriesById(id: $id) { id mediaCount } }",
                                             variables: ["id": .string(seriesID)])
        guard let series = reply.seriesById else { throw MangaError.notFound }
        return SeriesCount(count: series.mediaCount ?? 0, unit: .book)
    }

    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        struct Reply: Decodable { var seriesById: StumpSeries? }
        let reply: Reply = try await graphQL("""
            query($id: ID!) { seriesById(id: $id) { id resolvedName resolvedDescription libraryId createdAt updatedAt \
            mediaCount unreadCount tags { name } metadata { genres writers links status ageRating } \
            library { name config { defaultReadingDir defaultReadingMode } } \
            media { id resolvedName extension pages status seriesPosition createdAt updatedAt tags { name } \
            metadata { summary genres writers pencillers ageRating language number } \
            readProgress { page updatedAt locator { locations { fragments } } } readHistory { completedAt dnf } } } }
            """, variables: ["id": .string(seriesID)])
        guard let series = reply.seriesById else { throw MangaError.notFound }
        let books = series.media ?? []
        let synopsis = ([series.resolvedDescription] + books.prefix(1).map { $0.metadata?.summary })
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
        let tags = Self.tags(of: series)
        var detail = SeriesDetail(
            summary: summary(series),
            synopsis: synopsis,
            authors: Self.unique(Self.writers(of: series) + Self.artists(of: series)),
            genres: GenreVocabulary.chipOrder(Self.unique(Self.genres(of: series) + tags)),
            status: PublicationStatus.allCases.first { $0.stumpValues.contains(series.metadata?.status?.lowercased() ?? "") }?.title,
            chapters: Self.chapters(from: books, seriesRef: ref(series.id)))
        if let name = series.library?.name, !name.isEmpty { detail.placement = SeriesPlacement(categories: [name]) }
        detail.tags = tags
        detail.language = books.lazy.compactMap { $0.metadata?.language }.first
        detail.ageRating = Self.ageRating(of: series)
        detail.webLinks = (series.metadata?.links ?? []).compactMap(URL.init(string:))
        (detail.writers, detail.artists) = Self.roles(of: series)
        return detail
    }

    // MARK: Pages and progress

    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        try? http.url("api/v2/media/\(HTTPClient.escape(chapter.id))/thumbnail")
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        // An all-pictures EPUB: Stump counts its text positions, not its pictures.
        if chapter.format == .epub { return try await download(chapter).pages() }
        struct Reply: Decodable { var mediaById: StumpMedia? }
        let reply: Reply = try await graphQL(
            "query($id: ID!) { mediaById(id: $id) { pages analysisData { dimensions { width height } } } }",
            variables: ["id": .string(chapter.id)])
        guard let book = reply.mediaById else { throw MangaError.notFound }
        let count = book.pages ?? 0
        // Sizes are known once Stump has analyzed the book.
        let sizes = book.analysisData?.dimensions ?? []
        return try (0..<max(0, count)).map { index in
            let size = sizes.count == count ? sizes[index] : nil
            return PageDescriptor(
                index: index, url: try http.url("api/v2/media/\(HTTPClient.escape(chapter.id))/page/\(index + 1)"),
                size: size.flatMap { $0.width > 0 && $0.height > 0 ? PageSize(width: Double($0.width), height: Double($0.height)) : nil })
        }
    }

    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        struct Reply: Decodable {}
        let id = JSONValue.string(chapter.id)
        if completed {
            let _: Reply = try await graphQL("mutation($id: ID!) { finishMediaProgress(id: $id) }", variables: ["id": id])
            return
        }
        let input: JSONValue
        if chapter.format == .epub {
            input = .object(["epub": try await bookPlace(chapter, section: page)])
        } else {
            // One-based, and reaching the last page finishes the book, so a
            // book left unfinished on it is saved a page earlier.
            let last = chapter.pageCount > 0 ? chapter.pageCount - 1 : Int.max
            input = .object(["paged": .object(["page": .int(min(max(0, page) + 1, last))])])
        }
        let _: Reply = try await graphQL(
            "mutation($id: ID!, $input: MediaProgressInput!) { updateMediaProgress(id: $id, input: $input) { id } }",
            variables: ["id": id, "input": input])
    }

    /// An EPUB's place as Stump keeps it: the section's file and how far
    /// into the book it starts. The section's number goes along as a
    /// fragment, which is what this app reads back (`section(of:)`).
    private func bookPlace(_ chapter: Chapter, section: Int) async throws -> JSONValue {
        let book = try await download(chapter)
        let package = try await book.archives.epub(for: book.request, transport: transport)
        let count = package.imagePages?.count ?? package.sections.count
        let share = JSONValue.string(String(Double(min(section, count - 1)) / Double(count)))
        let item = package.sections[min(max(0, section), package.sections.count - 1)]
        let href = item.url.standardizedFileURL.pathComponents
            .dropFirst(package.folder.standardizedFileURL.pathComponents.count).joined(separator: "/")
        return .object(["percentage": share, "locator": .object([
            "chapterTitle": .string(chapter.title), "href": .string(href), "type": .string(item.mediaType),
            "locations": .object(["fragments": .array([.string("section=\(section)")]), "totalProgression": share]),
        ])])
    }

    /// The section this app saved, or nil for a place saved elsewhere.
    static func section(of progress: StumpMedia.Progress?) -> Int? {
        progress?.locator?.locations?.fragments?.lazy
            .compactMap { $0.hasPrefix("section=") ? Int($0.dropFirst(8)) : nil }.first
    }

    /// A book in progress and a finished one are separate records in Stump.
    public func markUnread(chapters: [Chapter]) async throws {
        for chapter in chapters { try await clearProgress(chapter.id) }
    }

    private func clearProgress(_ id: String) async throws {
        struct Reply: Decodable {}
        let _: Reply = try await graphQL(
            "mutation($id: ID!) { clearMediaProgress(id: $id) deleteMediaReadingHistory(id: $id) }",
            variables: ["id": .string(id)])
    }

    public func markSeriesUnread(_ seriesID: String) async throws {
        struct Books: Decodable { var media: StumpPage<StumpMedia> }
        struct Reply: Decodable {}
        // Clearing a series' history leaves the books still being read.
        let reading: Books = try await graphQL("""
            query($id: String!) { media(filter: {seriesId: {eq: $id}, readingStatus: {is: READING}}, orderBy: [], \
            pagination: {none: {unpaginated: true}}) { nodes { id } } }
            """, variables: ["id": .string(seriesID)])
        for id in reading.media.nodes.compactMap(\.id) { try await clearProgress(id) }
        let _: Reply = try await graphQL("mutation($id: ID!) { clearSeriesReadingHistory(id: $id) }",
                                         variables: ["id": .string(seriesID)])
    }

    // MARK: Mapping

    func ref(_ id: String) -> SeriesRef { SeriesRef(serverID: config.id, seriesID: id) }

    func summary(_ dto: StumpSeries) -> SeriesSummary {
        var s = SeriesSummary(ref: ref(dto.id), title: dto.resolvedName ?? "",
                              coverURL: try? http.url("api/v2/series/\(HTTPClient.escape(dto.id))/thumbnail"),
                              unreadCount: dto.unreadCount, libraryID: dto.libraryId,
                              chapterCount: dto.mediaCount, countUnit: .book)
        s.authors = Self.unique(Self.writers(of: dto) + Self.artists(of: dto))
        (s.writers, s.artists) = Self.roles(of: dto)
        s.serverAddedAt = dto.createdAt
        s.serverReadingStyle = ServerReadingStyle.stump(direction: dto.library?.config?.defaultReadingDir,
                                                        mode: dto.library?.config?.defaultReadingMode)
        return s
    }

    // A series' own metadata and its books' as one, each name once.
    static func writers(of s: StumpSeries) -> [String] {
        unique((s.metadata?.writers ?? []) + (s.media ?? []).flatMap { $0.metadata?.writers ?? [] })
    }

    static func artists(of s: StumpSeries) -> [String] {
        unique((s.media ?? []).flatMap { $0.metadata?.pencillers ?? [] })
    }

    /// Writers and artists apart, or nils when no artist is named.
    static func roles(of s: StumpSeries) -> ([String]?, [String]?) {
        let artists = artists(of: s)
        return artists.isEmpty ? (nil, nil) : (writers(of: s), artists)
    }

    static func genres(of s: StumpSeries) -> [String] {
        unique((s.metadata?.genres ?? []) + (s.media ?? []).flatMap { $0.metadata?.genres ?? [] })
    }

    static func tags(of s: StumpSeries) -> [String] {
        unique(((s.tags ?? []) + (s.media ?? []).flatMap { $0.tags ?? [] }).map(\.name))
    }

    /// The highest age any of its books asks for.
    static func ageRating(of s: StumpSeries) -> AgeRating? {
        KomgaClient.ageRating(years: ([s.metadata?.ageRating] + (s.media ?? []).map { $0.metadata?.ageRating })
            .compactMap { $0 }.max())
    }

    static func unique(_ names: [String]) -> [String] {
        var seen = Set<String>()
        return names.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }

    /// Books in Stump's order. A book whose file is gone stays listed as
    /// MISSING until someone cleans the library, so those are left out.
    static func chapters(from books: [StumpMedia], seriesRef: SeriesRef) -> [Chapter] {
        books.filter { $0.status != "MISSING" }
            .sorted { ($0.seriesPosition ?? .max) < ($1.seriesPosition ?? .max) }
            .enumerated().compactMap { index, book in
                guard let id = book.id else { return nil }
                let format: ContentFormat? = switch book.extension?.lowercased() {
                case "epub": .epub
                case "pdf": .pdf
                default: nil
                }
                let pages = book.pages ?? 0
                let last = max(pages - 1, 0)
                // Marked Did Not Finish: not read.
                let finished = book.readHistory?.filter { $0.dnf != true } ?? []
                let place: Int
                if let progress = book.readProgress {
                    place = format == .epub ? section(of: progress) ?? 0 : min(max(0, (progress.page ?? 1) - 1), last)
                } else {
                    place = finished.isEmpty ? 0 : last
                }
                return Chapter(
                    id: id, seriesRef: seriesRef, title: book.resolvedName ?? "", number: Double(index + 1),
                    pageCount: pages, lastPageRead: place, isRead: !finished.isEmpty,
                    updatedAt: book.updatedAt ?? book.createdAt, format: format,
                    lastReadAt: ([book.readProgress?.updatedAt] + finished.map(\.completedAt)).compactMap { $0 }.max(),
                    chapterNumber: book.metadata?.number?.value, addedAt: book.createdAt)
            }
    }
}

/// EPUBs: Stump serves the file and the app reads it on device, like
/// OPDS, Calibre and Komga books.
extension StumpClient: DownloadsBookFiles {
    func download(_ chapter: Chapter) async throws -> DownloadedBook {
        // The file isn't a GraphQL call, so a password login just after
        // launch has no token yet. Failing is fine: the book may be cached.
        if apiKey.isEmpty, tokens.accessToken == nil { try? await signIn() }
        var r = try http.request("GET", "api/v2/media/\(HTTPClient.escape(chapter.id))/file")
        r.timeoutInterval = 300
        r.setValue(nil, forHTTPHeaderField: "Accept")
        return DownloadedBook(request: r, kind: .epub, archives: .shared, transport: transport)
    }

    /// Reads the book's file, and once more when the login had run out.
    func withBook<T>(_ chapter: Chapter, _ read: (DownloadedBook) async throws -> T) async throws -> T {
        let book = try await download(chapter)
        do {
            return try await read(book)
        } catch MangaError.unauthorized {
            guard try await renewLogin(refused: book.request) else { throw MangaError.unauthorized }
            return try await read(try await download(chapter))
        }
    }

    public func bookManifest(for chapter: Chapter) async throws -> BookManifest {
        try await withBook(chapter) { try await $0.manifest(title: chapter.title) }
    }

    public func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection {
        try await withBook(chapter) { try await $0.section(index) }
    }

    public func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? {
        try await withBook(chapter) { try await $0.document(index) }
    }
}

/// Stump's login reply sets a session cookie, and a request's cookie beats
/// its token: with the shared cookie store, one profile's requests would
/// read and save as another's user.
private struct CookielessTransport: HTTPTransport {
    let inner: HTTPTransport

    private func plain(_ request: URLRequest) -> URLRequest {
        var request = request
        request.httpShouldHandleCookies = false
        return request
    }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) { try await inner.send(plain(request)) }

    func download(_ request: URLRequest, to file: URL) async throws -> HTTPURLResponse {
        try await inner.download(plain(request), to: file)
    }
}
