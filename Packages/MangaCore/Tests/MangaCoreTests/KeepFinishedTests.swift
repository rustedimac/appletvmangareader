import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Re-reading a finished chapter and leaving on the first page or halfway
/// keeps it read: locally, in the queued push, and on Kavita / Suwayomi.
final class KeepFinishedTests: XCTestCase {
    let config = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local:5000")!)
    var ref: SeriesRef { SeriesRef(serverID: config.id, seriesID: "5") }
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func detail(read: Bool, at: Date? = nil) -> SeriesDetail {
        SeriesDetail(summary: SeriesSummary(ref: ref, title: "T", coverURL: nil), synopsis: nil,
                     authors: [], genres: [], status: nil,
                     chapters: [Chapter(id: "1", seriesRef: ref, title: "1", number: 1, pageCount: 20,
                                        lastPageRead: read ? 19 : 0, isRead: read, lastReadAt: at)])
    }

    // MARK: Deciding

    func testUnreadChapterLeftEarlyIsNotFinished() {
        let s = AppState.initial()
        let p = s.profiles[0].id
        XCTAssertFalse(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: false, profile: p))
        XCTAssertTrue(s.keepsFinished(ref, chapterID: "1", completed: true, serverSaysRead: false, profile: p))
    }

    func testChapterFinishedHereStaysFinished() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.recordProgress(ref, chapterID: "1", page: 19, completed: true, profile: p)
        // Opened again, left on the first page, then halfway.
        XCTAssertTrue(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: false, profile: p))
        s.recordProgress(ref, chapterID: "1", page: 0, completed: false, profile: p)
        XCTAssertTrue(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: false, profile: p))
        XCTAssertTrue(s.hasRead(ref, chapterID: "1", profile: p))
    }

    func testChapterReadOnTheServerStaysFinished() {
        // Read in the Kavita web reader or on another device.
        let s = AppState.initial()
        let p = s.profiles[0].id
        XCTAssertTrue(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: true, profile: p))
    }

    func testMarkAsUnreadLetsItGoBackToUnread() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.recordProgress(ref, chapterID: "1", page: 19, completed: true, profile: p)
        s.markUnread(ref, chapterIDs: ["1"], profile: p)
        // The series page may still show the old server state for a moment.
        XCTAssertFalse(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: true, profile: p))
    }

    func testMarkSeriesUnreadLetsItGoBackToUnread() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.markSeriesUnread(ref, profile: p)
        XCTAssertFalse(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: true, profile: p))
    }

    // MARK: Queued push and reconcile

    func testQueuedEarlyExitFromFinishedChapterKeepsItRead() {
        // The save the app queues for a re-read left on page 3.
        var s = AppState.initial()
        let p = s.profiles[0].id
        let saved = s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: true, profile: p)
        let change = PendingProgress(chapterID: "1", page: 3, completed: saved, at: t0.addingTimeInterval(60))
        s.queuePending(change, for: ref, profile: p)
        let r = ProgressSync.reconcile(detail(read: true, at: t0), pending: s.pending(ref, profile: p))
        XCTAssertTrue(r.detail.chapters[0].isRead)
        XCTAssertEqual(r.push.map(\.completed), [true])
    }

    // MARK: What the servers get

    func testKavitaGetsTheChapterFinished() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Plugin/authenticate", body: #"{"username":"john","token":"jwt-1"}"#)
        mock.on("POST", "api/Reader/progress", body: "")
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        let chapter = Chapter(id: "77", seriesRef: ref, title: "1", number: 1, pageCount: 20, isRead: true)
        let saved = AppState.initial().keepsFinished(ref, chapterID: chapter.id, completed: false,
                                                     serverSaysRead: chapter.isRead,
                                                     profile: AppState.initial().profiles[0].id)
        try await client.saveProgress(chapter: chapter, libraryID: nil, page: 0, completed: saved)
        let body = jsonBody(mock.lastRequest(containing: "api/Reader/progress"))
        XCTAssertEqual(body["pageNum"] as? Int, 20)
    }

    func testSuwayomiGetsTheChapterReadWithThePageKept() async throws {
        let suwayomi = ServerConfig(kind: .suwayomi, name: "Suwayomi", baseURL: URL(string: "http://suwayomi.local:4567/")!)
        let sref = SeriesRef(serverID: suwayomi.id, seriesID: "9")
        let mock = MockTransport()
        mock.onGraphQL("updateChapter", body: #"{"data":{"updateChapter":{"clientMutationId":null}}}"#)
        let client = SuwayomiClient(config: suwayomi, username: nil, password: nil, transport: mock)
        let chapter = Chapter(id: "11", seriesRef: sref, title: "1", number: 1, pageCount: 20, isRead: true)
        let s = AppState.initial()
        let saved = s.keepsFinished(sref, chapterID: chapter.id, completed: false,
                                    serverSaysRead: chapter.isRead, profile: s.profiles[0].id)
        try await client.saveProgress(chapter: chapter, libraryID: nil, page: 9, completed: saved)
        let vars = jsonBody(mock.lastRequest(containing: "updateChapter"))["variables"] as? [String: Any]
        XCTAssertEqual(vars?["read"] as? Bool, true)
        XCTAssertEqual(vars?["page"] as? Int, 9)
    }
}
