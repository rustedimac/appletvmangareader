import XCTest
@testable import MangaCore

/// Offline downloads, PR 2 (docs/DOWNLOADS.md §3-5): downloading a chapter
/// into the store, reading it back through `OfflineServer` and the image
/// pipeline's file path, when a saved series page may stand in for the
/// server, and the row and summary words.
final class OfflineReadingTests: XCTestCase {
    let serverID = UUID()
    let alice = UUID()
    var dir: URL!
    var store: DownloadStore!

    override func setUp() {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("offline-\(UUID().uuidString)")
        store = DownloadStore(directory: dir)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: dir)
    }

    func chapter(_ n: Int, pages: Int = 3) -> Chapter {
        Chapter(id: "c\(n)", seriesRef: SeriesRef(serverID: serverID, seriesID: "s1"), title: "Chapter \(n)",
                number: Double(n), pageCount: pages)
    }

    func pageURLs(_ chapter: Chapter) -> [PageDescriptor] {
        (0..<chapter.pageCount).map { PageDescriptor(index: $0, url: URL(string: "http://stub/\(chapter.id)/\($0)")!) }
    }

    /// Fetches pages from a dictionary and counts the calls.
    final class PageSource: @unchecked Sendable {
        private let lock = NSLock()
        var data: [String: Data] = [:]
        private(set) var fetched: [String] = []
        var failAt: String?

        func fetch(_ url: URL) throws -> Data {
            lock.lock(); defer { lock.unlock() }
            fetched.append(url.absoluteString)
            if url.absoluteString == failAt { throw URLError(.networkConnectionLost) }
            return data[url.absoluteString] ?? makePNG(width: 20, height: 30)
        }
    }

    func downloader(_ source: PageSource) -> ChapterDownloader {
        ChapterDownloader(store: store, pageList: { [unowned self] in self.pageURLs($0) },
                          fetchPage: { try source.fetch($0) })
    }

    // MARK: ChapterDownloader

    func testDownloadWritesEveryPageThenCompletes() async throws {
        let c = chapter(1)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        let source = PageSource()
        let manifest = try await downloader(source).run(c)
        XCTAssertEqual(manifest.pages.map(\.file), ["0001.png", "0002.png", "0003.png"])
        let entry = try XCTUnwrap(store.index[DownloadKey(c)])
        XCTAssertEqual(entry.state, .complete)
        XCTAssertEqual(entry.pagesDone, 3)
        XCTAssertEqual(entry.pageCount, 3)
        XCTAssertGreaterThan(entry.bytes, 0)
        let local = try XCTUnwrap(store.offlinePages(DownloadKey(c)))
        XCTAssertTrue(local.allSatisfy(\.url.isFileURL))
        XCTAssertEqual(local.map(\.index), [0, 1, 2])
        // The page size came from the bytes, since the server didn't say.
        XCTAssertEqual(local.first?.size, PageSize(width: 20, height: 30))
    }

    /// A dropped connection leaves the saved pages; the next run fetches
    /// only the rest, and nothing opens offline before then.
    func testInterruptedDownloadResumesWithoutRefetching() async throws {
        let c = chapter(2, pages: 4)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        let source = PageSource()
        source.failAt = "http://stub/c2/2"
        do { try await downloader(source).run(c); XCTFail("should fail") } catch {}
        let key = DownloadKey(c)
        XCTAssertEqual(store.index[key]?.pagesDone, 2)
        XCTAssertNotEqual(store.index[key]?.state, .complete)
        XCTAssertNil(store.offlinePages(key))

        source.failAt = nil
        try await downloader(source).run(c)
        XCTAssertEqual(source.fetched, ["http://stub/c2/0", "http://stub/c2/1", "http://stub/c2/2",
                                        "http://stub/c2/2", "http://stub/c2/3"])
        XCTAssertEqual(store.index[key]?.state, .complete)
    }

    /// A login page or error body never makes a chapter complete.
    func testPageThatDoesNotDecodeIsNotComplete() async {
        let c = chapter(3, pages: 2)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        let source = PageSource()
        source.data["http://stub/c3/1"] = Data("<html>sign in</html>".utf8)
        do {
            try await downloader(source).run(c)
            XCTFail("should fail")
        } catch {
            XCTAssertEqual(error as? DownloadError, .pageDidNotDecode(1))
        }
        XCTAssertNotEqual(store.index[DownloadKey(c)]?.state, .complete)
        XCTAssertEqual(store.index[DownloadKey(c)]?.pagesDone, 1)
    }

    /// A page file damaged on disk is caught before the chapter completes.
    func testDamagedFileOnDiskIsFetchedAgain() async throws {
        let c = chapter(4, pages: 2)
        let key = DownloadKey(c)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        let source = PageSource()
        try await downloader(source).run(c)
        // Corrupt page 1, and make the entry pending again.
        try Data("junk".utf8).write(to: store.chapterDirectory(key).appendingPathComponent("0001.png"))
        store.mutate { $0.setState(.queued, for: key) }
        do { try await downloader(source).run(c); XCTFail("should fail") } catch {
            XCTAssertEqual(error as? DownloadError, .pageDidNotDecode(0))
        }
        // Next time page 1 downloads again and the chapter completes.
        try await downloader(source).run(c)
        XCTAssertEqual(store.index[key]?.state, .complete)
        XCTAssertEqual(source.fetched.filter { $0 == "http://stub/c4/0" }.count, 2)
    }

    func testDeletedWhileDownloadingStopsAndRemovesFiles() async {
        let c = chapter(5, pages: 3)
        let key = DownloadKey(c)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        let store = self.store!
        let owner = alice
        let d = ChapterDownloader(store: store, pageList: { [unowned self] in self.pageURLs($0) }, fetchPage: { url in
            // The person deletes it while page 1 comes in.
            if url.absoluteString.hasSuffix("/1") { store.mutate { _ = $0.remove([key], owner: owner) } }
            return makePNG(width: 10, height: 10)
        })
        do { try await d.run(c); XCTFail("should stop") } catch {
            XCTAssertEqual(error as? DownloadError, .removed)
        }
        XCTAssertNil(store.index[key])
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.chapterDirectory(key).path))
    }

    /// Cancelled as a page is saved, which makes the chapter's folder again: nothing may stay for the next launch to find.
    func testDeletedAsAPageIsSavedLeavesNoFiles() async {
        let c = chapter(6, pages: 3)
        let key = DownloadKey(c)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        let store = self.store!, owner = alice, d = downloader(PageSource())
        let run = Task {
            try await d.run(c, onProgress: {
                guard store.index[key]?.pagesDone == 1 else { return }
                store.mutate { _ = $0.remove([key], owner: owner) }
                withUnsafeCurrentTask { $0?.cancel() }
            })
        }
        do { _ = try await run.value; XCTFail("should stop") } catch {}
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.chapterDirectory(key).path))
    }

    // MARK: OfflineServer

    func testOfflineServerServesDownloadedPagesAndForwardsTheRest() async throws {
        let c = chapter(1)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        try await downloader(PageSource()).run(c)
        let store = self.store!
        let base = RecordingServer(config: ServerConfig(id: serverID, kind: .kavita, name: "K", baseURL: URL(string: "http://stub")!))
        let offline = OfflineServer(base: base) { store.offlinePages(DownloadKey($0)) }
        let local = try await offline.pages(for: c)
        XCTAssertTrue(local.allSatisfy(\.url.isFileURL))
        XCTAssertEqual(base.pageCalls, 0, "a downloaded chapter never asks the server")
        // Not downloaded: the server's pages.
        let other = try await offline.pages(for: chapter(9))
        XCTAssertEqual(other.first?.url.isFileURL, false)
        XCTAssertEqual(base.pageCalls, 1)
        // Progress still goes to the server.
        try await offline.saveProgress(chapter: c, libraryID: nil, page: 2, completed: true)
        XCTAssertEqual(base.saved, ["c1:2"])
        XCTAssertTrue((offline.unfiltered as AnyObject) === base)
    }

    // MARK: Pipeline

    func testPipelineReadsFilesWithoutTransportOrCaching() async throws {
        let c = chapter(1)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor", owner: alice) }
        try await downloader(PageSource()).run(c)
        let page = try XCTUnwrap(store.offlinePages(DownloadKey(c))?.first)
        let transport = ImageTransport()
        let diskDir = dir.appendingPathComponent("cache")
        let pipeline = ImagePipeline(transport: transport, diskDirectory: diskDir)
        let image = try await pipeline.load(page.url, server: ImageStubServer(), targetSize: nil)
        XCTAssertEqual(image.pixelSize, PageSize(width: 20, height: 30))
        let size = try await pipeline.preloadPage(page.url, server: ImageStubServer(), thumbnailSize: CGSize(width: 10, height: 10))
        XCTAssertEqual(size, PageSize(width: 20, height: 30))
        let bytes = try await pipeline.downloadPage(page.url, server: ImageStubServer())
        XCTAssertEqual(ImageDecoder.pixelSize(of: bytes), PageSize(width: 20, height: 30))
        XCTAssertTrue(transport.requests.isEmpty)
        XCTAssertEqual(pipeline.diskUsage, 0, "downloaded pages aren't copied into the image cache")
    }

    func testDownloadPageUsesTheCacheButNeverFillsIt() async throws {
        let transport = ImageTransport()
        transport.serve("http://stub/p/0", data: makePNG(width: 40, height: 60))
        transport.serve("http://stub/p/1", data: Data("<html>".utf8))
        let pipeline = ImagePipeline(transport: transport, diskDirectory: dir.appendingPathComponent("cache"))
        let data = try await pipeline.downloadPage(URL(string: "http://stub/p/0")!, server: ImageStubServer())
        XCTAssertEqual(ImageDecoder.pixelSize(of: data), PageSize(width: 40, height: 60))
        XCTAssertEqual(pipeline.diskUsage, 0)
        do {
            _ = try await pipeline.downloadPage(URL(string: "http://stub/p/1")!, server: ImageStubServer())
            XCTFail("not an image")
        } catch {
            XCTAssertEqual(error as? ImagePipelineError, .undecodable)
        }
        // A page the reader already cached isn't downloaded again.
        _ = try await pipeline.load(URL(string: "http://stub/p/0")!, server: ImageStubServer(), targetSize: nil)
        let before = transport.count("http://stub/p/0")
        _ = try await pipeline.downloadPage(URL(string: "http://stub/p/0")!, server: ImageStubServer())
        XCTAssertEqual(transport.count("http://stub/p/0"), before)
    }

    // MARK: Fallback rule

    func testSavedSeriesStandsInOnlyWhenTheServerCantBeReached() {
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: URLError(.notConnectedToInternet)))
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: URLError(.cannotConnectToHost)))
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: URLError(.timedOut)))
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: MangaError.unreachable(server: "K", addresses: 2)))
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: MangaError.http(status: 503, body: "")))
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: NSError(domain: NSURLErrorDomain, code: URLError.Code.notConnectedToInternet.rawValue)))
        XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: FolderError("Lost", isUnanswered: true)))
        // The server answered: a deleted or filtered series, a sign-out.
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: FolderError("No", isRefusal: true)))
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: MangaError.notFound))
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: MangaError.unauthorized))
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: MangaError.missingCredential))
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: MangaError.contentFilterUnsupported))
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: MangaError.http(status: 500, body: "")))
        XCTAssertFalse(OfflineFallback.allowsSavedCopy(after: CancellationError()))
    }

    // MARK: Words

    func testRowStates() {
        let key = DownloadKey(chapter(1))
        var entry = DownloadEntry(key: key, seriesTitle: "", chapterTitle: "", chapterNumber: 1, owners: [alice],
                                  pageCount: 20, addedAt: Date())
        XCTAssertEqual(DownloadRowState(nil), .none)
        // One mark for several chapters (Collection > Updates).
        XCTAssertEqual(DownloadRowState.combined([.downloaded, .none]), .none)
        XCTAssertEqual(DownloadRowState.combined([.downloaded, .downloaded]), .downloaded)
        XCTAssertEqual(DownloadRowState.combined([.downloaded, .downloading(fraction: 0.5)]), .downloading(fraction: 0.75))
        XCTAssertEqual(DownloadRowState.combined([.queued(), .failed(message: "No")]), .failed(message: "No"))
        XCTAssertEqual(DownloadRowState(entry), .queued())
        entry.state = .downloading
        entry.pagesDone = 5
        XCTAssertEqual(DownloadRowState(entry), .downloading(fraction: 0.25))
        XCTAssertEqual(DownloadRowState(entry).accessibilityValue, "downloading 25 percent")
        // A book is one file (one "page"): no fraction, the ring spins.
        var book = entry
        book.pageCount = 1
        book.pagesDone = 0
        XCTAssertEqual(DownloadRowState(book), .downloading(fraction: nil))
        XCTAssertEqual(DownloadRowState(book).accessibilityValue, "downloading")
        entry.state = .waitingForNetwork
        XCTAssertEqual(DownloadRowState(entry).accessibilityValue, "waiting for network")
        XCTAssertEqual(DownloadRowState.failureLine("The server didn't answer"),
                       "Download failed: The server didn't answer")
        XCTAssertEqual(DownloadRowState.failureLine(nil), "Download failed")
        XCTAssertEqual(DownloadRowState.failureLine("  "), "Download failed")
        entry.state = .failed
        entry.lastError = "Couldn't reach the server."
        XCTAssertEqual(DownloadRowState(entry), .failed(message: "Couldn't reach the server."))
        entry.state = .complete
        XCTAssertEqual(DownloadRowState(entry), .downloaded)
        XCTAssertTrue(DownloadRowState(entry).isOnDevice)
        XCTAssertFalse(DownloadRowState.none.isOnDevice)
    }

    func testSummaryLineCountsOnlyCompleteChaptersOfThisProfile() {
        var index = DownloadIndex()
        let ref = SeriesRef(serverID: serverID, seriesID: "s1")
        index.enqueue([chapter(1), chapter(2), chapter(3)], seriesTitle: "Harbor", owner: alice)
        XCTAssertNil(index.summaryLine(of: ref, for: alice))
        for (n, bytes) in [(1, 420_000_000), (2, 420_000_000)] {
            let key = DownloadKey(chapter(n))
            index.update(key) { $0.bytes = bytes }
            index.setState(.complete, for: key)
        }
        XCTAssertEqual(index.summaryLine(of: ref, for: alice), "2 chapters downloaded · 840 MB")
        XCTAssertNil(index.summaryLine(of: ref, for: UUID()))
        // One that waits for the network says what for, also before any is
        // there; offline the page already says so.
        let cellular = DownloadNetwork(isOnline: true, isCellular: true)
        XCTAssertEqual(index.summaryLine(of: ref, for: alice, network: cellular), "2 chapters downloaded · 840 MB")
        index.setState(.waitingForNetwork, for: DownloadKey(chapter(3)))
        XCTAssertEqual(index.summaryLine(of: ref, for: alice, network: cellular), "2 chapters downloaded · 840 MB · 1 waiting for Wi-Fi")
        XCTAssertEqual(index.summaryLine(of: ref, for: alice, network: DownloadNetwork(isOnline: false)), "2 chapters downloaded · 840 MB")
        var waiting = DownloadIndex()
        waiting.enqueue([chapter(1), chapter(2)], seriesTitle: "Harbor", owner: alice)
        waiting.follow(cellular, settings: DownloadSettings())
        XCTAssertEqual(waiting.summaryLine(of: ref, for: alice, network: cellular), "2 waiting for Wi-Fi")
        XCTAssertEqual(index.entries(of: ref, for: alice).map(\.key.chapterID), ["c1", "c2", "c3"])
    }

    func testSizeLabels() {
        XCTAssertEqual(DownloadSize.label(0), "0 KB")
        XCTAssertEqual(DownloadSize.label(350_000), "350 KB")
        XCTAssertEqual(DownloadSize.label(840_000_000), "840 MB")
        XCTAssertEqual(DownloadSize.label(1_240_000_000), "1.2 GB")
        XCTAssertEqual(DownloadSize.label(12_400_000_000), "12 GB")
    }

    // MARK: Demo server

    func testDemoServerCanBeMadeUnreachable() async throws {
        let demo = SampleLibraryServer(config: ServerConfig(kind: .kavita, name: "Demo", baseURL: URL(string: "https://demo.invalid")!),
                                       latency: .zero)
        let scoped = demo.scoped(to: nil)
        _ = try await scoped.seriesDetail("1")
        demo.isUnreachable = true
        do { _ = try await scoped.seriesDetail("1"); XCTFail("should be unreachable") } catch {
            XCTAssertTrue(OfflineFallback.allowsSavedCopy(after: error))
        }
    }
}

/// Counts page lists and records progress saves.
final class RecordingServer: MangaServer, @unchecked Sendable {
    let config: ServerConfig
    private let lock = NSLock()
    private(set) var pageCalls = 0
    private(set) var saved: [String] = []
    /// Thrown instead of recording a save, by chapter id.
    var failures: [String: Error] = [:]

    init(config: ServerConfig) { self.config = config }

    func validate() async throws -> String { "ok" }
    func categories() async throws -> [MangaCategory] { [] }
    func series(in category: MangaCategory, page: Int, pageSize: Int) async throws -> Paged<SeriesSummary> { Paged(items: [], hasMore: false) }
    func feed(_ feed: HomeFeed, limit: Int) async throws -> [SeriesSummary] { [] }
    func search(_ query: String) async throws -> [SeriesSummary] { [] }
    func seriesDetail(_ seriesID: String) async throws -> SeriesDetail { throw MangaError.notFound }
    func pages(for chapter: Chapter) async throws -> [PageDescriptor] {
        lock.withLock { pageCalls += 1 }
        return [PageDescriptor(index: 0, url: URL(string: "http://stub/\(chapter.id)/0")!)]
    }
    func saveProgress(chapter: Chapter, libraryID: String?, page: Int, completed: Bool) async throws {
        if let failure = failures[chapter.id] { throw failure }
        lock.withLock { saved.append("\(chapter.id):\(page)") }
    }
    func markUnread(chapters: [Chapter]) async throws {
        for chapter in chapters { if let failure = failures[chapter.id] { throw failure } }
        lock.withLock { saved.append("unread:" + chapters.map(\.id).joined(separator: ",")) }
    }
    func markSeriesUnread(_ seriesID: String) async throws {}
    func authorize(_ request: URLRequest) -> URLRequest { request }
}
