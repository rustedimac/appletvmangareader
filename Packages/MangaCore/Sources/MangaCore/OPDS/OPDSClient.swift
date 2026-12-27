import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A generic OPDS catalog client (OPDS 1.2 Atom and OPDS 2.0 JSON), for
/// servers without a native client here: Calibre-Web, Calibre's content
/// server, Ubooquity, Codex, Stump, and Komga/Kavita's own OPDS feeds.
///
/// Mapping onto `MangaServer`:
/// - The address may be the catalog URL or just the host; well-known
///   catalog paths are tried (`OPDSClient.catalogPaths`).
/// - Categories are the root catalog's sections. A section whose entries
///   are themselves folders of folders ("Libraries" → "Manga" → series) is
///   replaced by its children ("Libraries › Manga").
/// - In a section, a folder entry (a series, an author…) is a series whose
///   chapters are the books inside it; a book entry is a one-chapter series.
/// - Pages stream through OPDS-PSE (`{pageNumber}`, zero-based) or an OPDS 2
///   DiViNa manifest. Otherwise the file is downloaded and read on device
///   (`DownloadedBook`): CBZ and PDF as pages, EPUB and text in the book
///   reader.
/// - OPDS has no way to write progress back, so progress stays on the
///   Apple TV (`saveProgress` does nothing; the server form turns sync off).
public final class OPDSClient: MangaServer, @unchecked Sendable {
    public let config: ServerConfig
    let transport: HTTPTransport
    public let categoryScope: Set<String>?
    /// Basic, or Digest once the server asks for it (Calibre's content
    /// server does over plain HTTP).
    let auth: PasswordAuth?
    let archives: LocalArchiveCache
    private let state = OPDSState()
    /// The ids the app has something saved under on this server, the ones to prefer first: its sections and series
    /// (`AppState.savedIDs`), or the chapters of the series asked for (`AppState.savedChapterIDs`).
    public var savedIDs: @Sendable (String?) async -> [String] = { _ in [] }

    /// Tried in order after the address itself, relative to it.
    public static let catalogPaths = [
        "opds/v1.2/catalog",  // Komga, Stump
        "opds",               // Calibre-Web, Ubooquity (books), Calibre content server
        "opds-comics",        // Ubooquity (comics)
        "opds/v1.2",          // Codex
        "opds/v2/catalog",    // Komga (OPDS 2)
        "opds/v2.0/catalog",  // Stump (OPDS 2)
        "opds/v2.0",          // Codex (OPDS 2)
    ]

    /// Width passed for OPDS-PSE `{maxWidth}`.
    static let pseMaxWidth = 2560
    /// How many pages of one folder are read for its chapter list.
    static let maxFeedPages = 40

    public init(config: ServerConfig, username: String?, password: String?, categoryScope: Set<String>? = nil,
                archives: LocalArchiveCache = .shared, transport: HTTPTransport) {
        self.config = config
        self.categoryScope = categoryScope
        self.archives = archives
        if let username, !username.isEmpty {
            let auth = PasswordAuth(username: username, password: password ?? "")
            self.auth = auth
            self.transport = PasswordAuthTransport(inner: transport, auth: auth, origins: config.addresses)
        } else {
            auth = nil
            self.transport = transport
        }
    }

    // MARK: Fetching

    func request(_ url: URL) -> URLRequest {
        var r = URLRequest(url: url)
        r.timeoutInterval = 30
        r.setValue("application/atom+xml, application/opds+json;q=0.9, application/json;q=0.8, */*;q=0.5",
                   forHTTPHeaderField: "Accept")
        return authorize(r)
    }

    func feed(at url: URL) async throws -> OPDSFeed {
        if let cached = await state.feed(url) { return cached }
        let (data, response) = try await transport.send(request(url))
        switch response.statusCode {
        case 200..<300: break
        case 401, 403: throw MangaError.unauthorized
        case 404: throw MangaError.notFound
        default: throw MangaError.http(status: response.statusCode, body: String(decoding: data.prefix(300), as: UTF8.self))
        }
        let base = response.url ?? url
        let parsed = atMain(try OPDSParser.parse(data, contentType: response.value(forHTTPHeaderField: "Content-Type"), baseURL: base))
        await state.store(parsed, for: url)
        return parsed
    }

    /// The root catalog: the address itself if it's a feed, else the first
    /// well-known path that is.
    func root() async throws -> (url: URL, feed: OPDSFeed) {
        if let known = await state.root { return known }
        var candidates = [config.baseURL]
        let base = config.baseURL.absoluteString.hasSuffix("/") ? config.baseURL : config.baseURL.appendingPathComponent("")
        for path in Self.catalogPaths {
            if let url = URL(string: path, relativeTo: base)?.absoluteURL, !candidates.contains(url) { candidates.append(url) }
        }
        var firstError: Error?
        for url in candidates {
            do {
                let found = try await feed(at: url)
                await state.setRoot((url, found))
                return (url, found)
            } catch MangaError.unauthorized {
                // The catalog is here but the login is wrong; don't keep guessing.
                throw MangaError.unauthorized
            } catch {
                if firstError == nil { firstError = error }
            }
        }
        throw MangaError.decoding("No OPDS catalog found at this address. Try the full catalog URL, e.g. http://host/opds.")
    }

    // MARK: MangaServer

    public func validate() async throws -> String {
        let (_, feed) = try await root()
        let name = feed.title.isEmpty ? "OPDS catalog" : feed.title
        let sections = feed.entries.count
        return "Connected to \(name) (\(sections) section\(sections == 1 ? "" : "s"))"
    }

    public func categories() async throws -> [MangaCategory] {
        let all = try await allCategories()
        guard let categoryScope else { return all }
        let picked = asListed(categoryScope, in: all)
        return all.filter { picked.contains($0.id) }
    }

    /// Every section, before the profile's selection.
    func allCategories() async throws -> [MangaCategory] {
        if let cached = await state.categories { return cached }
        let (_, rootFeed) = try await root()
        let rootURL = await state.root?.url
        var sections: [(order: Int, items: [MangaCategory])] = []
        // A flat catalog (books right in the root) is one section.
        if !rootFeed.topLevel.filter(\.isPublication).isEmpty, let rootURL {
            sections.append((-1, [MangaCategory(id: rootURL.absoluteString, name: rootFeed.title.isEmpty ? "All Books" : rootFeed.title)]))
        }
        // Sections to look into: the root's folders, then OPDS 2 groups.
        var candidates: [(title: String, url: URL)] = rootFeed.topLevel
            .filter { !$0.isPublication && !$0.isCatalogUtility }
            .compactMap { entry in entry.navigationURL.map { (entry.title, $0) } }
        for group in rootFeed.groups {
            if let url = group.url, url != rootURL {
                candidates.append((group.title, url))
            } else {
                // A group without its own feed: its folders are sections.
                for entry in group.entries where !entry.isPublication && !entry.isCatalogUtility {
                    if let url = entry.navigationURL { candidates.append(("\(group.title) › \(entry.title)", url)) }
                }
            }
        }
        var seenURLs = Set<URL>()
        candidates = candidates.filter { $0.url != rootURL && seenURLs.insert($0.url).inserted }
        let navs = Array(candidates.prefix(40))
        try await withThrowingTaskGroup(of: (Int, [MangaCategory]).self) { group in
            for (index, entry) in navs.enumerated() {
                group.addTask { (index, await self.expand(section: entry.title, url: entry.url)) }
            }
            for try await result in group { sections.append(result) }
        }
        let saved = await savedByKey()
        var seen = Set<String>()
        let flat = sections.sorted { $0.order < $1.order }.flatMap(\.items)
            .map { MangaCategory(id: saved[stableKey($0.id)] ?? $0.id, name: $0.name) }
            .filter { seen.insert($0.id).inserted }
        let categories = flat.enumerated().map { MangaCategory(id: $1.id, name: $1.name, order: $0) }
        await state.setCategories(categories)
        return categories
    }

    /// A root section as categories: itself, its children (when it holds
    /// folders of folders), or nothing when it's empty or unreachable.
    func expand(section title: String, url: URL) async -> [MangaCategory] {
        guard let feed = try? await feed(at: url), !feed.entries.isEmpty else { return [] }
        let itself = [MangaCategory(id: url.absoluteString, name: title)]
        if !feed.publications.isEmpty { return itself }
        let children = feed.navigationEntries
        guard let firstURL = children.first?.navigationURL,
              let first = try? await self.feed(at: firstURL) else { return itself }
        // Children that hold books are series: keep the section whole.
        if !first.publications.isEmpty || first.navigationEntries.isEmpty || children.count > 50 || feed.nextURL != nil {
            return itself
        }
        return children.compactMap { child in
            child.navigationURL.map { MangaCategory(id: $0.absoluteString, name: "\(title) › \(child.title)") }
        }
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        guard let url = try await pageURL(category: category.id, page: max(1, page)) else {
            return Paged(items: [], hasMore: false)
        }
        let feed = try await feed(at: url)
        if let next = feed.nextURL { await state.setPage(next, category: category.id, page: max(1, page) + 1) }
        return Paged(items: await summaries(feed.entries, category: category.id), hasMore: feed.nextURL != nil)
    }

    /// Page n is found by following `next` links, so asking for several at
    /// once would walk the same links again.
    public var loadsPagesInParallel: Bool { false }

    /// Page `n` of a section, following `next` links from the last known page.
    func pageURL(category: String, page: Int) async throws -> URL? {
        guard let first = URL(string: category) else { throw MangaError.invalidURL(category) }
        if page == 1 { return first }
        if let known = await state.page(category: category, page: page) { return known }
        var n = 1
        var url = first
        while n < page {
            if let known = await state.page(category: category, page: n + 1) {
                url = known
            } else {
                guard let next = try await feed(at: url).nextURL else { return nil }
                await state.setPage(next, category: category, page: n + 1)
                url = next
            }
            n += 1
        }
        return url
    }

    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        let all = try await categories()
        guard let category = Self.category(for: feed, in: all) else { return [] }
        let page = try await series(in: category, page: 1, pageSize: limit)
        return Array(page.items.prefix(limit))
    }

    /// Matches home rows to sections by name ("Keep Reading", "Latest
    /// Series", "Recently Added"…). Rows pick in a fixed order and a
    /// section is used for one row only.
    static func category(for feed: HomeFeed, in categories: [MangaCategory]) -> MangaCategory? {
        let order: [(HomeFeed, [String])] = [
            (.continueReading, ["keep reading", "continue reading", "in progress", "currently reading", "on deck"]),
            (.newlyAdded, ["latest series", "recently added", "new series", "newest", "new books", "latest additions"]),
            (.recentlyUpdated, ["latest books", "recently updated", "updated", "latest chapters", "latest"]),
        ]
        var used = Set<String>()
        for (row, words) in order {
            var found: MangaCategory?
            for word in words where found == nil {
                found = categories.first { !used.contains($0.id) && !$0.name.contains("›") && $0.name.lowercased().contains(word) }
            }
            if row == feed { return found }
            if let found { used.insert(found.id) }
        }
        return nil
    }

    public func search(_ query: String) async throws -> [SeriesSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, categoryScope?.isEmpty != true else { return [] }
        let (rootURL, rootFeed) = try await root()
        guard let link = rootFeed.searchLink else { return [] }
        guard let url = try await searchURL(link, query: trimmed, base: rootURL) else { return [] }
        let results = try await feed(at: url)
        return await summaries(results.entries, category: nil)
    }

    func searchURL(_ link: OPDSLink, query: String, base: URL) async throws -> URL? {
        let escaped = HTTPClient.escape(query)
        if link.baseType == "application/opensearchdescription+xml" {
            if let cached = await state.searchTemplate {
                return URL(string: cached.replacingOccurrences(of: "{searchTerms}", with: escaped))
            }
            let (data, response) = try await transport.send(request(link.href))
            guard (200..<300).contains(response.statusCode),
                  let template = OPDSParser.openSearchTemplate(data, baseURL: response.url ?? link.href) else { return nil }
            await state.setSearchTemplate(template)
            return URL(string: Self.fillSearch(template, escaped))
        }
        let template = link.template ?? link.href.absoluteString
        return URL(string: Self.fillSearch(template, escaped))
    }

    /// Fills `{searchTerms}`, `{?query}` (RFC 6570) and `{query}`.
    static func fillSearch(_ template: String, _ escaped: String) -> String {
        var s = template.replacingOccurrences(of: "{searchTerms}", with: escaped)
        if let range = s.range(of: "{?query}") {
            let hasQuery = s[..<range.lowerBound].contains("?")
            s.replaceSubrange(range, with: (hasQuery ? "&" : "?") + "query=" + escaped)
        }
        s = s.replacingOccurrences(of: "{query}", with: escaped)
        // Optional OpenSearch parameters ({startPage?}) are left empty.
        return s.replacingOccurrences(of: "\\{[^}]*\\?\\}", with: "", options: .regularExpression)
    }

    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        switch OPDSSeriesID(seriesID) {
        case .folder(let url):
            return try await folderDetail(url, seriesID: seriesID)
        case .book(let saved):
            // The id keeps the summary and reading place it was saved with; the listing has today's.
            let book = await state.book(seriesID) ?? saved
            var chapter = Self.chapter(book, seriesRef: ref(seriesID), number: 1, lastReadFromZero: lastReadCountsFromZero)
            // Progress and the download are saved under this one, whatever its file is called now (`book(_:)`).
            chapter.id = saved.chapterID
            let summary = SeriesSummary(ref: ref(seriesID), title: book.title, coverURL: book.cover.flatMap(URL.init(string:)),
                                        format: book.format)
            let listed = await underSavedIDs([chapter], of: seriesID)
            // The chapter's id leaves the cover out.
            await state.setCovers(listed.compactMap { chapter in summary.coverURL.map { (chapter.id, $0) } })
            return SeriesDetail(summary: summary, synopsis: book.summary, authors: book.authors, genres: [], status: nil,
                                chapters: listed)
        case nil:
            throw MangaError.notFound
        }
    }

    func folderDetail(_ url: URL, seriesID: String) async throws -> SeriesDetail {
        var books: [OPDSEntry] = []
        var title = ""
        var next: URL? = url
        var pages = 0
        while let current = next, pages < Self.maxFeedPages {
            let page = try await feed(at: current)
            if title.isEmpty { title = page.title }
            books += page.publications
            // A folder of folders: gather the books one level down.
            if page.publications.isEmpty, pages == 0 {
                for child in page.navigationEntries.prefix(30) {
                    guard let childURL = child.navigationURL, let childFeed = try? await feed(at: childURL) else { continue }
                    books += childFeed.publications
                }
            }
            next = page.nextURL
            pages += 1
        }
        var seen = Set<String>()
        books = books.filter { seen.insert($0.id).inserted }
        let ref = ref(seriesID)
        let fromZero = lastReadCountsFromZero
        let chapters = books.enumerated().map { index, entry in
            Self.chapter(OPDSBook(entry), seriesRef: ref, number: Double(index + 1), lastReadFromZero: fromZero)
        }
        var people = Set<String>()
        let authors = books.flatMap(\.authors).filter { people.insert($0).inserted }
        let synopsis = books.count == 1 ? books[0].summary : nil
        let summary = SeriesSummary(ref: ref, title: title.isEmpty ? (books.first?.title ?? "Untitled") : title,
                                    coverURL: books.first?.coverURL)
        let genres = Array(Set(books.flatMap(\.categories))).sorted()
        let listed = await underSavedIDs(chapters, of: seriesID)
        await state.setCovers(zip(listed, books).compactMap { chapter, entry in entry.coverURL.map { (chapter.id, $0) } })
        return SeriesDetail(summary: summary, synopsis: synopsis, authors: authors, genres: genres, status: nil,
                            chapters: listed)
    }

    /// The entry's cover, as the feed listed it. Never a page: on some servers
    /// asking for one moves the reader's place to it (`withoutSavingPlace`).
    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        guard let book = await book(chapter) else { return nil }
        return await state.cover(chapter.id) ?? book.cover.flatMap(URL.init(string:))
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        guard let book = await book(chapter) else { throw MangaError.notFound }
        // EPUB and text: never the server's page stream (see `format`).
        if book.isBookFile, let download = download(book) { return try await download.pages() }
        if let manifest = book.divina.flatMap(URL.init(string:)) {
            let (data, response) = try await transport.send(request(manifest))
            if (200..<300).contains(response.statusCode),
               let decoded = try? JSONDecoder().decode(DivinaManifest.self, from: data), !decoded.readingOrder.isEmpty {
                let base = response.url ?? manifest
                return decoded.readingOrder.enumerated().compactMap { index, link in
                    guard let url = OPDSParser.resolve(link.href, base) else { return nil }
                    let size = (link.width ?? 0) > 0 && (link.height ?? 0) > 0
                        ? PageSize(width: link.width!, height: link.height!) : nil
                    return PageDescriptor(index: index, url: url, size: size)
                }
            }
        }
        if let template = book.stream, let count = book.count, count > 0 {
            return (0..<min(count, Chapter.pageLimit)).compactMap { index in
                let filled = template
                    .replacingOccurrences(of: "{pageNumber}", with: String(index))
                    .replacingOccurrences(of: "{maxWidth}", with: String(Self.pseMaxWidth))
                return URL(string: filled).map { PageDescriptor(index: index, url: $0) }
            }
        }
        guard let download = download(book) else {
            throw MangaError.decoding("This book has no pages or file to read.")
        }
        if download.kind == .other {
            throw MangaError.decoding("This book's format (\(book.fileType ?? download.request.url?.pathExtension ?? "")) isn't supported.")
        }
        return try await download.pages()
    }

    /// The book's file, for reading on device.
    func download(_ book: OPDSBook) -> DownloadedBook? {
        guard let file = book.file.flatMap(URL.init(string:)) else { return nil }
        var r = URLRequest(url: file)
        r.timeoutInterval = 300
        return DownloadedBook(request: authorize(r), kind: ContentKind(mediaType: book.fileType ?? "", url: file),
                              archives: archives, transport: transport)
    }

    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        // OPDS is read-only; the app keeps progress on the Apple TV.
    }

    public func markUnread(chapters: [Chapter]) async throws {
        // Nothing to clear on the server; local progress is cleared by the app.
    }

    public func markSeriesUnread(_ seriesID: String) async throws {}

    public func authorize(_ request: URLRequest) -> URLRequest {
        var r = request
        r.url = request.url.map(Self.withoutSavingPlace)
        guard let auth, r.url.map(config.isOwnAddress) == true else { return r }
        r.setValue(auth.header(for: r), forHTTPHeaderField: "Authorization")
        return r
    }

    /// Kavita's OPDS saves every page it sends as the reader's place, and
    /// Suwayomi's does while its feed says so. The app loads whole chapters ahead,
    /// so that would be far from it: a page is asked for without. Here, not in
    /// `pages(for:)`, so pages already kept are found under the feed's address.
    static func withoutSavingPlace(_ url: URL) -> URL {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: false), var items = parts.percentEncodedQueryItems else { return url }
        if url.path.contains("/api/opds/"), url.path.hasSuffix("/image") {
            items.append(URLQueryItem(name: "saveProgress", value: "false"))
        } else if let at = items.firstIndex(where: { $0.name == "updateProgress" }) {
            items[at].value = "false"
        } else {
            return url
        }
        parts.percentEncodedQueryItems = items
        return parts.url ?? url
    }

    // MARK: Ids

    /// A link as the main address gives it, whichever address answered.
    private func atMain(_ link: String) -> String { ServerAddressRouter.rewrite(link, for: config, to: config.baseURL) }
    private func atMain(_ url: URL) -> URL { ServerAddressRouter.rewrite(url, for: config, to: config.baseURL) }

    /// Ids are made of links, so a feed's are the same from every address.
    private func atMain(_ feed: OPDSFeed) -> OPDSFeed {
        guard config.hasAlternateAddresses else { return feed }
        func links(_ list: [OPDSLink]) -> [OPDSLink] {
            list.map { var link = $0; link.href = atMain(link.href); link.template = link.template.map(atMain); return link }
        }
        func entries(_ list: [OPDSEntry]) -> [OPDSEntry] {
            list.map { var entry = $0; entry.links = links(entry.links); entry.images = entry.images.map(atMain); return entry }
        }
        var feed = feed
        feed.links = links(feed.links)
        feed.entries = entries(feed.entries)
        feed.topLevel = entries(feed.topLevel)
        feed.groups = feed.groups.map { OPDSGroup(title: $0.title, url: $0.url.map(atMain), entries: entries($0.entries)) }
        return feed
    }

    /// What stays the same about an id: its link. A book's entry also holds its summary, cover, dates and reading
    /// place, which change.
    func stableKey(_ id: String) -> String {
        if id.hasPrefix("b:"), let book = OPDSBook.decode(String(id.dropFirst(2))),
           let link = book.stream ?? book.divina ?? book.file { return "b:" + atMain(link) }
        guard config.hasAlternateAddresses else { return id }
        if id.hasPrefix("f:") { return "f:" + atMain(String(id.dropFirst(2))) }
        guard var book = OPDSBook(chapterID: id) else { return atMain(id) }
        book.stream = book.stream.map(atMain)
        book.divina = book.divina.map(atMain)
        book.file = book.file.map(atMain)
        return book.chapterID
    }

    /// What a chapter is read from. A book listed on its own keeps its chapter id, so its links and page count come
    /// from the listing.
    func book(_ chapter: Chapter) async -> OPDSBook? {
        if let listed = await state.book(chapter.seriesRef.seriesID) { return listed }
        return OPDSBook(chapterID: chapter.id)
    }

    /// `ids` as `sections` has them: a section may have been picked while another address answered.
    public func asListed(_ ids: Set<String>, in sections: [MangaCategory]) -> Set<String> {
        let listed = Dictionary(sections.map { (stableKey($0.id), $0.id) }, uniquingKeysWith: { first, _ in first })
        return Set(ids.map { listed[stableKey($0)] ?? $0 })
    }

    private func savedByKey(chaptersOf series: String? = nil) async -> [String: String] {
        Dictionary(await savedIDs(series).map { (stableKey($0), $0) }, uniquingKeysWith: { first, _ in first })
    }

    private func summaries(_ entries: [OPDSEntry], category: String?) async -> [SeriesSummary] {
        let saved = await savedByKey()
        var books: [String: OPDSBook] = [:]
        let items = entries.compactMap { entry in
            let item = summary(entry, category: category, saved: saved)
            if let item, entry.isPublication { books[item.ref.seriesID] = OPDSBook(entry) }
            return item
        }
        await state.setBooks(books)
        return items
    }

    /// Only another address changes the id of a chapter in a folder that still has it.
    private func underSavedIDs(_ chapters: [Chapter], of series: String) async -> [Chapter] {
        guard config.hasAlternateAddresses else { return chapters }
        let saved = await savedByKey(chaptersOf: series)
        return chapters.map { chapter in
            var chapter = chapter
            let key = stableKey(chapter.id)
            chapter.id = saved[key] ?? key
            return chapter
        }
    }

    // MARK: Mapping

    func ref(_ id: String) -> SeriesRef { SeriesRef(serverID: config.id, seriesID: id) }

    /// `saved`: the ids things were saved under, by `stableKey`.
    func summary(_ entry: OPDSEntry, category: String?, saved: [String: String] = [:]) -> SeriesSummary? {
        let id: String
        if entry.isCatalogUtility { return nil }
        if entry.isPublication {
            id = OPDSSeriesID.book(OPDSBook(entry)).rawValue
        } else if let url = entry.navigationURL {
            id = OPDSSeriesID.folder(url).rawValue
        } else {
            return nil
        }
        let format = entry.isPublication ? OPDSBook(entry).format : nil
        var s = SeriesSummary(ref: ref(saved[stableKey(id)] ?? id), title: entry.title, coverURL: entry.coverURL,
                              libraryID: category, format: format)
        // A folder entry (a Kavita series) names no author; its books do.
        if entry.isPublication { s.authors = entry.authors }
        return s
    }

    /// Kavita's feed (`…/api/opds/<key>`) sends `pse:lastRead` as its
    /// zero-based page; Komga and others count from one.
    var lastReadCountsFromZero: Bool { config.baseURL.path.contains("/api/opds/") }

    static func chapter(_ book: OPDSBook, seriesRef: SeriesRef, number: Double,
                        lastReadFromZero: Bool = false) -> Chapter {
        let count = max(0, book.count ?? 0)
        let read = max(0, book.lastRead ?? 0)
        let last = max(0, min(read - (lastReadFromZero ? 0 : 1), max(count - 1, 0)))
        return Chapter(id: book.chapterID, seriesRef: seriesRef, title: book.title, number: number, pageCount: count,
                       lastPageRead: last, isRead: count > 0 && read >= count, updatedAt: book.updated,
                       format: book.format)
    }
}

/// What the app needs to open one OPDS book, carried in its ids so a
/// favorite or a progress entry still works after the catalog changes.
struct OPDSBook: Codable, Hashable {
    var title: String
    /// OPDS-PSE template.
    var stream: String?
    var count: Int?
    var lastRead: Int?
    /// OPDS 2 DiViNa manifest.
    var divina: String?
    /// Acquisition link and its type.
    var file: String?
    var fileType: String?
    var cover: String?
    var summary: String?
    var authors: [String]
    var updated: Date?

    init(_ entry: OPDSEntry) {
        title = entry.title
        let pse = entry.pseLink
        stream = pse.map { $0.template ?? $0.href.absoluteString }
        count = pse?.pseCount ?? entry.numberOfPages
        lastRead = pse?.pseLastRead
        divina = entry.divinaManifest?.absoluteString
        let acquisition = entry.preferredAcquisition
        file = acquisition?.href.absoluteString
        fileType = acquisition?.baseType
        cover = entry.coverURL?.absoluteString
        summary = entry.summary.map { String($0.prefix(600)) }
        authors = Array(entry.authors.prefix(4))
        updated = entry.updated
    }

    /// How the app reads it: nil (pages) when the server streams pages or
    /// the file is a comic archive. An EPUB or text file always opens in
    /// the book reader, even when the server also offers a page stream:
    /// Stump (and others) advertise OPDS-PSE for EPUBs, but its "pages"
    /// are the book's XHTML files, not pictures. A picture-book EPUB still
    /// reads as pages: the reader checks the downloaded file first.
    var format: ContentFormat? {
        guard let file else { return nil }
        let kind = ContentKind(mediaType: fileType ?? "", url: URL(string: file))
        if kind.isBook { return kind.contentFormat }
        guard stream == nil, divina == nil else { return nil }
        return kind.contentFormat
    }

    /// The file is an EPUB or plain text, read on device rather than
    /// through the server's page stream.
    var isBookFile: Bool {
        guard let file else { return false }
        return ContentKind(mediaType: fileType ?? "", url: URL(string: file)).isBook
    }

    /// The chapter id leaves out display-only fields to stay short.
    var chapterID: String {
        var lean = self
        lean.title = ""
        lean.cover = nil
        lean.summary = nil
        lean.authors = []
        lean.lastRead = nil
        lean.updated = nil
        return "c:" + Self.encode(lean)
    }

    init?(chapterID: String) {
        guard chapterID.hasPrefix("c:"), let book = Self.decode(String(chapterID.dropFirst(2))) else { return nil }
        self = book
    }

    static func encode(_ book: OPDSBook) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        encoder.dateEncodingStrategy = .secondsSince1970
        let data = (try? encoder.encode(book)) ?? Data()
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func decode(_ text: String) -> OPDSBook? {
        var b64 = text.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        return try? decoder.decode(OPDSBook.self, from: data)
    }
}

/// EPUB and text books are downloaded and read on device.
extension OPDSClient: DownloadsBookFiles {
    public func bookManifest(for chapter: Chapter) async throws -> BookManifest {
        guard let book = await book(chapter), let download = download(book) else { throw MangaError.notFound }
        return try await download.manifest(title: chapter.title)
    }

    public func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection {
        guard let book = await book(chapter), let download = download(book) else { throw MangaError.notFound }
        return try await download.section(index)
    }

    public func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? {
        guard let book = await book(chapter), let download = download(book) else { throw MangaError.notFound }
        return try await download.document(index)
    }
}

/// Series ids: `f:<feed URL>` for a folder, `b:<encoded OPDSBook>` for a
/// single book.
enum OPDSSeriesID: Equatable {
    case folder(URL)
    case book(OPDSBook)

    init?(_ raw: String) {
        if raw.hasPrefix("f:"), let url = URL(string: String(raw.dropFirst(2))) {
            self = .folder(url)
        } else if raw.hasPrefix("b:"), let book = OPDSBook.decode(String(raw.dropFirst(2))) {
            self = .book(book)
        } else {
            return nil
        }
    }

    var rawValue: String {
        switch self {
        case .folder(let url): return "f:" + url.absoluteString
        case .book(let book): return "b:" + OPDSBook.encode(book)
        }
    }
}

/// Per-client caches: the root, sections, page links and feeds (feeds
/// expire after a minute so new books show up).
actor OPDSState {
    var root: (url: URL, feed: OPDSFeed)?
    var categories: [MangaCategory]?
    var searchTemplate: String?
    private var pages: [String: [Int: URL]] = [:]
    private var feeds: [URL: (OPDSFeed, Date)] = [:]
    /// Books as last listed, by series id.
    private var books: [String: OPDSBook] = [:]
    /// By chapter id.
    private var covers: [String: URL] = [:]

    func setRoot(_ value: (url: URL, feed: OPDSFeed)) { root = value }
    func setCategories(_ value: [MangaCategory]) { categories = value }
    func setSearchTemplate(_ value: String) { searchTemplate = value }

    func page(category: String, page: Int) -> URL? { pages[category]?[page] }
    func setPage(_ url: URL, category: String, page: Int) { pages[category, default: [:]][page] = url }

    func book(_ seriesID: String) -> OPDSBook? { books[seriesID] }
    func setBooks(_ value: [String: OPDSBook]) {
        if books.count > 2000 { books.removeAll() }
        books.merge(value) { $1 }
    }

    func cover(_ chapterID: String) -> URL? { covers[chapterID] }
    func setCovers(_ value: [(String, URL)]) {
        if covers.count > 2000 { covers.removeAll() }
        covers.merge(value) { $1 }
    }

    func feed(_ url: URL) -> OPDSFeed? {
        guard let (feed, date) = feeds[url], Date().timeIntervalSince(date) < 60 else { return nil }
        return feed
    }

    func store(_ feed: OPDSFeed, for url: URL) {
        if feeds.count > 200 { feeds.removeAll() }
        feeds[url] = (feed, Date())
    }
}

extension OPDSClient {
    /// Sections are views of one catalog ("All", "By author", "Hot"): a
    /// section lists folders (letters, authors) beside books, and a book's
    /// entry differs from section to section, so neither a sum nor a union
    /// is the catalog's size (Calibre-Web read "46 series" for 10 books,
    /// 2026-12-03). Each section keeps its own count; the server shows no
    /// total.
    public var countsServerTotal: Bool { false }
}
