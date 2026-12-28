import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Wraps the reader's server client so a downloaded chapter's pages come
/// from the device (docs/DOWNLOADS.md §5), even when the server answers:
/// it saves the server the work and opens at once. Everything else goes
/// to the wrapped client unchanged, so progress still saves (and queues as
/// `PendingProgress` when the server can't be reached).
///
/// `offlinePages` returns the local page list for a chapter the active
/// profile downloaded completely (`DownloadStore.offlinePages`), or nil.
public class OfflineServer: MangaServer, @unchecked Sendable {
    public let base: MangaServer
    private let offlinePages: @Sendable (Chapter) -> [PageDescriptor]?

    public init(base: MangaServer, offlinePages: @escaping @Sendable (Chapter) -> [PageDescriptor]?) {
        self.base = base
        self.offlinePages = offlinePages
    }

    /// The downloaded pages when there are some, otherwise the server's.
    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        if let local = offlinePages(chapter), !local.isEmpty { return local }
        return try await base.pages(for: chapter)
    }

    public func page(_ index: Int, of chapter: Chapter) async throws -> PageDescriptor? {
        if let local = offlinePages(chapter), !local.isEmpty { return local.first { $0.index == index } }
        return try await base.page(index, of: chapter)
    }

    /// A downloaded chapter's first page, so its tile shows offline;
    /// otherwise the server's cover.
    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        if let first = offlinePages(chapter)?.first, chapter.format != .pdf, !(chapter.format?.isText ?? false) {
            return first.url
        }
        return await base.chapterCoverURL(for: chapter)
    }

    // MARK: Forwarded

    public var config: ServerConfig { base.config }
    public func validate() async throws -> String { try await base.validate() }
    public func categories() async throws -> [MangaCategory] { try await base.categories() }
    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await base.series(in: category, page: page, pageSize: pageSize)
    }
    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        try await base.series(in: category, page: page, pageSize: pageSize, sort: sort)
    }
    public var libraryFilterSupport: LibraryFilterSupport { base.libraryFilterSupport }
    public var filtersTitles: Bool { base.filtersTitles }
    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                       filter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        try await base.series(in: category, page: page, pageSize: pageSize, sort: sort, filter: filter)
    }
    public func filterGenres(in category: MangaCategory) async throws -> [String] { try await base.filterGenres(in: category) }
    public func titleIndexLetters(in category: MangaCategory, filter: LibraryFilter) async throws -> Set<String>? {
        try await base.titleIndexLetters(in: category, filter: filter)
    }

    public func withAuthors(_ series: [SeriesSummary], in category: MangaCategory) async throws -> [SeriesSummary] {
        try await base.withAuthors(series, in: category)
    }
    public var collectionSupport: ServerCollectionSupport { base.collectionSupport }
    public func collections(_ kind: ServerCollectionKind) async throws -> [ServerCollection] { try await base.collections(kind) }
    public func series(in collection: ServerCollection, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await base.series(in: collection, page: page, pageSize: pageSize)
    }
    public func readingListEntries(_ list: ServerCollection) async throws -> [ReadingListEntry] {
        try await base.readingListEntries(list)
    }
    public func seriesCount(in category: MangaCategory) async throws -> Int? { try await base.seriesCount(in: category) }
    public func seriesIDs(in category: MangaCategory) async throws -> [String]? { try await base.seriesIDs(in: category) }
    public var categoriesShareSeries: Bool { base.categoriesShareSeries }
    public var countsServerTotal: Bool { base.countsServerTotal }
    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { try await base.feed(feed, limit: limit) }
    public func search(_ query: String) async throws -> [SeriesSummary] { try await base.search(query) }
    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { try await base.seriesDetail(seriesID) }
    public func chapterCount(seriesID: String) async throws -> SeriesCount { try await base.chapterCount(seriesID: seriesID) }
    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        try await base.saveProgress(chapter: chapter, libraryID: libraryID, page: page, completed: completed)
    }
    public func markUnread(chapters: [Chapter]) async throws { try await base.markUnread(chapters: chapters) }
    public func markSeriesUnread(_ seriesID: String) async throws { try await base.markSeriesUnread(seriesID) }
    public func markRead(chapters: [Chapter], libraryID: String?) async throws {
        try await base.markRead(chapters: chapters, libraryID: libraryID)
    }
    public func authorize(_ request: URLRequest) -> URLRequest { base.authorize(request) }
    public func contentFacets() async throws -> ContentFacets { try await base.contentFacets() }
    public func people() async throws -> [Person] { try await base.people() }
    public func publishers() async throws -> [String] { try await base.publishers() }
    public func languages() async throws -> [String] { try await base.languages() }
    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        try await base.hiddenSeriesIDs(for: filter)
    }
    public func seriesGate(for filter: ContentFilter) async throws -> SeriesGate { try await base.seriesGate(for: filter) }
}

/// When a series page may open from its saved copy instead
/// (docs/DOWNLOADS.md §5): only when the server couldn't be reached. A
/// server that answers "not found" (the series was deleted, or a content
/// filter hides it), refuses the login or can't apply the filter keeps
/// its error, so a saved copy never gets round a filter or a sign-out.
public enum OfflineFallback {
    public static func allowsSavedCopy(after error: Error) -> Bool {
        if error is CancellationError { return false }
        if ServerAddressRouter.isConnectivityError(error) { return true }
        if let manga = error as? MangaError {
            switch manga {
            case .unreachable: return true
            case .http(let status, _): return status == 502 || status == 503 || status == 504
            default: return false
            }
        }
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain { return ServerAddressRouter.isConnectivityError(URLError(URLError.Code(rawValue: ns.code))) }
        return false
    }
}
