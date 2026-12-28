import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for Kavita's REST API, signed in as one Kavita user through one
/// of that user's auth keys (see docs/PROGRESS_SYNC.md).
///
/// API calls send the key in the `x-api-key` header, so the client never
/// logs in and never replaces the user's refresh token (Kavita keeps one
/// per user, and a new login would sign their web browser out). Servers
/// that predate `x-api-key` answer 401; the client then exchanges the key
/// for a JWT through `api/Plugin/authenticate` and uses that from then on.
/// Image requests carry the key as a query parameter, which Kavita accepts;
/// `authorize(_:)` adds it, so image addresses can be saved.
public final class KavitaClient: MangaServer, @unchecked Sendable {
    public let config: ServerConfig
    let apiKey: String
    let transport: HTTPTransport
    /// Library ids to show; nil shows every library.
    public let categoryScope: Set<String>?
    private let tokenCache = TokenCache()
    /// Each library's type, by library id (`ServerReadingStyle.kavita`).
    let libraryTypes = KavitaLibraryTypes()
    /// Where PDF chapters are downloaded and drawn (`pdfPages(for:)`).
    var archives: LocalArchiveCache = .shared

    public static let pluginName = "AppleTVMangaReader"
    /// Name of the auth key the app creates on a user's account at sign-in.
    public static let authKeyName = "Apple TV Manga Reader"

    /// Kavita's sentinel volume numbers.
    static let looseLeafVolumeNumber: Double = -100_000
    static let specialVolumeNumber: Double = 100_000

    public init(config: ServerConfig, apiKey: String, categoryScope: Set<String>? = nil, transport: HTTPTransport) {
        self.config = config
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        self.categoryScope = categoryScope
        self.transport = transport
    }

    /// The selected library ids as numbers, sorted, or nil for all.
    var scopedLibraryIDs: [Int]? {
        categoryScope.map { $0.compactMap(Int.init).sorted() }
    }

    private var anonymous: HTTPClient { HTTPClient(baseURL: config.baseURL, transport: transport) }

    // MARK: Sign-in

    /// Signs in with a Kavita username and password and returns a
    /// credential holding one of that user's auth keys: the app's own key
    /// ("Apple TV Manga Reader", no expiry), created on first sign-in, or
    /// the account's OPDS key when the user may not create keys. The
    /// password is not kept.
    public static func signIn(baseURL: URL, username: String, password: String,
                              transport: HTTPTransport, now: Date = Date()) async throws -> ServerCredential {
        let http = HTTPClient(baseURL: baseURL, transport: transport)
        let user: KavitaUserDTO = try await http.post(
            "api/Account/login",
            body: KavitaLoginDTO(username: username.trimmingCharacters(in: .whitespacesAndNewlines), password: password)
        )
        let name = user.username ?? username
        if let existing = user.authKeys?.first(where: { $0.name == authKeyName && !$0.isExpired(now: now) }),
           !existing.key.isEmpty {
            return ServerCredential(apiKey: existing.key, username: name)
        }
        if let token = user.token, !token.isEmpty {
            let authed = HTTPClient(baseURL: baseURL, transport: transport,
                                    defaultHeaders: ["Authorization": "Bearer \(token)"])
            let created: KavitaAuthKeyDTO? = try? await authed.post(
                "api/Account/create-auth-key",
                body: KavitaCreateAuthKeyDTO(keyLength: 32, name: authKeyName, expiresUtc: nil)
            )
            if let key = created?.key, !key.isEmpty {
                return ServerCredential(apiKey: key, username: name)
            }
        }
        if let key = user.apiKey, !key.isEmpty {
            return ServerCredential(apiKey: key, username: name)
        }
        throw MangaError.unauthorized
    }

    // MARK: Auth

    /// Exchanges the key for a JWT. Also tells us whose key it is.
    func login() async throws -> KavitaUserDTO {
        guard !apiKey.isEmpty else { throw MangaError.missingCredential }
        let request = try anonymous.request("POST", "api/Plugin/authenticate",
                                            query: ["apiKey": apiKey, "pluginName": Self.pluginName])
        let data = try await anonymous.send(request)
        let user = try HTTPClient.decode(KavitaUserDTO.self, from: data)
        guard let token = user.token, !token.isEmpty else { throw MangaError.unauthorized }
        await tokenCache.set(token)
        return user
    }

    func authed() async throws -> HTTPClient {
        guard !apiKey.isEmpty else { throw MangaError.missingCredential }
        // Names this app and device in Kavita's reading history.
        let identity = Self.identity?.headers ?? [:]
        guard await tokenCache.usesJWT else {
            return HTTPClient(baseURL: config.baseURL, transport: transport,
                              defaultHeaders: identity.merging(["x-api-key": apiKey]) { $1 })
        }
        let token: String
        if let cached = await tokenCache.token {
            token = cached
        } else {
            _ = try await login()
            guard let fresh = await tokenCache.token else { throw MangaError.unauthorized }
            token = fresh
        }
        return HTTPClient(baseURL: config.baseURL, transport: transport,
                          defaultHeaders: identity.merging(["Authorization": "Bearer \(token)"]) { $1 })
    }

    /// Runs a call. On 401 with the key header, falls back to a JWT once
    /// (older Kavita); with a JWT, logs in again once (expired token).
    func withAuth<T>(_ body: (HTTPClient) async throws -> T) async throws -> T {
        do {
            return try await body(try await authed())
        } catch MangaError.unauthorized {
            if await tokenCache.usesJWT {
                await tokenCache.clear()
            } else {
                _ = try await login()
                await tokenCache.useJWT()
            }
            return try await body(try await authed())
        }
    }

    // MARK: MangaServer

    public func validate() async throws -> String {
        let user = try await login()
        return "Signed in to Kavita as \(user.username ?? "user")"
    }

    /// The Kavita user this key belongs to.
    public func username() async throws -> String? {
        try await login().username
    }

    public func categories() async throws -> [MangaCategory] {
        let libraries: [KavitaLibraryDTO] = try await withAuth { try await $0.get("api/Library/libraries") }
        libraryTypes.store(libraries)
        return libraries.enumerated()
            .map { index, lib in MangaCategory(id: String(lib.id), name: lib.name, order: index) }
            .filter { categoryScope?.contains($0.id) ?? true }
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: .default)
    }

    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        let libraries = scopedLibraryIDs
        if libraries?.isEmpty == true { return [] }
        await loadLibraryTypes()
        switch feed {
        case .continueReading:
            // On Deck filters by one library (0 = all). With several picked,
            // ask for more and drop the rest.
            let single = libraries?.count == 1 ? libraries![0] : 0
            let fetch = libraries == nil || single != 0 ? limit : limit * 4
            let items: [KavitaSeriesDTO] = try await withAuth {
                try await $0.post("api/Series/on-deck",
                                  query: ["pageNumber": "1", "pageSize": String(fetch), "libraryId": String(single)],
                                  body: EmptyBody())
            }
            let zone = Self.serverZone(items)
            return Array(items.map { summary($0, feedDate: Self.readDate($0.latestReadDate, zone: zone)) }
                .scoped(to: categoryScope).prefix(limit))
        case .newlyAdded:
            var filter = KavitaFilterV2()
            if let libraries { filter.statements = [KavitaFilterV2.libraries(libraries)] }
            let items: [KavitaSeriesDTO] = try await withAuth {
                try await $0.post("api/Series/recently-added-v2",
                                  query: ["pageNumber": "1", "pageSize": String(limit)],
                                  body: filter)
            }
            return Array(items.map { summary($0, feedDate: $0.createdUtc ?? $0.created) }.scoped(to: categoryScope).prefix(limit))
        case .recentlyUpdated:
            // Kavita returns a fixed-size list with no library filter.
            let items: [KavitaRecentlyUpdatedDTO] = try await withAuth {
                try await $0.post("api/Series/recently-updated-series", body: EmptyBody())
            }
            let all = items.map {
                var s = SeriesSummary(ref: ref($0.seriesId), title: $0.seriesName ?? "Untitled",
                                      coverURL: coverURL(seriesID: $0.seriesId), libraryID: $0.libraryId.map(String.init))
                s.feedDate = Self.realDate($0.created)
                s.serverReadingStyle = readingStyle(libraryID: $0.libraryId)
                return s
            }
            return Array(all.scoped(to: categoryScope).prefix(limit))
        }
    }

    /// Titles, then series by a matching writer or penciller, then series
    /// with a matching genre or tag (`SearchMatch`). Kavita's own search
    /// matches series names only and lists the people, genres and tags
    /// separately; their series come from one FilterV2 query each.
    public func search(_ query: String) async throws -> [SeriesSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, scopedLibraryIDs?.isEmpty != true else { return [] }
        await loadLibraryTypes()
        let group: KavitaSearchResultGroupDTO = try await withAuth {
            try await $0.get("api/Search/search", query: ["queryString": trimmed, "includeChapterAndFiles": "false"])
        }
        // Kavita's search has no library filter.
        let titles = (group.series ?? []).map {
            var s = SeriesSummary(ref: ref($0.seriesId), title: $0.name, coverURL: coverURL(seriesID: $0.seriesId),
                                  libraryID: $0.libraryId.map(String.init), format: ContentFormat(kavitaFormat: $0.format))
            s.serverReadingStyle = readingStyle(libraryID: $0.libraryId)
            return s
        }
        let people = (group.persons ?? []).map(\.id)
        let genres = (group.genres ?? []).filter { SearchMatch.genreMatches($0.label, query: trimmed) }.map(\.id)
        let tags = (group.tags ?? []).filter { SearchMatch.genreMatches($0.label, query: trimmed) }.map(\.id)
        let F = KavitaFilterV2.Field.self
        // Writers and pencillers apart, so `writer:` and `artist:` can
        // tell them apart (the matched names stand in for the full lists).
        async let byWriters = seriesMatching(people.isEmpty ? [] : [(F.writers, people)])
        async let byArtists = seriesMatching(people.isEmpty ? [] : [(F.penciller, people)])
        async let byGenre = seriesMatching([(F.genres, genres), (KavitaFilterV2.Field.tags, tags)].filter { !$0.1.isEmpty })
        let writers = try await byWriters, artists = try await byArtists
        let names = (group.persons ?? []).map(\.label)
        let wrote = Set(writers.map(\.ref)), drew = Set(artists.map(\.ref))
        return SearchMatch.merge(titles, writers, artists, try await byGenre).map { series in
            guard wrote.contains(series.ref) || drew.contains(series.ref) else { return series }
            var s = series
            s.writers = wrote.contains(s.ref) ? names : []
            s.artists = drew.contains(s.ref) ? names : []
            return s
        }.scoped(to: categoryScope)
    }

    /// Up to `searchPageSize` series matching any of the statements (field
    /// contains one of the ids), by title; none for no statements.
    func seriesMatching(_ fields: [(Int, [Int])]) async throws -> [SeriesSummary] {
        guard !fields.isEmpty else { return [] }
        var body = KavitaFilterV2()
        body.statements = fields.map {
            .init(comparison: KavitaFilterV2.Comparison.contains, field: $0.0,
                  value: Array(Set($0.1)).sorted().map(String.init).joined(separator: ","))
        }
        body.combination = KavitaFilterV2.or
        body.sortOptions = .init(sortField: KavitaFilterV2.Sort.sortName, isAscending: true)
        let items: [KavitaSeriesDTO] = try await withAuth {
            try await $0.post("api/Series/v2", query: ["pageNumber": "1", "pageSize": String(Self.searchPageSize)],
                              body: body)
        }
        return items.map { summary($0) }
    }

    /// Series per author or genre in a search.
    static let searchPageSize = 60

    /// Kavita keeps web links as one comma-separated string.
    static func webLinks(_ text: String?) -> [URL] {
        (text ?? "").split(separator: ",").compactMap {
            let t = $0.trimmingCharacters(in: .whitespaces)
            guard t.lowercased().hasPrefix("http") else { return nil }
            return URL(string: t)
        }
    }

    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        guard let id = Int(seriesID) else { throw MangaError.notFound }
        return try await withAuth { client in
            async let seriesTask: KavitaSeriesDTO = client.get("api/Series/\(id)")
            async let volumesTask: [KavitaVolumeDTO] = client.get("api/Series/volumes", query: ["seriesId": seriesID])
            let metadata: KavitaSeriesMetadataDTO? = try? await client.get("api/Series/metadata", query: ["seriesId": seriesID])
            let series = try await seriesTask
            let volumes = try await volumesTask
            // Genres and tags as one chip list (GenreVocabulary decides the order).
            let names: [String] = (metadata?.genres ?? []).map(\.title) + (metadata?.tags ?? []).map(\.title)
            var detail = SeriesDetail(
                summary: summary(series),
                synopsis: metadata?.summary,
                authors: metadata?.writers?.map(\.name) ?? [],
                genres: GenreVocabulary.chipOrder(names),
                status: KavitaPublicationStatus.name(metadata?.publicationStatus),
                chapters: Self.chapters(from: volumes, seriesRef: ref(id),
                                        seriesFormat: ContentFormat(kavitaFormat: series.format))
            )
            // Kavita sends 0001-01-01 for "never".
            detail.latestChapterAt = Self.realDate(series.lastChapterAddedUtc) ?? Self.realDate(series.lastChapterAdded)
            if let artists = metadata?.pencillers?.map(\.name), !artists.isEmpty {
                detail.writers = detail.authors
                detail.artists = artists
            }
            detail.webLinks = Self.webLinks(metadata?.webLinks)
            detail.tags = metadata?.tags?.map(\.title)
            detail.language = metadata?.language
            detail.releaseYear = metadata?.releaseYear.flatMap { $0 > 0 ? $0 : nil } // 0: not set
            detail.ageRating = metadata?.ageRating.flatMap(AgeRating.init(rawValue:))
            if let library = series.libraryName, !library.isEmpty {
                detail.placement = SeriesPlacement(categories: [library])
            }
            return detail
        }
    }

    /// One `api/Series/volumes` call (series detail makes three). Kavita
    /// series listings have pages but no chapter count.
    public func chapterCount(seriesID: String) async throws -> SeriesCount {
        guard let id = Int(seriesID) else { throw MangaError.notFound }
        let volumes: [KavitaVolumeDTO] = try await withAuth {
            try await $0.get("api/Series/volumes", query: ["seriesId": seriesID])
        }
        return Self.count(volumes, seriesRef: ref(id))
    }

    /// Volumes when every entry is a whole volume file (no chapter split),
    /// books for ebooks and PDFs, chapters otherwise.
    static func count(_ volumes: [KavitaVolumeDTO], seriesRef: SeriesRef, seriesFormat: ContentFormat? = nil) -> SeriesCount {
        let list = chapters(from: volumes, seriesRef: seriesRef, seriesFormat: seriesFormat)
        var count = SeriesCount(chapters: list, seriesFormat: seriesFormat)
        count.authors = writers(volumes)
        let entries = volumes.flatMap { volume in (volume.chapters ?? []).map { (volume.minNumber ?? 0, $0) } }
        let allVolumeFiles = entries.allSatisfy { entry in
            let (volumeNumber, chapter) = entry
            return (chapter.minNumber ?? 0) <= looseLeafVolumeNumber && chapter.isSpecial != true
                && volumeNumber > looseLeafVolumeNumber && volumeNumber < specialVolumeNumber
        }
        if count.unit == .chapter, !entries.isEmpty, allVolumeFiles { count.unit = .volume }
        return count
    }

    /// Every writer named on the series' chapters, first seen first, one
    /// entry per name (case ignored). Empty when no chapter names one.
    static func writers(_ volumes: [KavitaVolumeDTO]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for chapter in volumes.flatMap({ $0.chapters ?? [] }) {
            for name in (chapter.writers ?? []).map({ $0.name.trimmingCharacters(in: .whitespacesAndNewlines) })
            where !name.isEmpty && seen.insert(name.lowercased()).inserted {
                out.append(name)
            }
        }
        return out
    }

    /// Kavita draws a cover for every chapter, PDFs and EPUBs too.
    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        Int(chapter.id).flatMap { chapterCoverURL($0) }
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        if chapter.format == .pdf { return try await pdfPages(for: chapter) }
        let dimensions: [KavitaFileDimensionDTO]? = try? await withAuth {
            try await $0.get("api/Reader/file-dimensions", query: ["chapterId": chapter.id, "extractPdf": "true"])
        }
        let sizes = Dictionary((dimensions ?? []).map { ($0.pageNumber, PageSize(width: $0.width, height: $0.height)) },
                               uniquingKeysWith: { first, _ in first })
        let count = max(chapter.pageCount, dimensions?.count ?? 0)
        return try (0..<count).map { index in
            PageDescriptor(index: index, url: try pageURL(chapterID: chapter.id, page: index), size: sizes[index])
        }
    }

    /// A PDF chapter's pages, drawn on the device from the file.
    ///
    /// Not `api/Reader/image?extractPdf=true`: for that, Kavita draws every
    /// page of the PDF to a PNG before it answers anything (BookService
    /// `ExtractPdfImages`), so a long PDF's first page takes minutes, the
    /// requests time out, and pages asked for while it works fail (its
    /// cache folder exists before the pages do). `api/Reader/pdf` sends the
    /// original file and answers range requests, so the first page shows
    /// after the few hundred KB it needs while the rest downloads behind it
    /// (`streamingPDFPages`, `RangedPDF`); `LocalPDFRenderer` draws each
    /// page as it's read, sharper than Kavita's 1080x1920 renders. Without
    /// ranges it's one download with a progress bar (`DownloadProgress`).
    /// See docs/BOOKS-AND-PDF.md.
    func pdfPages(for chapter: Chapter) async throws -> [PageDescriptor] {
        try await withAuth { client in
            try await archives.streamingPDFPages(for: try pdfDownloadRequest(chapter, client: client), transport: transport)
        }
    }

    /// `api/Reader/pdf` for `chapter`: the original file, byte ranges allowed.
    func pdfDownloadRequest(_ chapter: Chapter, client: HTTPClient) throws -> URLRequest {
        var request = try client.request("GET", "api/Reader/pdf", query: ["chapterId": chapter.id, "apiKey": apiKey])
        request.setValue("application/pdf", forHTTPHeaderField: "Accept")
        // Kavita copies the file into its cache before sending it.
        request.timeoutInterval = 120
        return request
    }

    /// Kavita works out the volume, series and library from the chapter, so
    /// only the chapter id and page matter; the rest is sent when known.
    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        try await postProgress(chapter: chapter, libraryID: libraryID, page: page, completed: completed, scroll: nil)
    }

    func postProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool, scroll: String?) async throws {
        guard let chapterID = Int(chapter.id) else { throw MangaError.notFound }
        let body = KavitaProgressDTO(volumeId: chapter.volumeID.flatMap(Int.init) ?? 0, chapterId: chapterID,
                                     pageNum: completed ? max(chapter.pageCount, page + 1) : max(0, page),
                                     seriesId: Int(chapter.seriesRef.seriesID) ?? 0,
                                     libraryId: libraryID.flatMap(Int.init) ?? 0,
                                     bookScrollId: scroll)
        try await withAuth { try await $0.postIgnoringResponse("api/Reader/progress", body: body) }
    }

    /// One call for any number of chapters (`mark-multiple-read`), which
    /// needs no volume or library id.
    public func markRead(chapters: [Chapter], libraryID: String?) async throws {
        guard let body = try markMultipleBody(chapters) else { return }
        try await withAuth { try await $0.postIgnoringResponse("api/Reader/mark-multiple-read", body: body) }
    }

    private func markMultipleBody(_ chapters: [Chapter]) throws -> KavitaMarkMultipleDTO? {
        guard let first = chapters.first else { return nil }
        guard let seriesID = Int(first.seriesRef.seriesID) else { throw MangaError.notFound }
        let ids = try chapters.map { chapter -> Int in
            guard let id = Int(chapter.id), chapter.seriesRef == first.seriesRef else { throw MangaError.notFound }
            return id
        }
        return KavitaMarkMultipleDTO(seriesId: seriesID, volumeIds: [], chapterIds: ids)
    }

    public func markUnread(chapters: [Chapter]) async throws {
        guard let first = chapters.first else { return }
        guard let seriesID = Int(first.seriesRef.seriesID) else { throw MangaError.notFound }
        let ids = try chapters.map { chapter -> Int in
            guard let id = Int(chapter.id), chapter.seriesRef == first.seriesRef else { throw MangaError.notFound }
            return id
        }
        let body = KavitaMarkMultipleDTO(seriesId: seriesID, volumeIds: [], chapterIds: ids)
        try await withAuth { try await $0.postIgnoringResponse("api/Reader/mark-multiple-unread", body: body) }
    }

    public func markSeriesUnread(_ seriesID: String) async throws {
        guard let id = Int(seriesID) else { throw MangaError.notFound }
        try await withAuth { try await $0.postIgnoringResponse("api/Reader/mark-unread", body: KavitaMarkSeriesDTO(seriesId: id)) }
    }

    /// Adds the key the way Kavita takes it (`?apiKey=`, first) as the
    /// request is made, and only for this server's own addresses. The
    /// addresses hold no key: they're saved with favorites and lists and go
    /// into backups.
    public func authorize(_ request: URLRequest) -> URLRequest {
        guard !apiKey.isEmpty, let url = request.url.map(currentAddress(ofCover:)), config.isOwnAddress(url),
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
              // A book's pictures come with an image-only key of their own.
              parts.queryItems?.contains(where: { $0.name.lowercased() == "apikey" }) != true else { return request }
        parts.percentEncodedQuery = ["apiKey=" + HTTPClient.escape(apiKey), parts.percentEncodedQuery]
            .compactMap { $0 }.joined(separator: "&")
        var request = request
        request.url = parts.url ?? url
        return request
    }

    /// A cover saved before this server's address was edited, at the
    /// address in use now. Any other address as it is.
    private func currentAddress(ofCover url: URL) -> URL {
        let text = url.absoluteString
        guard let path = text.range(of: "/api/Image/", options: .caseInsensitive),
              !config.addresses.contains(where: {
                  ServerAddressRouter.trimmed($0.absoluteString) == text[..<path.lowerBound]
              }) else { return url }
        let base = ServerAddressRouter.trimmed(ServerAddressRouter.shared.currentAddress(for: config).absoluteString)
        return URL(string: base + text[path.lowerBound...]) ?? url
    }

    // MARK: Helpers

    func ref(_ id: Int) -> SeriesRef { SeriesRef(serverID: config.id, seriesID: String(id)) }

    func summary(_ dto: KavitaSeriesDTO) -> SeriesSummary {
        let unread: Int? = {
            guard let pages = dto.pages, let read = dto.pagesRead else { return nil }
            return max(0, pages - read)
        }()
        let title = (dto.localizedName?.isEmpty == false ? dto.localizedName : nil) ?? dto.name
        var s = SeriesSummary(ref: ref(dto.id), title: title, coverURL: coverURL(seriesID: dto.id),
                              unreadCount: unread, libraryID: dto.libraryId.map(String.init),
                              pageCount: dto.pages, pagesRead: dto.pagesRead,
                              format: ContentFormat(kavitaFormat: dto.format))
        s.serverAddedAt = Self.realDate(dto.created)
        s.latestChapterAt = Self.realDate(dto.lastChapterAdded)
        s.serverReadingStyle = readingStyle(libraryID: dto.libraryId)
        return s
    }

    /// How a series in this library reads, from the library's type.
    func readingStyle(libraryID: Int?) -> LibraryReadingStyle? {
        ServerReadingStyle.kavita(libraryType: libraryID.flatMap { libraryTypes.type(of: $0) })
    }

    /// A saved summary, or one listed before the library types were known:
    /// looks its library's type up.
    public func readingStyle(for series: SeriesSummary) async -> LibraryReadingStyle? {
        if let style = series.serverReadingStyle { return style }
        guard let id = series.libraryID.flatMap(Int.init) else { return nil }
        await loadLibraryTypes()
        return readingStyle(libraryID: id)
    }

    /// Fetches the library types once per client, for listings made before
    /// the libraries were (Home, Search). A failure isn't retried by every
    /// listing: the types stay unknown and those series start in the
    /// default direction until the client is made again or the libraries
    /// are listed.
    func loadLibraryTypes() async {
        guard !libraryTypes.isLoaded else { return }
        if let libraries: [KavitaLibraryDTO] = try? await withAuth({ try await $0.get("api/Library/libraries") }) {
            libraryTypes.store(libraries)
        } else if !Task.isCancelled {
            libraryTypes.store([])
        }
    }

    /// `summary(_:)` with the date that orders a Home feed.
    func summary(_ dto: KavitaSeriesDTO, feedDate: Date?) -> SeriesSummary {
        var s = summary(dto)
        s.feedDate = Self.realDate(feedDate)
        return s
    }

    func coverURL(seriesID: Int) -> URL? {
        try? anonymous.url("api/Image/series-cover", query: ["seriesId": String(seriesID)])
    }

    func pageURL(chapterID: String, page: Int) throws -> URL {
        try anonymous.url("api/Reader/image", query: ["chapterId": chapterID, "page": String(page), "extractPdf": "true"])
    }

    /// Flattens Kavita volumes into one reading-ordered chapter list:
    /// numbered volumes first, then loose chapters, then specials.
    /// `seriesFormat` is used for chapters whose files don't say.
    static func chapters(from volumes: [KavitaVolumeDTO], seriesRef: SeriesRef,
                         seriesFormat: ContentFormat? = nil) -> [Chapter] {
        func volumeRank(_ v: KavitaVolumeDTO) -> (Int, Double) {
            let n = v.minNumber ?? 0
            if n <= looseLeafVolumeNumber { return (1, 0) }
            if n >= specialVolumeNumber { return (2, 0) }
            return (0, n)
        }
        // Numbers decide; ties (specials and loose volumes often share one)
        // fall back to the names in natural order, then the ids.
        let sorted = volumes.sorted { a, b in
            let (ra, rb) = (volumeRank(a), volumeRank(b))
            if ra != rb { return ra < rb }
            let byName = NaturalSort.compare(a.name ?? "", b.name ?? "")
            return byName != .orderedSame ? byName == .orderedAscending : a.id < b.id
        }
        var result: [Chapter] = []
        var sequence = 0.0
        for volume in sorted {
            let rank = volumeRank(volume)
            let chapters = (volume.chapters ?? []).sorted { a, b in
                let (oa, ob) = (a.sortOrder ?? a.minNumber ?? 0, b.sortOrder ?? b.minNumber ?? 0)
                if oa != ob { return oa < ob }
                let byName = NaturalSort.compare(chapterSortName(a), chapterSortName(b))
                return byName != .orderedSame ? byName == .orderedAscending : a.id < b.id
            }
            for dto in chapters {
                let pages = dto.pages ?? 0
                let read = dto.pagesRead ?? 0
                let title = chapterTitle(dto, volume: volume, volumeRank: rank.0)
                sequence += 1
                result.append(Chapter(
                    id: String(dto.id),
                    seriesRef: seriesRef,
                    volumeID: String(dto.volumeId ?? volume.id),
                    title: title,
                    number: sequence,
                    pageCount: pages,
                    lastPageRead: max(0, min(read, max(pages - 1, 0))),
                    isRead: pages > 0 && read >= pages,
                    updatedAt: realDate(dto.lastModifiedUtc) ?? realDate(dto.createdUtc) ?? realDate(dto.created),
                    format: dto.files?.lazy.compactMap { ContentFormat(kavitaFormat: $0.format) }.first ?? seriesFormat,
                    // Kept for unread chapters too: "mark unread" elsewhere
                    // must beat an older change queued here (an unread
                    // chapter that was never opened has Kavita's 0001 date,
                    // which `realDate` drops).
                    lastReadAt: realDate(dto.lastReadingProgressUtc),
                    group: dto.releaseGroup,
                    chapterNumber: releaseNumber(dto),
                    volume: volumeNumber(dto, volume: volume, volumeRank: rank.0),
                    addedAt: realDate(dto.createdUtc) ?? realDate(dto.created)
                ))
            }
        }
        return result
    }

    /// The chapter's own number, for matching two groups' releases of it.
    /// Nil for specials and for Kavita's "no chapter number" placeholders
    /// (volume-only files, at -100000; specials at 100000).
    static func releaseNumber(_ dto: KavitaChapterDTO) -> Double? {
        guard dto.isSpecial != true, let n = dto.minNumber, n >= 0, n < 99_999 else { return nil }
        return n
    }

    /// The chapter's volume: the number of the numbered volume it's in.
    /// Nil for loose chapters and specials (Kavita's sentinel volumes).
    static func volumeNumber(_ dto: KavitaChapterDTO, volume: KavitaVolumeDTO, volumeRank: Int) -> Double? {
        guard volumeRank == 0, dto.isSpecial != true, let n = volume.minNumber, n >= 0 else { return nil }
        return n
    }

    /// What a chapter is called on disk or in its metadata, for ordering
    /// chapters Kavita gives the same sort number (e.g. specials).
    static func chapterSortName(_ dto: KavitaChapterDTO) -> String {
        [dto.range, dto.title, dto.titleName].compactMap { $0 }.first { !$0.isEmpty } ?? ""
    }

    /// The series' `latestReadDate`: the server's clock time with no zone,
    /// read in `zone` (`serverZone`). One with a zone is taken as sent.
    static func readDate(_ text: String?, zone: TimeZone) -> Date? {
        text.flatMap { DateParsing.parse($0, naiveZone: zone) }
    }

    /// The server's time zone, wherever this device is. Kavita doesn't name
    /// it, but sends each series' `lastChapterAdded` in its clock and again
    /// in UTC: each pair is the server's offset on that date. The first zone
    /// (this device's, then every known one) that matches every pair is
    /// used, so its daylight-saving rules convert each read time; zones that
    /// agree on all the dates convert the same. With no pair, this device's.
    /// shortcut: pairs only from one season can't tell a zone with daylight
    /// saving from one without; a wrong guess is an hour off in the other
    /// season for reads outside the app (reads here order by the app's own
    /// time, `HomeSource.localReadDates`).
    static func serverZone(_ items: [KavitaSeriesDTO]) -> TimeZone {
        let seen = items.compactMap { item -> (at: Date, offset: Int)? in
            guard let local = realDate(item.lastChapterAdded), let utc = realDate(item.lastChapterAddedUtc) else { return nil }
            let offset = local.timeIntervalSince(utc)
            // No time zone is a day from UTC: a broken date.
            guard abs(offset) < 86_400 else { return nil }
            return (utc, Int((offset / 900).rounded()) * 900)
        }
        guard let newest = seen.max(by: { $0.at < $1.at }) else { return .current }
        func fits(_ zone: TimeZone) -> Bool { seen.allSatisfy { zone.secondsFromGMT(for: $0.at) == $0.offset } }
        if fits(.current) { return .current }
        let named = TimeZone.knownTimeZoneIdentifiers.lazy.compactMap(TimeZone.init(identifier:))
        return named.first(where: fits) ?? TimeZone(secondsFromGMT: newest.offset) ?? .current
    }

    /// Kavita sends `0001-01-01T00:00:00` for "never"; one past the year
    /// 4000 is a broken number.
    static func realDate(_ date: Date?) -> Date? {
        guard let date, date.timeIntervalSince1970 > 86_400, date < .distantFuture else { return nil }
        return date
    }

    static func chapterTitle(_ dto: KavitaChapterDTO, volume: KavitaVolumeDTO, volumeRank: Int) -> String {
        if let name = dto.titleName, !name.isEmpty {
            if let range = dto.range, !range.isEmpty, dto.isSpecial != true, (dto.minNumber ?? 0) > looseLeafVolumeNumber,
               !name.localizedCaseInsensitiveContains(range) {
                return "Chapter \(range): \(name)"
            }
            return name
        }
        if dto.isSpecial == true || volumeRank == 2 {
            return dto.title?.isEmpty == false ? dto.title! : (dto.range ?? "Special")
        }
        let chapterNumber = dto.minNumber ?? 0
        if chapterNumber <= looseLeafVolumeNumber {
            // A volume file with no chapter split.
            return "Volume \(volume.name ?? String(format: "%g", volume.minNumber ?? 0))"
        }
        return "Chapter \(dto.range ?? String(format: "%g", chapterNumber))"
    }
}

struct EmptyBody: Encodable {}

actor TokenCache {
    private(set) var token: String?
    /// True once the server turned the `x-api-key` header down.
    private(set) var usesJWT = false
    func set(_ token: String) { self.token = token }
    func clear() { token = nil }
    func useJWT() { usesJWT = true }
}
