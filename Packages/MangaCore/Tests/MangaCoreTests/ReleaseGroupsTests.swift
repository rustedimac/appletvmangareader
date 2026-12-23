import XCTest
@testable import MangaCore

/// Release groups (docs/RELEASE_GROUPS.md): which teams a series offers,
/// the chapter list for a picked team with and without Fill Gaps, the
/// reader's heads-up, the saved choices, and group names from Suwayomi
/// download file names. Fictional teams and titles only.
final class ReleaseGroupsTests: XCTestCase {
    private let server = UUID(uuidString: "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A")!
    private let alice = UUID(uuidString: "0E5B8C3A-1111-4A7B-9C3D-000000000001")!
    private var ref: SeriesRef { SeriesRef(serverID: server, seriesID: "42") }

    private func chapter(_ id: String, _ number: Double?, _ group: String?) -> Chapter {
        Chapter(id: id, seriesRef: ref, title: "Ch. \(number.map { String(format: "%g", $0) } ?? "?") \(group ?? "")",
                number: 0, pageCount: 20, group: group, chapterNumber: number)
    }

    /// A MangaDex-style series in reading order: Alpha has 1-4 and 6,
    /// Beta re-released 1-3 and has 5, an uploader posted 7, and Beta has
    /// an unnumbered extra.
    private var mixed: [Chapter] {
        [
            chapter("a1", 1, "Alpha Scans"), chapter("b1", 1, "Beta Team"),
            chapter("a2", 2, "Alpha Scans"), chapter("b2", 2, "Beta Team"),
            chapter("a3", 3, "Alpha Scans"), chapter("b3", 3, "Beta Team"),
            chapter("a4", 4, "Alpha Scans"),
            chapter("b5", 5, "Beta Team"),
            chapter("a6", 6, "Alpha Scans"),
            chapter("bx", nil, "Beta Team"),
            chapter("u7", 7, "Uploaded by someone"),
        ]
    }

    private func detail(_ chapters: [Chapter]) -> SeriesDetail {
        SeriesDetail(summary: SeriesSummary(ref: ref, title: "Fixture Series", coverURL: nil),
                     synopsis: nil, authors: [], genres: [], status: nil, chapters: chapters)
    }

    func testGroupsMostChaptersFirstWithoutUploaders() {
        let groups = ReleaseGroups.groups(in: mixed)
        XCTAssertEqual(groups.map(\.name), ["Alpha Scans", "Beta Team"])
        XCTAssertEqual(groups.map(\.count), [5, 5])
        XCTAssertEqual(groups.first?.menuTitle, "Alpha Scans (5)")
        XCTAssertTrue(detail(mixed).showsChapterGroups)
    }

    /// Whole volumes have no chapter number: the one in the title says which are the same.
    func testAPickedTeamsVolumesCoverTheOtherTeams() {
        func volume(_ id: String, _ title: String, _ group: String) -> Chapter {
            Chapter(id: id, seriesRef: ref, title: title, number: 0, pageCount: 180, group: group)
        }
        let volumes = [volume("a1", "Lantern Courier v01", "Alpha Scans"), volume("b1", "Lantern Courier v01", "Beta Team"),
                       volume("a2", "Lantern Courier v02", "Alpha Scans"), volume("b2", "Lantern Courier v02", "Beta Team"),
                       volume("b3", "Lantern Courier v03", "Beta Team"), volume("bx", "Lantern Courier v02 Extras", "Beta Team"),
                       volume("by", "Afterword", "Beta Team")]
        XCTAssertEqual(ReleaseGroups.chapters(volumes, for: ReleaseChoice(group: "Alpha Scans", fillsGaps: true)).map(\.id),
                       ["a1", "a2", "b3", "bx", "by"])
    }

    func testOneTeamOffersNoChoice() {
        // One team plus an uploader's one-off: rows name groups (two labels),
        // but there's nothing to pick.
        let one = [chapter("a1", 1, "Alpha Scans"), chapter("a2", 2, "Alpha Scans"), chapter("u3", 3, "Uploaded by someone")]
        XCTAssertEqual(ReleaseGroups.groups(in: one), [])
        XCTAssertTrue(detail(one).showsChapterGroups)
        // No groups at all (most Kavita libraries).
        let none = [chapter("c1", 1, nil), chapter("c2", 2, " ")]
        XCTAssertEqual(ReleaseGroups.groups(in: none), [])
        XCTAssertFalse(detail(none).showsChapterGroups)
        // A saved pick reads as All.
        XCTAssertEqual(ReleaseGroups.chapters(one, for: ReleaseChoice(group: "Alpha Scans")).map(\.id), ["a1", "a2", "u3"])
    }

    func testAllKeepsEveryRelease() {
        XCTAssertEqual(ReleaseGroups.chapters(mixed, for: .all).map(\.id), mixed.map(\.id))
    }

    func testPickedGroupFillsGapsFromOthers() {
        let ids = ReleaseGroups.chapters(mixed, for: ReleaseChoice(group: "Alpha Scans", fillsGaps: true)).map(\.id)
        // Alpha's own, Beta's 5 and the extra, the uploader's 7; never Beta's
        // copies of 1-3.
        XCTAssertEqual(ids, ["a1", "a2", "a3", "a4", "b5", "a6", "bx", "u7"])
    }

    func testPickedGroupWithoutFillGapsReadsOnlyItsOwn() {
        let ids = ReleaseGroups.chapters(mixed, for: ReleaseChoice(group: "Beta Team", fillsGaps: false)).map(\.id)
        XCTAssertEqual(ids, ["b1", "b2", "b3", "b5", "bx"])
    }

    func testGapFillPrefersTheBiggerGroupThenReadingOrder() {
        let chapters = [
            chapter("a1", 1, "Alpha Scans"), chapter("a2", 2, "Alpha Scans"), chapter("a4", 4, "Alpha Scans"),
            chapter("d3", 3, "Delta Crew"),
            chapter("g1", 1, "Gamma"), chapter("g3", 3, "Gamma"), chapter("g3b", 3, "Gamma"), chapter("g5", 5, "Gamma"),
            chapter("d5", 5, "Delta Crew"),
        ]
        // Gamma has more chapters than Delta, so its first chapter 3 fills
        // Alpha's gap (once), though Delta's comes earlier; 5 likewise.
        let ids = ReleaseGroups.chapters(chapters, for: ReleaseChoice(group: "Alpha Scans")).map(\.id)
        XCTAssertEqual(ids, ["a1", "a2", "a4", "g3", "g5"])
    }

    func testFilteredDetailDrivesContinue() {
        var chapters = mixed
        chapters[0].isRead = true // a1
        let shown = detail(chapters).filtered(by: ReleaseChoice(group: "Alpha Scans"))
        XCTAssertEqual(shown.chapters.count, 8)
        XCTAssertEqual(shown.continueAction?.chapter.id, "a2")
        XCTAssertEqual(shown.readCount, 1)
    }

    func testHandoffNoteOnlyWhenTheGroupChanges() {
        let a4 = chapter("a4", 4, "Alpha Scans"), b5 = chapter("b5", 5, "Beta Team"), a6 = chapter("a6", 6, "Alpha Scans")
        XCTAssertEqual(ReleaseHandoff.note(from: a4, to: b5, picked: "Alpha Scans"), "Next chapter is from Beta Team")
        XCTAssertEqual(ReleaseHandoff.note(from: b5, to: a6, picked: "Alpha Scans"), "Next chapter is from Alpha Scans")
        XCTAssertNil(ReleaseHandoff.note(from: a4, to: a6, picked: "Alpha Scans"))
        XCTAssertNil(ReleaseHandoff.note(from: a4, to: b5, picked: nil), "All Releases: no note")
        XCTAssertNil(ReleaseHandoff.note(from: a4, to: nil, picked: "Alpha Scans"))
        XCTAssertNil(ReleaseHandoff.note(from: a4, to: chapter("n", 5, nil), picked: "Alpha Scans"))
    }

    func testSavedChoicesDefaultsAndReset() throws {
        var state = AppState()
        XCTAssertEqual(state.releaseChoice(for: ref, profile: alice), ReleaseChoice(group: nil, fillsGaps: true))
        XCTAssertNil(state.profileData[alice.uuidString]?.releases, "Nothing saved until changed")

        state.setReleaseGroup("Alpha Scans", for: ref, profile: alice)
        state.setFillsReleaseGapsDefault(false, profile: alice)
        XCTAssertEqual(state.releaseChoice(for: ref, profile: alice), ReleaseChoice(group: "Alpha Scans", fillsGaps: false))

        state.setFillsReleaseGaps(true, for: ref, profile: alice)
        let own = state.fillsReleaseGaps(for: ref, profile: alice)
        XCTAssertEqual(own, FillGapsChoice(value: true, isOverride: true, profileDefault: false))
        state.setFillsReleaseGaps(nil, for: ref, profile: alice)
        XCTAssertFalse(state.fillsReleaseGaps(for: ref, profile: alice).isOverride)

        // Survives a save.
        let data = try JSONEncoder().encode(state)
        let back = try JSONDecoder().decode(AppState.self, from: data)
        XCTAssertEqual(back.releaseChoice(for: ref, profile: alice), ReleaseChoice(group: "Alpha Scans", fillsGaps: false))

        state.resetSeriesReleases(profile: alice)
        XCTAssertNil(state.releaseChoice(for: ref, profile: alice).group)
        XCTAssertFalse(state.fillsReleaseGapsDefault(profile: alice), "Reset keeps the default")
        state.setFillsReleaseGapsDefault(true, profile: alice)
        XCTAssertNil(state.profileData[alice.uuidString]?.releases, "Back to defaults saves nothing")
    }

    func testRemovingTheServerDropsItsChoices() {
        var state = AppState()
        state.setReleaseGroup("Alpha Scans", for: ref, profile: alice)
        state.setFillsReleaseGaps(false, for: ref, profile: alice)
        state.removeServer(server)
        XCTAssertNil(state.profileData[alice.uuidString]?.releases)
    }

    func testBadSavedChoicesCostOnlyThemselves() throws {
        let json = #"{"releases": {"fillsGaps": "maybe", "groups": {"k|1": "Alpha", "k|2": 5}, "fillsGapsOverrides": {"k|1": true}}}"#
        let profile = try JSONDecoder().decode(ProfileData.self, from: Data(json.utf8))
        XCTAssertNil(profile.releases?.fillsGaps)
        XCTAssertEqual(profile.releases?.groups, ["k|1": "Alpha"])
        XCTAssertEqual(profile.releases?.fillsGapsOverrides, ["k|1": true])
    }

    func testSuwayomiDownloadNames() {
        let named = DownloadedChapterName("Alpha Scans_Vol.1 Ch.12.5 - The Long Night")
        XCTAssertEqual(named.group, "Alpha Scans")
        XCTAssertEqual(named.title, "Vol.1 Ch.12.5 - The Long Night")

        XCTAssertEqual(DownloadedChapterName("Beta Team_Chapter 3").group, "Beta Team")
        // Underscores that aren't a group prefix stay in the title.
        let plain = DownloadedChapterName("My_Series_01")
        XCTAssertNil(plain.group)
        XCTAssertEqual(plain.title, "My_Series_01")
        XCTAssertNil(DownloadedChapterName("Vol.2 Ch.7").group)
    }
}
