import XCTest
@testable import MangaCore

final class ProgressSyncTests: XCTestCase {
    let server = UUID()
    var ref: SeriesRef { SeriesRef(serverID: server, seriesID: "7") }
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    func chapter(_ n: Int, read: Bool = false, page: Int = 0, at: Date? = nil) -> Chapter {
        Chapter(id: "\(n)", seriesRef: ref, title: "Chapter \(n)", number: Double(n), pageCount: 20,
                lastPageRead: page, isRead: read, lastReadAt: at)
    }

    func detail(_ chapters: [Chapter]) -> SeriesDetail {
        SeriesDetail(summary: SeriesSummary(ref: ref, title: "T", coverURL: nil), synopsis: nil,
                     authors: [], genres: [], status: nil, chapters: chapters)
    }

    // MARK: Stats' footnote

    func testUnsentProgressLine() {
        let profile = UUID()
        let a = ServerConfig(id: server, kind: .kavita, name: "Kavita", baseURL: URL(string: "http://a.test")!)
        let b = ServerConfig(id: UUID(), kind: .komga, name: "Komga", baseURL: URL(string: "http://b.test")!)
        var state = AppState()
        func queue(_ chapter: String, on server: ServerConfig) {
            state.queuePending(PendingProgress(chapterID: chapter, page: 3, completed: false, at: t0),
                               for: SeriesRef(serverID: server.id, seriesID: "7"), profile: profile)
        }
        func line(after seconds: TimeInterval, _ servers: [ServerConfig]) -> String? {
            state.unsentProgressLine(servers: servers, profile: profile, now: t0.addingTimeInterval(seconds))
        }
        queue("1", on: a)
        XCTAssertNil(line(after: 60, [a, b]), "A save on its way isn't stuck")
        XCTAssertEqual(line(after: 900, [a, b]),
                       "Progress in 1 chapter hasn't reached Kavita yet. The app keeps trying.")
        XCTAssertNil(line(after: 900, [b]), "Only servers the profile syncs to count")
        queue("2", on: b)
        XCTAssertEqual(line(after: 900, [a, b]),
                       "Progress in 2 chapters hasn't reached 2 servers yet. The app keeps trying.")
    }

    func testOneMissingSeriesDoesNotHoldBackTheRest() {
        for error: Error in [MangaError.notFound, MangaError.graphQL(["gone"]), MangaError.decoding("empty")] {
            XCTAssertFalse(ProgressSync.stopsServer(after: error), "\(error)")
        }
        for error: Error in [MangaError.unreachable(server: "K", addresses: 1), URLError(.timedOut),
                             MangaError.unauthorized, MangaError.missingCredential] {
            XCTAssertTrue(ProgressSync.stopsServer(after: error), "\(error)")
        }
    }

    // MARK: Sending the queue

    /// Pushes page 4 of chapters 1, 2 and 3 to a server that fails for
    /// `failures`. `queue` is what still waits, as the app keeps it.
    @MainActor
    private func push(_ failures: [String: Error] = [:],
                      whenSent: (PendingProgress, inout [PendingProgress]) -> Void = { _, _ in })
        async -> (saved: [String], waiting: [String], serverAnswered: Bool) {
        let target = RecordingServer(config: ServerConfig(id: server, kind: .kavita, name: "K",
                                                          baseURL: URL(string: "http://k.test")!))
        target.failures = failures
        let changes = [1, 2, 3].map { PendingProgress(chapterID: "\($0)", page: 4, completed: false, at: t0) }
        var queue = changes
        let answered = await ProgressSync.push(changes, of: detail([chapter(1), chapter(2), chapter(3)]), to: target,
                                               isQueued: { queue.contains($0) }) { change in
            queue.removeAll { $0 == change }
            whenSent(change, &queue)
        }
        return (target.saved, queue.map { "\($0.chapterID):\($0.page)" }, answered)
    }

    /// A book's paragraph that waited goes out with its section.
    @MainActor
    func testAQueuedBookPlaceKeepsItsParagraph() async throws {
        let mock = MockTransport()
        mock.on("POST", "api/Reader/progress", body: "")
        let config = ServerConfig(id: server, kind: .kavita, name: "K", baseURL: URL(string: "http://k.test")!)
        let client = KavitaClient(config: config, apiKey: "KEY", transport: mock)
        let change = PendingProgress(chapterID: "1", page: 4, completed: false, at: t0, path: "//body/p[5]")
        var sent: [PendingProgress] = []
        _ = await ProgressSync.push([change], of: detail([chapter(1)]), to: client, isQueued: { _ in true }) { sent.append($0) }
        XCTAssertEqual(sent, [change])
        let body = jsonBody(mock.lastRequest(containing: "api/Reader/progress"))
        XCTAssertEqual(body["bookScrollId"] as? String, "//body/p[5]")
        XCTAssertEqual(body["pageNum"] as? Int, 4)
    }

    /// A change the server turns down waits by itself; the others go out.
    @MainActor
    func testARefusedChangeDoesNotHoldUpTheRest() async {
        for refusal: Error in [MangaError.http(status: 400, body: ""), MangaError.notFound, MangaError.unauthorized] {
            let result = await push(["1": refusal])
            XCTAssertEqual(result.saved, ["2:4", "3:4"], "\(refusal)")
            XCTAssertEqual(result.waiting, ["1:4"], "\(refusal)")
            XCTAssertTrue(result.serverAnswered, "\(refusal)")
        }
    }

    /// An error that may pass by itself: the rest goes out, and the timer tries again.
    @MainActor
    func testAPassingErrorIsTriedAgain() async {
        for status in [408, 429, 500] {
            let error = MangaError.http(status: status, body: "")
            let pushed = await push(["1": error])
            XCTAssertEqual(pushed.saved, ["2:4", "3:4"], "\(status)")
            XCTAssertEqual(pushed.waiting, ["1:4"], "\(status)")
            XCTAssertFalse(pushed.serverAnswered, "\(status)")
            let result = await run { throw error }
            XCTAssertEqual(result.sent, ["1", "3"], "\(status)")
            XCTAssertFalse(result.finished, "\(status)")
        }
    }

    @MainActor
    func testAServerThatStopsAnsweringEndsThePush() async {
        let result = await push(["2": URLError(.cannotConnectToHost)])
        XCTAssertEqual(result.saved, ["1:4"])
        XCTAssertEqual(result.waiting, ["2:4", "3:4"])
        XCTAssertFalse(result.serverAnswered)
    }

    /// Read on in chapter 2 and marked chapter 3 unread while chapter 1 was
    /// being sent: neither older page goes out after it.
    @MainActor
    func testAChangeReplacedMeanwhileIsNotSent() async {
        let result = await push { change, queue in
            guard change.chapterID == "1" else { return }
            queue = [PendingProgress(chapterID: "2", page: 12, completed: false, at: self.t0.addingTimeInterval(60))]
        }
        XCTAssertEqual(result.saved, ["1:4"])
        XCTAssertEqual(result.waiting, ["2:12"])
        XCTAssertTrue(result.serverAnswered)
    }

    /// Runs series 1, 2 and 3, where `second` is what series 2 does.
    @MainActor
    private func run(loginWorks: Bool = true, second: () throws -> Bool) async -> (sent: [String], finished: Bool) {
        var sent: [String] = []
        let finished = await ProgressSync.run(["1", "2", "3"].map { SeriesRef(serverID: server, seriesID: $0) },
                                              loginWorks: { loginWorks }) { ref in
            if ref.seriesID == "2", try !second() { return false }
            sent.append(ref.seriesID)
            return true
        }
        return (sent, finished)
    }

    /// A series that is gone, or that this login may not open, is passed
    /// over, and nothing is tried again until the next time the queue goes out.
    @MainActor
    func testASeriesTheServerRefusesIsPassedOver() async {
        for refusal: Error in [MangaError.notFound, MangaError.unauthorized, CancellationError()] {
            let result = await run { throw refusal }
            XCTAssertEqual(result.sent, ["1", "3"], "\(refusal)")
            XCTAssertTrue(result.finished, "\(refusal)")
        }
    }

    @MainActor
    func testAServerThatCantBeReachedOrRefusesTheLoginEndsTheRun() async {
        for failure: Error in [MangaError.unreachable(server: "K", addresses: 1), MangaError.unauthorized,
                               MangaError.missingCredential] {
            let result = await run(loginWorks: false) { throw failure }
            XCTAssertEqual(result.sent, ["1"], "\(failure)")
            XCTAssertFalse(result.finished, "\(failure)")
        }
    }

    /// The copy saved with a series' downloads stood in for the server: the
    /// others aren't asked for one after another.
    @MainActor
    func testASavedCopyEndsTheRun() async {
        let result = await run { false }
        XCTAssertEqual(result.sent, ["1"])
        XCTAssertFalse(result.finished)
    }

    // MARK: Reconcile

    func testLocalChangeNewerThanServerWinsAndIsPushed() {
        let server = detail([chapter(1, read: true, at: t0), chapter(2, page: 3, at: t0)])
        let local = PendingProgress(chapterID: "2", page: 9, completed: false, at: t0.addingTimeInterval(60))
        let r = ProgressSync.reconcile(server, pending: [local])
        XCTAssertEqual(r.push, [local])
        XCTAssertEqual(r.dropped, [])
        XCTAssertEqual(r.detail.chapters[1].lastPageRead, 9)
        XCTAssertEqual(r.detail.chapters[1].lastReadAt, local.at)
        XCTAssertEqual(r.detail.continueChapter?.id, "2")
    }

    func testServerNewerThanLocalWinsAndLocalIsDropped() {
        // Read further on the Kavita web reader after this Apple TV went offline.
        let server = detail([chapter(1, read: true, at: t0.addingTimeInterval(500)), chapter(2, page: 12, at: t0.addingTimeInterval(600))])
        let stale = PendingProgress(chapterID: "2", page: 4, completed: false, at: t0)
        let r = ProgressSync.reconcile(server, pending: [stale])
        XCTAssertEqual(r.push, [])
        XCTAssertEqual(r.dropped, [stale])
        XCTAssertEqual(r.detail, server)
    }

    func testServerWithoutDateLosesToQueuedChange() {
        let server = detail([chapter(1), chapter(2)])
        let local = PendingProgress(chapterID: "1", page: 19, completed: true, at: t0)
        let r = ProgressSync.reconcile(server, pending: [local])
        XCTAssertEqual(r.push, [local])
        XCTAssertTrue(r.detail.chapters[0].isRead)
        XCTAssertEqual(r.detail.continueChapter?.id, "2")
    }

    func testPerChapterDecisionsAndMissingChapters() {
        let server = detail([chapter(1, read: true, at: t0.addingTimeInterval(100)), chapter(2)])
        let older = PendingProgress(chapterID: "1", page: 2, completed: false, at: t0)
        let newer = PendingProgress(chapterID: "2", page: 5, completed: false, at: t0.addingTimeInterval(200))
        let gone = PendingProgress(chapterID: "99", page: 1, completed: false, at: t0)
        let r = ProgressSync.reconcile(server, pending: [newer, gone, older])
        XCTAssertEqual(r.push, [newer])
        XCTAssertEqual(Set(r.dropped), [older, gone])
        XCTAssertTrue(r.detail.chapters[0].isRead, "server's newer read state kept")
    }

    /// Chapters 4 to 9 finished offline, then 6 finished and 7 half read on
    /// the server before the sync: all six end up finished.
    func testFinishedOfflineBeatsNewerHalfReadOnTheServer() {
        let later = t0.addingTimeInterval(600)
        let server = detail((4...9).map { n in
            n == 6 ? chapter(6, read: true, at: later) : n == 7 ? chapter(7, page: 10, at: later) : chapter(n)
        })
        let queued = (4...9).map {
            PendingProgress(chapterID: "\($0)", page: 19, completed: true, at: t0.addingTimeInterval(Double($0)))
        }
        let r = ProgressSync.reconcile(server, pending: queued)
        XCTAssertTrue(r.detail.chapters.allSatisfy(\.isRead))
        XCTAssertEqual(r.push.map(\.chapterID), ["4", "5", "7", "8", "9"])
        XCTAssertEqual(r.dropped.map(\.chapterID), ["6"])
    }

    func testFurthestPageWinsHoweverOld() {
        let server = detail([chapter(1, read: true, at: t0), chapter(2, page: 12, at: t0), chapter(3, page: 4, at: t0)])
        let newer = t0.addingTimeInterval(60), older = t0.addingTimeInterval(-60)
        let reread = PendingProgress(chapterID: "1", page: 3, completed: false, at: newer)
        let behind = PendingProgress(chapterID: "2", page: 5, completed: false, at: newer)
        let ahead = PendingProgress(chapterID: "3", page: 9, completed: false, at: older)
        let r = ProgressSync.reconcile(server, pending: [reread, behind, ahead])
        XCTAssertEqual(r.push, [ahead])
        XCTAssertEqual(r.dropped, [reread, behind])
        XCTAssertTrue(r.detail.chapters[0].isRead)
        XCTAssertEqual(r.detail.chapters.map(\.lastPageRead).suffix(2), [12, 9])
    }

    func testMarkedUnreadOnTheServerBeatsOnlyWhatWasReadBefore() {
        let server = detail([chapter(1, at: t0)])
        let before = PendingProgress(chapterID: "1", page: 19, completed: true, at: t0.addingTimeInterval(-60))
        let after = PendingProgress(chapterID: "1", page: 5, completed: false, at: t0.addingTimeInterval(60))
        XCTAssertEqual(ProgressSync.reconcile(server, pending: [before]).dropped, [before])
        XCTAssertEqual(ProgressSync.reconcile(server, pending: [after]).push, [after])
    }

    func testReaderOpensAtTheServersFurtherPage() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let at = t0.addingTimeInterval(60)
        s.recordProgress(ref, chapterID: "2", page: 5, completed: false, profile: p, now: at)
        s.queuePending(PendingProgress(chapterID: "2", page: 5, completed: false, at: at), for: ref, profile: p)
        let r = ProgressSync.reconcile(detail([chapter(2, page: 12, at: t0)]), pending: s.pending(ref, profile: p))
        s.acceptServerProgress(r, for: ref, profile: p)
        XCTAssertEqual(s.pending(ref, profile: p), [])
        XCTAssertEqual(ResumePosition.startPage(for: r.detail.chapters[0], local: s.progress(ref, profile: p),
                                                serverReadAt: r.detail.chapters[0].lastReadAt), 12)
    }

    // MARK: Mark as Unread made offline

    /// One sync of `s`'s queue against `server`'s copy; returns what the
    /// server was sent and what the series page shows.
    @MainActor
    private func sync(_ s: inout AppState, with server: SeriesDetail, kind: ServerKind = .kavita,
                      failures: [String: Error] = [:]) async -> (sent: [String], shown: SeriesDetail) {
        let p = s.profiles[0].id
        let target = RecordingServer(config: ServerConfig(id: ref.serverID, kind: kind, name: "K", baseURL: URL(string: "http://stub")!))
        target.failures = failures
        let r = ProgressSync.reconcile(server, pending: s.pending(ref, profile: p))
        s.acceptServerProgress(r, for: ref, profile: p)
        var state = s
        _ = await ProgressSync.push(r.push, unread: r.unread, of: r.detail, to: target,
                                    isQueued: { state.pending(self.ref, profile: p).contains($0) },
                                    sent: { state.clearPending(self.ref, chapterIDs: [$0.chapterID], through: $0.at, profile: p) })
        s = state
        return (target.saved, r.detail)
    }

    @MainActor
    func testChaptersMarkedUnreadOfflineAreSent() async {
        var s = AppState.initial()
        let p = s.profiles[0].id
        for id in ["1", "2", "3", "4"] { s.queuePending(.unread(id, at: t0), for: ref, profile: p) }
        // 1 finished before the mark, 2 half read with no date, 3 read
        // there after it, 4 unread there already.
        let server = detail([chapter(1, read: true, at: t0.addingTimeInterval(-60)), chapter(2, page: 5),
                             chapter(3, page: 8, at: t0.addingTimeInterval(60)), chapter(4), chapter(5, read: true)])
        let result = await sync(&s, with: server)
        XCTAssertEqual(result.sent, ["unread:1,2"])
        XCTAssertEqual(result.shown.chapters.map(\.isRead), [false, false, false, false, true])
        XCTAssertEqual(result.shown.chapters.map(\.lastPageRead), [0, 0, 8, 0, 0])
        XCTAssertEqual(s.pending(ref, profile: p), [])
    }

    /// The whole series marked unread, then chapter 2 begun again and 3
    /// finished: the server ends up with just those two.
    @MainActor
    func testSeriesMarkedUnreadOfflineThenReadAgain() async {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.markSeriesUnread(ref, profile: p, now: t0)
        s.queuePending(.unread(nil, at: t0), for: ref, profile: p)
        let again = PendingProgress(chapterID: "2", page: 3, completed: false, at: t0.addingTimeInterval(60))
        s.queuePending(again, for: ref, profile: p)
        s.queuePending(PendingProgress(chapterID: "3", page: 19, completed: true, at: t0.addingTimeInterval(90)), for: ref, profile: p)
        let server = detail((1...4).map { chapter($0, read: true, at: t0.addingTimeInterval(-60)) })

        // The connection breaks at chapter 2: nothing is lost.
        var broken = s
        let first = await sync(&broken, with: server, failures: ["2": URLError(.notConnectedToInternet)])
        XCTAssertEqual(first.sent, [])
        XCTAssertEqual(broken.pending(ref, profile: p), s.pending(ref, profile: p))

        // An error for chapter 2 alone: the rest goes out, and the mark
        // waits with the page, or the server's finished mark would beat it.
        var failed = s
        let partly = await sync(&failed, with: server, failures: ["2": MangaError.http(status: 500, body: "")])
        XCTAssertEqual(partly.sent, ["3:19", "unread:1,4"])
        XCTAssertEqual(failed.pending(ref, profile: p), [.unread(nil, at: t0), again])
        let next = await sync(&failed, with: detail([chapter(1), chapter(2, read: true, at: t0.addingTimeInterval(-60)),
                                                     chapter(3, read: true, at: t0.addingTimeInterval(120)), chapter(4)]))
        XCTAssertEqual(next.sent, ["2:3"])
        XCTAssertEqual(next.shown.chapters.map(\.isRead), [false, false, true, false])
        XCTAssertEqual(failed.pending(ref, profile: p), [])

        let result = await sync(&s, with: server)
        XCTAssertEqual(result.sent, ["2:3", "3:19", "unread:1,4"])
        XCTAssertEqual(result.shown.chapters.map(\.isRead), [false, false, true, false])
        XCTAssertEqual(result.shown.chapters[1].lastPageRead, 3)
        XCTAssertEqual(s.pending(ref, profile: p), [])
    }

    /// Marked unread offline, then read to page 3: stays unfinished here
    /// and on the server, whatever the reader's older copy said.
    @MainActor
    func testChapterMarkedUnreadOfflineThenReadAgain() async {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.markUnread(ref, chapterIDs: ["1"], profile: p, now: t0)
        s.queuePending(.unread("1", at: t0), for: ref, profile: p)
        let at = t0.addingTimeInterval(60)
        s.recordProgress(ref, chapterID: "1", page: 3, completed: false, profile: p, now: at)
        XCTAssertFalse(s.keepsFinished(ref, chapterID: "1", completed: false, serverSaysRead: true, profile: p))
        s.queuePending(PendingProgress(chapterID: "1", page: 3, completed: false, at: at), for: ref, profile: p)
        let server = detail([chapter(1, read: true, at: t0.addingTimeInterval(-60))])
        var onStump = s
        let stump = await sync(&onStump, with: server, kind: .stump)
        XCTAssertEqual(stump.sent, ["unread:1", "1:3"], "Stump keeps the finished record beside the page")
        let result = await sync(&s, with: server)
        XCTAssertEqual(result.sent, ["1:3"])
        XCTAssertFalse(result.shown.chapters[0].isRead)
        XCTAssertEqual(s.pending(ref, profile: p), [])
    }

    func testUnreadMarksDontCountTowardTheCapAndUndoDropsThem() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.recordProgress(ref, chapterID: "1", page: 4, completed: false, profile: p, now: t0)
        let before = s.progress(ref, profile: p)
        for n in 0..<50 { s.queuePending(.unread("\(n)", at: t0), for: ref, profile: p) }
        XCTAssertEqual(s.pending(ref, profile: p).count, 50)
        s.restoreProgress(ref, before, profile: p)
        XCTAssertEqual(s.pending(ref, profile: p), [])
    }

    func testOnlyARefusalIsToldAboutAMark() {
        XCTAssertTrue(ProgressSync.waits(after: URLError(.notConnectedToInternet)))
        XCTAssertTrue(ProgressSync.waits(after: MangaError.http(status: 500, body: "")))
        XCTAssertFalse(ProgressSync.waits(after: MangaError.http(status: 400, body: "")))
    }

    // MARK: Queue in AppState

    func testQueueKeepsNewestPerChapterAndClears() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        s.queuePending(PendingProgress(chapterID: "1", page: 1, completed: false, at: t0), for: ref, profile: p)
        s.queuePending(PendingProgress(chapterID: "1", page: 5, completed: false, at: t0.addingTimeInterval(5)), for: ref, profile: p)
        s.queuePending(PendingProgress(chapterID: "2", page: 0, completed: false, at: t0.addingTimeInterval(9)), for: ref, profile: p)
        XCTAssertEqual(s.pending(ref, profile: p).map(\.page), [5, 0])
        XCTAssertEqual(s.seriesWithPending(server: server, profile: p), [ref])
        XCTAssertEqual(s.seriesWithPending(server: UUID(), profile: p), [])

        // A push made at t0+3 doesn't clear a change made later.
        s.clearPending(ref, chapterIDs: ["1"], through: t0.addingTimeInterval(3), profile: p)
        XCTAssertEqual(s.pending(ref, profile: p).count, 2)
        s.clearPending(ref, chapterIDs: ["1", "2"], through: t0.addingTimeInterval(9), profile: p)
        XCTAssertEqual(s.pending(ref, profile: p), [])
        XCTAssertEqual(s.seriesWithPending(server: server, profile: p), [])
    }

    /// A save can still be on its way to the server when its profile is
    /// removed: the server's answer keeps nothing for that profile.
    func testClearingTheQueueOfARemovedProfileKeepsNothing() {
        var s = AppState.initial()
        let kid = s.addProfile(name: "Kid").id
        s.queuePending(PendingProgress(chapterID: "1", page: 1, completed: false, at: t0), for: ref, profile: kid)
        s.removeProfile(kid)
        s.clearPending(ref, chapterIDs: ["1"], through: t0, profile: kid)
        XCTAssertNil(s.profileData[kid.uuidString])
    }

    /// Page changes are capped; finished marks aren't (OnDeckTests
    /// `testFinishedMarksDontPushOutQueuedPages`).
    func testQueueIsCapped() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        for i in 0..<(AppState.maxPendingPerSeries + 5) {
            s.queuePending(PendingProgress(chapterID: "\(i)", page: 1, completed: false, at: t0.addingTimeInterval(Double(i))),
                           for: ref, profile: p)
        }
        let pending = s.pending(ref, profile: p)
        XCTAssertEqual(pending.count, AppState.maxPendingPerSeries)
        XCTAssertEqual(pending.last?.chapterID, "\(AppState.maxPendingPerSeries + 4)")
    }

    func testQueueIsPerProfile() {
        var s = AppState.initial()
        let me = s.profiles[0].id
        let kid = s.addProfile(name: "Kid").id
        s.queuePending(PendingProgress(chapterID: "1", page: 1, completed: false, at: t0), for: ref, profile: me)
        XCTAssertEqual(s.pending(ref, profile: kid), [])
    }

    // MARK: Local Continue Reading

    func testLocalContinueReadingNewestFirstWithoutSecrets() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let other = SeriesRef(serverID: server, seriesID: "8")
        let cover = URL(string: "http://kavita.local/api/Image/series-cover?apiKey=SECRET&seriesId=7")!
        s.recordProgress(ref, chapterID: "1", page: 2, completed: false, profile: p, now: t0,
                         series: SeriesSummary(ref: ref, title: "Seven", coverURL: cover))
        s.recordProgress(other, chapterID: "3", page: 0, completed: true, profile: p, now: t0.addingTimeInterval(9),
                         series: SeriesSummary(ref: other, title: "Eight", coverURL: nil))
        // Progress with no summary (recorded by an older build) is skipped.
        s.recordProgress(SeriesRef(serverID: server, seriesID: "9"), chapterID: "1", page: 1, completed: false, profile: p)
        s.recordProgress(SeriesRef(serverID: UUID(), seriesID: "1"), chapterID: "1", page: 1, completed: false, profile: p,
                         series: SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Elsewhere", coverURL: nil))

        // A mark made by hand isn't reading.
        s.markRead(ref, chapterIDs: ["0"], profile: p, now: t0.addingTimeInterval(20))

        let row = s.localContinueReading(server: server, profile: p)
        XCTAssertEqual(row.map(\.title), ["Eight", "Seven"])
        XCTAssertEqual(row[1].coverURL?.absoluteString, "http://kavita.local/api/Image/series-cover?seriesId=7")
        let saved = String(decoding: try! JSONEncoder().encode(s), as: UTF8.self)
        XCTAssertFalse(saved.contains("SECRET"), "API keys never reach AppState")
    }

    func testOldSavedProgressStillDecodes() throws {
        let json = #"{"chapterID":"5","page":3,"updatedAt":700000000,"readChapterIDs":["4"]}"#
        let p = try JSONDecoder().decode(SeriesProgress.self, from: Data(json.utf8))
        XCTAssertEqual(p.chapterID, "5")
        XCTAssertEqual(p.readChapterIDs, ["4"])
        XCTAssertNil(p.series)
        XCTAssertEqual(p.pending, [])
        // Empty fields aren't written back.
        let encoded = String(decoding: try JSONEncoder().encode(p), as: UTF8.self)
        XCTAssertFalse(encoded.contains("pending"))
        XCTAssertFalse(encoded.contains("series"))
    }

    func testHomeShowsLocalContinueReadingWhenNotSyncing() async {
        let demo = SampleLibraryServer(config: ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "https://demo.invalid")!),
                                       seriesCount: 10, latency: .zero)
        let mine = SeriesSummary(ref: SeriesRef(serverID: demo.config.id, seriesID: "3"), title: "Mine", coverURL: nil)
        let local = await HomeLoader.load(HomeSource(server: demo, includeContinueReading: false, localContinueReading: [mine]))
        XCTAssertEqual(local.rows.first?.feed, .continueReading)
        XCTAssertEqual(local.rows.first?.series, [mine])
        // A syncing profile uses the server's row, not the local one.
        let synced = await HomeLoader.load(HomeSource(server: demo, includeContinueReading: true, localContinueReading: [mine]))
        XCTAssertFalse(synced.rows.contains { $0.feed == .continueReading }, "nothing read on the server yet")
    }

    // MARK: Continue point

    func testContinueChapterFollowsKavitaRules() {
        // Most recently read unfinished chapter wins.
        let twoStarted = detail([chapter(1, page: 4, at: t0.addingTimeInterval(50)), chapter(2, read: true), chapter(3, page: 2, at: t0)])
        XCTAssertEqual(twoStarted.continueChapter?.id, "1")
        // Without dates, the later one in reading order.
        let undated = detail([chapter(1, page: 4), chapter(2), chapter(3, page: 2)])
        XCTAssertEqual(undated.continueChapter?.id, "3")
        // Nothing in progress: the first unread after the last read, even
        // if an earlier chapter was skipped.
        let skipped = detail([chapter(1, read: true), chapter(2), chapter(3, read: true), chapter(4)])
        XCTAssertEqual(skipped.continueChapter?.id, "4")
        // Last chapter read but an earlier one wasn't: that one.
        let lastRead = detail([chapter(1), chapter(2, read: true)])
        XCTAssertEqual(lastRead.continueChapter?.id, "1")
        XCTAssertEqual(detail([chapter(1), chapter(2)]).continueChapter?.id, "1")
        XCTAssertEqual(detail([chapter(1, read: true), chapter(2, read: true)]).continueChapter?.id, "1")
    }

    // MARK: Server form

    func testKavitaPasswordSignInDraft() {
        var d = ServerDraft(kind: .kavita, address: "kavita.local", kavitaMethod: .password)
        XCTAssertEqual(d.validationMessage, "Enter your Kavita username.")
        d.username = "john"
        XCTAssertEqual(d.validationMessage, "Enter your Kavita password.")
        d.password = "pw"
        XCTAssertTrue(d.isValid)
        XCTAssertTrue(d.needsKavitaSignIn)
        XCTAssertNil(d.credential, "a password is never saved; the app signs in instead")

        // Pasting an OPDS URL switches to the key.
        d.address = "http://kavita.local/api/opds/abc"
        XCTAssertFalse(d.needsKavitaSignIn)
        XCTAssertTrue(d.absorbOPDS())
        XCTAssertEqual(d.kavitaMethod, .apiKey)
        XCTAssertEqual(d.credential?.apiKey, "abc")
    }

    func testEditingAPasswordLoginKeepsIt() {
        let config = ServerConfig(kind: .kavita, name: "K", baseURL: URL(string: "http://kavita.local")!)
        let saved = ServerCredential(apiKey: "app-key", username: "john")
        var d = ServerDraft(editing: config, credential: saved, syncProgress: true)
        XCTAssertEqual(d.kavitaMethod, .password)
        XCTAssertEqual(d.username, "john")
        XCTAssertEqual(d.password, "")
        XCTAssertEqual(d.apiKey, "", "the app's key isn't shown")
        XCTAssertTrue(d.keepsExistingLogin)
        XCTAssertTrue(d.isValid)
        XCTAssertFalse(d.needsKavitaSignIn)
        XCTAssertEqual(d.credential, saved)

        // Another address (typed, or sent from a phone): the saved key
        // isn't sent there, so it needs the password.
        var moved = d
        moved.address = "http://other.example"
        XCTAssertFalse(moved.keepsExistingLogin)
        XCTAssertNil(moved.credential)
        moved.address = "http://kavita.local/"
        XCTAssertTrue(moved.keepsExistingLogin, "a trailing slash is the same address")

        // Every kind: a saved key or password the form still holds is
        // dropped when the address moves, and sent again once retyped.
        let komga = ServerConfig(kind: .komga, name: "K", baseURL: URL(string: "http://komga.local:25600")!)
        var k1 = ServerDraft(editing: komga, credential: ServerCredential(apiKey: "komga-key"), syncProgress: true)
        XCTAssertEqual(k1.credential?.apiKey, "komga-key", "same address keeps it")
        k1.address = "http://komga.evil.example"
        XCTAssertNil(k1.credential, "the saved Komga key never goes to a new address")
        k1.apiKey = "typed-again"
        XCTAssertEqual(k1.credential?.apiKey, "typed-again")
        let opds = ServerConfig(kind: .opds, name: "O", baseURL: URL(string: "https://books.example/opds")!)
        var o1 = ServerDraft(editing: opds, credential: ServerCredential(username: "me", password: "secret"), syncProgress: true)
        XCTAssertEqual(o1.credential?.password, "secret")
        o1.address = "https://elsewhere.example/opds"
        XCTAssertNil(o1.credential, "the saved password never goes to a new address")
        o1.password = "secret2"
        XCTAssertEqual(o1.credential?.password, "secret2")

        // Someone else: needs their password.
        d.username = "kid"
        XCTAssertFalse(d.isValid)
        d.password = "pw"
        XCTAssertTrue(d.needsKavitaSignIn)

        // A pasted key keeps showing as a key, with its owner.
        let pasted = ServerCredential(apiKey: "opds-key")
        let k = ServerDraft(editing: config, credential: pasted, syncProgress: true)
        XCTAssertEqual(k.kavitaMethod, .apiKey)
        XCTAssertEqual(k.apiKey, "opds-key")
        XCTAssertEqual(k.credential, pasted)

        // No login yet: offers username and password.
        XCTAssertEqual(ServerDraft(editing: config, credential: nil, syncProgress: true).kavitaMethod, .password)
    }

    func testSuwayomiDraftKeepsLoginModeOnlyWhenUnchanged() {
        let config = ServerConfig(kind: .suwayomi, name: "S", baseURL: URL(string: "http://s.local")!)
        let saved = ServerCredential(username: "john", password: "pw", suwayomiLogin: .token)
        var d = ServerDraft(editing: config, credential: saved, syncProgress: false)
        XCTAssertEqual(d.credential, saved)
        d.password = "new"
        XCTAssertNil(d.credential?.suwayomiLogin, "detected again on save")
    }
}

final class RetryBackoffTests: XCTestCase {
    func testDoublesUpToTheCap() {
        let b = RetryBackoff()
        XCTAssertEqual(b.delay(afterFailures: 1, random: 0), 5)
        XCTAssertEqual(b.delay(afterFailures: 2, random: 0), 10)
        XCTAssertEqual(b.delay(afterFailures: 3, random: 0), 20)
        XCTAssertEqual(b.delay(afterFailures: 7, random: 0), 300)
        XCTAssertEqual(b.delay(afterFailures: 1_000, random: 0), 300)
        XCTAssertEqual(b.delay(afterFailures: 0, random: 0), 5, "treated as the first failure")
    }

    func testJitterOnlyShortensTheWait() {
        let b = RetryBackoff()
        XCTAssertEqual(b.delay(afterFailures: 2, random: 1), 8, accuracy: 0.0001)
        for _ in 0..<50 {
            let d = b.delay(afterFailures: 3)
            XCTAssertTrue((16...20).contains(d), "\(d)")
        }
    }

    func testHasPending() {
        var s = AppState.initial()
        let p = s.profiles[0].id
        let server = UUID(), other = UUID()
        XCTAssertFalse(s.hasPending(servers: [server], profile: p))
        s.queuePending(PendingProgress(chapterID: "1", page: 3, completed: false, at: Date()),
                       for: SeriesRef(serverID: server, seriesID: "9"), profile: p)
        XCTAssertTrue(s.hasPending(servers: [server, other], profile: p))
        XCTAssertFalse(s.hasPending(servers: [other], profile: p))
        XCTAssertFalse(s.hasPending(servers: [server], profile: UUID()))
    }
}
