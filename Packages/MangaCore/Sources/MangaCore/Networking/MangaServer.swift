import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Everything the app needs from a backend. Kavita and Suwayomi each
/// implement this so the UI never has to care which one it is talking to.
public protocol MangaServer: Sendable {
    var config: ServerConfig { get }

    /// Checks the connection and credentials. Returns a short description
    /// of the server (e.g. version) for the "Test connection" button.
    func validate() async throws -> String

    /// The Kavita libraries or Suwayomi categories this client imports
    /// (see `MangaServerFactory.make(categoryScope:)`). Feeds and search
    /// only return series from these.
    func categories() async throws -> [MangaCategory]

    /// Series in a category, `page` starting at 1.
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary>

    /// Series in a category in `sort` order. Servers that can't sort keep
    /// their own order (the default implementation).
    func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary>

    /// Which library filters this server can apply. Sort & View offers
    /// only these. Default: none.
    var libraryFilterSupport: LibraryFilterSupport { get }

    /// Whether `series(in:…filter:)` finds `LibraryFilter.title` in the whole
    /// category. Default: no, and the app looks through all of it.
    var filtersTitles: Bool { get }

    /// Whether several pages of `series(in:)` may be asked for at once
    /// (`WholeCategory`). Default: yes.
    var loadsPagesInParallel: Bool { get }

    /// Series in a category in `sort` order, narrowed by `filter`. Parts
    /// of `filter` outside `libraryFilterSupport` are ignored. The default
    /// ignores the filter, which is right for servers that support none.
    func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                filter: LibraryFilter) async throws -> Paged<SeriesSummary>

    /// The genres used in a category, for the genre filter. Empty when the
    /// server doesn't support it.
    func filterGenres(in category: MangaCategory) async throws -> [String]

    /// The quick-index letters (`AlphabetIndex.letter(for:)`) of a
    /// category's titles under `filter`, so the index lists only letters
    /// that have titles (John 2026-12-03). Nil when the server would have
    /// to list the whole category to tell (the default); the app then
    /// shows every letter of the scripts it sees at both ends of the list
    /// and in the pages it has loaded. Wrapper servers must forward it.
    func titleIndexLetters(in category: MangaCategory, filter: LibraryFilter) async throws -> Set<String>?

    /// Which reading lists, collections and smart filters this server can
    /// list (`ServerCollections.swift`). Default: none. Wrapper servers must
    /// forward this and the three calls below.
    var collectionSupport: ServerCollectionSupport { get }

    /// The server's lists of one kind, in the server's order. Empty when
    /// the kind isn't supported.
    func collections(_ kind: ServerCollectionKind) async throws -> [ServerCollection]

    /// Series in a collection or smart filter, `page` starting at 1.
    func series(in collection: ServerCollection, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary>

    /// A reading list's chapters in list order.
    func readingListEntries(_ list: ServerCollection) async throws -> [ReadingListEntry]

    /// How many series a category holds, for the counts under server
    /// names and on category buttons (`LibraryStats.swift`). Nil when the
    /// server can't tell without listing more than `SeriesListing.maxIDs`.
    /// The default counts `seriesIDs(in:)`; Kavita and Komga ask for the
    /// total instead. Wrapper servers must forward this and the two below.
    func seriesCount(in category: MangaCategory) async throws -> Int?

    /// Ids of every series in a category, or nil when there are more than
    /// `SeriesListing.maxIDs`. `ContentFilteredServer` counts with these, so
    /// hidden series never add to a count. The default pages through
    /// `series(in:page:pageSize:)`.
    func seriesIDs(in category: MangaCategory) async throws -> [String]?

    /// True when one series can sit in several categories (Suwayomi,
    /// OPDS sections), so a server total can't just add category counts.
    var categoriesShareSeries: Bool { get }

    /// False when the categories' entries don't add up to a number of
    /// series: OPDS sections list folders (letters, authors, publishers)
    /// beside books, and the same book has a different entry in each
    /// section. The server then shows no total, only its categories'
    /// own counts. Default: true.
    var countsServerTotal: Bool { get }

    /// A home-screen row.
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary]

    func search(_ query: String) async throws -> [SeriesSummary]

    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail

    /// How many chapters (or volumes or books) a series has, for poster
    /// captions when the listing left it out (`SeriesSummary.chapterCount`
    /// nil). The app asks lazily, for posters on screen, and caches it.
    /// The default loads series detail; clients with a lighter request
    /// override it.
    func chapterCount(seriesID: String) async throws -> SeriesCount

    /// `series` (all from `category`) with `SeriesSummary.authors` filled
    /// in where the listing left them out, for the Author sort
    /// (`AuthorOrder`). The default returns them as they are: every
    /// listing but Kavita's already says. Wrapper servers must forward it.
    func withAuthors(_ series: [SeriesSummary], in category: MangaCategory) async throws -> [SeriesSummary]

    /// Page URLs (and sizes, when the server knows them) for a chapter.
    func pages(for chapter: Chapter) async throws -> [PageDescriptor]

    /// One page, to show outside the reader (a bookmark's picture). The
    /// default takes it from `pages(for:)`. Suwayomi's list can change the
    /// read page (KOReader sync), so it never asks for that here. Wrapper
    /// servers must forward it.
    func page(_ index: Int, of chapter: Chapter) async throws -> PageDescriptor?

    /// The picture for the chapter's tile in a series page's chapter grid
    /// (`BrowsePreferences.chapterLayout`), only where it costs no more
    /// than a cover: the server's chapter cover, or a first page whose
    /// address is known without fetching the chapter. Nil otherwise (the
    /// tile shows its title). Wrapper servers must forward it.
    func chapterCoverURL(for chapter: Chapter) async -> URL?

    /// Saves reading progress. `page` is zero-based.
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws

    /// Marks chapters of one series as unread and clears their page
    /// progress. Does nothing for an empty list.
    func markUnread(chapters: [Chapter]) async throws

    /// Marks every chapter of a series as unread.
    func markSeriesUnread(_ seriesID: String) async throws

    /// Marks chapters of one series as read. Does nothing for an empty
    /// list. The default saves each chapter's progress as completed.
    func markRead(chapters: [Chapter], libraryID: String?) async throws

    /// Adds what the server needs to fetch an image URL it returned (covers
    /// and pages): auth headers, or Kavita's key.
    func authorize(_ request: URLRequest) -> URLRequest

    /// The genres and tags used on the server, for the content filter
    /// settings. Not limited by `categoryScope`.
    func contentFacets() async throws -> ContentFacets

    /// The writers and artists credited on the server, for Search's Authors
    /// and Artists list. Empty where the server can't list them.
    func people() async throws -> [Person]

    /// The publishers on the server, for Search's Publishers list. Empty
    /// where the server can't filter by publisher (`.publishers`).
    func publishers() async throws -> [String]

    /// The language codes of the server's series, as it spells them, for
    /// Search's Language list (`.languages`).
    func languages() async throws -> [String]

    /// Ids of the library series `filter` hides (genres, tags, age rating).
    /// Empty when the filter is inactive. Throws rather than guessing, so
    /// callers can fail closed. `ContentFilteredServer` uses this to filter
    /// every list.
    func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String>

    /// Which series `filter` puts at each level. The default asks
    /// `hiddenSeriesIDs(for:)` once for each level the filter uses
    /// (`ContentFilter.part(_:)`); `ContentFilteredServer` caches it.
    func seriesGate(for filter: ContentFilter) async throws -> SeriesGate

    /// How the server says a series reads, for a summary that doesn't say
    /// (one saved before the app kept it, or listed before the server's
    /// libraries were). Default: what the summary says.
    func readingStyle(for series: SeriesSummary) async -> LibraryReadingStyle?
}

public extension MangaServer {
    func readingStyle(for series: SeriesSummary) async -> LibraryReadingStyle? { series.serverReadingStyle }

    func page(_ index: Int, of chapter: Chapter) async throws -> PageDescriptor? {
        try await pages(for: chapter).first { $0.index == index }
    }

    /// None: finding a first page through `pages(for:)` opens the chapter
    /// (Calibre downloads the book, Suwayomi may have to fetch it from its
    /// source), too much for every tile of a grid.
    func chapterCoverURL(for chapter: Chapter) async -> URL? { nil }

    /// Backends without genre data offer nothing to filter on.
    func contentFacets() async throws -> ContentFacets { ContentFacets() }

    func people() async throws -> [Person] { [] }

    func publishers() async throws -> [String] { [] }

    func languages() async throws -> [String] { [] }

    /// A backend that can't tell what a filter hides fails closed: with an
    /// active filter it shows nothing rather than everything.
    func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        guard filter.isActive else { return [] }
        throw MangaError.contentFilterUnsupported
    }

    func seriesGate(for filter: ContentFilter) async throws -> SeriesGate {
        // Library and category levels need no server call: series carry
        // their library (`ContentFilter.categoryLevel(of:)`).
        guard filter.needsGate else { return .open }
        let hidden: Set<String> = filter.hidesByMetadata ? try await hiddenSeriesIDs(for: filter.hidingPart) : []
        var partial: [ContentLevel: Set<String>] = [:]
        for level in ContentLevel.partial where filter.usesByMetadata(level) {
            partial[level] = try await hiddenSeriesIDs(for: filter.part(level))
        }
        return SeriesGate(hidden: hidden, blurred: partial[.blurred] ?? [], coverBlurred: partial[.coverBlurred] ?? [],
                          offHome: partial[.offHome] ?? [])
    }

    func markRead(chapters: [Chapter], libraryID: String?) async throws {
        for chapter in chapters {
            try await saveProgress(chapter: chapter, libraryID: libraryID,
                                   page: max(0, chapter.pageCount - 1), completed: true)
        }
    }

    func chapterCount(seriesID: String) async throws -> SeriesCount {
        let detail = try await seriesDetail(seriesID)
        var count = SeriesCount(chapters: detail.chapters, seriesFormat: detail.summary.format)
        count.authors = detail.authors
        return count
    }

    func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize)
    }

    func withAuthors(_ series: [SeriesSummary], in category: MangaCategory) async throws -> [SeriesSummary] { series }

    var libraryFilterSupport: LibraryFilterSupport { [] }

    var filtersTitles: Bool { false }

    var loadsPagesInParallel: Bool { true }

    func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                filter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: sort)
    }

    func filterGenres(in category: MangaCategory) async throws -> [String] { [] }

    func titleIndexLetters(in category: MangaCategory, filter: LibraryFilter) async throws -> Set<String>? { nil }

    var collectionSupport: ServerCollectionSupport { [] }

    func collections(_ kind: ServerCollectionKind) async throws -> [ServerCollection] { [] }

    func series(in collection: ServerCollection, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        Paged(items: [], hasMore: false)
    }

    func readingListEntries(_ list: ServerCollection) async throws -> [ReadingListEntry] { [] }

    func imageRequest(_ url: URL) -> URLRequest {
        // Images follow the address API requests settled on (see
        // `ServerAddressRouter`).
        var request = URLRequest(url: ServerAddressRouter.shared.rewrite(url, for: config))
        request.timeoutInterval = 60
        // Ask for a picture. Without it URLSession sends */*, and Komga
        // answers a PDF book's page with the raw one-page PDF instead of a
        // JPEG.
        request.setValue(imageAcceptHeader, forHTTPHeaderField: "Accept")
        return authorize(request)
    }

    /// Runs `fetch` with the request for a page or cover, and once more
    /// with a new login when the server says the one it carried ran out
    /// (Suwayomi's lasts five minutes; Stump's runs out too).
    func withImageRequest<T>(_ url: URL, _ fetch: (URLRequest) async throws -> T) async throws -> T {
        let request = imageRequest(url)
        do {
            return try await fetch(request)
        } catch MangaError.unauthorized {
            let renewed = switch unfiltered {
            case let server as SuwayomiClient: try await server.renewLogin(refused: request)
            case let server as StumpClient: try await server.renewLogin(refused: request)
            default: false
            }
            guard renewed else { throw MangaError.unauthorized }
            return try await fetch(imageRequest(url))
        }
    }
}

/// The `Accept` header of page and cover requests.
let imageAcceptHeader = "image/jpeg,image/png,image/webp,image/*;q=0.9,*/*;q=0.5"

/// Creates the right client for a saved server.
public enum MangaServerFactory {
    /// `categoryScope` limits the client to these library/category ids
    /// (`ProfileServerSettings.selectedCategoryIDs`); nil means everything.
    /// An active `contentFilter` wraps the client in `ContentFilteredServer`.
    ///
    /// A server with several addresses gets a `FailoverTransport`, so the
    /// client reaches it through whichever address answers.
    public static func make(config: ServerConfig, credential: ServerCredential?, categoryScope: Set<String>? = nil,
                            contentFilter: ContentFilter = .none,
                            transport: HTTPTransport = URLSessionTransport(),
                            router: ServerAddressRouter = .shared) -> MangaServer {
        let client = makeUnfiltered(config: config, credential: credential, categoryScope: categoryScope,
                                    transport: transport, router: router)
        return ContentFilteredServer.wrapping(client, filter: contentFilter)
    }

    static func makeUnfiltered(config: ServerConfig, credential: ServerCredential?, categoryScope: Set<String>?,
                               transport: HTTPTransport, router: ServerAddressRouter) -> MangaServer {
        let transport: HTTPTransport = config.hasAlternateAddresses
            ? FailoverTransport(inner: transport, config: config, router: router)
            : transport
        switch config.kind {
        case .kavita:
            return KavitaClient(config: config, apiKey: credential?.apiKey ?? "", categoryScope: categoryScope,
                                transport: transport)
        case .suwayomi:
            return SuwayomiClient(config: config, username: credential?.username, password: credential?.password,
                                  loginMode: credential?.suwayomiLogin, categoryScope: categoryScope, transport: transport)
        case .komga:
            return KomgaClient(config: config, apiKey: credential?.apiKey, username: credential?.username,
                               password: credential?.password, categoryScope: categoryScope, transport: transport)
        case .stump:
            return StumpClient(config: config, apiKey: credential?.apiKey, username: credential?.username,
                               password: credential?.password, categoryScope: categoryScope, transport: transport)
        case .opds:
            return OPDSClient(config: config, username: credential?.username, password: credential?.password,
                              categoryScope: categoryScope, transport: transport)
        case .calibre:
            return CalibreClient(config: config, username: credential?.username, password: credential?.password,
                                 categoryScope: categoryScope, transport: transport)
        case .freeLibrary:
            return FreeLibraryClient(config: config, categoryScope: categoryScope, transport: transport)
        case .folder:
            return FolderLibraryClient(config: config,
                                       source: FolderSources.make(config: config, credential: credential, transport: transport),
                                       categoryScope: categoryScope)
        }
    }
}

extension Sequence where Element == SeriesSummary {
    /// Drops series outside `scope` (nil keeps everything) and repeats.
    func scoped(to scope: Set<String>?) -> [SeriesSummary] {
        let settings = ProfileServerSettings(selectedCategoryIDs: scope)
        var seen = Set<SeriesRef>()
        return filter { settings.includes($0) && seen.insert($0.ref).inserted }
    }
}
