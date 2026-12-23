import XCTest
@testable import MangaCore

/// Look-Ahead Cache (docs/DOWNLOADS.md §6f): the next chapters of the series
/// being read, kept apart from downloads.
final class LookAheadCacheTests: XCTestCase {
    let server = UUID()
    let alice = UUID()
    let bob = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func ref(_ id: String = "12") -> SeriesRef { SeriesRef(serverID: server, seriesID: id) }

    func detail(_ id: String = "12", read: Int, total: Int = 12) -> SeriesDetail {
        let r = ref(id)
        let chapters = (1...total).map { n in
            Chapter(id: "\(id)-c\(n)", seriesRef: r, title: "Chapter \(n)", number: Double(n),
                    pageCount: 20, lastPageRead: n <= read ? 19 : 0, isRead: n <= read)
        }
        return SeriesDetail(summary: SeriesSummary(ref: r, title: "Lantern \(id)", coverURL: nil), synopsis: nil,
                            authors: [], genres: [], status: nil, chapters: chapters)
    }

    func ids(_ chapters: [Chapter]) -> [String] { chapters.map(\.id) }

    // MARK: Window and plan

    func testWindowStartsAtTheContinuePoint() {
        XCTAssertEqual(ids(LookAheadCache.window(detail(read: 4), count: 3)), ["12-c5", "12-c6", "12-c7"])
        XCTAssertEqual(ids(LookAheadCache.window(detail(read: 10), count: 5)), ["12-c11", "12-c12"])
        XCTAssertEqual(LookAheadCache.window(detail(read: 4), count: 0), [])
    }

    func testPlanCachesTheWindowAndDropsWhatWasReadPast() {
        var index = DownloadIndex()
        var plan = LookAheadCache.plan(detail(read: 4), count: 3, index: index, profile: alice)
        XCTAssertEqual(ids(plan.toCache), ["12-c5", "12-c6", "12-c7"])
        XCTAssertEqual(plan.toDrop, [])
        index.cacheForLookAhead(plan.toCache, seriesTitle: "Lantern", profile: alice, now: now)

        // Two chapters later: c5 and c6 go, c8 and c9 come.
        plan = LookAheadCache.plan(detail(read: 6), count: 3, index: index, profile: alice)
        XCTAssertEqual(ids(plan.toCache), ["12-c8", "12-c9"])
        XCTAssertEqual(plan.toDrop.map(\.chapterID), ["12-c5", "12-c6"])

        // Another profile's cache is its own.
        XCTAssertEqual(ids(LookAheadCache.plan(detail(read: 4), count: 3, index: index, profile: bob).toCache),
                       ["12-c5", "12-c6", "12-c7"])
    }

    func testAtMostThreeSeriesTheOldestGoes() {
        var index = DownloadIndex()
        for (i, id) in ["a", "b", "c"].enumerated() {
            let d = detail(id, read: 0)
            index.cacheForLookAhead(Array(d.chapters.prefix(2)), seriesTitle: id, profile: alice,
                                 now: now.addingTimeInterval(Double(i)))
        }
        let plan = LookAheadCache.plan(detail("d", read: 0), count: 2, index: index, profile: alice)
        XCTAssertEqual(plan.toDrop.map(\.chapterID), ["a-c1", "a-c2"], "a is the oldest of the other three")
        XCTAssertEqual(LookAheadCache.seriesToTopUp(reading: ref("d"), index: index, profile: alice),
                       [ref("d"), ref("c"), ref("b")])
        XCTAssertEqual(LookAheadCache.seriesToTopUp(reading: nil, index: index, profile: alice),
                       [ref("c"), ref("b"), ref("a")])
    }

    // MARK: Apart from downloads

    func testCachingADownloadedChapterOnlyAddsTheClaim() {
        var index = DownloadIndex()
        let d = detail(read: 0)
        index.enqueue([d.chapters[0]], seriesTitle: "Lantern", owner: alice, now: now)
        let key = DownloadKey(d.chapters[0])
        index.setState(.complete, for: key, now: now)
        let added = index.cacheForLookAhead(Array(d.chapters.prefix(2)), seriesTitle: "Lantern", profile: alice, now: now)
        XCTAssertEqual(added.map(\.chapterID), ["12-c2"], "Only the chapter not on the device is queued")
        XCTAssertEqual(index[key]?.state, .complete)
        XCTAssertEqual(index[key]?.cachedFor, [alice])
        // The Downloads screen sees only the download.
        XCTAssertEqual(index.entries(for: alice).map(\.key), [key])
        // A chapter cached first and downloaded later isn't downloaded twice.
        let second = DownloadKey(d.chapters[1])
        index.setState(.complete, for: second, now: now)
        XCTAssertEqual(index.enqueue([d.chapters[1]], seriesTitle: "Lantern", owner: alice, now: now), [])
        XCTAssertTrue(index.isComplete(second, for: alice))
    }

    func testRemoveAfterReadingKeepsTheCachedFiles() {
        var index = DownloadIndex()
        let d = detail(read: 0)
        let key = DownloadKey(d.chapters[0])
        index.enqueue([d.chapters[0]], seriesTitle: "Lantern", owner: alice, now: now)
        index.cacheForLookAhead([d.chapters[0]], seriesTitle: "Lantern", profile: alice, now: now)
        index.setState(.complete, for: key, now: now)
        // Remove After Reading: the download goes, the cache keeps the files.
        XCTAssertEqual(index.removeRead([key], owner: alice) { _ in false }, [])
        XCTAssertFalse(index.isComplete(key, for: alice))
        XCTAssertTrue(index.isReadable(key, for: alice))
        XCTAssertFalse(index.isReadable(key, for: bob))
        XCTAssertTrue(index[key]?.isLookAheadCacheOnly ?? false)
        // The person deleting it lets both go.
        index.enqueue([d.chapters[0]], seriesTitle: "Lantern", owner: alice, now: now)
        XCTAssertEqual(index.remove([key], owner: alice), [key])
    }

    func testClearingKeepsDownloadsAndDropsCacheOnlyChapters() {
        var index = DownloadIndex()
        let d = detail(read: 0)
        index.enqueue([d.chapters[0]], seriesTitle: "Lantern", owner: alice, now: now)
        index.cacheForLookAhead(Array(d.chapters.prefix(3)), seriesTitle: "Lantern", profile: alice, now: now)
        index.cacheForLookAhead([d.chapters[2]], seriesTitle: "Lantern", profile: bob, now: now)
        index.update(DownloadKey(d.chapters[0])) { $0.bytes = 100 }
        index.update(DownloadKey(d.chapters[1])) { $0.bytes = 40 }
        XCTAssertEqual(index.downloadBytes, 100)
        XCTAssertEqual(index.lookAheadCacheBytes, 40)
        XCTAssertEqual(index.totalBytes, 140)

        // Bob's profile is removed: his claim goes, Alice's stays.
        XCTAssertEqual(index.removeOwner(bob), [])
        XCTAssertEqual(index[DownloadKey(d.chapters[2])]?.cachedFor, [alice])

        let gone = index.clearLookAheadCache()
        XCTAssertEqual(gone.map(\.chapterID), ["12-c2", "12-c3"])
        XCTAssertEqual(index.entries.keys.map(\.chapterID), ["12-c1"])
        XCTAssertEqual(index[DownloadKey(d.chapters[0])]?.cachedFor, [])
        XCTAssertEqual(index.order.map(\.chapterID), ["12-c1"])
    }

    func testDroppingFromTheCacheLeavesDownloads() {
        var index = DownloadIndex()
        let d = detail(read: 0)
        index.enqueue([d.chapters[0]], seriesTitle: "Lantern", owner: alice, now: now)
        index.cacheForLookAhead(Array(d.chapters.prefix(2)), seriesTitle: "Lantern", profile: alice, now: now)
        let gone = index.dropFromLookAheadCache(d.chapters.prefix(2).map(DownloadKey.init), profile: alice)
        XCTAssertEqual(gone.map(\.chapterID), ["12-c2"])
        XCTAssertNotNil(index[DownloadKey(d.chapters[0])])
    }

    func testAFailedCachedChapterIsTriedAgain() {
        var index = DownloadIndex()
        let d = detail(read: 0)
        index.cacheForLookAhead([d.chapters[0], d.chapters[1]], seriesTitle: "Lantern", profile: alice, now: now)
        index.setState(.failed, for: DownloadKey(d.chapters[0]), error: "timeout")
        // Not by every top-up while the cache holds it, only once it's
        // asked for anew.
        XCTAssertEqual(LookAheadCache.plan(d, count: 2, index: index, profile: alice).toCache, [])
        XCTAssertEqual(index.cacheForLookAhead([d.chapters[0]], seriesTitle: "Lantern", profile: alice, now: now), [])
        XCTAssertEqual(index[DownloadKey(d.chapters[0])]?.state, .queued)
        XCTAssertEqual(index.order.map(\.chapterID), ["12-c2", "12-c1"])
    }

    // MARK: Network, settings, clearing

    func testCacheDownloadsOnCellularButNotInLowDataMode() {
        let d = detail(read: 0)
        let download = DownloadEntry(key: DownloadKey(d.chapters[0]), seriesTitle: "", chapterTitle: "",
                                     chapterNumber: 1, owners: [alice], addedAt: now)
        var cached = download
        cached.cachedFor = [alice]
        let cell = DownloadNetwork(isOnline: true, isCellular: true)
        XCTAssertFalse(cell.allows(download, settings: DownloadSettings()))
        XCTAssertTrue(cell.allows(cached, settings: DownloadSettings()))
        XCTAssertFalse(DownloadNetwork(isOnline: true, isConstrained: true).allows(cached, settings: DownloadSettings()))
        XCTAssertFalse(DownloadNetwork(isOnline: false).allows(cached, settings: DownloadSettings()))
    }

    func testSettingDecodesTolerantly() throws {
        func decode(_ json: String) throws -> DownloadSettings {
            try JSONDecoder().decode(DownloadSettings.self, from: Data(json.utf8))
        }
        XCTAssertEqual(try decode(#"{"allowsCellular": true}"#).lookAheadCache, 0)
        XCTAssertEqual(try decode(#"{"lookAheadCache": 4}"#).lookAheadCache, 3)
        XCTAssertEqual(try decode(#"{"lookAheadCache": "lots"}"#).lookAheadCache, 0)
        let saved = DownloadSettings(lookAheadCache: 10)
        XCTAssertEqual(try JSONDecoder().decode(DownloadSettings.self, from: JSONEncoder().encode(saved)), saved)
        XCTAssertEqual(LookAheadCache.title(0), "Off")
        XCTAssertEqual(LookAheadCache.title(5), "Next 5")
    }

    func testEntryClaimsSurviveSaving() throws {
        var index = DownloadIndex()
        index.cacheForLookAhead([detail(read: 0).chapters[0]], seriesTitle: "Lantern", profile: alice, now: now)
        let data = try JSONEncoder.downloads.encode(index)
        let back = try JSONDecoder.downloads.decode(DownloadIndex.self, from: data)
        XCTAssertEqual(back, index)
        // Saved before the Look-Ahead Cache existed: no claims.
        let key = #"{"serverID":"\#(server.uuidString)","seriesID":"s1","chapterID":"c1"}"#
        let old = try JSONDecoder.downloads.decode(DownloadIndex.self, from: Data(#"{"entries":[{"key":\#(key),"owners":["\#(alice.uuidString)"]}]}"#.utf8))
        XCTAssertEqual(old.entries.values.first?.cachedFor, [])
    }

    func testClearsAfterTwoHoursAway() {
        XCTAssertFalse(LookAheadCache.shouldClear(awaySince: now.addingTimeInterval(-3600), now: now))
        XCTAssertTrue(LookAheadCache.shouldClear(awaySince: now.addingTimeInterval(-2 * 3600), now: now))
        XCTAssertFalse(LookAheadCache.shouldClear(awaySince: nil, now: now), "foreground when it stopped")
    }

    func testAnOpenReaderKeepsTheCacheUntilItCloses() {
        let long = now.addingTimeInterval(-3 * 3600)
        XCTAssertEqual(LookAheadCache.afterAway(since: long, whileReading: true, now: now), .clearWhenTheReaderCloses)
        XCTAssertEqual(LookAheadCache.afterAway(since: long, whileReading: false, now: now), .clear)
        // Ten seconds away, then hours of reading: the time away is used up at once.
        XCTAssertEqual(LookAheadCache.afterAway(since: now.addingTimeInterval(-10), whileReading: true, now: now), .keep)
    }
}
