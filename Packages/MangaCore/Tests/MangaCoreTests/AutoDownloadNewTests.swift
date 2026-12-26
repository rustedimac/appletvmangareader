import XCTest
@testable import MangaCore

/// Auto-Download New Chapters for favorites (docs/DOWNLOADS.md §6e).
final class AutoDownloadNewTests: XCTestCase {
    let server = UUID()
    let alice = UUID()
    let bob = UUID()
    var ref: SeriesRef { SeriesRef(serverID: server, seriesID: "12") }
    var summary: SeriesSummary { SeriesSummary(ref: ref, title: "Lantern", coverURL: nil) }

    /// Chapters `ids` in reading order; those in `read` are read.
    func detail(_ ids: [String], read: Set<String> = []) -> SeriesDetail {
        let chapters = ids.enumerated().map { n, id in
            Chapter(id: id, seriesRef: ref, title: "Chapter \(n + 1)", number: Double(n + 1), pageCount: 20,
                    lastPageRead: read.contains(id) ? 19 : 0, isRead: read.contains(id))
        }
        return SeriesDetail(summary: summary, synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
    }

    func ids(_ range: ClosedRange<Int>) -> [String] { range.map { "c\($0)" } }

    // MARK: Settings

    func testDefaultOffOverrideAndReset() {
        var state = AppState()
        XCTAssertEqual(state.autoDownloadNew(for: ref, profile: alice),
                       AutoDownloadChoice(value: false, isOverride: false, profileDefault: false))
        XCTAssertEqual(state.autoDownloadNew(for: ref, profile: alice).subtitle, "Default (Off)")
        state.setAutoDownloadNewDefault(true, profile: alice)
        XCTAssertEqual(state.autoDownloadNew(for: ref, profile: alice).subtitle, "Default (On)")
        XCTAssertTrue(state.autoDownloadNew(for: ref, profile: alice).value)
        // A series can opt out of the default...
        state.setAutoDownloadNew(false, for: ref, profile: alice)
        XCTAssertEqual(state.autoDownloadNew(for: ref, profile: alice),
                       AutoDownloadChoice(value: false, isOverride: true, profileDefault: true))
        XCTAssertEqual(state.autoDownloadNew(for: ref, profile: alice).subtitle, "Off")
        // ...and Reset follows it again.
        state.setAutoDownloadNew(nil, for: ref, profile: alice)
        XCTAssertTrue(state.autoDownloadNew(for: ref, profile: alice).value)
        // Profiles are separate.
        XCTAssertFalse(state.autoDownloadNew(for: ref, profile: bob).value)
        // Back to all defaults: nothing left saved.
        state.setAutoDownloadNewDefault(false, profile: alice)
        XCTAssertNil(state.profileData[alice.uuidString]?.downloads)
    }

    func testOnlyFavoritesThatHaveItOn() {
        var state = AppState()
        let other = SeriesRef(serverID: server, seriesID: "13")
        state.setFavorite(summary, true, profile: alice)
        state.setFavorite(SeriesSummary(ref: other, title: "Tide", coverURL: nil), true, profile: alice)
        XCTAssertEqual(state.autoDownloadFavorites(profile: alice), [])
        state.setAutoDownloadNew(true, for: other, profile: alice)
        XCTAssertEqual(state.autoDownloadFavorites(profile: alice), [other])
        state.setAutoDownloadNewDefault(true, profile: alice)
        XCTAssertEqual(Set(state.autoDownloadFavorites(profile: alice)), [ref, other])
        state.setAutoDownloadNew(false, for: ref, profile: alice)
        XCTAssertEqual(state.autoDownloadFavorites(profile: alice), [other])

        let on = AutoDownloadChoice(value: true, isOverride: false, profileDefault: true)
        XCTAssertTrue(AutoDownloadNew.applies(on, isFavorite: true))
        XCTAssertFalse(AutoDownloadNew.applies(on, isFavorite: false))
        XCTAssertFalse(AutoDownloadNew.applies(AutoDownloadChoice(value: false, isOverride: true, profileDefault: true),
                                               isFavorite: true))
    }

    func testFirstFavoriteOfferIsAskedOncePerProfileAndOnlyWhileOff() {
        var state = AppState()
        XCTAssertTrue(state.offersAutoDownload(profile: alice))
        state.markAutoDownloadOffered(profile: alice)
        XCTAssertFalse(state.offersAutoDownload(profile: alice))
        // Not Now stays answered after the switch goes on and off again.
        state.setAutoDownloadNewDefault(true, profile: alice)
        state.setAutoDownloadNewDefault(false, profile: alice)
        XCTAssertFalse(state.offersAutoDownload(profile: alice))
        // A profile that turned it on in Settings is never asked.
        state.setAutoDownloadNewDefault(true, profile: bob)
        XCTAssertFalse(state.offersAutoDownload(profile: bob))
    }

    func testDecodingIsTolerant() throws {
        let prefs = try JSONDecoder().decode(DownloadPreferences.self, from: Data(
            #"{"autoDownloadNew": "yes", "autoDownloadNewOverrides": {"a|1": true, "a|2": 3}, "keepNextUnread": 3}"#.utf8))
        XCTAssertNil(prefs.autoDownloadNew)
        XCTAssertEqual(prefs.autoDownloadNewOverrides, ["a|1": true])
        XCTAssertEqual(prefs.keepNextUnread, 3)
        let round = try JSONDecoder().decode(DownloadPreferences.self, from: JSONEncoder().encode(
            DownloadPreferences(autoDownloadNew: true, autoDownloadNewOverrides: ["a|1": false])))
        XCTAssertEqual(round.autoDownloadNew, true)
        XCTAssertEqual(round.autoDownloadNewOverrides, ["a|1": false])
    }

    // MARK: Planning

    func testFirstCheckOnlyRecordsTheChapters() {
        let plan = AutoDownloadNew.plan(detail(ids(1...5)), known: nil, index: DownloadIndex(), profile: alice)
        XCTAssertEqual(plan.chapters, [])
        XCTAssertEqual(plan.known, Set(ids(1...5)))
    }

    func testQueuesChaptersThatAppearedSinceLastCheck() {
        let plan = AutoDownloadNew.plan(detail(ids(1...7)), known: Set(ids(1...5)), index: DownloadIndex(), profile: alice)
        XCTAssertEqual(plan.chapters.map(\.id), ["c6", "c7"])
        XCTAssertEqual(plan.known, Set(ids(1...7)))
        // Nothing new: nothing queued.
        let again = AutoDownloadNew.plan(detail(ids(1...7)), known: plan.known, index: DownloadIndex(), profile: alice)
        XCTAssertEqual(again.chapters, [])
    }

    func testSkipsReadAndAlreadyDownloadedNewChapters() {
        var index = DownloadIndex()
        let d = detail(ids(1...8), read: ["c6"])
        index.enqueue([d.chapters[6]], seriesTitle: "Lantern", owner: alice)   // c7 already Alice's
        index.enqueue([d.chapters[7]], seriesTitle: "Lantern", owner: bob)     // c8 only Bob's
        let plan = AutoDownloadNew.plan(d, known: Set(ids(1...5)), index: index, profile: alice)
        XCTAssertEqual(plan.chapters.map(\.id), ["c8"])
        // Skipped ones still count as seen, so they never come back.
        XCTAssertEqual(plan.known, Set(ids(1...8)))
    }

    func testCapsEachCheckAndKeepsTheRestForNextTime() {
        let d = detail(ids(1...8))
        let first = AutoDownloadNew.plan(d, known: Set(ids(1...2)), index: DownloadIndex(), profile: alice, maxPerCheck: 4)
        XCTAssertEqual(first.chapters.map(\.id), ["c3", "c4", "c5", "c6"])
        XCTAssertEqual(first.known, Set(ids(1...6)))
        let second = AutoDownloadNew.plan(d, known: first.known, index: DownloadIndex(), profile: alice, maxPerCheck: 4)
        XCTAssertEqual(second.chapters.map(\.id), ["c7", "c8"])
    }

    func testRenumberedSeriesIsRecordedAfreshNotDownloadedWhole() {
        let plan = AutoDownloadNew.plan(detail(["x1", "x2", "x3"]), known: Set(ids(1...3)), index: DownloadIndex(),
                                        profile: alice)
        XCTAssertEqual(plan.chapters, [])
        XCTAssertEqual(plan.known, ["x1", "x2", "x3"])
        // A chapter removed from the server is forgotten.
        let removed = AutoDownloadNew.plan(detail(ids(2...4)), known: Set(ids(1...3)), index: DownloadIndex(),
                                           profile: alice)
        XCTAssertEqual(removed.chapters.map(\.id), ["c4"])
        XCTAssertEqual(removed.known, Set(ids(2...4)))
    }

    // MARK: Which favorites a check loads

    func testDueSeriesNeverCheckedFirstThenOldest() {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        let a = SeriesRef(serverID: server, seriesID: "a"), b = SeriesRef(serverID: server, seriesID: "b")
        let c = SeriesRef(serverID: server, seriesID: "c"), d = SeriesRef(serverID: server, seriesID: "d")
        var ledger = AutoDownloadLedger()
        ledger[alice, a] = .init(known: [], checkedAt: t0.addingTimeInterval(-3600))
        ledger[alice, b] = .init(known: [], checkedAt: t0.addingTimeInterval(-60))      // checked a minute ago
        ledger[alice, c] = .init(known: [], checkedAt: t0.addingTimeInterval(-7200))
        ledger[bob, d] = .init(known: [], checkedAt: t0)                                // Bob's check, not Alice's
        XCTAssertEqual(AutoDownloadNew.dueSeries([a, b, c, d], ledger: ledger, profile: alice, now: t0), [d, c, a])
        XCTAssertEqual(AutoDownloadNew.dueSeries([a, b, c, d], ledger: ledger, profile: alice, now: t0, limit: 2), [d, c])
        XCTAssertEqual(AutoDownloadNew.dueSeries([a, b, c, d], ledger: ledger, profile: bob, now: t0, limit: 1), [a])
    }

    func testLedgerSavesInTheDownloadsFolderAndToleratesJunk() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = DownloadStore(directory: folder)
        XCTAssertEqual(store.autoDownloadLedger, AutoDownloadLedger())
        var ledger = AutoDownloadLedger()
        ledger[alice, ref] = .init(known: ["c1", "c2"], checkedAt: Date(timeIntervalSince1970: 1_800_000_000))
        ledger[bob, ref] = .init(known: ["c1"], checkedAt: Date(timeIntervalSince1970: 1_800_000_000))
        store.saveAutoDownloadLedger(ledger)
        XCTAssertEqual(DownloadStore(directory: folder).autoDownloadLedger, ledger)
        ledger.removeProfile(bob)
        XCTAssertNil(ledger[bob, ref])
        XCTAssertNotNil(ledger[alice, ref])

        try Data(#"{"entries": {"x": {"known": 5}, "y": {"known": ["c1"], "checkedAt": "2026-12-01T00:00:00Z"}}}"#.utf8)
            .write(to: folder.appendingPathComponent("auto-new.json"))
        XCTAssertEqual(DownloadStore(directory: folder).autoDownloadLedger.entries.keys.sorted(), ["y"])
    }
}
