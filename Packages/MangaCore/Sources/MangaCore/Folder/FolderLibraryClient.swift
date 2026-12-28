import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// The Folder server type: books in plain folders, on this device or on a
/// NAS share (WebDAV now, SMB later), read through a `FolderSource`.
/// `FolderLayout` says how folders map to libraries, series and chapters.
///
/// - Books open like OPDS and Calibre downloads: CBZ and ZIP unpack into
///   `LocalArchiveCache`, PDFs are drawn on device, EPUB and text go to the
///   book reader. Folders of pictures are read page by page.
/// - Covers are a cover picture in the series folder, else the first page
///   of the first chapter, read from the archive with ranged reads
///   (`RangedZip`) instead of fetching the whole file. PDFs and EPUBs get
///   a cover made on device (`BookCovers`): page 1 drawn, or the EPUB's
///   cover picture.
/// - Content filters read ComicInfo.xml (genres, tags, age rating) from a
///   series folder or its first archive. A series without one is unrated,
///   so "hide unrated" decides; one whose ComicInfo.xml couldn't be read
///   is hidden while a filter is on. Read metadata is kept in Caches
///   (`FolderMetadataStore`) until the folder changes.
/// - There's no server to keep progress, so it stays on the device.
public final class FolderLibraryClient: MangaServer, DownloadsBookFiles, @unchecked Sendable {
    public let config: ServerConfig
    public let source: FolderSource
    public let categoryScope: Set<String>?
    let archives: LocalArchiveCache
    let metadataStore: FolderMetadataStore?
    let coverStore: BookCoverStore?
    let state = FolderState()
    let routes: FolderRoutes
    /// A read that took this long without an answer isn't tried again at
    /// the next checks (`FolderState.silentLifetime`).
    let slowRead: Duration

    /// How long a folder listing is reused before it's read again.
    static let listingLifetime: TimeInterval = 300
    /// How long a root listing proves that the share still answers.
    static let answerLifetime: TimeInterval = 10
    /// Folders listed at the same time when scanning a library.
    static let concurrency = 6

    public init(config: ServerConfig, source: FolderSource, categoryScope: Set<String>? = nil,
                archives: LocalArchiveCache = .shared, metadataStore: FolderMetadataStore? = .shared,
                coverStore: BookCoverStore? = .shared, routes: FolderRoutes = .shared,
                slowRead: Duration = .seconds(5)) {
        self.config = config
        self.source = source
        self.categoryScope = categoryScope
        self.archives = archives
        self.metadataStore = metadataStore
        self.coverStore = coverStore
        self.routes = routes
        self.slowRead = slowRead
        let serverID = config.id
        // Held strongly: the image pipeline asks for covers long after the
        // screen that made this client is gone. The next client made for
        // the same server takes its place.
        routes.register(serverID) { [self] url in try await self.data(for: url) }
    }

    var transport: HTTPTransport {
        FolderTransport(handler: { [weak self] url in
            guard let self else { throw MangaError.notFound }
            return try await self.data(for: url)
        }, downloader: { [weak self] url, file in
            guard let self else { throw MangaError.notFound }
            try await self.download(url, to: file)
        }, inner: URLSessionTransport())
    }

    // MARK: MangaServer

    public func validate() async throws -> String {
        let root = FolderLayout.visible(try await source.list(""))
        let folders = root.filter(\.isDirectory).count
        let books = root.filter { FolderLayout.kind(of: $0).isBook }.count
        var parts: [String] = []
        if folders > 0 { parts.append("\(folders) folder\(folders == 1 ? "" : "s")") }
        if books > 0 { parts.append("\(books.formatted()) book\(books == 1 ? "" : "s")") }
        var guestNote = ""
        if let smb = source as? SMBSource, (try? await smb.signedInAsGuestDespiteLogin()) == true {
            guestNote = " Signed in as Guest: the server didn't accept that login, so you'll see only what guests may."
        }
        guard !parts.isEmpty else { return "Connected, but the folder is empty.\(guestNote)" }
        let connected = "Connected (\(parts.joined(separator: " and ")))"
        return guestNote.isEmpty ? connected : connected + "." + guestNote
    }

    public func categories() async throws -> [MangaCategory] {
        try await allCategories().filter { categoryScope?.contains($0.id) ?? true }
    }

    /// Every library, scope ignored (content filters look at all of them).
    func allCategories() async throws -> [MangaCategory] {
        categories(in: try await rootLayout())
    }

    private func categories(in layout: FolderRootLayout) -> [MangaCategory] {
        var libraries = layout.libraries.enumerated().map { MangaCategory(id: $1.path, name: $1.name, order: $0) }
        if layout.hasRootSeries {
            let name = libraries.isEmpty ? config.name : "Other"
            libraries.append(MangaCategory(id: folderRootCategoryID, name: name, order: libraries.count))
        }
        return libraries
    }

    /// Which top-level folders are libraries and which are series.
    func rootLayout() async throws -> FolderRootLayout {
        let root = FolderLayout.visible(try await listing(""))
        if let known = await state.rootLayout(for: root) { return known }
        let folders = FolderLayout.sorted(root.filter(\.isDirectory))
        let probes: [Result<Bool, Error>]
        if folders.count > FolderLayout.probeLimit {
            // A share with this many top-level folders is a library of
            // series (the usual "Manga/<series>" layout); probing each
            // would take a request or two per series.
            probes = folders.map { _ in .success(true) }
        } else {
            probes = try await concurrentMap(folders) { [self] folder -> Result<Bool, Error> in
                do { return .success(try await isSeriesFolder(folder)) } catch where Self.isRefusal(error) { return .failure(error) }
            }
        }
        var layout = FolderRootLayout()
        var refusal: Error?
        for (folder, probe) in zip(folders, probes) {
            switch probe {
            case .success(true): layout.rootSeries.append(folder)
            case .success(false): layout.libraries.append(folder)
            case .failure(let error):
                layout.refused.append(folder)
                refusal = error
            }
        }
        layout.looseBooks = root.filter { FolderLayout.kind(of: $0).isBook }
        // Nothing left to show: the login is the problem, not one folder.
        if let refusal, layout.libraries.isEmpty, !layout.hasRootSeries { throw refusal }
        // Being let in again doesn't change the root's listing.
        if refusal == nil { await state.setRootLayout(layout, for: root) }
        return layout
    }

    /// The server says this login may not open the folder, or that it's
    /// gone, so it's left out. Any other error may be the connection, so
    /// the call fails.
    static func isRefusal(_ error: Error) -> Bool {
        (error as? FolderError)?.isRefusal == true || [.unauthorized, .notFound].contains(error as? MangaError)
    }

    /// Whether a top-level folder is a series (rather than a library of
    /// series), from its own listing alone:
    /// - pictures lying in it: a series (its pages);
    /// - no subfolders (extras aside): a series when it holds books;
    /// - otherwise a series when at least half of its subfolders are named
    ///   like volumes or chapters ("Delta/Vol 01/", "Beta/Chapter 1/",
    ///   "계절푸름/01화/"), else a library of series ("Manga/Alpha/").
    ///
    /// Names decide, not what the first subfolder holds: "Manga/Aaa/001.jpg"
    /// is a series of pictures in a library, "Beta/Chapter 1/001.jpg" a
    /// chapter of a series, and only the names tell them apart.
    func isSeriesFolder(_ folder: FolderEntry) async throws -> Bool {
        let children = FolderLayout.visible(try await listing(folder.path))
        if !FolderLayout.pictures(in: children).isEmpty { return true }
        let subfolders = children.filter { $0.isDirectory && !FolderLayout.isExtras($0.name) }
        guard !subfolders.isEmpty else { return FolderLayout.holdsReadables(children) }
        let chapterLike = subfolders.filter { FolderLayout.looksLikeChapterOrVolume($0.name) }.count
        return chapterLike * 2 >= subfolders.count
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: .default)
    }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort) async throws -> Paged<SeriesSummary> {
        try await series(in: category, page: page, pageSize: pageSize, sort: sort, filter: .empty)
    }

    /// The whole folder is listed here.
    public var filtersTitles: Bool { true }

    public func series(in category: MangaCategory, page: Int, pageSize: Int, sort: LibrarySort,
                       filter: LibraryFilter) async throws -> Paged<SeriesSummary> {
        let all = Self.sorted(try await seriesList(category.id).filter { filter.matches(title: $0.title) }, by: sort)
        let size = max(1, pageSize)
        let start = (max(1, page) - 1) * size
        guard start < all.count else { return Paged(items: [], hasMore: false) }
        let slice = all[start..<min(all.count, start + size)]
        return Paged(items: slice.map(summary), hasMore: start + size < all.count)
    }

    public func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] {
        // Folders only know when they last changed, which is "updated".
        guard feed == .recentlyUpdated else { return [] }
        let all = try await allSeries().filter { $0.modified != nil }
        return Self.sorted(all, by: .recentlyUpdated).prefix(limit).map { series in
            var s = summary(series)
            s.feedDate = series.modified
            return s
        }
    }

    public func search(_ query: String) async throws -> [SeriesSummary] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        return try await allSeries()
            .filter { $0.title.range(of: trimmed, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
            .map(summary)
    }

    public func seriesDetail(_ seriesID: String) async throws -> SeriesDetail {
        guard let id = FolderItemID(seriesID) else { throw MangaError.notFound }
        let series = try await findSeries(id)
        let chapters = try await chapters(of: series)
        let info = try? await metadata(for: series)
        var people = Set<String>()
        let authors = ((info?.writers ?? []) + (info?.artists ?? [])).filter { people.insert($0.lowercased()).inserted }
        let genres = GenreVocabulary.chipOrder((info?.genres ?? []) + (info?.tags ?? []))
        var head = summary(series)
        head.chapterCount = chapters.count
        var detail = SeriesDetail(summary: head, synopsis: info?.summary, authors: authors, genres: genres,
                                  status: nil, chapters: chapters)
        detail.latestChapterAt = chapters.compactMap(\.updatedAt).max()
        detail.tags = info?.tags
        detail.ageRating = info?.ageRating
        if let info, !info.artists.isEmpty {
            detail.writers = info.writers
            detail.artists = info.artists
        }
        return detail
    }

    public func chapterCount(seriesID: String) async throws -> SeriesCount {
        guard let id = FolderItemID(seriesID) else { throw MangaError.notFound }
        let chapters = try await chapters(of: try await findSeries(id))
        return SeriesCount(chapters: chapters)
    }

    /// Read in ranges, like series covers (`firstPage(of:version:)`), so
    /// a grid of remote books never downloads them whole; PDFs and EPUBs
    /// get their covers too.
    public func chapterCoverURL(for chapter: Chapter) async -> URL? {
        guard FolderItemID(chapter.id) != nil, chapter.format != .text else { return nil }
        let version = chapter.updatedAt.map { String(Int($0.timeIntervalSince1970)) }
        return FolderURL.chapterCover(server: config.id, chapterID: chapter.id, version: version)
    }

    public func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        guard let id = FolderItemID(chapter.id) else { throw MangaError.notFound }
        if !id.isFile {
            // A folder of pictures, then any extra pages in its Extra folder
            // (mdownloader keeps them there; its CBZs put them last too).
            let images = try await pictureFolderPages(id.path)
            guard !images.isEmpty else { throw FolderError("This folder has no pictures.") }
            return images.enumerated().map { index, entry in
                PageDescriptor(index: index, url: fileURL(entry))
            }
        }
        return try await downloadedBook(id).pages()
    }

    public func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        // Nowhere to write it: progress stays on the device.
    }

    public func markUnread(chapters: [Chapter]) async throws {}

    public func markSeriesUnread(_ seriesID: String) async throws {}

    public func authorize(_ request: URLRequest) -> URLRequest { request }

    // MARK: Content filters (ComicInfo.xml)

    public func contentFacets() async throws -> ContentFacets {
        var genres: [String] = [], tags: [String] = []
        var seenGenres = Set<String>(), seenTags = Set<String>()
        // A library at a time: files that don't answer in one don't stop the others.
        for list in Dictionary(grouping: try await allSeries(), by: \.categoryID).values {
            for info in try await allMetadata(list).values {
                for g in info.genres where seenGenres.insert(ContentFilter.normalize(g)).inserted { genres.append(g) }
                for t in info.tags where seenTags.insert(ContentFilter.normalize(t)).inserted { tags.append(t) }
            }
        }
        func sort(_ list: [String]) -> [String] { list.sorted { $0.localizedStandardCompare($1) == .orderedAscending } }
        return ContentFacets(genres: sort(genres), tags: sort(tags), supportsAgeRating: true)
    }

    public func hiddenSeriesIDs(for filter: ContentFilter) async throws -> Set<String> {
        guard filter.isActive else { return [] }
        let layout = try await rootLayout()
        // What's in a folder that can't be opened isn't known: its id stands
        // for everything in it (`SeriesGate.level(of:)`).
        var hidden = Set(layout.refused.map { FolderItemID(path: $0.path, isFile: false).rawValue })
        for category in categories(in: layout) {
            let list: [FolderSeries]
            do {
                list = try await category.id == folderRootCategoryID ? layout.series : seriesList(category.id)
            } catch where Self.isRefusal(error) {
                hidden.insert(FolderItemID(path: category.id, isFile: false).rawValue)
                continue
            }
            let infos = try await allMetadata(list)
            for series in list {
                // Not read, or damaged: any of the limits may apply to it.
                guard let info = infos[series.id.rawValue], !info.isDamaged else {
                    hidden.insert(series.id.rawValue)
                    continue
                }
                if filter.hides(genres: info.genres, tags: info.tags, ageRating: info.ageRating, supportsAgeRating: true) {
                    hidden.insert(series.id.rawValue)
                }
            }
        }
        return hidden
    }

    // MARK: Listings

    /// A folder's entries, listed again when they're older than `maxAge`.
    func listing(_ path: String, maxAge: TimeInterval = listingLifetime) async throws -> [FolderEntry] {
        if let cached = await state.listing(path, maxAge: maxAge) { return cached }
        return try await state.loading(path) { [source] in try await source.list(path) }
    }

    /// The series of every library. A library that stopped opening since
    /// the libraries were loaded is left out, as it is when they load.
    private func allSeries() async throws -> [FolderSeries] {
        var all: [FolderSeries] = []
        var opened = false
        var refusal: Error?
        for category in try await categories() {
            do {
                all += try await seriesList(category.id)
                opened = true
            } catch where Self.isRefusal(error) { refusal = error }
        }
        // Nothing left to show: the login is the problem, not one folder.
        if !opened, let refusal { throw refusal }
        return all
    }

    /// The series of a library: its folders, and books lying in it.
    func seriesList(_ categoryID: String) async throws -> [FolderSeries] {
        if categoryID == folderRootCategoryID { return try await rootLayout().series }
        let entries = FolderLayout.visible(try await listing(categoryID))
        return entries.filter { $0.isDirectory || FolderLayout.kind(of: $0).isBook }
            .map { FolderSeries(entry: $0, categoryID: categoryID) }
    }

    /// The series with this id, looked up in its parent folder's listing.
    func findSeries(_ id: FolderItemID) async throws -> FolderSeries {
        let parent = FolderPath.parent(id.path)
        let entries = try await listing(parent)
        guard let entry = entries.first(where: { $0.path == id.path && $0.isDirectory != id.isFile }) else {
            throw MangaError.notFound
        }
        return FolderSeries(entry: entry, categoryID: parent.isEmpty ? folderRootCategoryID : parent)
    }

    /// A series' chapters in reading order:
    /// 1. what sits in subfolders (volumes): "Vol 1/Ch 1.cbz",
    ///    "Vol 1/Chapter 1/001.jpg";
    /// 2. loose chapters: books and picture folders right in the series
    ///    folder (new chapters not yet gathered into a volume come after
    ///    the volumes, as Kavita orders them);
    /// 3. specials and extras ("Specials/", "Extras/", "Omake/").
    /// Each group in natural name order. Text files are left out when
    /// there's anything else to read.
    func chapters(of series: FolderSeries) async throws -> [Chapter] {
        let ref = ref(series.id.rawValue)
        if series.id.isFile {
            let kind = FolderLayout.kind(of: series.entry)
            return [Chapter(id: series.id.rawValue, seriesRef: ref, title: series.title, number: 1, pageCount: 0,
                            updatedAt: series.modified, format: kind.contentFormat)]
        }
        struct Item {
            enum Group: Int { case volume, loose, extras }
            var group: Group
            var sortKey: String
            var id: FolderItemID
            var title: String
            var modified: Date?
            var format: ContentFormat?
            /// Found in a subfolder (so its name isn't a downloader's
            /// "<group>_<chapter>").
            var nested: Bool
            /// The folder names and file name the chapter's numbers are
            /// read from: ["Vol 1", "Ch 3"], ["01화"]. Empty for pictures
            /// lying in the series folder.
            var nameParts: [String] = []
            var isText: Bool { format == .text }
        }
        func book(_ entry: FolderEntry, group: Item.Group, sortKey: String, title: String, nested: Bool,
                  in folder: FolderEntry? = nil) -> Item {
            Item(group: group, sortKey: sortKey, id: FolderItemID(path: entry.path, isFile: true), title: title,
                 modified: entry.modified, format: FolderLayout.kind(of: entry).contentFormat, nested: nested,
                 nameParts: (folder.map { [$0.name] } ?? []) + [entry.baseName])
        }
        func pictureFolder(_ entry: FolderEntry, group: Item.Group, sortKey: String, title: String, nested: Bool,
                           in volume: FolderEntry? = nil) -> Item {
            Item(group: group, sortKey: sortKey, id: FolderItemID(path: entry.path, isFile: false), title: title,
                 modified: entry.modified, format: .images, nested: nested,
                 nameParts: (volume.map { [$0.name] } ?? []) + [entry.name])
        }

        var items: [Item] = []
        let entries = FolderLayout.visible(try await listing(series.id.path))
        for entry in FolderLayout.books(in: entries) {
            items.append(book(entry, group: .loose, sortKey: entry.name, title: entry.baseName, nested: false))
        }
        // Pictures right in the series folder (not just its cover) are one
        // chapter.
        let pictures = FolderLayout.pictures(in: entries)
        if !pictures.isEmpty {
            items.append(Item(group: .loose, sortKey: "", id: FolderItemID(path: series.id.path, isFile: false),
                              title: series.title, modified: pictures.compactMap(\.modified).max(), format: .images,
                              nested: false))
        }
        let folders = entries.filter(\.isDirectory)
        let inside = try await concurrentMap(folders) { [self] folder in FolderLayout.visible(try await listing(folder.path)) }
        // Subfolders of volume folders, listed one level further down.
        var deeper: [(volume: FolderEntry, folder: FolderEntry)] = []
        for (folder, children) in zip(folders, inside) {
            let extras = FolderLayout.isExtras(folder.name)
            if children.contains(where: { !$0.isDirectory && FolderLayout.kind(of: $0) == .image }) {
                // A chapter of pictures (an Extra folder inside it holds
                // more of its pages, not a chapter).
                items.append(pictureFolder(folder, group: extras ? .extras : .loose, sortKey: folder.name, title: folder.name,
                                           nested: false))
                continue
            }
            let group: Item.Group = extras ? .extras : .volume
            for entry in FolderLayout.books(in: children) {
                items.append(book(entry, group: group, sortKey: folder.name + "/" + entry.name,
                                  title: "\(folder.name) · \(entry.baseName)", nested: true, in: folder))
            }
            deeper += children.filter(\.isDirectory).map { (folder, $0) }
        }
        let deeperChildren = try await concurrentMap(deeper) { [self] pair in
            FolderLayout.visible(try await listing(pair.folder.path))
        }
        for ((volume, folder), children) in zip(deeper, deeperChildren) {
            let group: Item.Group = FolderLayout.isExtras(volume.name) || FolderLayout.isExtras(folder.name) ? .extras : .volume
            let key = volume.name + "/" + folder.name
            if children.contains(where: { !$0.isDirectory && FolderLayout.kind(of: $0) == .image }) {
                items.append(pictureFolder(folder, group: group, sortKey: key, title: "\(volume.name) · \(folder.name)",
                                           nested: true, in: volume))
                continue
            }
            for entry in FolderLayout.books(in: children) {
                items.append(book(entry, group: group, sortKey: key + "/" + entry.name,
                                  title: "\(volume.name) · \(entry.baseName)", nested: true, in: volume))
            }
        }
        if items.contains(where: { !$0.isText }) { items.removeAll(where: \.isText) }

        struct Named {
            var item: Item
            var group: String?
            var parsed: FolderChapterName
            var title: String
            var folderKey = ""
            var order: ChapterOrder {
                // A loose book with a volume number ("Vol 1.cbz") reads
                // with the volume folders.
                let g: Item.Group = item.group == .loose && parsed.volume != nil && !item.sortKey.isEmpty ? .volume : item.group
                return ChapterOrder(group: g.rawValue, folderKey: folderKey, sortKey: item.sortKey, parsed: parsed)
            }
        }
        let named: [Named] = items.map { item in
            // Suwayomi/Mihon downloads: "<group>_<chapter name>", right in
            // the series folder (not "Folder · file" from a subfolder).
            guard let last = item.nameParts.last else {
                return Named(item: item, group: nil, parsed: FolderChapterName(""), title: item.title)
            }
            let download = item.nested ? DownloadedChapterName(group: nil, title: last) : DownloadedChapterName(last)
            var parsed = FolderChapterName(download.title, seriesTitle: series.title)
            var title = parsed.title
            var folderKey = ""
            if item.nameParts.count > 1 {
                // "Vol 1/Ch 3.cbz": the volume comes from the folder.
                let folder = FolderChapterName(item.nameParts[0], seriesTitle: series.title)
                if parsed.volume == nil, folder.volume != nil {
                    parsed.volume = folder.volume
                    title = folder.title + " · " + title
                } else if parsed.volume == nil || folder.volume != parsed.volume {
                    title = folder.title + " · " + title
                }
                if folder.isSpecial { parsed.isSpecial = true }
                // A subfolder that isn't a volume ("Sigma/", "Artbook/")
                // keeps its chapters together.
                if folder.volume == nil, !folder.isSpecial { folderKey = item.nameParts[0] }
            }
            if item.group == .extras { parsed.isSpecial = true }
            return Named(item: item, group: download.group, parsed: parsed, title: title.isEmpty ? item.title : title,
                         folderKey: folderKey)
        }
        let ordered = named.sorted { a, b in Self.readsBefore(a.order, b.order) }
        return ordered.enumerated().map { index, entry in
            Chapter(id: entry.item.id.rawValue, seriesRef: ref, title: entry.title, number: Double(index + 1),
                    pageCount: 0, updatedAt: entry.item.modified, format: entry.item.format,
                    group: entry.group, chapterNumber: entry.parsed.releaseNumber,
                    volume: entry.parsed.isSpecial ? nil : entry.parsed.volume)
        }
    }

    /// What a series' chapters are ordered by (`readsBefore`).
    struct ChapterOrder {
        /// 0 volumes, 1 loose chapters, 2 extras.
        var group: Int
        /// A non-volume subfolder's name, so its chapters stay together.
        var folderKey: String
        var sortKey: String
        var parsed: FolderChapterName
    }

    /// Reading order within a series: by group (volumes, loose chapters,
    /// extras); then a non-volume subfolder's chapters together; then
    /// chapters with a volume number before those without, as Kavita does;
    /// then by volume and chapter number, a special after the chapter it's
    /// numbered with; chapters with no number after numbered ones; then
    /// natural name order. Pictures lying in the series folder (sort key
    /// "") come first in their group.
    static func readsBefore(_ a: ChapterOrder, _ b: ChapterOrder) -> Bool {
        if a.group != b.group { return a.group < b.group }
        if a.sortKey.isEmpty != b.sortKey.isEmpty { return a.sortKey.isEmpty }
        if a.folderKey != b.folderKey {
            return NaturalSort.areInIncreasingOrder(a.folderKey, b.folderKey, options: .fileName)
        }
        let pa = a.parsed, pb = b.parsed
        if pa.hasNumbers != pb.hasNumbers { return pa.hasNumbers }
        if pa.hasNumbers {
            if (pa.volume == nil) != (pb.volume == nil) { return pa.volume != nil }
            if let va = pa.volume, let vb = pb.volume, va != vb { return va < vb }
            let ca = pa.chapter ?? -1, cb = pb.chapter ?? -1
            if ca != cb { return ca < cb }
            if pa.isSpecial != pb.isSpecial { return !pa.isSpecial }
        }
        return NaturalSort.areInIncreasingOrder(a.sortKey, b.sortKey, options: .fileName)
    }

    /// A picture chapter's pages: its pictures, then those in an Extra
    /// folder inside it.
    func pictureFolderPages(_ path: String) async throws -> [FolderEntry] {
        let children = FolderLayout.visible(try await listing(path))
        func images(_ list: [FolderEntry]) -> [FolderEntry] {
            FolderLayout.sorted(list.filter { !$0.isDirectory && FolderLayout.kind(of: $0) == .image })
        }
        var pages = images(children)
        for extra in FolderLayout.sorted(children.filter { $0.isDirectory && FolderLayout.isExtras($0.name) }) {
            pages += images(FolderLayout.visible(try await listing(extra.path)))
        }
        return pages
    }

    // MARK: Mapping

    func ref(_ id: String) -> SeriesRef { SeriesRef(serverID: config.id, seriesID: id) }

    func summary(_ series: FolderSeries) -> SeriesSummary {
        let kind = FolderLayout.kind(of: series.entry)
        return SeriesSummary(ref: ref(series.id.rawValue), title: series.title,
                             coverURL: FolderURL.cover(server: config.id, seriesID: series.id.rawValue, version: series.version),
                             libraryID: series.categoryID, chapterCount: series.id.isFile ? 1 : nil,
                             countUnit: series.id.isFile ? .book : nil,
                             format: series.id.isFile ? kind.contentFormat : nil)
    }

    /// A URL the image pipeline can read: the file itself when it's on this
    /// device, else a `mangafolder://` URL.
    func fileURL(_ entry: FolderEntry) -> URL {
        source.localURL(for: entry.path)
            ?? FolderURL.file(server: config.id, path: entry.path, version: FolderURL.version(size: entry.size, modified: entry.modified))
    }

    static func sorted(_ list: [FolderSeries], by sort: LibrarySort) -> [FolderSeries] {
        func byTitle(_ a: FolderSeries, _ b: FolderSeries) -> Bool {
            AlphabetIndex.areInIncreasingOrder(a.title, b.title) {
                NaturalSort.areInIncreasingOrder($0, $1, options: .ignoringBracketedTags)
            }
        }
        switch sort {
        // Author: the app sorts the loaded list (`AuthorOrder`).
        case .titleAscending, .recentlyRead, .oldestRead, .random, .authorAscending, .authorDescending: return list.sorted(by: byTitle)
        case .titleDescending: return list.sorted { byTitle($1, $0) }
        case .recentlyAdded, .recentlyUpdated, .oldestAdded, .oldestUpdated:
            return list.sorted { a, b in
                let da = a.modified ?? .distantPast, db = b.modified ?? .distantPast
                return da != db ? (da < db) == sort.ascending : byTitle(a, b)
            }
        }
    }

    // MARK: Files, covers and metadata

    /// The bytes behind one of this server's `mangafolder://` URLs.
    func data(for url: URL) async throws -> Data {
        guard let (server, target) = FolderURL.parse(url), server == config.id else { throw MangaError.notFound }
        switch target {
        case .file(let path):
            let isBook = FolderLayout.kind(of: FolderEntry(name: FolderPath.name(path), path: path, isDirectory: false)).isBook
            if isBook, let size = try? await source.size(of: path), size > LocalArchiveCache.maxArchiveBytes {
                throw FolderError("This book is too big to open here.")
            }
            return try await source.read(path, range: nil)
        case .cover(let seriesID):
            guard let id = FolderItemID(seriesID) else { throw MangaError.notFound }
            return try await cover(of: try await findSeries(id))
        case .chapterCover(let chapterID, let version):
            guard let id = FolderItemID(chapterID) else { throw MangaError.notFound }
            return try await firstPage(of: id, version: version)
        }
    }

    /// Saves one of this server's `mangafolder://` files to `file` on this
    /// device, streamed from the source, so a book of any size opens.
    func download(_ url: URL, to file: URL) async throws {
        guard let (server, target) = FolderURL.parse(url), server == config.id else { throw MangaError.notFound }
        switch target {
        case .file(let path): try await source.download(path, to: file)
        case .cover, .chapterCover: try await data(for: url).write(to: file)
        }
    }

    /// The series' cover picture, or the first page of its first chapter.
    func cover(of series: FolderSeries) async throws -> Data {
        if !series.id.isFile {
            let entries = FolderLayout.sorted(FolderLayout.visible(try await listing(series.id.path)))
            if let cover = entries.first(where: FolderLayout.isCover) {
                return try await source.read(cover.path, range: nil)
            }
        }
        guard let first = try await chapters(of: series).first, let id = FolderItemID(first.id) else { throw MangaError.notFound }
        return try await firstPage(of: id, version: series.version)
    }

    /// A chapter's first picture: a picture folder's first image, an
    /// archive's first page, a PDF's first page or an EPUB's cover. Read
    /// in ranges where the source allows, so a whole book never downloads.
    func firstPage(of id: FolderItemID, version: String?) async throws -> Data {
        if !id.isFile {
            let images = FolderLayout.sorted(FolderLayout.visible(try await listing(id.path))
                .filter { FolderLayout.kind(of: $0) == .image })
            guard let page = images.first else { throw MangaError.notFound }
            return try await source.read(page.path, range: nil)
        }
        let kind = FolderLayout.kind(of: FolderEntry(name: FolderPath.name(id.path), path: id.path, isDirectory: false))
        if kind == .pdf || kind == .epub {
            return try await bookCover(id.path, kind: kind, version: version)
        }
        guard kind == .archive else { throw MangaError.notFound }
        if let zip = try? await rangedZip(id.path) {
            guard let page = zip.imageEntries.first else { throw MangaError.notFound }
            return try await zip.extract(page)
        }
        // CBR/RAR or CB7: unpacked from the start of the file, so kept
        // like PDF and EPUB covers.
        let key = BookCoverStore.key(server: config.id.uuidString, path: id.path, version: version)
        if let known = coverStore?.cover(for: key) { return known }
        guard let page = try await archiveStart(id.path, comicInfo: false).cover else { throw MangaError.notFound }
        coverStore?.store(page, for: key)
        return page
    }

    /// A PDF's first page or an EPUB's cover picture (`BookCovers`), from
    /// `coverStore` when it was made before.
    func bookCover(_ path: String, kind: FolderLayout.ItemKind, version: String?) async throws -> Data {
        let key = BookCoverStore.key(server: config.id.uuidString, path: path, version: version)
        if let known = coverStore?.cover(for: key) { return known }
        let size = try await source.size(of: path)
        let read: BookCovers.Reader = { [source] range in try await source.read(path, range: range) }
        let cover: Data?
        if kind == .pdf {
            cover = try await BookCovers.pdfCover(size: size, read: read)
        } else {
            cover = try await BookCovers.epubCover(try await RangedZip.open(size: size, read: read))
        }
        guard let cover else { throw MangaError.notFound }
        coverStore?.store(cover, for: key)
        return cover
    }

    /// The first page or, with `comicInfo`, ComicInfo.xml of a RAR or 7z
    /// archive. A small one is read whole; a bigger one through
    /// `ShareReader`, so only what libarchive looks at is fetched (a 7z's
    /// header at the end and its first pages, a RAR's start), up to
    /// `archiveReadLimit`. When a failed read or a damaged file keeps it
    /// from finding what was asked for, that error is thrown.
    func archiveStart(_ path: String, comicInfo: Bool) async throws -> (cover: Data?, comicInfo: Data?) {
        let size = try await source.size(of: path)
        let found: (cover: Data?, comicInfo: Data?, error: Error?)
        if size <= Self.archiveWholeReadLimit {
            found = LibArchive.coverAndComicInfo(try await source.read(path, range: nil),
                                                 cover: !comicInfo, comicInfo: comicInfo)
        } else {
            // Looking for ComicInfo.xml skips a RAR's other pages, so reading
            // ahead would only use up the limit. A solid 7z's are read anyway.
            let skipsPages = comicInfo && !["cb7", "7z"].contains((path as NSString).pathExtension.lowercased())
            let ahead = skipsPages ? ShareReader.blockSize : Self.archiveReadAhead
            let file = ShareReader(size: size, limit: Self.archiveReadLimit, minimumRead: ahead) { [source] range in
                try await source.read(path, range: range)
            }
            found = await ShareReader.blocking { LibArchive.coverAndComicInfo(file, comicInfo: comicInfo) }
        }
        if (comicInfo ? found.comicInfo : found.cover) == nil, let error = found.error { throw error }
        return (found.cover, found.comicInfo)
    }

    /// RAR and 7z files up to this size are read whole for their cover.
    static let archiveWholeReadLimit = 4 * 1024 * 1024
    /// The most read from a bigger one before giving up.
    static let archiveReadLimit = 64 * 1024 * 1024
    /// Reads for a big RAR's or 7z's cover are at least this long (libarchive
    /// reads in small pieces; each read is a request to the share).
    static let archiveReadAhead = 1024 * 1024

    func rangedZip(_ path: String) async throws -> RangedZip {
        let size = try await source.size(of: path)
        return try await RangedZip.open(size: size) { [source] range in try await source.read(path, range: range) }
    }

    /// A series' ComicInfo.xml: one in its folder, else the one in its
    /// first archive. Empty when there's none, `isDamaged` when it can't be
    /// made out. A read that fails or is cancelled throws and isn't kept.
    func metadata(for series: FolderSeries) async throws -> ComicInfo {
        if let known = await knownMetadata(of: series) { return known }
        let key = series.id.rawValue
        let version = series.version ?? ""
        let info = try await readMetadata(series)
        await state.setMetadata(info, key, version: version)
        await state.gotAnswer()
        await metadataStore?.set(info, server: config.id, series: key, version: version)
        return info
    }

    /// The same, when it was read before.
    func knownMetadata(of series: FolderSeries) async -> ComicInfo? {
        let key = series.id.rawValue
        let version = series.version ?? ""
        if let known = await state.metadata(key, version: version) { return known }
        guard let stored = await metadataStore?.info(server: config.id, series: key, version: version) else { return nil }
        await state.setMetadata(stored, key, version: version)
        return stored
    }

    func readMetadata(_ series: FolderSeries) async throws -> ComicInfo {
        var archivePath: String?
        if series.id.isFile {
            archivePath = FolderLayout.kind(of: series.entry) == .archive ? series.id.path : nil
        } else {
            let entries = FolderLayout.visible(try await listing(series.id.path))
            if let xml = entries.first(where: { !$0.isDirectory && $0.name.caseInsensitiveCompare("ComicInfo.xml") == .orderedSame }) {
                return ComicInfo.parse(try await source.read(xml.path, range: nil)) ?? .damaged
            }
            let first = try await chapters(of: series).first.flatMap { FolderItemID($0.id) }
            if let first, first.isFile,
               FolderLayout.kind(of: FolderEntry(name: FolderPath.name(first.path), path: first.path, isDirectory: false)) == .archive {
                archivePath = first.path
            }
        }
        guard let archivePath else { return ComicInfo() }
        do {
            let zip = try await rangedZip(archivePath)
            guard let entry = zip.entry(named: "ComicInfo.xml") else { return ComicInfo() }
            return ComicInfo.parse(try await zip.extract(entry)) ?? .damaged
        } catch is ZipArchive.ZipError {
            // CBR/RAR or CB7, or a ZIP only libarchive can read.
        }
        do {
            guard let xml = try await archiveStart(archivePath, comicInfo: true).comicInfo else { return ComicInfo() }
            return ComicInfo.parse(xml) ?? .damaged
        } catch ZipArchive.ZipError.tooLong {
            return .pastReadLimit
        } catch is ZipArchive.ZipError {
            return .damaged
        }
    }

    /// Metadata of many series, a few at a time, by series id. A series
    /// that can't be read is left out and tried again next time. After
    /// `concurrency` reads in a row without an answer the unread ones are
    /// left out too: nobody should wait for every series to time out. One
    /// that kept the check waiting (`slowRead`) is tried again after
    /// `FolderState.silentLifetime`. A cancelled task or a share that no
    /// longer lists its root fails the call. The root is listed at most
    /// every `answerLifetime` and once at the end, however many series fail.
    func allMetadata(_ list: [FolderSeries]) async throws -> [String: ComicInfo] {
        let infos: [ComicInfo?]
        // Counted from zero each time, so the next check tries again.
        await state.gotAnswer()
        do {
            infos = try await concurrentMap(list) { [self] series -> ComicInfo? in
                try Task.checkCancellation()
                if let known = await knownMetadata(of: series) { return known }
                guard await state.mayRead(series.id.rawValue) else { return nil }
                // Not cancelled with the check: one that's cut short, as the
                // Top Shelf's is, still learns which file doesn't answer.
                return try await Task { () -> ComicInfo? in
                    let start = SuspendingClock.now
                    do { return try await metadata(for: series) } catch {
                        let waited = start.duration(to: .now) >= slowRead
                        _ = try await listing("", maxAge: Self.answerLifetime)
                        if Self.isUnanswered(error) { await state.gotNoAnswer(from: series.id.rawValue, waited: waited) }
                        return nil
                    }
                }.value
            }
            if infos.contains(nil) { _ = try await listing("", maxAge: 0) }
        } catch {
            // What was read so far is kept, so the next try starts there.
            await metadataStore?.save()
            throw error
        }
        await metadataStore?.save()
        return Dictionary(zip(list, infos).compactMap { series, info in info.map { (series.id.rawValue, $0) } },
                          uniquingKeysWith: { a, _ in a })
    }

    /// The read timed out or lost its connection, unlike an error the
    /// server answered with.
    static func isUnanswered(_ error: Error) -> Bool {
        if case .unreachable? = error as? MangaError { return true }
        return error is URLError || (error as? FolderError)?.isUnanswered == true
    }

    /// `transform` over `items`, `concurrency` at a time, results in order.
    func concurrentMap<T: Sendable, R: Sendable>(_ items: [T], _ transform: @escaping @Sendable (T) async throws -> R) async throws -> [R] {
        guard !items.isEmpty else { return [] }
        var results = [R?](repeating: nil, count: items.count)
        try await withThrowingTaskGroup(of: (Int, R).self) { group in
            var next = 0
            func add() {
                guard next < items.count else { return }
                let index = next, item = items[index]
                next += 1
                group.addTask { (index, try await transform(item)) }
            }
            for _ in 0..<Self.concurrency { add() }
            while let (index, result) = try await group.next() {
                results[index] = result
                add()
            }
        }
        return results.compactMap { $0 }
    }

    func downloadedBook(_ id: FolderItemID) async throws -> DownloadedBook {
        let parent = try await listing(FolderPath.parent(id.path))
        guard let entry = parent.first(where: { $0.path == id.path && !$0.isDirectory }) else { throw MangaError.notFound }
        let kind = FolderLayout.kind(of: entry)
        guard kind.isBook else { throw FolderError("This file's format can't be read here.") }
        var request = URLRequest(url: FolderURL.file(server: config.id, path: id.path,
                                                     version: FolderURL.version(size: entry.size, modified: entry.modified)))
        request.timeoutInterval = 300
        return DownloadedBook(request: request, kind: kind.contentKind, archives: archives, transport: transport)
    }
}

extension FolderLibraryClient {
    public func bookManifest(for chapter: Chapter) async throws -> BookManifest {
        guard let id = FolderItemID(chapter.id), id.isFile else { throw MangaError.notFound }
        return try await downloadedBook(id).manifest(title: chapter.title)
    }

    public func bookSection(_ index: Int, of chapter: Chapter) async throws -> BookSection {
        guard let id = FolderItemID(chapter.id), id.isFile else { throw MangaError.notFound }
        return try await downloadedBook(id).section(index)
    }

    public func bookDocument(_ index: Int, of chapter: Chapter) async throws -> BookDocument? {
        guard let id = FolderItemID(chapter.id), id.isFile else { throw MangaError.notFound }
        return try await downloadedBook(id).document(index)
    }
}

/// A series: a folder in a library, or a book file lying in one.
struct FolderSeries: Hashable, Sendable {
    var entry: FolderEntry
    var categoryID: String

    var id: FolderItemID { FolderItemID(path: entry.path, isFile: !entry.isDirectory) }
    var title: String { entry.baseName }
    var modified: Date? { entry.modified }
    /// Changes when the folder or file does.
    var version: String? { FolderURL.version(size: entry.isDirectory ? nil : entry.size, modified: entry.modified) }
}

/// The share's top level: library folders, series folders, loose books.
struct FolderRootLayout: Sendable {
    var libraries: [FolderEntry] = []
    var rootSeries: [FolderEntry] = []
    var looseBooks: [FolderEntry] = []
    /// Folders this login may not open.
    var refused: [FolderEntry] = []

    var hasRootSeries: Bool { !rootSeries.isEmpty || !looseBooks.isEmpty }
    /// The top level's own series.
    var series: [FolderSeries] {
        (rootSeries + looseBooks).map { FolderSeries(entry: $0, categoryID: folderRootCategoryID) }
    }
}

/// Per-client caches: listings and metadata.
actor FolderState {
    private var listings: [String: ([FolderEntry], Date)] = [:]
    private var running: [String: Task<[FolderEntry], Error>] = [:]
    private var metadata: [String: (String, ComicInfo)] = [:]
    private var root: ([FolderEntry], FolderRootLayout)?
    /// Series in a row whose read got no answer.
    private var unanswered = 0
    /// When a series' read took long and got no answer.
    private var silent: [String: Date] = [:]
    /// Longer than the checks are apart (up to 10 minutes for the Top
    /// Shelf), so they don't all wait for the same files.
    static let silentLifetime: TimeInterval = 3600

    func mayRead(_ series: String) -> Bool {
        guard unanswered < FolderLibraryClient.concurrency else { return false }
        return silent[series].map { -$0.timeIntervalSinceNow > Self.silentLifetime } ?? true
    }

    func gotAnswer() { unanswered = 0 }
    func gotNoAnswer(from series: String, waited: Bool) {
        unanswered += 1
        if waited { silent[series] = Date() }
    }

    /// The root's layout, while the root listing is the one it came from.
    func rootLayout(for listing: [FolderEntry]) -> FolderRootLayout? {
        guard let (entries, layout) = root, entries == listing else { return nil }
        return layout
    }

    func setRootLayout(_ layout: FolderRootLayout, for listing: [FolderEntry]) {
        root = (listing, layout)
    }

    func listing(_ path: String, maxAge: TimeInterval) -> [FolderEntry]? {
        guard let (entries, date) = listings[path], Date().timeIntervalSince(date) < maxAge else { return nil }
        return entries
    }

    /// Lists a folder once even when several screens ask at the same time.
    func loading(_ path: String, _ load: @escaping @Sendable () async throws -> [FolderEntry]) async throws -> [FolderEntry] {
        if let task = running[path] { return try await task.value }
        let task = Task { try await load() }
        running[path] = task
        defer { running[path] = nil }
        let entries = try await task.value
        listings[path] = (entries, Date())
        return entries
    }

    func metadata(_ key: String, version: String) -> ComicInfo? {
        guard let (v, info) = metadata[key], v == version else { return nil }
        return info
    }

    func setMetadata(_ info: ComicInfo, _ key: String, version: String) {
        metadata[key] = (version, info)
    }
}

/// ComicInfo read from folder servers, kept in Caches so content filters
/// don't read every archive again on each launch. Entries are dropped
/// when their folder's version changes. Damaged ones aren't written, so a
/// repaired file is picked up at the next launch, unless reading them again
/// would mean reading up to the limit.
public actor FolderMetadataStore {
    public static let shared = FolderMetadataStore()

    struct Stored: Codable {
        var version: String
        var info: ComicInfo
    }

    let directory: URL
    private var loaded: [UUID: [String: Stored]] = [:]
    private var dirty = Set<UUID>()
    /// Servers removed since launch: a read that ends after its server is gone
    /// must not bring the file back. (Books added back is kept again at the
    /// next launch.)
    private var forgotten = Set<UUID>()
    /// Entries set since the last save, and how many start one: a scan
    /// that's cut short goes on from there.
    private var unsaved = 0
    private static let saveInterval = 50

    public init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("FolderMetadata", isDirectory: true)
    }

    func file(_ server: UUID) -> URL { directory.appendingPathComponent(server.uuidString + ".json") }

    private func entries(_ server: UUID) -> [String: Stored] {
        if let known = loaded[server] { return known }
        let data = FileManager.default.contents(atPath: file(server).path) ?? Data()
        let decoded = (try? JSONDecoder().decode([String: Stored].self, from: data)) ?? [:]
        loaded[server] = decoded
        return decoded
    }

    func info(server: UUID, series: String, version: String) -> ComicInfo? {
        guard let stored = entries(server)[series], stored.version == version else { return nil }
        return stored.info
    }

    func set(_ info: ComicInfo, server: UUID, series: String, version: String) {
        guard !forgotten.contains(server) else { return }
        var all = entries(server)
        all[series] = Stored(version: version, info: info)
        loaded[server] = all
        dirty.insert(server)
        unsaved += 1
        if unsaved >= Self.saveInterval { save() }
    }

    /// A server was removed: what was read from it goes.
    public func forget(_ server: UUID) {
        forgotten.insert(server)
        loaded[server] = nil
        dirty.remove(server)
        try? FileManager.default.removeItem(at: file(server))
    }

    /// Writes what changed since the last save.
    func save() {
        for server in dirty {
            guard let all = loaded[server]?.filter({ !$0.value.info.isDamaged || $0.value.info.reachedReadLimit }),
                  let data = try? JSONEncoder().encode(all) else { continue }
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? data.write(to: file(server), options: .atomic)
        }
        dirty.removeAll()
        unsaved = 0
    }
}
