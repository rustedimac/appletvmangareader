import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Offline downloads (docs/DOWNLOADS.md): the index, the Download menu's
/// choices, Remove After Reading, the space rule and the disk layout.
final class DownloadTests: XCTestCase {
    let server = UUID()
    let alice = UUID()
    let bob = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func chapter(_ n: Int, read: Bool = false, lastPage: Int = 0, format: ContentFormat? = nil,
                 series: String = "s1", pages: Int = 10) -> Chapter {
        Chapter(id: "c\(n)", seriesRef: SeriesRef(serverID: server, seriesID: series), title: "Chapter \(n)",
                number: Double(n), pageCount: pages, lastPageRead: lastPage, isRead: read, format: format)
    }

    func detail(_ chapters: [Chapter]) -> SeriesDetail {
        SeriesDetail(summary: SeriesSummary(ref: SeriesRef(serverID: server, seriesID: "s1"), title: "Harbor Lights", coverURL: nil),
                     synopsis: nil, authors: [], genres: ["Drama"], status: nil, chapters: chapters)
    }

    // MARK: Index

    func testEnqueueTakesBooksTooAndSharesFilesBetweenProfiles() {
        var index = DownloadIndex()
        let added = index.enqueue([chapter(1), chapter(2, format: .epub), chapter(3, format: .pdf), chapter(4, format: .text)],
                                  seriesTitle: "Harbor Lights", owner: alice, now: now)
        // Books download as one file since PR 5 (docs/DOWNLOADS.md §7).
        XCTAssertEqual(added.map(\.chapterID), ["c1", "c2", "c3", "c4"])
        // Bob asking for the same chapter downloads nothing new.
        XCTAssertEqual(index.enqueue([chapter(1)], seriesTitle: "Harbor Lights", owner: bob, now: now), [])
        XCTAssertEqual(index[DownloadKey(chapter(1))]?.owners, [alice, bob])
        XCTAssertEqual(index.entries(for: bob).map(\.key.chapterID), ["c1"])
    }

    func testFilesGoOnlyWithTheLastOwner() {
        var index = DownloadIndex()
        index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
        index.enqueue([chapter(1)], seriesTitle: "", owner: bob, now: now)
        let key = DownloadKey(chapter(1))
        XCTAssertEqual(index.remove([key], owner: alice), [])
        XCTAssertTrue(index.entries(for: alice).isEmpty)
        XCTAssertEqual(index.removeOwner(bob), [key])
        XCTAssertNil(index[key])
        XCTAssertTrue(index.order.isEmpty)
    }

    func testRemovingAServerDropsEveryOwnersDownloads() {
        var index = DownloadIndex()
        index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
        let other = Chapter(id: "x", seriesRef: SeriesRef(serverID: UUID(), seriesID: "s"), title: "", number: 1, pageCount: 1)
        index.enqueue([other], seriesTitle: "", owner: bob, now: now)
        XCTAssertEqual(index.removeServer(server).count, 1)
        XCTAssertEqual(index.entries.count, 1)
    }

    func testQueueStartsInOrderUpToTheLimit() {
        var index = DownloadIndex()
        index.enqueue((1...4).map { chapter($0) }, seriesTitle: "", owner: alice, now: now)
        XCTAssertEqual(index.nextToStart(concurrent: 2).map(\.chapterID), ["c1", "c2"])
        index.setState(.downloading, for: DownloadKey(chapter(1)))
        XCTAssertEqual(index.nextToStart(concurrent: 2).map(\.chapterID), ["c2"])
        index.pause([DownloadKey(chapter(2))])
        XCTAssertEqual(index.nextToStart(concurrent: 2).map(\.chapterID), ["c3"])
        index.resume([DownloadKey(chapter(2))])
        XCTAssertEqual(index.nextToStart(concurrent: 3).map(\.chapterID), ["c2", "c3"])
    }

    func testAskingAgainRetriesAFailedDownloadAtTheBack() {
        var index = DownloadIndex()
        index.enqueue([chapter(1), chapter(2)], seriesTitle: "", owner: alice, now: now)
        index.setState(.failed, for: DownloadKey(chapter(1)), error: "Server unreachable")
        XCTAssertEqual(index[DownloadKey(chapter(1))]?.lastError, "Server unreachable")
        index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
        XCTAssertEqual(index[DownloadKey(chapter(1))]?.state, .queued)
        XCTAssertNil(index[DownloadKey(chapter(1))]?.lastError)
        XCTAssertEqual(index.order.map(\.chapterID), ["c2", "c1"])
    }

    func testWaitingAndInterruptedDownloadsAreLookedAtAgain() {
        var index = DownloadIndex()
        index.enqueue([chapter(1), chapter(2), chapter(3)], seriesTitle: "", owner: alice, now: now)
        index.setState(.downloading, for: DownloadKey(chapter(1)))
        index.setState(.waitingForSpace, for: DownloadKey(chapter(2)))
        index.setState(.waitingForNetwork, for: DownloadKey(chapter(3)))
        index.resetInterrupted()
        XCTAssertEqual(index[DownloadKey(chapter(1))]?.state, .queued)
        index.requeueWaiting()
        XCTAssertEqual(index.pending.map(\.state), [.queued, .queued, .queued])
    }

    /// A download runs with the login of someone who asked for it, whoever
    /// is reading now.
    func testADownloadRunsForWhoeverAskedForIt() {
        var index = DownloadIndex()
        index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
        index.cacheForLookAhead([chapter(2)], seriesTitle: "", profile: alice, now: now)
        for c in [chapter(1), chapter(2)] {
            XCTAssertEqual(index[DownloadKey(c)]?.requester(active: alice), alice)
            XCTAssertEqual(index[DownloadKey(c)]?.requester(active: bob), alice)
        }
        index.enqueue([chapter(1)], seriesTitle: "", owner: bob, now: now)
        XCTAssertEqual(index[DownloadKey(chapter(1))]?.requester(active: bob), bob, "both asked: whoever reads now")
        XCTAssertEqual(index[DownloadKey(chapter(1))]?.requester(active: alice), alice)
    }

    func testSeriesGroupingNewestFirstChaptersInReadingOrder() {
        var index = DownloadIndex()
        index.enqueue([chapter(2), chapter(1)], seriesTitle: "Harbor Lights", owner: alice, now: now)
        index.enqueue([chapter(1, series: "s2")], seriesTitle: "Paper Moons", owner: alice, now: now.addingTimeInterval(60))
        let series = index.series(for: alice)
        XCTAssertEqual(series.map(\.title), ["Paper Moons", "Harbor Lights"])
        XCTAssertEqual(series[1].chapters.map(\.key.chapterID), ["c1", "c2"])
        XCTAssertEqual(index.series(for: alice, servers: []).count, 0)
    }

    func testCompleteOnlyForAnOwner() {
        var index = DownloadIndex()
        index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
        let key = DownloadKey(chapter(1))
        XCTAssertFalse(index.isComplete(key, for: alice))
        index.setState(.complete, for: key, now: now)
        XCTAssertTrue(index.isComplete(key, for: alice))
        XCTAssertFalse(index.isComplete(key, for: bob))
        XCTAssertEqual(index[key]?.completedAt, now)
    }

    func testIndexSurvivesUnknownStatesAndLostOrder() throws {
        let key = #"{"serverID":"\#(server.uuidString)","seriesID":"s1","chapterID":"c1"}"#
        let json = #"{"entries":[{"key":\#(key),"state":"fromTheFuture","owners":["\#(alice.uuidString)"]},{"broken":true}],"order":[]}"#
        let index = try JSONDecoder.downloads.decode(DownloadIndex.self, from: Data(json.utf8))
        XCTAssertEqual(index.entries.count, 1)
        XCTAssertEqual(index.entries.values.first?.state, .queued)
        XCTAssertEqual(index.order.count, 1)
    }

    func testFraction() {
        var e = DownloadEntry(key: DownloadKey(chapter(1)), seriesTitle: "", chapterTitle: "", chapterNumber: 1,
                              owners: [alice], pagesDone: 3, pageCount: 12, bytes: 900, addedAt: now)
        XCTAssertEqual(e.fraction, 0.25)
        XCTAssertEqual(e.bytesPerPage, 300)
        e.pageCount = 0
        XCTAssertEqual(e.fraction, 0)
    }

    // MARK: Download menu

    func testChoices() {
        let d = detail([chapter(1, read: true), chapter(2, lastPage: 4), chapter(3), chapter(4, format: .epub),
                        chapter(5), chapter(6, read: true), chapter(7)])
        // Books (c4) are picked like any chapter.
        XCTAssertEqual(DownloadChoice.all.chapters(in: d).map(\.id), ["c1", "c2", "c3", "c4", "c5", "c6", "c7"])
        XCTAssertEqual(DownloadChoice.unread.chapters(in: d).map(\.id), ["c2", "c3", "c4", "c5", "c7"])
        // From the half-read chapter on.
        XCTAssertEqual(DownloadChoice.nextUnread(3).chapters(in: d).map(\.id), ["c2", "c3", "c4"])
        XCTAssertEqual(DownloadChoice.nextUnread(0).chapters(in: d), [])
        XCTAssertEqual(DownloadChoice.nextUnread(5).title, "Next 5 Unread")
    }

    // MARK: Remove After Reading

    func testRemoveAfterReading() {
        var e = DownloadEntry(key: DownloadKey(chapter(1)), seriesTitle: "", chapterTitle: "", chapterNumber: 1,
                              owners: [alice], state: .complete, addedAt: now)
        let finished = now
        XCTAssertFalse(RemoveAfterReading.off.shouldRemove(e, finishedAt: finished, now: now.addingTimeInterval(1e7)))
        XCTAssertTrue(RemoveAfterReading.afterFinishing.shouldRemove(e, finishedAt: finished, now: now))
        XCTAssertFalse(RemoveAfterReading.oneDay.shouldRemove(e, finishedAt: finished, now: now.addingTimeInterval(3600)))
        XCTAssertTrue(RemoveAfterReading.oneDay.shouldRemove(e, finishedAt: finished, now: now.addingTimeInterval(86_400)))
        XCTAssertFalse(RemoveAfterReading.oneWeek.shouldRemove(e, finishedAt: nil, now: now))
        e.state = .downloading
        XCTAssertFalse(RemoveAfterReading.afterFinishing.shouldRemove(e, finishedAt: finished, now: now))
    }

    // MARK: Settings, space, network

    func testSettingsDecodeTolerantly() throws {
        let s = try JSONDecoder().decode(DownloadSettings.self, from: Data(#"{"limitMB":-5,"allowsCellular":"yes"}"#.utf8))
        XCTAssertEqual(s, DownloadSettings())
        XCTAssertNil(DownloadSettings(limitMB: 0).limitBytes)
        XCTAssertEqual(DownloadSettings.label(forLimit: 0), "No Limit")
        XCTAssertEqual(DownloadSettings.label(forLimit: 5000), "5 GB")
    }

    func testSpaceRule() {
        XCTAssertEqual(DownloadSpace.estimate(pageCount: 10, averagePageBytes: nil), 4_000_000)
        XCTAssertTrue(DownloadSpace.canStart(estimatedBytes: 10, usedBytes: 0, limitBytes: nil, freeBytes: nil))
        XCTAssertFalse(DownloadSpace.canStart(estimatedBytes: 600, usedBytes: 500, limitBytes: 1000, freeBytes: nil))
        XCTAssertFalse(DownloadSpace.canStart(estimatedBytes: 100_000_000, usedBytes: 0, limitBytes: nil, freeBytes: 550_000_000))
        XCTAssertTrue(DownloadSpace.canStart(estimatedBytes: 10_000_000, usedBytes: 0, limitBytes: nil, freeBytes: 550_000_000))
    }

    func testNetworkRule() {
        let wifi = DownloadNetwork(isOnline: true)
        let cell = DownloadNetwork(isOnline: true, isCellular: true)
        XCTAssertTrue(wifi.allowsDownloads(DownloadSettings()))
        XCTAssertFalse(cell.allowsDownloads(DownloadSettings()))
        XCTAssertTrue(cell.allowsDownloads(DownloadSettings(allowsCellular: true)))
        XCTAssertFalse(DownloadNetwork(isOnline: true, isConstrained: true).allowsDownloads(DownloadSettings(allowsCellular: true)))
        XCTAssertFalse(DownloadNetwork(isOnline: false).allowsDownloads(DownloadSettings()))
    }

    /// Waiting downloads go on by themselves as soon as the network or the
    /// setting allows them; a paused one stays paused.
    func testWaitingDownloadsFollowTheNetworkRule() {
        var index = DownloadIndex()
        index.enqueue([chapter(1), chapter(2), chapter(3)], seriesTitle: "", owner: alice, now: now)
        let keys = [1, 2, 3].map { DownloadKey(chapter($0)) }
        index.setState(.downloading, for: keys[0])
        index.pause([keys[2]])
        func states() -> [DownloadState?] { keys.map { index[$0]?.state } }
        let cellular = DownloadNetwork(isOnline: true, isCellular: true)

        XCTAssertEqual(index.follow(cellular, settings: DownloadSettings()), [keys[0]], "the running one stops")
        XCTAssertEqual(states(), [.waitingForNetwork, .waitingForNetwork, .paused])
        XCTAssertEqual(index.follow(cellular, settings: DownloadSettings(allowsCellular: true)), [])
        XCTAssertEqual(states(), [.queued, .queued, .paused], "allowed now: they go on by themselves")

        // The Look-Ahead Cache may use cellular, and what waits for room
        // keeps saying so.
        index.cacheForLookAhead([chapter(2)], seriesTitle: "", profile: alice, now: now)
        index.setState(.waitingForSpace, for: keys[2])
        index.follow(cellular, settings: DownloadSettings())
        XCTAssertEqual(states(), [.waitingForNetwork, .queued, .waitingForSpace])
        index.follow(DownloadNetwork(isOnline: true, isConstrained: true), settings: DownloadSettings(allowsCellular: true))
        XCTAssertEqual(states(), [.waitingForNetwork, .waitingForNetwork, .waitingForSpace])
    }

    /// A stopped run says nothing about its chapter, whatever its last page
    /// ended with (a PDF page finds its file gone).
    func testAStoppedRunLeavesItsChapterAsItIs() {
        let wifi = DownloadNetwork(isOnline: true)
        func ended(in state: DownloadState, _ error: Error, stopped: Bool = false, _ network: DownloadNetwork) -> DownloadState? {
            var index = DownloadIndex()
            index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
            index.setState(state, for: DownloadKey(chapter(1)))
            index.runEnded(DownloadKey(chapter(1)), error: error, stopped: stopped, network: network, settings: DownloadSettings())
            return index[DownloadKey(chapter(1))]?.state
        }
        XCTAssertEqual(ended(in: .queued, MangaError.notFound, stopped: true, wifi), .queued)
        XCTAssertEqual(ended(in: .paused, MangaError.unauthorized, stopped: true, wifi), .paused)
        XCTAssertEqual(ended(in: .downloading, MangaError.notFound, wifi), .failed)
        XCTAssertEqual(ended(in: .downloading, CancellationError(), wifi), .queued)
        XCTAssertEqual(ended(in: .downloading, URLError(.notConnectedToInternet), DownloadNetwork(isOnline: false)), .waitingForNetwork)
        XCTAssertEqual(ended(in: .downloading, MangaError.notFound, DownloadNetwork(isOnline: true, isCellular: true)), .waitingForNetwork)
    }

    /// iOS keeps to the rule too, while the app is suspended.
    func testRequestsCarryTheCellularRule() {
        let request = URLRequest(url: URL(string: "http://kavita.local/page/1")!)
        let wifiOnly = request.forDownload(allowsCellular: false), any = request.forDownload(allowsCellular: true)
        XCTAssertFalse(wifiOnly.allowsCellularAccess)
        XCTAssertTrue(any.allowsCellularAccess)
        #if canImport(Darwin)
        XCTAssertFalse(wifiOnly.allowsExpensiveNetworkAccess)
        XCTAssertFalse(wifiOnly.allowsConstrainedNetworkAccess)
        XCTAssertTrue(any.allowsExpensiveNetworkAccess)
        XCTAssertFalse(any.allowsConstrainedNetworkAccess, "never in Low Data Mode")
        #endif
    }

    func testWhatAWaitingDownloadWaitsFor() {
        XCTAssertEqual(DownloadNetwork(isOnline: true, isCellular: true).awaited, "Wi-Fi")
        XCTAssertEqual(DownloadNetwork(isOnline: true, isConstrained: true).awaited, "Low Data Mode to end")
        XCTAssertEqual(DownloadNetwork(isOnline: true, isCellular: true, isConstrained: true).awaited, "Low Data Mode to end")
        XCTAssertEqual(DownloadNetwork(isOnline: false).awaited, "network")
    }

    // MARK: Disk

    func makeStore() -> (DownloadStore, URL) {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("downloads-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return (DownloadStore(directory: dir), dir)
    }

    let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3])
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])

    func testStoreSavesPagesByIndexAndOpensOnlyCompleteChapters() throws {
        let (store, dir) = makeStore()
        let c = chapter(1, pages: 2)
        let key = DownloadKey(c)
        store.mutate { $0.enqueue([c], seriesTitle: "Harbor Lights", owner: alice, now: now) }
        store.saveSeries(detail([c]))
        let p0 = try store.writePage(jpeg, index: 0, size: PageSize(width: 800, height: 1200), for: key)
        let p1 = try store.writePage(png, index: 1, size: nil, for: key)
        XCTAssertEqual([p0.file, p1.file], ["0001.jpg", "0002.png"])
        try store.saveManifest(DownloadedChapter(chapter: c, pages: [p1, p0]), for: key)
        XCTAssertEqual(store.pagesOnDisk(key).count, 2)
        XCTAssertEqual(store.bytesOnDisk(key) > jpeg.count + png.count, true) // + chapter.json
        XCTAssertNil(store.offlinePages(key), "not complete yet")
        store.mutate { $0.setState(.complete, for: key, now: now) }
        let pages = try XCTUnwrap(store.offlinePages(key))
        XCTAssertEqual(pages.map(\.index), [0, 1])
        XCTAssertTrue(pages.allSatisfy(\.url.isFileURL))
        XCTAssertEqual(pages[0].size, PageSize(width: 800, height: 1200))
        // No server URL or API key is ever on disk.
        XCTAssertEqual(store.series(SeriesRef(serverID: server, seriesID: "s1"))?.summary.title, "Harbor Lights")

        // A file gone missing means it doesn't open offline.
        try FileManager.default.removeItem(at: pages[1].url)
        XCTAssertNil(store.offlinePages(key))

        // The index survives a relaunch.
        let reopened = DownloadStore(directory: dir)
        XCTAssertEqual(reopened.index[key]?.state, .complete)
    }

    /// A favorite's page, kept with no download, survives the launch sweep.
    func testFavoritePagesOutliveTheLaunchSweep() {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("pages-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        let dir = base.appendingPathComponent("Downloads")
        let store = DownloadStore(directory: dir)
        store.mutate { $0.enqueue([chapter(2, series: "s2")], seriesTitle: "Other", owner: alice, now: now) }
        store.savePage(detail([chapter(1)]))
        let ref = SeriesRef(serverID: server, seriesID: "s1")
        XCTAssertNil(store.series(ref), "not a download")
        XCTAssertEqual(DownloadStore(directory: dir).page(ref)?.chapters.map(\.id), ["c1"])
        store.removePages(server: server)
        XCTAssertNil(store.page(ref), "a removed server's pages go")
    }

    /// Folders the index doesn't name (a crash between deleting the entry
    /// and its files, an old build's leftovers) go at launch; a damaged
    /// index never sweeps anything.
    func testLaunchSweepsFoldersTheIndexDoesntName() throws {
        let (store, dir) = makeStore()
        let kept = chapter(1, pages: 1)
        store.mutate { $0.enqueue([kept], seriesTitle: "Harbor Lights", owner: alice, now: now) }
        let page = try store.writePage(jpeg, index: 0, size: nil, for: DownloadKey(kept))
        try store.saveManifest(DownloadedChapter(chapter: kept, pages: [page]), for: DownloadKey(kept))
        let fm = FileManager.default
        let strayChapter = store.seriesDirectory(kept.seriesRef).appendingPathComponent("stray", isDirectory: true)
        let strayServer = dir.appendingPathComponent(UUID().uuidString, isDirectory: true)
        for folder in [strayChapter, strayServer] { try fm.createDirectory(at: folder, withIntermediateDirectories: true) }

        _ = DownloadStore(directory: dir)
        XCTAssertFalse(fm.fileExists(atPath: strayChapter.path))
        XCTAssertFalse(fm.fileExists(atPath: strayServer.path))
        XCTAssertEqual(store.pagesOnDisk(DownloadKey(kept)).count, 1, "named downloads stay")

        // An index that can't be read whole deletes nothing: not JSON, valid
        // JSON with no entries, or entries this build can't read.
        let indexFile = dir.appendingPathComponent("index.json")
        let good = try Data(contentsOf: indexFile)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: good) as? [String: Any])
        var entries = try XCTUnwrap(object["entries"] as? [Any])
        entries.append(["from": "a newer build"])
        object["entries"] = entries
        for damaged in [Data("not json".utf8), Data("{}".utf8), try JSONSerialization.data(withJSONObject: object)] {
            try damaged.write(to: indexFile)
            _ = DownloadStore(directory: dir)
            XCTAssertEqual(store.pagesOnDisk(DownloadKey(kept)).count, 1, "a partly read index deleted downloads")
        }
    }

    /// Saves `count` pages of a chapter with its manifest.
    private func save(_ c: Chapter, pages count: Int, in store: DownloadStore) throws {
        let pages = try (0..<count).map { try store.writePage(jpeg, index: $0, size: nil, for: DownloadKey(c)) }
        try store.saveManifest(DownloadedChapter(chapter: c, pages: pages), for: DownloadKey(c))
    }

    /// Downloads outlive an index that can't be read: they're found again
    /// on disk, and neither that launch nor the next deletes one.
    func testDownloadsOutliveADamagedIndex() throws {
        let newer = Data(#"{"entries":[{"from":"a newer build"}],"order":[]}"#.utf8)
        for damaged in [Data("not json".utf8), Data("{}".utf8), newer] {
            let (store, dir) = makeStore()
            let whole = chapter(1, pages: 1), half = chapter(3, pages: 2)
            store.mutate { $0.enqueue([whole, half], seriesTitle: "Harbor Lights", owner: alice, now: now) }
            store.saveSeries(detail([whole, half]))
            try save(whole, pages: 1, in: store)
            try save(half, pages: 1, in: store)
            let file = dir.appendingPathComponent("index.json")
            try damaged.write(to: file)

            // This launch downloads something else, which saves the index;
            // the next one reads it whole.
            DownloadStore(directory: dir, recoveringFor: alice)
                .mutate { $0.enqueue([chapter(2, series: "s2")], seriesTitle: "Other", owner: alice, now: now) }
            let next = DownloadStore(directory: dir, recoveringFor: alice)
            XCTAssertEqual(next.offlinePages(DownloadKey(whole))?.count, 1, "a whole chapter still opens")
            XCTAssertEqual(next.index[DownloadKey(whole)]?.owners, [alice])
            XCTAssertEqual(next.index[DownloadKey(whole)]?.seriesTitle, "Harbor Lights")
            XCTAssertGreaterThan(next.index[DownloadKey(whole)]?.bytes ?? 0, 0)
            XCTAssertEqual(next.index[DownloadKey(half)]?.state, .queued, "a partial one goes on")
            XCTAssertEqual(next.pagesOnDisk(DownloadKey(half)).count, 1)
            XCTAssertEqual(next.index.entries.count, 3)
            XCTAssertEqual(try? Data(contentsOf: file.appendingPathExtension("unreadable")), damaged)
        }
    }

    /// Entries that can still be read stay as they are; the others come back.
    func testRecoveryKeepsWhatTheIndexStillSays() throws {
        let (store, dir) = makeStore()
        let bobs = chapter(1, pages: 1), lost = chapter(2, pages: 1)
        store.mutate {
            $0.enqueue([bobs], seriesTitle: "Harbor Lights", owner: bob, now: now)
            $0.setState(.complete, for: DownloadKey(bobs), now: now)
        }
        try save(bobs, pages: 1, in: store)
        try save(lost, pages: 1, in: store)
        let file = dir.appendingPathComponent("index.json")
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        object["entries"] = try XCTUnwrap(object["entries"] as? [Any]) + [["from": "a newer build"]]
        try JSONSerialization.data(withJSONObject: object).write(to: file)

        let next = DownloadStore(directory: dir, recoveringFor: alice)
        XCTAssertEqual(next.index[DownloadKey(bobs)]?.owners, [bob])
        XCTAssertEqual(next.index[DownloadKey(bobs)]?.completedAt, now)
        XCTAssertEqual(next.index[DownloadKey(lost)]?.owners, [alice])
        XCTAssertEqual(next.index[DownloadKey(lost)]?.state, .complete)
    }

    /// An empty index beside chapters on disk (a damaged one was saved over)
    /// finds them too. Deleted downloads stay deleted.
    func testAnEmptyIndexFindsTheChaptersOnDisk() throws {
        let (store, dir) = makeStore()
        let c = chapter(1, pages: 1), key = DownloadKey(c)
        try save(c, pages: 1, in: store)
        try Data(#"{"entries":[],"order":[]}"#.utf8).write(to: dir.appendingPathComponent("index.json"))
        XCTAssertEqual(DownloadStore(directory: dir).index.entries.count, 0)

        let found = DownloadStore(directory: dir, recoveringFor: alice)
        XCTAssertNotNil(found.offlinePages(key))
        found.deleteFiles(found.mutate { $0.removeAll() })
        XCTAssertEqual(DownloadStore(directory: dir, recoveringFor: alice).index.entries.count, 0)
    }

    func testRelaunchRequeuesInterruptedDownloads() {
        let (store, dir) = makeStore()
        let key = DownloadKey(chapter(1))
        store.mutate { index in
            index.enqueue([chapter(1)], seriesTitle: "", owner: alice, now: now)
            index.setState(.downloading, for: key)
        }
        XCTAssertEqual(DownloadStore(directory: dir).index[key]?.state, .queued)
    }

    func testDeletingTheLastChapterRemovesTheSeriesFolder() throws {
        let (store, dir) = makeStore()
        let c1 = chapter(1), c2 = chapter(2)
        store.mutate { $0.enqueue([c1, c2], seriesTitle: "", owner: alice, now: now) }
        store.saveSeries(detail([c1, c2]))
        _ = try store.writePage(jpeg, index: 0, size: nil, for: DownloadKey(c1))
        _ = try store.writePage(jpeg, index: 0, size: nil, for: DownloadKey(c2))
        let gone = store.mutate { $0.remove([DownloadKey(c1)], owner: alice) }
        store.deleteFiles(gone)
        let fm = FileManager.default
        XCTAssertFalse(fm.fileExists(atPath: store.chapterDirectory(DownloadKey(c1)).path))
        XCTAssertNotNil(store.series(c1.seriesRef), "series stays while a chapter is left")
        store.deleteFiles(store.mutate { $0.removeAll() })
        XCTAssertFalse(fm.fileExists(atPath: store.seriesDirectory(c1.seriesRef).path))
        XCTAssertFalse(fm.fileExists(atPath: dir.appendingPathComponent(server.uuidString).path))
    }

    func testImageExtensions() {
        XCTAssertEqual(DownloadStore.imageExtension(jpeg), "jpg")
        XCTAssertEqual(DownloadStore.imageExtension(png), "png")
        XCTAssertEqual(DownloadStore.imageExtension(Data("GIF89a".utf8)), "gif")
        XCTAssertEqual(DownloadStore.imageExtension(Data("RIFF\0\0\0\0WEBPVP8 ".utf8)), "webp")
        XCTAssertEqual(DownloadStore.imageExtension(Data([0, 0, 0, 0x1C]) + Data("ftypavif".utf8)), "avif")
        XCTAssertEqual(DownloadStore.imageExtension(Data()), "img")
    }
}
