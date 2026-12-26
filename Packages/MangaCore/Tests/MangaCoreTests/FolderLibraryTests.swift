import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// The Folder server type (`FolderLibraryClient`, `FolderLayout`,
/// `WebDAVSource`, `RangedZip`, `ComicInfo`). Every file is made here:
/// code-written stand-ins for pages, never real books.
final class FolderLibraryTests: XCTestCase {
    var root: URL!
    var cacheDir: URL!
    var archives: LocalArchiveCache!
    var metadata: FolderMetadataStore!
    var routes: FolderRoutes!
    var config: ServerConfig!

    override func setUpWithError() throws {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("folders-\(UUID().uuidString)")
        root = base.appendingPathComponent("share")
        cacheDir = base.appendingPathComponent("cache")
        archives = LocalArchiveCache(directory: cacheDir)
        metadata = FolderMetadataStore(directory: base.appendingPathComponent("meta"))
        routes = FolderRoutes()
        config = ServerConfig(kind: .folder, name: "My NAS", baseURL: root)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }

    func write(_ path: String, _ data: Data) throws {
        let url = root.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    func write(_ path: String, text: String) throws { try write(path, Data(text.utf8)) }

    static let comicInfo = """
    <?xml version="1.0"?>
    <ComicInfo xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
      <Series>Alpha</Series><Number>1</Number>
      <Summary>A lighthouse keeper's notes.</Summary>
      <Writer>Test Writer</Writer><Penciller>Test Artist</Penciller>
      <Genre>Action, Comedy</Genre><Tags>Sea</Tags>
      <AgeRating>Teen</AgeRating><Manga>YesAndRightToLeft</Manga>
      <Pages><Page Image="0" Type="FrontCover"/></Pages>
    </ComicInfo>
    """

    /// share/
    ///   Manga/ Alpha/ (cover.jpg, Vol 1/2/10.cbz), Beta/ (Chapter 1/, Chapter 2/), Loose Book.pdf, @eaDir/
    ///   Comics/ Gamma/ Gamma 01.cbz
    ///   Root Series/ page1.jpg page2.jpg
    ///   .hidden/
    func makeTree() throws {
        try write("Manga/Alpha/cover.jpg", text: "alpha cover")
        try write("Manga/Alpha/Vol 1.cbz", DownloadedBookTests.storedZip([
            ("ComicInfo.xml", Self.comicInfo), ("001.jpg", "alpha 1-1"), ("002.jpg", "alpha 1-2"),
        ]))
        try write("Manga/Alpha/Vol 2.cbz", DownloadedBookTests.storedZip([("001.jpg", "alpha 2-1")]))
        try write("Manga/Alpha/Vol 10.cbz", DownloadedBookTests.storedZip([("001.jpg", "alpha 10-1")]))
        try write("Manga/Beta/Chapter 1/001.jpg", text: "beta 1-1")
        try write("Manga/Beta/Chapter 1/002.jpg", text: "beta 1-2")
        try write("Manga/Beta/Chapter 2/001.jpg", text: "beta 2-1")
        try write("Manga/Loose Book.pdf", text: "%PDF-1.4 stand-in")
        try write("Manga/@eaDir/Thumb.jpg", text: "nas thumbnail")
        try write("Comics/Gamma/Gamma 01.cbz", DownloadedBookTests.storedZip([
            ("Gamma/__MACOSX/._x.jpg", "fork"), ("Gamma/p02.jpg", "gamma 2"), ("Gamma/p01.jpg", "gamma 1"),
        ]))
        try write("Root Series/page1.jpg", text: "root 1")
        try write("Root Series/page2.jpg", text: "root 2")
        try write(".hidden/secret.cbz", DownloadedBookTests.storedZip([("1.jpg", "x")]))
    }

    func client(scope: Set<String>? = nil) -> FolderLibraryClient {
        FolderLibraryClient(config: config, source: LocalFolderSource(root: root), categoryScope: scope,
                                   archives: archives, metadataStore: metadata,
                                   coverStore: BookCoverStore(directory: cacheDir.appendingPathComponent("covers"), limit: 1 << 20),
                                   routes: routes)
    }

    /// The test tree read like a share: requests on the paths set with
    /// `fail` get that error, and a cancelled task's requests fail, as
    /// URLSession's do.
    final class FaultyShare: FolderSource, @unchecked Sendable {
        private let inner: LocalFolderSource
        private let lock = NSLock()
        private var errors: [String: Error] = [:]
        private var paths: [String] = []
        /// How long a request takes before it fails.
        private var delays: [String: Duration] = [:]

        init(_ root: URL) { inner = LocalFolderSource(root: root) }

        /// Paths asked for so far.
        var asked: [String] { lock.withLock { paths } }
        func fail(_ path: String, with error: Error?, after delay: Duration? = nil) {
            lock.withLock { errors[path] = error; delays[path] = delay }
        }

        private func ask(_ path: String) async throws {
            try Task.checkCancellation()
            let (error, delay) = lock.withLock { paths.append(path); return (errors[path], delays[path]) }
            if let delay { try await Task.sleep(for: delay) }
            if let error { throw error }
        }
        func list(_ path: String) async throws -> [FolderEntry] {
            try await ask(path)
            return try await inner.list(path)
        }
        func size(of path: String) async throws -> Int {
            try await ask(path)
            return try await inner.size(of: path)
        }
        func read(_ path: String, range: Range<Int>?) async throws -> Data {
            try await ask(path)
            return try await inner.read(path, range: range)
        }
    }

    func client(_ source: FolderSource, slowRead: Duration = .seconds(5)) -> FolderLibraryClient {
        FolderLibraryClient(config: config, source: source, archives: archives, metadataStore: metadata,
                            coverStore: nil, routes: routes, slowRead: slowRead)
    }

    func titles(_ c: FolderLibraryClient, _ category: String) async throws -> [String] {
        let cat = try await c.categories().first { $0.id == category }
        return try await c.series(in: XCTUnwrap(cat), page: 1, pageSize: 50).items.map(\.title)
    }

    // MARK: Layout

    func testLibrariesSeriesAndChapters() async throws {
        try makeTree()
        let c = client()
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["Comics", "Manga", "Other"])
        XCTAssertEqual(categories.map(\.id), ["Comics", "Manga", "/"])

        let manga = try await titles(c, "Manga")
        XCTAssertEqual(manga, ["Alpha", "Beta", "Loose Book"], "NAS folders are skipped")
        let rootSeries = try await titles(c, "/")
        XCTAssertEqual(rootSeries, ["Root Series"], "hidden folders are skipped")

        let alpha = try await c.seriesDetail("d:Manga/Alpha")
        XCTAssertEqual(alpha.chapters.map(\.title), ["Volume 1", "Volume 2", "Volume 10"], "natural order, cover isn't a chapter")
        XCTAssertEqual(alpha.chapters.map(\.id), ["f:Manga/Alpha/Vol 1.cbz", "f:Manga/Alpha/Vol 2.cbz", "f:Manga/Alpha/Vol 10.cbz"])
        XCTAssertEqual(alpha.summary.libraryID, "Manga")
        XCTAssertEqual(alpha.synopsis, "A lighthouse keeper's notes.")
        XCTAssertEqual(alpha.authors, ["Test Writer", "Test Artist"])
        XCTAssertEqual(alpha.genres, ["Action", "Comedy", "Sea"])

        let beta = try await c.seriesDetail("d:Manga/Beta")
        XCTAssertEqual(beta.chapters.map(\.title), ["Chapter 1", "Chapter 2"])
        XCTAssertEqual(beta.chapters.map(\.format), [.images, .images])

        let loose = try await c.seriesDetail("f:Manga/Loose Book.pdf")
        XCTAssertEqual(loose.chapters.count, 1)
        XCTAssertEqual(loose.chapters.first?.format, .pdf)
        XCTAssertEqual(loose.summary.format, .pdf)

        let rootOne = try await c.seriesDetail("d:Root Series")
        XCTAssertEqual(rootOne.chapters.map(\.id), ["d:Root Series"], "pictures in the series folder are one chapter")
        XCTAssertEqual(rootOne.summary.libraryID, "/")
    }

    func testRootThatHoldsSeriesIsOneLibraryNamedAfterTheServer() async throws {
        try write("One/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Two/b.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        let c = client()
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["My NAS"])
        let all = try await titles(c, "/")
        XCTAssertEqual(all, ["One", "Two"])
    }

    func testVolumeFoldersOfArchivesFlattenIntoChapters() async throws {
        try write("Lib/Delta/Vol 2/Ch 3.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Lib/Delta/Vol 1/Ch 2.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Lib/Delta/Vol 1/Ch 1.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        let detail = try await client().seriesDetail("d:Lib/Delta")
        XCTAssertEqual(detail.chapters.map(\.title), ["Volume 1 · Chapter 1", "Volume 1 · Chapter 2", "Volume 2 · Chapter 3"])
        XCTAssertEqual(detail.chapters.map(\.number), [1, 2, 3])
    }

    /// A library whose first series holds only pictures is still a library, not one series.
    func testLibraryWhoseFirstSeriesIsPicturesStaysALibrary() async throws {
        try write("Manga/Aaa/001.jpg", text: "p")
        try write("Manga/Aaa/002.jpg", text: "p")
        try write("Manga/Bbb/Bbb 01.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Manga/Ccc/Ch 1/001.jpg", text: "p")
        let c = client()
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["Manga"])
        let series = try await titles(c, "Manga")
        XCTAssertEqual(series, ["Aaa", "Bbb", "Ccc"])
        let ccc = try await c.seriesDetail("d:Manga/Ccc")
        XCTAssertEqual(ccc.chapters.map(\.title), ["Chapter 1"])
    }

    /// Volume folders inside a top-level series folder become chapters of one series, not separate series.
    func testTopLevelSeriesSplitIntoVolumeFoldersIsOneSeries() async throws {
        try write("Delta/Vol 01/Ch 001.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Delta/Vol 01/Ch 002.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Delta/Vol 02/Ch 003.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Epsilon/Ch 1.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        let c = client()
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["My NAS"])
        let series = try await titles(c, "/")
        XCTAssertEqual(series, ["Delta", "Epsilon"])
        let delta = try await c.seriesDetail("d:Delta")
        XCTAssertEqual(delta.chapters.map(\.title), ["Volume 1 · Chapter 1", "Volume 1 · Chapter 2", "Volume 2 · Chapter 3"])
    }

    /// Volume chapters come first, then loose chapters, then specials, all in one numbered order.
    func testVolumesThenLooseChaptersThenSpecials() async throws {
        try write("Lib/Zeta/Vol 1/Chapter 1/001.jpg", text: "p")
        try write("Lib/Zeta/Vol 1/Chapter 2/001.jpg", text: "p")
        try write("Lib/Zeta/Vol 2/Ch 3.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Lib/Zeta/Ch 4.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        try write("Lib/Zeta/Chapter 5/001.jpg", text: "p")
        try write("Lib/Zeta/Specials/SP/001.jpg", text: "p")
        let zeta = try await client().seriesDetail("d:Lib/Zeta")
        XCTAssertEqual(zeta.chapters.map(\.title), ["Volume 1 · Chapter 1", "Volume 1 · Chapter 2", "Volume 2 · Chapter 3", "Chapter 4", "Chapter 5", "Specials · SP"])
        XCTAssertEqual(zeta.chapters.map(\.number), [1, 2, 3, 4, 5, 6])
        XCTAssertEqual(zeta.chapters.map(\.id).first, "d:Lib/Zeta/Vol 1/Chapter 1")
    }

    /// Downloader notes and manifests are not chapters, and extra pages sort after the chapter's own pages.
    func testDownloaderNotesAreNotChaptersAndExtraPagesComeLast() async throws {
        try write("Downloads/Haru/01화/001.jpg", text: "1")
        try write("Downloads/Haru/01화/002.jpg", text: "2")
        try write("Downloads/Haru/01화/source.txt", text: "url")
        try write("Downloads/Haru/01화/mdownloader-manifest.json", text: "{}")
        try write("Downloads/Haru/01화/Extra/e1.jpg", text: "e")
        try write("Downloads/Haru/02화/001.jpg", text: "1")
        try write("Downloads/Haru/02화/external_links.txt", text: "x")
        try write("Downloads/Haru/notes.txt", text: "n")
        try write("Single/General/001.jpg", text: "1")
        try write("Single/General/source.txt", text: "u")
        let c = client()
        let haru = try await c.seriesDetail("d:Downloads/Haru")
        XCTAssertEqual(haru.chapters.map(\.title), ["01화", "02화"])
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["Downloads", "Other"])
        let loose = try await titles(c, "/")
        XCTAssertEqual(loose, ["Single"])
        let pages = try await c.pages(for: XCTUnwrap(haru.chapters.first))
        XCTAssertEqual(pages.map { $0.url.lastPathComponent }, ["001.jpg", "002.jpg", "e1.jpg"])
    }

    func testCategoryScopeLimitsLibrariesAndSearch() async throws {
        try makeTree()
        let c = client(scope: ["Manga"])
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.id), ["Manga"])
        let found = try await c.search("GAMMA")
        XCTAssertEqual(found.map(\.title), [], "Comics isn't imported")
        let alpha = try await c.search("alp")
        XCTAssertEqual(alpha.map(\.title), ["Alpha"])
    }

    // MARK: Pages and covers

    func testImageFolderPagesAreFileURLs() async throws {
        try makeTree()
        let c = client()
        let chapter = try await c.seriesDetail("d:Manga/Beta").chapters[0]
        let pages = try await c.pages(for: chapter)
        XCTAssertEqual(pages.count, 2)
        XCTAssertTrue(pages[0].url.isFileURL)
        XCTAssertEqual(FileManager.default.contents(atPath: pages[1].url.path), Data("beta 1-2".utf8))
    }

    func testArchivePagesUnpackFromTheShare() async throws {
        try makeTree()
        let c = client()
        let chapter = try await c.seriesDetail("d:Manga/Alpha").chapters[0]
        let pages = try await c.pages(for: chapter)
        XCTAssertEqual(pages.count, 2, "ComicInfo.xml isn't a page")
        XCTAssertEqual(FileManager.default.contents(atPath: pages[0].url.path), Data("alpha 1-1".utf8))
    }

    /// A share whose books say they're 700 MB and can't be read into
    /// memory whole: opening one has to go through `download`.
    struct HugeBookSource: FolderSource {
        let inner: LocalFolderSource
        let downloads = Counter()
        final class Counter: @unchecked Sendable {
            private let lock = NSLock()
            private var n = 0
            var value: Int { lock.lock(); defer { lock.unlock() }; return n }
            func add() { lock.lock(); n += 1; lock.unlock() }
        }
        func list(_ path: String) async throws -> [FolderEntry] { try await inner.list(path) }
        func read(_ path: String, range: Range<Int>?) async throws -> Data {
            if range == nil, path.hasSuffix(".cbz") { XCTFail("book read into memory: \(path)") }
            return try await inner.read(path, range: range)
        }
        func size(of path: String) async throws -> Int {
            path.hasSuffix(".cbz") ? 700 * 1024 * 1024 : try await inner.size(of: path)
        }
        func download(_ path: String, to file: URL) async throws {
            downloads.add()
            try await inner.download(path, to: file)
        }
    }

    func testBooksOpenThroughADownloadWithNoSizeCap() async throws {
        try makeTree()
        let source = HugeBookSource(inner: LocalFolderSource(root: root))
        let c = FolderLibraryClient(config: config, source: source, archives: archives, metadataStore: nil,
                                    coverStore: nil, routes: routes)
        let chapter = try await c.seriesDetail("d:Manga/Alpha").chapters[0]
        let pages = try await c.pages(for: chapter)
        XCTAssertEqual(pages.count, 2)
        XCTAssertEqual(FileManager.default.contents(atPath: pages[0].url.path), Data("alpha 1-1".utf8))
        XCTAssertEqual(source.downloads.value, 1)
    }

    func testLocalSourceDownloadCopiesTheFile() async throws {
        try makeTree()
        let file = cacheDir.appendingPathComponent("copy.cbz")
        try FileManager.default.createDirectory(at: cacheDir, withIntermediateDirectories: true)
        try await LocalFolderSource(root: root).download("Manga/Alpha/Vol 2.cbz", to: file)
        XCTAssertEqual(FileManager.default.contents(atPath: file.path),
                       FileManager.default.contents(atPath: root.appendingPathComponent("Manga/Alpha/Vol 2.cbz").path))
        do {
            try await LocalFolderSource(root: root).download("Manga/Nope.cbz", to: file)
            XCTFail("missing file downloaded")
        } catch { XCTAssertEqual(error as? MangaError, .notFound) }
    }

    func testCoversFromCoverFileOrFirstPage() async throws {
        try makeTree()
        let c = client()
        let page = try await c.series(in: MangaCategory(id: "Manga", name: "Manga"), page: 1, pageSize: 10)
        let alphaCover = try XCTUnwrap(page.items.first { $0.title == "Alpha" }?.coverURL)
        XCTAssertEqual(alphaCover.scheme, FolderURL.scheme)
        let (data, response) = try await routes.respond(to: URLRequest(url: alphaCover))
        XCTAssertEqual(response.statusCode, 200)
        XCTAssertEqual(data, Data("alpha cover".utf8))

        let gamma = try await c.series(in: MangaCategory(id: "Comics", name: "Comics"), page: 1, pageSize: 10).items[0]
        let (gammaData, _) = try await routes.respond(to: URLRequest(url: try XCTUnwrap(gamma.coverURL)))
        XCTAssertEqual(gammaData, Data("gamma 1".utf8), "first page in natural order, resource forks skipped")

        let beta = page.items.first { $0.title == "Beta" }!
        let (betaData, _) = try await routes.respond(to: URLRequest(url: beta.coverURL!))
        XCTAssertEqual(betaData, Data("beta 1-1".utf8))

        let loose = page.items.first { $0.title == "Loose Book" }!
        let (_, pdfResponse) = try await routes.respond(to: URLRequest(url: loose.coverURL!))
        XCTAssertEqual(pdfResponse.statusCode, 404, "a damaged PDF has no cover: the poster shows its placeholder")
    }

    /// A chapter's grid tile: its first page through a `/chapter` address
    /// that parses back to the chapter, from a picture folder or a book.
    func testChapterCoversAreFirstPages() async throws {
        try makeTree()
        let c = client()
        let beta = try await c.seriesDetail("d:Manga/Beta")
        let second = try XCTUnwrap(beta.chapters.first { $0.title.contains("2") })
        let found = await c.chapterCoverURL(for: second)
        let url = try XCTUnwrap(found)
        guard case .chapterCover(let id, _)? = FolderURL.parse(url)?.target else { return XCTFail("\(url)") }
        XCTAssertEqual(id, second.id)
        let (data, _) = try await routes.respond(to: URLRequest(url: url))
        XCTAssertEqual(data, Data("beta 2-1".utf8))

        let alpha = try await c.seriesDetail("d:Manga/Alpha")
        let book = try XCTUnwrap(alpha.chapters.first)
        let bookURL = await c.chapterCoverURL(for: book)
        let (bookData, _) = try await routes.respond(to: URLRequest(url: try XCTUnwrap(bookURL)))
        XCTAssertEqual(bookData, Data("alpha 1-1".utf8), "a book's first page, read in ranges")
    }

    func testUnknownServerIs404() async throws {
        let url = FolderURL.file(server: UUID(), path: "a.jpg", version: nil)
        let (_, response) = try await routes.respond(to: URLRequest(url: url))
        XCTAssertEqual(response.statusCode, 404)
    }

    /// A read that fails keeps its reason; a missing file is still a 404
    /// and a refused login a 401.
    func testAFailedPictureReadKeepsItsReason() async throws {
        try makeTree()
        let share = FaultyShare(root)
        let c = client(share) // Answers the requests while it's kept.
        let page = "Manga/Beta/Chapter 1/001.jpg"
        let request = URLRequest(url: FolderURL.file(server: config.id, path: page, version: nil))
        for error in [URLError(.timedOut), MangaError.http(status: 503, body: ""), FolderError("Lost", isUnanswered: true)] as [Error] {
            share.fail(page, with: error)
            do {
                let (_, response) = try await routes.respond(to: request)
                XCTFail("answered \(response.statusCode)")
            } catch let thrown { XCTAssertTrue(RetryPolicy.isRetryable(thrown), "\(thrown)") }
        }
        for (error, status) in [(.unauthorized, 401), (.notFound, 404)] as [(MangaError, Int)] {
            share.fail(page, with: error)
            let (_, response) = try await routes.respond(to: request)
            XCTAssertEqual(response.statusCode, status)
        }
        _ = c
    }

    // MARK: Content filters

    func testComicInfoGenresAndAgeRatingDriveFilters() async throws {
        try makeTree()
        let c = client()
        let facets = try await c.contentFacets()
        XCTAssertEqual(facets.genres, ["Action", "Comedy"])
        XCTAssertEqual(facets.tags, ["Sea"])
        XCTAssertTrue(facets.supportsAgeRating)

        let byGenre = try await c.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["action"]))
        XCTAssertEqual(byGenre, ["d:Manga/Alpha"])

        let kids = try await c.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .everyone))
        XCTAssertEqual(kids, ["d:Manga/Alpha"], "untagged series are unrated and stay unless Hide Unrated is on")

        let strict = try await c.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .everyone, hideUnrated: true))
        XCTAssertTrue(strict.isSuperset(of: ["d:Manga/Alpha", "d:Manga/Beta", "f:Manga/Loose Book.pdf", "d:Comics/Gamma", "d:Root Series"]))
    }

    func testMetadataIsKeptBetweenClients() async throws {
        try makeTree()
        let first = client()
        _ = try await first.contentFacets()
        let alpha = try await first.findSeries(XCTUnwrap(FolderItemID("d:Manga/Alpha")))
        let stored = await metadata.info(server: config.id, series: "d:Manga/Alpha", version: alpha.version ?? "")
        XCTAssertEqual(stored?.genres, ["Action", "Comedy"])
        let other = await metadata.info(server: config.id, series: "d:Manga/Alpha", version: "changed")
        XCTAssertNil(other, "a changed folder is read again")
        // Saved to disk: a new store reads it back.
        let reopened = FolderMetadataStore(directory: root.deletingLastPathComponent().appendingPathComponent("meta"))
        let again = await reopened.info(server: config.id, series: "d:Manga/Alpha", version: alpha.version ?? "")
        XCTAssertEqual(again?.ageRating, .teen)
    }

    static let hidesAction = ContentFilter(hiddenGenres: ["action"])

    /// A read that fails isn't "no ComicInfo": the series is hidden while
    /// a filter is on, and read again at the next check.
    func testAFailedInfoReadHidesTheSeriesUntilItIsRead() async throws {
        try makeTree()
        let share = FaultyShare(root)
        let c = client(share)
        // The last two are what two addresses and SMB give.
        for error in [URLError(.networkConnectionLost), URLError(.cannotConnectToHost),
                      MangaError.unreachable(server: "NAS", addresses: 2), FolderError("Lost", isUnanswered: true)] as [Error] {
            share.fail("Manga/Alpha/Vol 1.cbz", with: error)
            let unread = try await c.hiddenSeriesIDs(for: Self.hidesAction)
            XCTAssertEqual(unread, ["d:Manga/Alpha"], "hidden while unknown; the others show")
        }

        share.fail("Manga/Alpha/Vol 1.cbz", with: nil)
        let read = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(read, ["d:Manga/Alpha"], "its real genre")
        let allowed = try await c.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["horror"]))
        XCTAssertEqual(allowed, [], "known now, and not limited")
        let later = try await client(share).hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(later, ["d:Manga/Alpha"], "nothing wrong was saved")
    }

    /// A cancelled check fails and keeps nothing it didn't read.
    func testACancelledCheckKeepsNoWrongInfo() async throws {
        try makeTree()
        let c = client(FaultyShare(root))
        let check = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await c.hiddenSeriesIDs(for: Self.hidesAction)
        }
        if case .success(let ids) = await check.result { XCTFail("a cancelled check answered \(ids)") }
        let hidden = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, ["d:Manga/Alpha"])
        let allowed = try await c.hiddenSeriesIDs(for: ContentFilter(hiddenGenres: ["horror"]))
        XCTAssertEqual(allowed, [], "and nothing counts as damaged")
    }

    /// The share stops answering: the check fails, rather than answering
    /// without the series it couldn't read.
    func testALostConnectionFailsTheCheck() async throws {
        try makeTree()
        let share = FaultyShare(root)
        let c = client(share)
        _ = try await c.categories()
        share.fail("", with: URLError(.timedOut))
        share.fail("Manga/Alpha/Vol 1.cbz", with: URLError(.timedOut))
        do {
            let ids = try await c.hiddenSeriesIDs(for: Self.hidesAction)
            XCTFail("answered \(ids)")
        } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }
    }

    /// Whether the share still answers is asked once for many failed reads,
    /// not once for each.
    func testManyFailedReadsListTheRootOnceMore() async throws {
        let share = FaultyShare(root)
        for n in 1...30 {
            try write("Manga/Series \(n)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
            share.fail("Manga/Series \(n)/a.cbz", with: MangaError.unauthorized)
        }
        let hidden = try await client(share).hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden.count, 30)
        XCTAssertEqual(share.asked.filter { $0 == "" }.count, 2, "the layout, then one check")
    }

    /// Damaged files hide only their own series, only from profiles with
    /// limits, and aren't read again for every check.
    func testDamagedFilesHideOnlyTheirSeries() async throws {
        try makeTree()
        try write("Manga/Cut/Cut 1.cbz", text: "an archive cut off while it was copied")
        // The age rating comes after the bare "&", so it's never reached.
        try write("Manga/Salt/ComicInfo.xml", text: """
        <ComicInfo><Series>Salt</Series><Summary>Salt & pepper</Summary><AgeRating>Adults Only 18+</AgeRating></ComicInfo>
        """)
        try write("Manga/Salt/Salt 1.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        // The directory lists ComicInfo.xml, but its data is overwritten.
        var torn = DownloadedBookTests.storedZip([("ComicInfo.xml", Self.comicInfo), ("1.jpg", "1")])
        torn.replaceSubrange(0..<4, with: Data(count: 4))
        try write("Manga/Torn/Torn 1.cbz", torn)

        let share = FaultyShare(root)
        let c = client(share)
        let damaged: Set = ["d:Manga/Cut", "d:Manga/Salt", "d:Manga/Torn"]
        let hidden = try await c.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(hidden, damaged, "Alpha is Teen, and series without ComicInfo stay")
        let facets = try await c.contentFacets()
        XCTAssertEqual(facets.genres, ["Action", "Comedy"])
        _ = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(share.asked.filter { $0 == "Manga/Salt/ComicInfo.xml" }.count, 1, "read once")
        let noLimits = try await c.hiddenSeriesIDs(for: ContentFilter())
        XCTAssertEqual(noLimits, [])
        let listed = try await titles(c, "Manga")
        XCTAssertEqual(listed, ["Alpha", "Beta", "Cut", "Loose Book", "Salt", "Torn"])

        let nextClient = try await client(share).hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(nextClient, damaged)
        XCTAssertEqual(share.asked.filter { $0 == "Manga/Salt/ComicInfo.xml" }.count, 1, "once a launch")

        // Replaced by a good copy.
        try write("Manga/Cut/Cut 1.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        metadata = FolderMetadataStore(directory: root.deletingLastPathComponent().appendingPathComponent("meta"))
        let nextLaunch = try await client(share).hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(nextLaunch, damaged.subtracting(["d:Manga/Cut"]))
    }

    /// ComicInfo.xml after every page of a big CBR is found. One that isn't
    /// reached within the read limit hides the series from profiles with
    /// limits, and isn't looked for again until the file changes.
    func testComicInfoAtTheEndOfABigCBR() async throws {
        for name in ["Adults", "Long"] {
            let folder = root.appendingPathComponent("Manga/\(name)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let adults = name == "Adults"
            try LibArchiveTests.writeBigRAR(
                to: folder.appendingPathComponent("\(name) 1.cbr"), pages: adults ? 300 : 700, pageSize: 1_500_000,
                comicInfo: adults ? "<ComicInfo><Genre>Drama</Genre><AgeRating>Adults Only 18+</AgeRating></ComicInfo>" : nil)
        }
        let share = FaultyShare(root)
        let c = client(share)
        let hidden = try await c.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(hidden, ["d:Manga/Adults", "d:Manga/Long"])
        let facets = try await c.contentFacets()
        XCTAssertEqual(facets.genres, ["Drama"])
        let noLimits = try await c.hiddenSeriesIDs(for: ContentFilter())
        XCTAssertEqual(noLimits, [])

        metadata = FolderMetadataStore(directory: root.deletingLastPathComponent().appendingPathComponent("meta"))
        let relaunched = FaultyShare(root)
        let nextLaunch = try await client(relaunched).hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(nextLaunch, hidden)
        XCTAssertEqual(relaunched.asked.filter { $0.hasSuffix(".cbr") }, [])
    }

    /// A page that can't be unpacked doesn't keep ComicInfo.xml from being
    /// read, in a big archive or a small one.
    func testADamagedFirstPageDoesNotHideTheComic() async throws {
        for (name, pageSize) in [("Big", 1_500_000), ("Small", 1_000)] {
            let file = root.appendingPathComponent("Manga/\(name)/\(name) 1.cbr")
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try LibArchiveTests.writeBigRAR(to: file, pages: 5, pageSize: pageSize,
                                            comicInfo: "<ComicInfo><Genre>Drama</Genre><AgeRating>Everyone</AgeRating></ComicInfo>",
                                            damagedFirstPage: true)
        }
        let c = client(FaultyShare(root))
        let hidden = try await c.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(hidden, [])
        let facets = try await c.contentFacets()
        XCTAssertEqual(facets.genres, ["Drama"])
    }

    /// One series folder that can't be listed doesn't fail the server.
    func testAnUnreadableSeriesFolderHidesOnlyThatSeries() async throws {
        try makeTree()
        let share = FaultyShare(root)
        share.fail("Manga/Beta", with: MangaError.http(status: 500, body: ""))
        let c = client(share)
        let hidden = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, ["d:Manga/Alpha", "d:Manga/Beta"])
        let facets = try await c.contentFacets()
        XCTAssertEqual(facets.genres, ["Action", "Comedy"])
    }

    /// A top-level folder this login may not open is left out. One that
    /// fails for another reason isn't: its series couldn't be checked.
    func testATopLevelFolderThatMayNotBeOpenedIsLeftOut() async throws {
        try makeTree()
        let share = FaultyShare(root)
        share.fail("Comics", with: MangaError.unauthorized)
        let c = client(share)
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["Manga", "Other"])
        let hidden = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, ["d:Manga/Alpha", "d:Comics"], "the folder stands for what's in it")

        share.fail("Comics", with: URLError(.timedOut))
        do {
            _ = try await client(share).categories()
            XCTFail("a lost connection isn't a folder to leave out")
        } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }

        for folder in ["Comics", "Manga", "Root Series"] { share.fail(folder, with: MangaError.unauthorized) }
        do {
            _ = try await client(share).categories()
            XCTFail("a login that opens nothing isn't an empty share")
        } catch { XCTAssertEqual(error as? MangaError, .unauthorized) }
    }

    /// What's in a folder that can't be opened isn't known, so everything
    /// in it is hidden while a filter is on. Once it opens, it's listed and
    /// checked like the rest.
    func testAFolderThatCantBeOpenedStandsForEverythingInIt() async throws {
        try makeTree()
        try write("Comics/Gamma/ComicInfo.xml", text: "<ComicInfo><AgeRating>Adults Only 18+</AgeRating></ComicInfo>")
        let share = FaultyShare(root)
        let c = client(share), filter = ContentFilter(maxAgeRating: .teen, ageLimitLevel: .blurred)
        let limited = ContentFilteredServer(base: c, filter: ContentFilter(maxAgeRating: .teen))
        share.fail("Comics", with: MangaError.unauthorized)
        let gate = try await limited.gate()
        XCTAssertEqual(gate.level(of: "d:Comics/Gamma"), .hidden)
        XCTAssertEqual(gate.level(of: "f:Comics/Loose.cbz"), .hidden)
        XCTAssertEqual(gate.level(of: "d:Manga/Alpha"), .visible)
        let blurred = try await c.seriesGate(for: filter)
        XCTAssertEqual(blurred.level(of: "d:Comics/Gamma"), .blurred, "the strictest level in use")

        share.fail("Comics", with: nil)
        let categories = try await c.categories()
        XCTAssertEqual(categories.map(\.name), ["Comics", "Manga", "Other"], "nothing else changed on the share")
        let count = try await limited.seriesCount(in: XCTUnwrap(categories.first))
        XCTAssertEqual(count, 0, "counted before it was checked")
        do {
            _ = try await limited.seriesDetail("d:Comics/Gamma")
            XCTFail("opened before it was checked")
        } catch { XCTAssertEqual(error as? MangaError, .notFound) }
        do {
            _ = try await limited.chapterCount(seriesID: "d:Comics/Gamma")
            XCTFail("counted before it was checked")
        } catch { XCTAssertEqual(error as? MangaError, .notFound) }
        let checked = try await c.hiddenSeriesIDs(for: ContentFilter(maxAgeRating: .teen))
        XCTAssertEqual(checked, ["d:Comics/Gamma"], "its own rating")
    }

    /// The same for a folder that stops opening after the libraries loaded.
    func testALibraryThatStopsOpeningStandsForEverythingInIt() async throws {
        try makeTree()
        let share = FaultyShare(root)
        let c = client(share)
        let top = FolderLayout.visible(try await c.listing(""))
        var layout = FolderRootLayout()
        layout.libraries = top.filter { $0.name != "Root Series" }
        await c.state.setRootLayout(layout, for: top)
        share.fail("Comics", with: MangaError.unauthorized)
        let hidden = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, ["d:Manga/Alpha", "d:Comics"])
    }

    /// Home, Search and the genre list go on without a library that stops
    /// opening after the libraries loaded.
    func testALibraryThatStopsOpeningIsLeftOutOfHomeSearchAndGenres() async throws {
        try makeTree()
        let share = FaultyShare(root)
        func loaded() async throws -> FolderLibraryClient {
            let c = client(share)
            let top = FolderLayout.visible(try await c.listing(""))
            var layout = FolderRootLayout()
            layout.libraries = top.filter { $0.name != "Root Series" }
            await c.state.setRootLayout(layout, for: top)
            return c
        }
        share.fail("Comics", with: MangaError.unauthorized)
        let c = try await loaded()
        let updated = try await c.feed(.recentlyUpdated, limit: 10)
        XCTAssertEqual(Set(updated.map(\.title)), ["Alpha", "Beta", "Loose Book"])
        let found = try await c.search("a")
        XCTAssertEqual(Set(found.map(\.title)), ["Alpha", "Beta"])
        let facets = try await c.contentFacets()
        XCTAssertEqual(facets.genres, ["Action", "Comedy"])

        // A lost connection isn't a folder to leave out.
        share.fail("Comics", with: URLError(.timedOut))
        do {
            _ = try await loaded().search("a")
            XCTFail("answered without a library that may be there")
        } catch { XCTAssertEqual((error as? URLError)?.code, .timedOut) }

        // Nothing opens: that's the login, not an empty share.
        for folder in ["Comics", "Manga"] { share.fail(folder, with: MangaError.unauthorized) }
        do {
            _ = try await loaded().feed(.recentlyUpdated, limit: 10)
            XCTFail("a login that opens nothing isn't an empty share")
        } catch { XCTAssertEqual(error as? MangaError, .unauthorized) }
    }

    /// The share lists its root, but no file on it answers: after a few of
    /// them the rest stay hidden and unread, instead of each being waited for.
    func testFilesThatNeverAnswerStopTheCheck() async throws {
        let share = FaultyShare(root)
        for n in 1...60 {
            try write("Manga/Series \(n)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
            share.fail("Manga/Series \(n)/a.cbz", with: URLError(.timedOut))
        }
        let hidden = try await client(share).hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden.count, 60)
        XCTAssertLessThan(share.asked.filter { $0.hasSuffix("a.cbz") }.count, 20)
    }

    /// Files that never answer in one library don't take the genres of the
    /// next one off the list.
    func testGenresOfOtherLibrariesShowWhileFilesDoNotAnswer() async throws {
        let share = FaultyShare(root)
        for n in 1...12 {
            try write("Comics/Series \(n)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
            share.fail("Comics/Series \(n)/a.cbz", with: URLError(.timedOut))
        }
        for n in 1...3 {
            let info = "<ComicInfo><Genre>Drama</Genre></ComicInfo>"
            try write("Manga/Book \(n)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1"), ("ComicInfo.xml", info)]))
        }
        let facets = try await client(share).contentFacets()
        XCTAssertEqual(facets.genres, ["Drama"])
    }

    /// Files that never answer hide their own series, however many there
    /// are and however often the share is checked.
    func testFilesThatNeverAnswerHideOnlyTheirSeries() async throws {
        let share = FaultyShare(root)
        func add(_ n: Int) throws {
            try write("Manga/Series \(n)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        }
        for n in 1...3 { try add(n) }
        let before = try await client(share).hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(before, [])
        let silent = 4...11
        for n in silent {
            try add(n)
            share.fail("Manga/Series \(n)/a.cbz", with: URLError(.timedOut))
        }
        let client = client(share)
        for _ in 1...8 {
            let hidden = try await client.hiddenSeriesIDs(for: Self.hidesAction)
            XCTAssertEqual(hidden, Set(silent.map { "d:Manga/Series \($0)" }))
        }
        // What a server with two addresses gives.
        XCTAssertTrue(FolderLibraryClient.isUnanswered(MangaError.unreachable(server: "NAS", addresses: 2)))
    }

    /// Files that don't answer aren't tried first again, so the ones after
    /// them get read.
    func testFilesThatNeverAnswerDoNotKeepOthersFromBeingRead() async throws {
        let share = FaultyShare(root)
        for n in 10...40 {
            try write("Manga/Series \(n)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
            if n < 22 { share.fail("Manga/Series \(n)/a.cbz", with: URLError(.timedOut)) }
        }
        let c = client(share, slowRead: .zero)
        for _ in 1...2 { _ = try await c.hiddenSeriesIDs(for: Self.hidesAction) }
        let hidden = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, Set((10..<22).map { "d:Manga/Series \($0)" }))
        XCTAssertEqual(share.asked.filter { $0 == "Manga/Series 10/a.cbz" }.count, 1, "not waited for again")
    }

    /// The Top Shelf waits for a check only so long. The next one doesn't
    /// wait for the same file again.
    func testACheckThatIsCutShortStillLearnsWhichFileDoesNotAnswer() async throws {
        let share = FaultyShare(root)
        for name in ["Fine", "Silent"] {
            try write("Manga/\(name)/a.cbz", DownloadedBookTests.storedZip([("1.jpg", "1")]))
        }
        share.fail("Manga/Silent/a.cbz", with: URLError(.timedOut), after: .seconds(1))
        let c = client(share, slowRead: .milliseconds(500))
        let check = Task { try await c.hiddenSeriesIDs(for: Self.hidesAction) }
        while !share.asked.contains("Manga/Silent/a.cbz") { try await Task.sleep(for: .milliseconds(5)) }
        check.cancel()
        _ = await check.result
        let hidden = try await c.hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, ["d:Manga/Silent"])
        XCTAssertEqual(share.asked.filter { $0 == "Manga/Silent/a.cbz" }.count, 1)
    }

    /// A long scan saves as it reads, so one that's cut short goes on from
    /// there.
    func testInfoIsSavedDuringALongScan() async throws {
        for n in 1...60 { await metadata.set(ComicInfo(), server: config.id, series: "d:Manga/\(n)", version: "1") }
        let nextLaunch = FolderMetadataStore(directory: root.deletingLastPathComponent().appendingPathComponent("meta"))
        let first = await nextLaunch.info(server: config.id, series: "d:Manga/1", version: "1")
        XCTAssertEqual(first, ComicInfo())
    }

    func testAFolderOnThisDeviceWithoutPermissionIsLeftOut() async throws {
        try XCTSkipIf(getuid() == 0, "root can open anything")
        try makeTree()
        try write("Locked/a.jpg", text: "a")
        let locked = root.appendingPathComponent("Locked").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: locked)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
        let categories = try await client().categories()
        XCTAssertEqual(categories.map(\.name), ["Comics", "Manga", "Other"])
    }

    /// Saved info that doesn't say whether the file was damaged isn't used:
    /// the series are read again, once.
    func testSavedInfoWithoutTheDamagedMarkIsReadAgain() async throws {
        try makeTree()
        let alpha = try await client().findSeries(XCTUnwrap(FolderItemID("d:Manga/Alpha")))
        let folder = root.deletingLastPathComponent().appendingPathComponent("meta")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let saved = """
        {"d:Manga/Alpha":{"version":"\(alpha.version ?? "")","info":
        {"writers":[],"artists":[],"genres":[],"tags":[],"rightToLeft":false}}}
        """
        try Data(saved.utf8).write(to: folder.appendingPathComponent(config.id.uuidString + ".json"))
        let hidden = try await client().hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(hidden, ["d:Manga/Alpha"])

        metadata = FolderMetadataStore(directory: folder)
        let share = FaultyShare(root)
        let again = try await client(share).hiddenSeriesIDs(for: Self.hidesAction)
        XCTAssertEqual(again, ["d:Manga/Alpha"])
        XCTAssertFalse(share.asked.contains("Manga/Alpha/Vol 1.cbz"), "kept from the first time")
    }

    // MARK: Pieces

    func testComicInfoParsing() throws {
        let info = try XCTUnwrap(ComicInfo.parse(Data(Self.comicInfo.utf8)))
        XCTAssertEqual(info.series, "Alpha")
        XCTAssertEqual(info.genres, ["Action", "Comedy"])
        XCTAssertEqual(info.tags, ["Sea"])
        XCTAssertEqual(info.ageRating, .teen)
        XCTAssertTrue(info.rightToLeft)
        XCTAssertEqual(ComicInfo.ageRating("Adults Only 18+"), .adultsOnly)
        XCTAssertEqual(ComicInfo.ageRating("Mature 17+"), .mature17Plus)
        XCTAssertEqual(ComicInfo.ageRating("MA15+"), .mature15Plus)
        XCTAssertEqual(ComicInfo.ageRating("Everyone 10+"), .everyone10Plus)
        XCTAssertEqual(ComicInfo.ageRating("Kids to Adults"), .kidsToAdults)
        XCTAssertNil(ComicInfo.ageRating("whatever"))
        XCTAssertFalse(info.isDamaged)
        XCTAssertEqual(ComicInfo.parse(Data("<ComicInfo/>".utf8)), ComicInfo(), "whole, with nothing in it")
        XCTAssertNil(ComicInfo.parse(Data("<html><body/></html>".utf8)), "a web page isn't an empty ComicInfo")
    }

    func testRangedZipReadsDirectoryOutsideTheTail() async throws {
        let files = (1...40).map { (String(format: "page%03d.jpg", $0), String(repeating: "x", count: 200) + "\($0)") }
        let zip = DownloadedBookTests.storedZip(files)
        let reader: RangedZip.Reader = { range in
            zip.subdata(in: max(0, range.lowerBound)..<min(zip.count, range.upperBound))
        }
        // A tail too short for the central directory forces a second read.
        let ranged = try await RangedZip.open(size: zip.count, tailLength: 64, read: reader)
        XCTAssertEqual(ranged.imageEntries.count, 40)
        let first = try await ranged.extract(ranged.imageEntries[0])
        XCTAssertEqual(String(decoding: first, as: UTF8.self), String(repeating: "x", count: 200) + "1")
        let whole = try await RangedZip.open(size: zip.count, read: reader)
        XCTAssertEqual(whole.entries.count, 40)
    }

    func testIdsAndURLs() throws {
        XCTAssertEqual(FolderItemID("d:Manga/Alpha"), FolderItemID(path: "Manga/Alpha", isFile: false))
        XCTAssertEqual(FolderItemID("f:a b/c.cbz")?.isFile, true)
        XCTAssertNil(FolderItemID("d:../etc"))
        XCTAssertNil(FolderItemID("f:/etc/passwd"))
        XCTAssertNil(FolderItemID("x:Manga"))
        let server = UUID()
        let url = FolderURL.file(server: server, path: "Manga/Ä b&c?.jpg", version: "12-34")
        let parsed = try XCTUnwrap(FolderURL.parse(url))
        XCTAssertEqual(parsed.server, server)
        XCTAssertEqual(parsed.target, .file("Manga/Ä b&c?.jpg"))
        XCTAssertNil(FolderURL.parse(URL(string: "https://example.com/file?p=a")!))
    }

    func testLocalSourceRefusesPathsOutsideTheRoot() async throws {
        try write("inside.txt", text: "ok")
        let source = LocalFolderSource(root: root)
        do {
            _ = try await source.read("../outside.txt", range: nil)
            XCTFail("read outside the root")
        } catch {}
        let part = try await source.read("inside.txt", range: 1..<2)
        XCTAssertEqual(part, Data("k".utf8))
    }

    func testFactoryPicksTheSourceFromTheAddress() {
        func source(_ address: String) -> FolderSource {
            FolderSources.make(config: ServerConfig(kind: .folder, name: "x", baseURL: URL(string: address)!),
                               credential: nil, transport: MockTransport())
        }
        XCTAssertTrue(source("https://nas.local:5006/manga") is WebDAVSource)
        XCTAssertTrue(source("smb://nas.local/manga") is SMBSource)
        XCTAssertTrue(source("smb://nas.local/") is UnavailableFolderSource, "no share name")
        XCTAssertTrue(source("file:///no/such/folder-\(UUID().uuidString)") is UnavailableFolderSource)
        let made = MangaServerFactory.make(config: ServerConfig(kind: .folder, name: "x", baseURL: URL(string: "https://nas.local/m")!),
                                           credential: nil)
        XCTAssertTrue(made is FolderLibraryClient)
        XCTAssertFalse(ServerKind.folder.canSyncProgress)
    }
}

/// `WebDAVSource` against canned `PROPFIND` answers.
final class WebDAVSourceTests: XCTestCase {
    static let listing = """
    <?xml version="1.0" encoding="utf-8"?>
    <D:multistatus xmlns:D="DAV:">
      <D:response><D:href>/dav/manga/</D:href>
        <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype>
          <D:getlastmodified>Mon, 30 Nov 2026 06:00:00 GMT</D:getlastmodified></D:prop>
          <D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
      <D:response><D:href>/dav/manga/Alpha%20Series/</D:href>
        <D:propstat><D:prop><D:resourcetype><D:collection/></D:resourcetype>
          <D:getlastmodified>Sun, 29 Nov 2026 10:00:00 GMT</D:getlastmodified></D:prop>
          <D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
      <D:response><D:href>http://nas.test/dav/manga/K%C3%B6nig%20Vol%201.cbz</D:href>
        <D:propstat><D:prop><D:resourcetype/><D:getcontentlength>12345</D:getcontentlength></D:prop>
          <D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
      <D:response><D:href>/dav/manga/raw space.pdf</D:href>
        <D:propstat><D:prop><D:resourcetype/><D:getcontentlength>9</D:getcontentlength></D:prop>
          <D:status>HTTP/1.1 200 OK</D:status></D:propstat></D:response>
    </D:multistatus>
    """

    func testListParsesMultistatus() async throws {
        let mock = MockTransport()
        mock.on("PROPFIND", "/dav/manga/", status: 207, body: Self.listing)
        let source = WebDAVSource(baseURL: URL(string: "http://nas.test/dav/manga")!, transport: mock)
        let entries = try await source.list("")
        XCTAssertEqual(entries.map(\.name), ["Alpha Series", "König Vol 1.cbz", "raw space.pdf"])
        XCTAssertEqual(entries.map(\.isDirectory), [true, false, false])
        XCTAssertEqual(entries[1].size, 12345)
        XCTAssertEqual(entries[0].modified, Date(timeIntervalSince1970: 1_795_946_400))
        XCTAssertEqual(mock.lastRequest(containing: "/dav/manga/")?.value(forHTTPHeaderField: "Depth"), "1")
    }

    func testSubfolderURLsAreEncoded() async throws {
        let mock = MockTransport()
        mock.on("PROPFIND", "/dav/manga/Alpha%20Series/", status: 207, body: """
        <d:multistatus xmlns:d="DAV:"><d:response><d:href>/dav/manga/Alpha%20Series/</d:href></d:response>
        <d:response><d:href>/dav/manga/Alpha%20Series/Vol%202.cbz</d:href></d:response></d:multistatus>
        """)
        let source = WebDAVSource(baseURL: URL(string: "http://nas.test/dav/manga/")!, transport: mock)
        let entries = try await source.list("Alpha Series")
        XCTAssertEqual(entries.map(\.path), ["Alpha Series/Vol 2.cbz"])
    }

    func testRangeReadsAndErrors() async throws {
        let mock = MockTransport()
        mock.on("GET", "/dav/a.cbz", status: 206, body: "PART")
        mock.on("PROPFIND", "/dav/locked/", status: 401, body: "")
        mock.on("PROPFIND", "/dav/", status: 405, body: "")
        let source = WebDAVSource(baseURL: URL(string: "http://nas.test/dav/")!, transport: mock)
        let part = try await source.read("a.cbz", range: 10..<14)
        XCTAssertEqual(part, Data("PART".utf8))
        XCTAssertEqual(mock.lastRequest(containing: "a.cbz")?.value(forHTTPHeaderField: "Range"), "bytes=10-13")
        do {
            _ = try await source.list("locked")
            XCTFail("expected a login error")
        } catch let error as MangaError {
            XCTAssertEqual(error, .unauthorized)
        }
        do {
            _ = try await source.list("")
            XCTFail("expected not-WebDAV")
        } catch let error as FolderError {
            XCTAssertTrue(error.message.contains("WebDAV"))
        }
    }

    func testFullAnswerToARangeIsSliced() async throws {
        let mock = MockTransport()
        mock.on("GET", "/dav/b.cbz", status: 200, body: "0123456789")
        let source = WebDAVSource(baseURL: URL(string: "http://nas.test/dav/")!, transport: mock)
        let part = try await source.read("b.cbz", range: 2..<5)
        XCTAssertEqual(part, Data("234".utf8))
    }
}

/// The Add Server form's Folder type (`ServerDraft`).
final class FolderDraftTests: XCTestCase {
    func testWebDAVAddressKeepsItsPath() {
        var draft = ServerDraft(kind: .folder)
        XCTAssertEqual(draft.validationMessage, "Choose a folder, or enter a WebDAV address.")
        draft.address = "nas.local:5006/books/manga/"
        XCTAssertEqual(draft.resolvedURL?.absoluteString, "http://nas.local:5006/books/manga")
        XCTAssertFalse(draft.isLocalFolder)
        XCTAssertNil(draft.validationMessage)
        XCTAssertEqual(draft.resolvedName, "nas.local")
    }

    func testPickedFolderAndOnThisDevice() {
        var draft = ServerDraft(kind: .folder)
        draft.address = "file:///private/var/mobile/Library/Mobile%20Documents/Manga/"
        XCTAssertTrue(draft.isLocalFolder)
        XCTAssertEqual(draft.resolvedName, "Manga")
        XCTAssertNil(draft.validationMessage)
        draft.address = LocalFolderAccess.onThisDeviceURL.absoluteString
        XCTAssertEqual(draft.resolvedURL, LocalFolderAccess.onThisDeviceURL)
        XCTAssertEqual(draft.resolvedName, LocalFolderAccess.onThisDeviceName)
        // Other types never take a file address.
        var opds = ServerDraft(kind: .opds)
        opds.address = "file:///tmp/x"
        XCTAssertNil(opds.resolvedURL)
    }

    func testSMBAddressIsKept() {
        var draft = ServerDraft(kind: .folder)
        draft.address = "smb://nas.local/manga"
        XCTAssertEqual(draft.resolvedURL?.scheme, "smb")
        draft.address = "\\\\nas.local\\Media\\My Manga"
        XCTAssertEqual(draft.resolvedURL?.absoluteString, "smb://nas.local/Media/My%20Manga", "Windows path")
        draft.address = "smb://"
        XCTAssertNotNil(draft.validationMessage)
        XCTAssertTrue(ServerKind.userAddable.contains(.folder))
    }

    func testOnThisDeviceResolvesToDocuments() {
        let config = ServerConfig(kind: .folder, name: "x", baseURL: LocalFolderAccess.onThisDeviceURL)
        #if os(tvOS)
        XCTAssertNil(LocalFolderAccess.resolve(config))
        #else
        XCTAssertEqual(LocalFolderAccess.resolve(config), LocalFolderAccess.documentsFolder)
        #endif
    }

    /// An entry whose header offset points past the end of the file throws
    /// instead of building a backwards range.
    func testRangedZipRejectsAnOffsetPastTheEnd() async throws {
        let zip = DownloadedBookTests.storedZip([("page001.jpg", "x")])
        let ranged = try await RangedZip.open(size: zip.count) { range in
            zip.subdata(in: max(0, range.lowerBound)..<min(zip.count, range.upperBound))
        }
        var entry = try XCTUnwrap(ranged.imageEntries.first)
        entry.localHeaderOffset = 0xFFFF_FFF0
        do {
            _ = try await ranged.extract(entry)
            XCTFail("a bad offset should throw")
        } catch {}
    }

    /// A deflated entry may not claim more than `maxEntryBytes`: the size
    /// is allocated up front, so a tiny file could ask for gigabytes.
    func testInflateRefusesAHugeClaimedSize() {
        XCTAssertThrowsError(try ZipArchive.inflate(Data([0x03, 0x00]), size: ZipArchive.maxEntryBytes + 1))
    }
}
