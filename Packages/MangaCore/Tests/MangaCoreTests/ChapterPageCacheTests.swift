#if canImport(ImageIO)
import XCTest
@testable import MangaCore

/// `ChapterPageCache` and the pipeline's preload path: pages on disk per
/// chapter, evicted when the third other chapter opens, guest folders,
/// thumbnails and the size limit.
final class ChapterPageCacheTests: XCTestCase {
    let server = ImageStubServer()
    var directory: URL!

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("ChapterPageCacheTests-\(UUID().uuidString)")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func ch(_ n: Int) -> ChapterCacheKey { ChapterCacheKey(serverID: "s", chapterID: "c\(n)") }

    private func pages(_ chapter: Int, count: Int = 3) -> [URL] {
        (0..<count).map { URL(string: "http://k/api/Reader/image?chapterId=\(chapter)&page=\($0)&apiKey=secret")! }
    }

    private func pipeline(_ transport: ImageTransport, cache: ChapterPageCache) -> ImagePipeline {
        ImagePipeline(transport: transport, diskDirectory: directory.appendingPathComponent("general"),
                      chapterCache: cache)
    }

    private func serve(_ transport: ImageTransport, _ urls: [URL], width: Int = 200, height: Int = 300) {
        for url in urls { transport.serve(url.absoluteString, data: makePNG(width: width, height: height)) }
    }

    func testPreloadedPagesAreServedWithoutAnotherDownload() async throws {
        let transport = ImageTransport()
        let cache = ChapterPageCache(directory: directory.appendingPathComponent("chapters"))
        let pipeline = pipeline(transport, cache: cache)
        let urls = pages(1)
        serve(transport, urls)
        cache.open(ch(1), pages: urls)
        for url in urls {
            let size = try await pipeline.preloadPage(url, server: server, thumbnailSize: CGSize(width: 0, height: 120))
            XCTAssertEqual(size, PageSize(width: 200, height: 300))
        }
        XCTAssertEqual(cache.storedPages(ch(1)), 3)
        let image = try await pipeline.load(urls[1], server: server, targetSize: CGSize(width: 1000, height: 1000))
        XCTAssertEqual(image.decodedSize, PageSize(width: 200, height: 300))
        XCTAssertEqual(transport.count(urls[1].absoluteString), 1, "from the chapter cache")
        // Pages of a preloaded chapter don't also fill the general cache.
        pipeline.disk?.flush()
        XCTAssertEqual(pipeline.diskUsage, 0)
    }

    func testThumbnailsComeFromMemoryForSmallRequests() async throws {
        let transport = ImageTransport()
        let cache = ChapterPageCache(directory: directory)
        let pipeline = pipeline(transport, cache: cache)
        let urls = pages(1, count: 1)
        serve(transport, urls, width: 800, height: 1200)
        cache.open(ch(1), pages: urls)
        try await pipeline.preloadPage(urls[0], server: server, thumbnailSize: CGSize(width: 0, height: 240))
        let thumb = pipeline.cachedImage(for: urls[0], targetSize: CGSize(width: 160, height: 240), scaling: .fit)
        XCTAssertEqual(thumb?.decodedSize.height, 240)
        XCTAssertNil(pipeline.cachedImage(for: urls[0], targetSize: CGSize(width: 1920, height: 1080), scaling: .fit),
                     "a thumbnail is never shown as a full page")
        XCTAssertNil(pipeline.cachedImage(for: urls[0], targetSize: CGSize(width: 160, height: 240), scaling: .fill))
        XCTAssertGreaterThan(cache.thumbnailUsage, 0)
    }

    func testChapterFilesAreRemovedWhenTheThirdOtherChapterOpens() async throws {
        let transport = ImageTransport()
        let cache = ChapterPageCache(directory: directory)
        let pipeline = pipeline(transport, cache: cache)
        for n in 1...4 {
            let urls = pages(n)
            serve(transport, urls)
            cache.open(ch(n), pages: urls)
            for url in urls { try await pipeline.preloadPage(url, server: server, thumbnailSize: CGSize(width: 0, height: 64)) }
            if n == 3 { XCTAssertTrue(cache.contains(pages(1)[0]), "two others opened: chapter 1 stays") }
        }
        XCTAssertFalse(cache.contains(pages(1)[0]))
        XCTAssertFalse(cache.isMember(pages(1)[0]))
        XCTAssertEqual(cache.storedPages(ch(1)), 0)
        XCTAssertEqual(cache.keptChapters, [ch(4), ch(3), ch(2)])
        XCTAssertTrue(cache.contains(pages(2)[2]))
        let folders = try FileManager.default.contentsOfDirectory(atPath: directory.path).filter { $0 != "state.json" }
        XCTAssertEqual(folders.count, 3, "one folder per kept chapter")
        XCTAssertFalse(folders.contains { $0.contains("c1") }, "hashed names")
    }

    func testKeptChaptersSurviveARelaunch() async throws {
        let transport = ImageTransport()
        let urls = pages(1)
        serve(transport, urls)
        do {
            let cache = ChapterPageCache(directory: directory)
            cache.open(ch(1), pages: urls)
            for url in urls { try await pipeline(transport, cache: cache).preloadPage(url, server: server, thumbnailSize: nil) }
        }
        let cache = ChapterPageCache(directory: directory)
        XCTAssertEqual(cache.keptChapters, [ch(1)])
        XCTAssertEqual(cache.storedPages(ch(1)), 3)
        cache.open(ch(1), pages: urls)
        _ = try await pipeline(transport, cache: cache).load(urls[0], server: server, targetSize: nil)
        XCTAssertEqual(transport.count(urls[0].absoluteString), 1)
    }

    func testSizeLimitDropsOlderChaptersButNeverForTheNextOne() async throws {
        let transport = ImageTransport()
        let png = makePNG(width: 200, height: 300)
        let cache = ChapterPageCache(directory: directory, limit: png.count * 4 + 10)
        let pipeline = pipeline(transport, cache: cache)
        let one = pages(1), two = pages(2), three = pages(3)
        serve(transport, one + two + three)
        cache.open(ch(1), pages: one)
        for url in one { try await pipeline.preloadPage(url, server: server, thumbnailSize: nil) }
        cache.open(ch(2), pages: two)
        for url in two { try await pipeline.preloadPage(url, server: server, thumbnailSize: nil) }
        XCTAssertEqual(cache.storedPages(ch(1)), 0, "the open chapter made room by dropping the older one")
        XCTAssertEqual(cache.storedPages(ch(2)), 3)
        cache.setUpcoming(ch(3), pages: three)
        for url in three { try await pipeline.preloadPage(url, server: server, thumbnailSize: nil) }
        XCTAssertEqual(cache.storedPages(ch(3)), 1, "the next chapter only fills free room")
        XCTAssertEqual(cache.storedPages(ch(2)), 3)
        XCTAssertLessThanOrEqual(cache.usage, cache.limit)
        cache.limit = png.count * 2
        XCTAssertLessThanOrEqual(cache.usage, png.count * 2)
    }

    func testGuestChaptersAreTemporaryAndLeaveTheOwnersAlone() async throws {
        let transport = ImageTransport()
        let cache = ChapterPageCache(directory: directory)
        let pipeline = pipeline(transport, cache: cache)
        let owner = pages(1), guest = pages(2)
        serve(transport, owner + guest)
        cache.open(ch(1), pages: owner)
        for url in owner { try await pipeline.preloadPage(url, server: server, thumbnailSize: nil) }

        cache.setEphemeral(true)
        XCTAssertEqual(cache.keptChapters, [])
        cache.open(ch(2), pages: guest)
        for url in guest { try await pipeline.preloadPage(url, server: server, thumbnailSize: CGSize(width: 0, height: 64)) }
        XCTAssertTrue(cache.contains(guest[0]))
        XCTAssertTrue(FileManager.default.fileExists(atPath: ChapterPageCache.ephemeralDirectory.path))

        cache.setEphemeral(false)
        XCTAssertFalse(FileManager.default.fileExists(atPath: ChapterPageCache.ephemeralDirectory.path),
                       "a guest's pages are deleted when the session ends")
        XCTAssertEqual(cache.keptChapters, [ch(1)])
        XCTAssertEqual(cache.storedPages(ch(1)), 3)
        XCTAssertEqual(cache.thumbnailUsage, 0)
    }

    func testRemoveAllEmptiesEverything() async throws {
        let transport = ImageTransport()
        let cache = ChapterPageCache(directory: directory)
        let urls = pages(1)
        serve(transport, urls)
        cache.open(ch(1), pages: urls)
        for url in urls { try await pipeline(transport, cache: cache).preloadPage(url, server: server, thumbnailSize: CGSize(width: 0, height: 64)) }
        cache.removeAll()
        XCTAssertEqual(cache.usage, 0)
        XCTAssertEqual(cache.thumbnailUsage, 0)
        XCTAssertEqual(cache.keptChapters, [])
    }
}
#endif
