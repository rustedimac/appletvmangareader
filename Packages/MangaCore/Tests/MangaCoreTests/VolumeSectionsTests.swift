import XCTest
@testable import MangaCore

/// Group by Volume on series pages (`VolumeSections`, `Chapter.volume`).
final class VolumeSectionsTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "5")

    private func chapter(_ n: Int, volume: Double?, read: Bool = false) -> Chapter {
        Chapter(id: "\(n)", seriesRef: ref, title: "Chapter \(n)", number: Double(n), pageCount: 20,
                isRead: read, chapterNumber: Double(n), volume: volume)
    }

    func testSectionsFollowTheListOrder() throws {
        let chapters = [chapter(1, volume: 1, read: true), chapter(2, volume: 1, read: true), chapter(3, volume: 2, read: true),
                        chapter(4, volume: 2), chapter(5, volume: nil), chapter(6, volume: nil)]
        let sections = try XCTUnwrap(VolumeSections.sections(chapters))
        XCTAssertEqual(sections.map(\.title), ["Volume 1", "Volume 2", "Other Chapters"])
        XCTAssertEqual(sections.map { $0.chapters.map(\.id) }, [["1", "2"], ["3", "4"], ["5", "6"]])
        XCTAssertEqual(sections.map(\.progressLine), ["All read", "1 of 2 read", "2 chapters"])

        // Newest first: the sections turn round with the list.
        let reversed = try XCTUnwrap(VolumeSections.sections(chapters.reversed()))
        XCTAssertEqual(reversed.map(\.title), ["Other Chapters", "Volume 2", "Volume 1"])
        XCTAssertEqual(reversed[0].chapters.map(\.id), ["6", "5"])
    }

    func testIDsStayUniqueWhenAVolumeComesBack() throws {
        let chapters = [chapter(1, volume: 1), chapter(2, volume: 1), chapter(3, volume: nil), chapter(4, volume: 1)]
        let sections = try XCTUnwrap(VolumeSections.sections(chapters))
        XCTAssertEqual(sections.count, 3)
        XCTAssertEqual(Set(sections.map(\.id)).count, 3)
    }

    func testNoGroupsWithoutAVolumeOfTwoChapters() {
        // No volumes at all.
        XCTAssertNil(VolumeSections.sections([chapter(1, volume: nil), chapter(2, volume: nil)]))
        // Every file a whole volume: one chapter each.
        XCTAssertNil(VolumeSections.sections([chapter(1, volume: 1), chapter(2, volume: 2), chapter(3, volume: nil)]))
        XCTAssertFalse(VolumeSections.applies(to: []))
        XCTAssertTrue(VolumeSections.applies(to: [chapter(1, volume: 3), chapter(2, volume: 3)]))
    }

    func testTitlesKeepHalfVolumes() {
        XCTAssertEqual(VolumeSection(id: "a", volume: 2.5, chapters: []).title, "Volume 2.5")
        XCTAssertEqual(VolumeSection(id: "a", volume: 12, chapters: [chapter(1, volume: 12)]).progressLine, "1 chapter")
    }

    func testKavitaChaptersCarryTheirVolume() throws {
        let json = """
        [{"id":1,"minNumber":1,"name":"1","chapters":[
          {"id":10,"range":"1","minNumber":1,"sortOrder":1,"pages":20,"pagesRead":0,"volumeId":1},
          {"id":11,"range":"2","minNumber":2,"sortOrder":2,"pages":20,"pagesRead":0,"volumeId":1}]},
         {"id":2,"minNumber":-100000,"name":"-100000","chapters":[
          {"id":20,"range":"3","minNumber":3,"sortOrder":3,"pages":20,"pagesRead":0,"volumeId":2}]},
         {"id":3,"minNumber":100000,"name":"100000","chapters":[
          {"id":30,"range":"Extra","minNumber":100000,"sortOrder":1,"pages":20,"pagesRead":0,"volumeId":3,"isSpecial":true}]}]
        """
        let volumes = try HTTPClient.decode([KavitaVolumeDTO].self, from: Data(json.utf8))
        let chapters = KavitaClient.chapters(from: volumes, seriesRef: ref)
        XCTAssertEqual(chapters.map(\.id), ["10", "11", "20", "30"])
        XCTAssertEqual(chapters.map(\.volume), [1, 1, nil, nil], "loose chapters and specials are in no volume")
    }

    func testSuwayomiReadsTheVolumeFromTheName() {
        let nodes = [SuwayomiChapterDTO(id: 1, name: "Vol.1 Ch.1 - Arrival", chapterNumber: 1, sourceOrder: 2),
                     SuwayomiChapterDTO(id: 2, name: "Vol.1 Ch.2", chapterNumber: 2, sourceOrder: 1),
                     SuwayomiChapterDTO(id: 3, name: "Ch.3", chapterNumber: 3, sourceOrder: 0)]
        let chapters = SuwayomiClient.chapters(from: nodes, seriesRef: ref)
        XCTAssertEqual(chapters.map(\.volume), [1, 1, nil])
    }

    func testDefaultAndSeriesChoice() throws {
        let one = SeriesRef(serverID: UUID(), seriesID: "1")
        let two = SeriesRef(serverID: UUID(), seriesID: "2")
        var prefs = BrowsePreferences()
        XCTAssertTrue(prefs.groupsByVolume, "on by default")
        XCTAssertEqual(prefs.groupsByVolume(for: one), GroupByVolumeChoice(isOn: true, isOverride: false, profileDefault: true))
        XCTAssertEqual(prefs.groupsByVolume(for: one).detail, "Default (On)")
        XCTAssertEqual(String(decoding: try JSONEncoder().encode(prefs), as: UTF8.self), "{}")

        prefs.setGroupsByVolume(false, for: one)
        XCTAssertEqual(prefs.groupsByVolume(for: one).detail, "Off")
        XCTAssertTrue(prefs.groupsByVolume(for: two).isOn)
        // A series' own choice outlives a change of the default, until reset.
        prefs.groupsByVolume = false
        prefs.setGroupsByVolume(true, for: two)
        XCTAssertEqual(prefs.groupsByVolume(for: one), GroupByVolumeChoice(isOn: false, isOverride: true, profileDefault: false))
        XCTAssertEqual(prefs.groupsByVolume(for: two).detail, "On")

        let back = try JSONDecoder().decode(BrowsePreferences.self, from: JSONEncoder().encode(prefs))
        XCTAssertEqual(back, prefs)

        prefs.setGroupsByVolume(nil, for: two)
        XCTAssertEqual(prefs.groupsByVolume(for: two).detail, "Default (Off)")

        // A bad entry costs that entry.
        let odd = try JSONDecoder().decode(BrowsePreferences.self, from: Data(
            #"{"groupsByVolume":"maybe","seriesGroupsByVolume":{"a|1":false,"a|2":"sideways"}}"#.utf8))
        XCTAssertTrue(odd.groupsByVolume)
        XCTAssertEqual(odd.seriesGroupsByVolume, ["a|1": false])
    }
}
