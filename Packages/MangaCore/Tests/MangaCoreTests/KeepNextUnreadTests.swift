import XCTest
@testable import MangaCore

/// Keep Next Chapters Downloaded (docs/DOWNLOADS.md §2) and when the app
/// syncs after coming back online (§5).
final class KeepNextUnreadTests: XCTestCase {
    let server = UUID()
    let alice = UUID()
    let bob = UUID()
    var ref: SeriesRef { SeriesRef(serverID: server, seriesID: "12") }

    func detail(read: Int, total: Int = 12, lastPageOfNext: Int = 0) -> SeriesDetail {
        var chapters: [Chapter] = []
        for n in 1...total {
            let isRead: Bool = n <= read
            var lastPage: Int = isRead ? 19 : 0
            if n == read + 1 { lastPage = lastPageOfNext }
            let chapter = Chapter(id: "c\(n)", seriesRef: ref, title: "Chapter \(n)", number: Double(n),
                                  pageCount: 20, lastPageRead: lastPage, isRead: isRead)
            chapters.append(chapter)
        }
        return SeriesDetail(summary: SeriesSummary(ref: ref, title: "Lantern", coverURL: nil), synopsis: nil,
                            authors: [], genres: [], status: nil, chapters: chapters)
    }

    // MARK: Settings

    func testDefaultOffOverrideAndReset() {
        var state = AppState()
        XCTAssertEqual(state.keepNextUnread(for: ref, profile: alice), KeepNextUnreadChoice(value: 0, isOverride: false, profileDefault: 0))
        XCTAssertEqual(state.keepNextUnread(for: ref, profile: alice).subtitle, "Default (Off)")
        state.setKeepNextUnreadDefault(3, profile: alice)
        XCTAssertEqual(state.keepNextUnread(for: ref, profile: alice).subtitle, "Default (3)")
        state.setKeepNextUnread(10, for: ref, profile: alice)
        XCTAssertEqual(state.keepNextUnread(for: ref, profile: alice).subtitle, "10")
        XCTAssertEqual(state.keepNextUnreadSeries(profile: alice), [ref])
        // The series' own Off is an override too, but it isn't listed.
        state.setKeepNextUnread(0, for: ref, profile: alice)
        XCTAssertTrue(state.keepNextUnread(for: ref, profile: alice).isOverride)
        XCTAssertEqual(state.keepNextUnreadSeries(profile: alice), [])
        state.setKeepNextUnread(nil, for: ref, profile: alice)
        XCTAssertEqual(state.keepNextUnread(for: ref, profile: alice).value, 3)
        XCTAssertEqual(state.keepNextUnread(for: ref, profile: bob).value, 0)
        state.setKeepNextUnreadDefault(0, profile: alice)
        XCTAssertNil(state.profileData[alice.uuidString]?.downloads, "Back to Off saves nothing")
    }

    func testOddCountsSnapToOfferedOnes() throws {
        XCTAssertEqual(KeepNextUnread.nearest(2), 1)
        XCTAssertEqual(KeepNextUnread.nearest(4), 3)
        XCTAssertEqual(KeepNextUnread.nearest(50), 10)
        XCTAssertEqual(KeepNextUnread.nearest(-3), 0)
        let prefs = try JSONDecoder().decode(DownloadPreferences.self, from: Data(#"{"keepNextUnread": 7, "keepNextUnreadOverrides": {"a|1": 2, "a|2": "many"}}"#.utf8))
        XCTAssertEqual(prefs.keepNextUnread, 5)
        XCTAssertEqual(prefs.keepNextUnreadOverrides, ["a|1": 1])
        XCTAssertEqual(SeriesRef(storageKey: "\(server.uuidString)|a|b"), SeriesRef(serverID: server, seriesID: "a|b"))
        XCTAssertNil(SeriesRef(storageKey: "nope"))
    }

    // MARK: Planning

    func testQueuesTheNextUnreadFromTheContinuePoint() {
        let index = DownloadIndex()
        // Chapters 1-4 read: 5, 6, 7 are next.
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 4), count: 3, index: index, profile: alice).map(\.id),
                       ["c5", "c6", "c7"])
        // Half-way through 5: it still counts.
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 4, lastPageOfNext: 8), count: 1, index: index, profile: alice).map(\.id),
                       ["c5"])
        // Near the end only what's left.
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 10), count: 5, index: index, profile: alice).map(\.id),
                       ["c11", "c12"])
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 12), count: 5, index: index, profile: alice), [])
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 0), count: 0, index: index, profile: alice), [])
    }

    func testSkipsWhatTheProfileAlreadyHasInAnyState() {
        var index = DownloadIndex()
        let d = detail(read: 4)
        index.enqueue([d.chapters[4]], seriesTitle: "Lantern", owner: alice)     // c5 queued
        index.enqueue([d.chapters[5]], seriesTitle: "Lantern", owner: alice)     // c6 paused
        index.pause([DownloadKey(d.chapters[5])])
        index.enqueue([d.chapters[6]], seriesTitle: "Lantern", owner: bob)       // c7 only Bob's
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(d, count: 3, index: index, profile: alice).map(\.id), ["c7"])
        // Reading on: the window moves.
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 5), count: 3, index: index, profile: alice).map(\.id),
                       ["c7", "c8"])
    }

    func testOnlySeriesWithADownloadOrTheirOwnSetting() {
        let fromDefault = KeepNextUnreadChoice(value: 3, isOverride: false, profileDefault: 3)
        XCTAssertFalse(KeepNextUnread.applies(fromDefault, hasDownloads: false))
        XCTAssertTrue(KeepNextUnread.applies(fromDefault, hasDownloads: true))
        XCTAssertTrue(KeepNextUnread.applies(KeepNextUnreadChoice(value: 1, isOverride: true, profileDefault: 0), hasDownloads: false))
        XCTAssertFalse(KeepNextUnread.applies(KeepNextUnreadChoice(value: 0, isOverride: true, profileDefault: 5), hasDownloads: true))
    }

    /// Every downloaded chapter read in one sitting: Remove After Reading
    /// empties the series, and the profile default must still keep it.
    func testRemoveAfterReadingKeepsTheSeriesInKeepNext() throws {
        var state = AppState()
        state.setKeepNextUnreadDefault(3, profile: alice)
        state.setRemoveAfterReadingDefault(.afterFinishing, profile: alice)
        let other = SeriesRef(serverID: server, seriesID: "99")
        state.setKeepNextUnread(0, for: other, profile: alice)
        var index = DownloadIndex()
        let d = detail(read: 0, total: 6)
        let otherChapter = Chapter(id: "o1", seriesRef: other, title: "One", number: 1, pageCount: 20, lastPageRead: 19, isRead: true)
        index.enqueue(Array(d.chapters[0..<3]), seriesTitle: "Lantern", owner: alice)
        index.enqueue([otherChapter], seriesTitle: "Other", owner: alice)
        let keys = d.chapters[0..<3].map(DownloadKey.init) + [DownloadKey(otherChapter)]
        for key in keys { index.setState(.complete, for: key) }
        index.markFinished(keys, by: alice, at: Date(timeIntervalSinceNow: -60))

        let due = DownloadRemoval.due(in: index, profile: alice,
                                      rule: { state.removeAfterReading(for: $0, profile: alice).value })
        XCTAssertEqual(due, keys.sorted())
        index.removeRead(due, owner: alice) { state.keepNextUnread(for: $0, profile: alice).value > 0 }
        XCTAssertTrue(index.entries(for: alice).isEmpty)
        // No download left, yet the series still takes part and tops up.
        XCTAssertTrue(index.keepsNext(ref, for: alice))
        XCTAssertTrue(KeepNextUnread.applies(state.keepNextUnread(for: ref, profile: alice),
                                             hasDownloads: index.keepsNext(ref, for: alice)))
        XCTAssertEqual(KeepNextUnread.chaptersToQueue(detail(read: 3, total: 6), count: 3, index: index, profile: alice).map(\.id),
                       ["c4", "c5", "c6"])
        // Keep Next Off for the other series, and another profile: not kept.
        XCTAssertEqual(index.keptForKeepNext(alice), [ref])
        XCTAssertFalse(index.keepsNext(ref, for: bob))
        // It survives a relaunch.
        let loaded = try JSONDecoder.downloads.decode(DownloadIndex.self, from: JSONEncoder.downloads.encode(index))
        XCTAssertTrue(loaded.keepsNext(ref, for: alice))

        // Deleted by hand, the series leaves Keep Next.
        index.enqueue([d.chapters[3]], seriesTitle: "Lantern", owner: alice)
        index.remove([DownloadKey(d.chapters[3])], owner: alice)
        XCTAssertFalse(index.keepsNext(ref, for: alice))
        // So do a removed server or profile, and Delete All.
        index.removeRead(due, owner: alice) { _ in true }
        index.removeServer(server)
        XCTAssertEqual(index.keptForKeepNext(alice), [])
        index.removeRead(due, owner: alice) { _ in true }
        index.removeOwner(alice)
        XCTAssertEqual(index.keptForKeepNext(alice), [])
        index.removeRead(due, owner: alice) { _ in true }
        index.removeAll()
        XCTAssertEqual(index.keptForKeepNext(alice), [])
    }

    // MARK: Sync trigger

    func testSyncsOnceWhenTheNetworkComesBack() {
        var trigger = SyncTrigger(minimumGap: 15)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        // The first path report at launch counts as coming online.
        XCTAssertTrue(trigger.shouldSync(.networkUp, isGuest: false, now: t0))
        // Path updates while already online don't.
        XCTAssertFalse(trigger.shouldSync(.networkUp, isGuest: false, now: t0.addingTimeInterval(60)))
        XCTAssertFalse(trigger.shouldSync(.networkDown, isGuest: false, now: t0.addingTimeInterval(70)))
        // Offline: coming to the foreground does nothing.
        XCTAssertFalse(trigger.shouldSync(.foreground, isGuest: false, now: t0.addingTimeInterval(80)))
        XCTAssertTrue(trigger.shouldSync(.networkUp, isGuest: false, now: t0.addingTimeInterval(90)))
    }

    func testForegroundIsDebouncedAndGuestsNeverSync() {
        var trigger = SyncTrigger(minimumGap: 15)
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertTrue(trigger.shouldSync(.foreground, isGuest: false, now: t0))
        XCTAssertFalse(trigger.shouldSync(.foreground, isGuest: false, now: t0.addingTimeInterval(5)))
        // A flapping network inside the gap makes one sync, not two.
        _ = trigger.shouldSync(.networkDown, isGuest: false, now: t0.addingTimeInterval(6))
        XCTAssertFalse(trigger.shouldSync(.networkUp, isGuest: false, now: t0.addingTimeInterval(8)))
        XCTAssertTrue(trigger.shouldSync(.foreground, isGuest: false, now: t0.addingTimeInterval(20)))

        var guest = SyncTrigger()
        XCTAssertFalse(guest.shouldSync(.networkUp, isGuest: true, now: t0))
        XCTAssertFalse(guest.shouldSync(.foreground, isGuest: true, now: t0.addingTimeInterval(100)))
    }
}
