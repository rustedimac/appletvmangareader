import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Kavita's EPUB API and format mapping. Response shapes follow Kavita's
/// `BookController`, `BookInfoDto`, `BookChapterItem` and `ChapterDto.files`.
final class KavitaBookTests: XCTestCase {
    let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    var mock: MockTransport!
    var client: KavitaClient!
    lazy var ref = SeriesRef(serverID: config.id, seriesID: "7")

    override func setUp() {
        mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"john","token":"jwt-1","apiKey":"KEY"}"#)
        client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
    }

    func testManifestReadsInfoAndNestedTOC() async throws {
        mock.on("GET", "api/Book/42/book-info", body: #"{"bookTitle":"Alice's Adventures in Wonderland","seriesId":7,"volumeId":3,"seriesFormat":3,"seriesName":"Alice","chapterNumber":"-100000","volumeNumber":"-100000","libraryId":2,"pages":14,"isSpecial":false,"chapterTitle":""}"#)
        mock.on("GET", "api/Book/42/chapters", body: #"[{"title":"Chapter I","part":"","page":2,"children":[{"title":"The Pool of Tears","part":"pool","page":3,"children":[]}]},{"title":"Bad","part":null,"page":99,"children":null}]"#)
        let chapter = Chapter(id: "42", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 14, format: .epub)
        let manifest = try await client.bookManifest(for: chapter)
        XCTAssertEqual(manifest.title, "Alice's Adventures in Wonderland")
        XCTAssertEqual(manifest.sectionCount, 14)
        XCTAssertEqual(manifest.toc, [
            BookTOCEntry(title: "Chapter I", section: 2, children: [BookTOCEntry(title: "The Pool of Tears", section: 3, anchor: "pool")]),
            BookTOCEntry(title: "Bad", section: 13),
        ])
        XCTAssertEqual(BookTOCEntry.flatten(manifest.toc).map(\.level), [0, 1, 0])
        let auth = mock.lastRequest(containing: "book-info")?.value(forHTTPHeaderField: "x-api-key")
        XCTAssertEqual(auth, "KEY")
    }

    /// On Deck's Play takes the book this way: with content levels on, a
    /// book that isn't downloaded still comes from the server.
    func testABookThatIsNotDownloadedReadsThroughContentLevels() async throws {
        mock.on("GET", "api/Book/42/book-info", body: #"{"bookTitle":"Alice","pages":3}"#)
        mock.on("GET", "api/Book/42/chapters", body: "[]")
        let filtered = ContentFilteredServer.wrapping(client, filter: ContentFilter(hiddenGenres: ["Horror"]))
        XCTAssertFalse(filtered is BookProviding)
        let books = try XCTUnwrap(OfflineBookServer(base: filtered) { _ in nil }.unfiltered as? BookProviding)
        let chapter = Chapter(id: "42", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 3, format: .epub)
        let manifest = try await books.bookManifest(for: chapter)
        XCTAssertEqual(manifest.sectionCount, 3)
    }

    func testManifestWithoutTOCStillOpens() async throws {
        mock.on("GET", "api/Book/42/book-info", body: #"{"bookTitle":"","pages":3}"#)
        mock.on("GET", "api/Book/42/chapters", status: 400, body: "epub-malformed")
        let chapter = Chapter(id: "42", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 3, format: .epub)
        let manifest = try await client.bookManifest(for: chapter)
        XCTAssertEqual(manifest.title, "Volume 1")
        XCTAssertEqual(manifest.toc, [])
    }

    func testSectionDecodesJSONStringAndRewritesImageHost() async throws {
        let html = #"<div class="body"><h2>Down the Rabbit-Hole</h2><p>Alice was <i>very</i> tired.</p><img src="//kavita-internal:8080/api/book/42/book-resources?apiKey=IMG&file=images%2Ftenniel.png"/></div>"#
        let json = String(data: try JSONEncoder().encode(html), encoding: .utf8)!
        mock.on("GET", "api/Book/42/book-page?page=1", body: json)
        let chapter = Chapter(id: "42", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 3, format: .epub)
        let section = try await client.bookSection(1, of: chapter)
        XCTAssertEqual(section.index, 1)
        XCTAssertEqual(section.blocks.map(\.plainText), ["Down the Rabbit-Hole", "Alice was very tired.", ""])
        XCTAssertEqual(section.imageURLs.map(\.absoluteString),
                       ["http://kavita.local:5000/api/book/42/book-resources?apiKey=IMG&file=images%2Ftenniel.png"])
    }

    func testSectionAcceptsPlainTextBody() {
        XCTAssertEqual(KavitaClient.decodeBookPage(Data("<p>Hi</p>".utf8)), "<p>Hi</p>")
        XCTAssertEqual(KavitaClient.decodeBookPage(Data(#" "<p>\"Hi\"</p>""#.utf8)), #"<p>"Hi"</p>"#)
    }

    func testResolveResourceKeepsReverseProxyPrefixFromKavita() {
        let base = URL(string: "https://home.example/kavita")!
        XCTAssertEqual(KavitaClient.resolveResource("//inner/kavita/api/book/1/book-resources?file=a.jpg", baseURL: base)?.absoluteString,
                       "https://home.example/kavita/api/book/1/book-resources?file=a.jpg")
        XCTAssertEqual(KavitaClient.resolveResource("api/x.png", baseURL: base)?.absoluteString,
                       "https://home.example/kavita/api/x.png")
        XCTAssertNil(KavitaClient.resolveResource("javascript:alert(1)", baseURL: base))
        XCTAssertNil(KavitaClient.resolveResource("  ", baseURL: base))
    }

    func testFormatsMapFromSeriesAndChapterFiles() async throws {
        mock.on("GET", "api/Series/7", body: #"{"id":7,"name":"Alice","libraryId":2,"format":3,"pages":14,"pagesRead":0}"#)
        mock.on("GET", "api/Series/volumes", body: loadFixture("kavita-volumes-file-formats"))
        mock.on("GET", "api/Series/metadata", body: #"{"summary":"","genres":[],"writers":[]}"#)
        let detail = try await client.seriesDetail("7")
        XCTAssertEqual(detail.summary.format, .epub)
        XCTAssertEqual(detail.chapters.map(\.format), [.epub, .pdf, .epub])
        XCTAssertEqual(detail.chapters.first?.lastPageRead, 5)
    }

    /// Shape from a real Kavita 0.9.1.4 save by its own web reader.
    func testScrollMarkFromProgressAndWhenItWins() async throws {
        mock.on("GET", "get-progress?chapterId=2665", body: #"{"volumeId":472,"chapterId":2665,"pageNum":9,"seriesId":295,"libraryId":2,"bookScrollId":"id(\"wrap\")/p[1]","lastModifiedUtc":"2025-12-05T10:53:29.3145525"}"#)
        let chapter = Chapter(id: "2665", seriesRef: ref, title: "Volume 1", number: 1, pageCount: 27, format: .epub)
        let found = await client.bookScrollMark(for: chapter)
        let mark = try XCTUnwrap(found)
        XCTAssertEqual(mark.section, 9)
        XCTAssertEqual(mark.path, #"id("wrap")/p[1]"#)
        XCTAssertEqual(mark.anchorID, "wrap")
        let savedAt = try XCTUnwrap(mark.savedAt)
        XCTAssertEqual(savedAt.timeIntervalSince1970, 1_764_932_009, accuracy: 1)

        XCTAssertTrue(mark.wins(resumeSection: 9, saved: nil))
        XCTAssertFalse(mark.wins(resumeSection: 8, saved: nil))
        XCTAssertTrue(mark.wins(resumeSection: 9, saved: BookPosition(section: 8, fraction: 0.5, updatedAt: savedAt + 60)))
        XCTAssertTrue(mark.wins(resumeSection: 9, saved: BookPosition(section: 9, fraction: 0.5, updatedAt: savedAt - 60)))
        XCTAssertFalse(mark.wins(resumeSection: 9, saved: BookPosition(section: 9, fraction: 0.5, updatedAt: savedAt + 60)))

        // The paragraph this device sent as the book closed isn't newer.
        let store = BookPositionStore(backing: InMemoryKeyValueStore())
        let me = UUID()
        store.setPosition(BookPosition(section: 9, fraction: 0.5, updatedAt: savedAt - 60), profile: me, chapter: chapter)
        store.noteSent(mark.path, section: 9, profile: me, chapter: chapter)
        XCTAssertFalse(mark.wins(resumeSection: 9, saved: store.position(profile: me, chapter: chapter)))
        store.setPosition(BookPosition(section: 9, fraction: 0.7, updatedAt: savedAt - 30), profile: me, chapter: chapter)
        XCTAssertFalse(mark.wins(resumeSection: 9, saved: store.position(profile: me, chapter: chapter)))
        let elsewhere = BookScrollMark(section: 9, path: #"id("wrap")/p[4]"#, savedAt: savedAt)
        XCTAssertTrue(elsewhere.wins(resumeSection: 9, saved: store.position(profile: me, chapter: chapter)))

        mock.on("GET", "get-progress?chapterId=2666", body: #"{"chapterId":2666,"pageNum":3,"bookScrollId":null}"#)
        let unmarked = Chapter(id: "2666", seriesRef: ref, title: "Volume 2", number: 2, pageCount: 27, format: .epub)
        let none = await client.bookScrollMark(for: unmarked)
        XCTAssertNil(none)
        XCTAssertNil(BookScrollMark(section: 0, path: "//body/p[2]").anchorID)
    }

    /// The app's own place goes back in the form Kavita writes, and reads
    /// back the same way.
    func testBookPlacePathAndSave() async throws {
        let path = try XCTUnwrap(BookScrollMark.kavitaPath(id: "wrap", steps: [("P", 3), ("span", 1)]))
        XCTAssertEqual(path, #"id("wrap")/p[3]/span[1]"#)
        XCTAssertEqual(BookScrollMark.kavitaPath(id: "wrap", steps: []), #"id("wrap")"#)
        XCTAssertEqual(BookScrollMark(section: 2, path: path).anchorID, "wrap")
        XCTAssertNil(BookScrollMark.kavitaPath(id: #"a"b"#, steps: []))
        XCTAssertNil(BookScrollMark.kavitaPath(id: "", steps: [("p", 1)]))
        // No id on the way up: Kavita's descoped form, which only the web
        // page can find (no id for Apple TV).
        let bodyPath = try XCTUnwrap(BookScrollMark.kavitaPath(id: nil, steps: [("div", 2), ("p", 1)]))
        XCTAssertEqual(bodyPath, "//body/div[2]/p[1]")
        XCTAssertNil(BookScrollMark(section: 0, path: bodyPath).anchorID)
        XCTAssertNil(BookScrollMark.kavitaPath(id: nil, steps: []))
        XCTAssertNil(BookScrollMark.kavitaPath(id: "wrap", steps: [("p", 0)]))

        mock.on("POST", "api/Reader/progress", body: "")
        let chapter = Chapter(id: "2665", seriesRef: ref, volumeID: "472", title: "Volume 1", number: 1, pageCount: 27, format: .epub)
        try await client.saveBookPlace(chapter: chapter, libraryID: "2", section: 9, path: path)
        let request = try XCTUnwrap(mock.lastRequest(containing: "api/Reader/progress"))
        let body = try XCTUnwrap(JSONSerialization.jsonObject(with: request.httpBody ?? Data()) as? [String: Any])
        XCTAssertEqual(body["pageNum"] as? Int, 9)
        XCTAssertEqual(body["bookScrollId"] as? String, path)
        try await client.saveProgress(chapter: chapter, libraryID: "2", page: 10, completed: false)
        let plain = try XCTUnwrap(mock.lastRequest(containing: "api/Reader/progress"))
        XCTAssertFalse(String(decoding: plain.httpBody ?? Data(), as: UTF8.self).contains("bookScrollId"))
    }
}
