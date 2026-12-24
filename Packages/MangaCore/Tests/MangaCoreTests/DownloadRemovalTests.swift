import XCTest
@testable import MangaCore

/// Remove After Reading (docs/DOWNLOADS.md §2): the profile default and
/// per-series overrides, when a finished chapter's download goes, and
/// that one profile's rule never takes another profile's download.
final class DownloadRemovalTests: XCTestCase {
    let server = UUID()
    let alice = UUID()
    let bob = UUID()
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    var lantern: SeriesRef { SeriesRef(serverID: server, seriesID: "12") }
    var harbor: SeriesRef { SeriesRef(serverID: server, seriesID: "40") }

    func chapter(_ id: String, in ref: SeriesRef) -> Chapter {
        Chapter(id: id, seriesRef: ref, title: id, number: 1, pageCount: 10)
    }

    // MARK: Settings

    func testDefaultIsOffAndOverridesWinUntilReset() {
        var state = AppState()
        XCTAssertEqual(state.removeAfterReading(for: lantern, profile: alice),
                       RemoveAfterReadingChoice(value: .off, isOverride: false, profileDefault: .off))
        XCTAssertEqual(state.removeAfterReading(for: lantern, profile: alice).menuTitle, "Remove After Reading: Default (Off)")

        state.setRemoveAfterReadingDefault(.oneWeek, profile: alice)
        XCTAssertEqual(state.removeAfterReading(for: lantern, profile: alice).value, .oneWeek)
        XCTAssertEqual(state.removeAfterReading(for: lantern, profile: alice).menuTitle,
                       "Remove After Reading: Default (1 Week After)")

        state.setRemoveAfterReading(.afterFinishing, for: lantern, profile: alice)
        let own = state.removeAfterReading(for: lantern, profile: alice)
        XCTAssertTrue(own.isOverride)
        XCTAssertEqual(own.value, .afterFinishing)
        XCTAssertEqual(own.menuTitle, "Remove After Reading: After Finishing")
        // Another series and another profile keep their own.
        XCTAssertEqual(state.removeAfterReading(for: harbor, profile: alice).value, .oneWeek)
        XCTAssertEqual(state.removeAfterReading(for: lantern, profile: bob).value, .off)

        // An override equal to the default is still the series' own choice.
        state.setRemoveAfterReading(.oneWeek, for: harbor, profile: alice)
        XCTAssertTrue(state.removeAfterReading(for: harbor, profile: alice).isOverride)

        state.setRemoveAfterReading(nil, for: lantern, profile: alice)
        XCTAssertFalse(state.removeAfterReading(for: lantern, profile: alice).isOverride)
        XCTAssertEqual(state.removeAfterReading(for: lantern, profile: alice).value, .oneWeek)
    }

    func testOffWritesNothingAndRemovingTheServerDropsOverrides() throws {
        var state = AppState()
        state.setRemoveAfterReadingDefault(.oneDay, profile: alice)
        state.setRemoveAfterReadingDefault(.off, profile: alice)
        XCTAssertNil(state.profileData[alice.uuidString]?.downloads, "Back to Off saves nothing")

        state.setRemoveAfterReading(.oneDay, for: lantern, profile: alice)
        state.removeServer(server)
        XCTAssertNil(state.profileData[alice.uuidString]?.downloads)
    }

    func testUnknownValuesReadAsTheDefault() throws {
        let json = """
        {"removeAfterReading": "everyFullMoon",
         "removeAfterReadingOverrides": {"a|1": "afterFinishing", "a|2": "fromANewerBuild"}}
        """
        let prefs = try JSONDecoder().decode(DownloadPreferences.self, from: Data(json.utf8))
        XCTAssertNil(prefs.removeAfterReading)
        XCTAssertEqual(prefs.removeAfterReadingOverrides, ["a|1": .afterFinishing])
        // A garbled value never costs the profile.
        let profile = try JSONDecoder().decode(ProfileData.self, from: Data(#"{"downloads": 7}"#.utf8))
        XCTAssertNil(profile.downloads)
    }

    // MARK: Removal timing

    /// Alice's and Bob's copy of one chapter, plus Alice's own chapter.
    func index() -> DownloadIndex {
        var index = DownloadIndex()
        index.enqueue([chapter("12-1", in: lantern), chapter("12-2", in: lantern)], seriesTitle: "Lantern", owner: alice, now: now)
        index.enqueue([chapter("12-1", in: lantern)], seriesTitle: "Lantern", owner: bob, now: now)
        for key in index.entries.keys { index.setState(.complete, for: key, now: now) }
        return index
    }

    func testAfterFinishingGoesOnceRead() {
        var index = index()
        let one = DownloadKey(chapter("12-1", in: lantern))
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .afterFinishing }, now: now), [],
                       "Nothing is finished yet")
        index.markFinished([one], by: alice, at: now)
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .afterFinishing }, now: now), [one])
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .off }, now: now.addingTimeInterval(1e7)), [])
        // Bob hasn't read it: his copy stays, so the files do too.
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: bob, rule: { _ in .afterFinishing }, now: now), [])
        let orphaned = index.remove([one], owner: alice)
        XCTAssertEqual(orphaned, [])
        XCTAssertEqual(index[one]?.owners, [bob])
    }

    func testNothingGoesUnderAnOpenReader() {
        var index = index()
        let one = DownloadKey(chapter("12-1", in: lantern))
        index.markFinished([one], by: alice, at: now)
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, whileReading: true,
                                           rule: { _ in .afterFinishing }, now: now), [])
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .afterFinishing }, now: now), [one])
    }

    /// Downloaded again after the rule took it: a new download, not one
    /// that was read long ago.
    func testDownloadingAgainStartsUnread() {
        var index = index()
        let one = DownloadKey(chapter("12-1", in: lantern))
        index.markFinished([one], by: alice, at: now)
        index.markFinished([one], by: bob, at: now)
        index.remove([one], owner: alice) // Bob keeps the files
        index.enqueue([chapter("12-1", in: lantern)], seriesTitle: "Lantern", owner: alice, now: now)
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .afterFinishing }, now: now), [])
        XCTAssertEqual(index[one]?.finishedAt(bob), now, "Bob's own clock goes on")
    }

    func testOneDayAndOneWeekWaitTheirTime() {
        var index = index()
        let one = DownloadKey(chapter("12-1", in: lantern))
        index.markFinished([one], by: alice, at: now)
        let day: TimeInterval = 24 * 3600
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .oneDay }, now: now.addingTimeInterval(day - 60)), [])
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .oneDay }, now: now.addingTimeInterval(day)), [one])
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .oneWeek }, now: now.addingTimeInterval(6 * day)), [])
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .oneWeek }, now: now.addingTimeInterval(7 * day)), [one])
        // Reading it again later doesn't restart the clock; marking it
        // unread does.
        index.markFinished([one], by: alice, at: now.addingTimeInterval(5 * day))
        XCTAssertEqual(index[one]?.finishedAt(alice), now)
        index.clearFinished([one], by: alice)
        XCTAssertNil(index[one]?.finishedAt(alice))
    }

    func testTheSeriesRuleDecidesAndUnfinishedDownloadsStay() {
        var index = index()
        let one = DownloadKey(chapter("12-1", in: lantern)), two = DownloadKey(chapter("12-2", in: lantern))
        index.markFinished([one, two], by: alice, at: now)
        index.setState(.downloading, for: two)
        // A download still running is left to finish.
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: { _ in .afterFinishing }, now: now), [one])
        var state = AppState()
        state.setRemoveAfterReading(.oneWeek, for: lantern, profile: alice)
        let a = alice
        let rule = { (ref: SeriesRef) in state.removeAfterReading(for: ref, profile: a).value }
        XCTAssertEqual(DownloadRemoval.due(in: index, profile: alice, rule: rule, now: now.addingTimeInterval(3600)), [])
    }

    func testMarkFinishedOnlyTouchesTheProfilesOwnDownloads() {
        var index = DownloadIndex()
        index.enqueue([chapter("12-1", in: lantern)], seriesTitle: "Lantern", owner: bob, now: now)
        let key = DownloadKey(chapter("12-1", in: lantern))
        index.markFinished([key], by: alice, at: now)
        XCTAssertNil(index[key]?.finishedAt(alice))
    }

    func testFinishedTimesSurviveSavingAndUnknownShapes() throws {
        var index = index()
        let one = DownloadKey(chapter("12-1", in: lantern))
        index.markFinished([one], by: alice, at: now)
        let data = try JSONEncoder.downloads.encode(index)
        let back = try JSONDecoder.downloads.decode(DownloadIndex.self, from: data)
        XCTAssertEqual(back[one]?.finishedAt(alice), now)
        // A garbled finishedBy loses the times, never the entry.
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        var entries = try XCTUnwrap(object["entries"] as? [[String: Any]])
        entries[0]["finishedBy"] = "garbled"
        object["entries"] = entries
        let damaged = try JSONDecoder.downloads.decode(DownloadIndex.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertEqual(damaged.entries.count, 2)
    }
}
