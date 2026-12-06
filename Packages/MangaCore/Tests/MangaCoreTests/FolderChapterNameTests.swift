import XCTest
@testable import MangaCore

/// Volume and chapter numbers from Folder server file and folder names
/// (`FolderChapterName`): Kavita's markers and mdownloader's Korean rules.
/// Every name here is made up.
final class FolderChapterNameTests: XCTestCase {
    struct Case {
        var name: String
        var series: String?
        var volume: Double?
        var chapter: Double?
        var end: Double? = nil
        var special = false
        var title: String
    }

    func check(_ cases: [Case], file: StaticString = #filePath, line: UInt = #line) {
        for c in cases {
            let n = FolderChapterName(c.name, seriesTitle: c.series)
            XCTAssertEqual(n.volume, c.volume, "volume of \(c.name)", file: file, line: line)
            XCTAssertEqual(n.chapter, c.chapter, "chapter of \(c.name)", file: file, line: line)
            XCTAssertEqual(n.chapterEnd, c.end, "end of \(c.name)", file: file, line: line)
            XCTAssertEqual(n.isSpecial, c.special, "special of \(c.name)", file: file, line: line)
            XCTAssertEqual(n.title, c.title, "title of \(c.name)", file: file, line: line)
        }
    }

    func testLatinMarkers() {
        check([
            Case(name: "Alpha Saga v01", series: "Alpha Saga", volume: 1, chapter: nil, title: "Volume 1"),
            Case(name: "Vol. 3", series: nil, volume: 3, chapter: nil, title: "Volume 3"),
            Case(name: "Volume 12", series: nil, volume: 12, chapter: nil, title: "Volume 12"),
            Case(name: "Beta c001", series: "Beta", volume: nil, chapter: 1, title: "Chapter 1"),
            Case(name: "Beta c010.5", series: "Beta", volume: nil, chapter: 10.5, title: "Chapter 10.5"),
            Case(name: "Ch.12", series: nil, volume: nil, chapter: 12, title: "Chapter 12"),
            Case(name: "Chapter 7", series: nil, volume: nil, chapter: 7, title: "Chapter 7"),
            Case(name: "Episode 3", series: nil, volume: nil, chapter: 3, title: "Chapter 3"),
            Case(name: "#5", series: nil, volume: nil, chapter: 5, title: "Chapter 5"),
            Case(name: "v02 c010", series: nil, volume: 2, chapter: 10, title: "Volume 2 · Chapter 10"),
            Case(name: "[Grp] Xi - c002 (v01) [Digital]", series: "Xi", volume: 1, chapter: 2, title: "Volume 1 · Chapter 2"),
            Case(name: "Gamma c001-006", series: "Gamma", volume: nil, chapter: 1, end: 6, title: "Chapter 1–6"),
            Case(name: "Chapter 12 - The Storm", series: nil, volume: nil, chapter: 12, title: "Chapter 12 - The Storm"),
        ])
    }

    func testBareNumbers() {
        check([
            Case(name: "Gamma 002", series: "Gamma", volume: nil, chapter: 2, title: "Chapter 2"),
            Case(name: "053", series: nil, volume: nil, chapter: 53, title: "Chapter 53"),
            Case(name: "Delta Park 12 (2019)", series: "Delta Park", volume: nil, chapter: 12, title: "Chapter 12"),
            // The series title's own digits aren't a chapter.
            Case(name: "Tower 99", series: "Tower 99", volume: nil, chapter: nil, title: "Tower 99"),
            Case(name: "Tower 99 004", series: "Tower 99", volume: nil, chapter: 4, title: "Chapter 4"),
            Case(name: "Prologue", series: nil, volume: nil, chapter: nil, title: "Prologue"),
        ])
    }

    func testKoreanAndJapaneseMarkers() {
        check([
            Case(name: "01화", series: nil, volume: nil, chapter: 1, title: "01화"),
            Case(name: "제5화", series: nil, volume: nil, chapter: 5, title: "제5화"),
            Case(name: "계절 05화", series: "계절", volume: nil, chapter: 5, title: "05화"),
            Case(name: "01.1화", series: nil, volume: nil, chapter: 1.1, title: "01.1화"),
            Case(name: "1-2화", series: nil, volume: nil, chapter: 1.2, title: "1-2화"),
            Case(name: "08-09화", series: nil, volume: nil, chapter: 8, end: 9, title: "08-09화"),
            Case(name: "01,02화", series: nil, volume: nil, chapter: 1, end: 2, title: "01,02화"),
            Case(name: "6권 04화", series: nil, volume: 6, chapter: 4, title: "6권 04화"),
            Case(name: "3권", series: nil, volume: 3, chapter: nil, title: "3권"),
            Case(name: "1화 중편", series: nil, volume: nil, chapter: 1.2, title: "1화 중편"),
            Case(name: "02화 (중복 2)", series: nil, volume: nil, chapter: 2, title: "02화 (중복 2)"),
            Case(name: "第12話", series: nil, volume: nil, chapter: 12, title: "第12話"),
            Case(name: "第三話", series: nil, volume: nil, chapter: 3, title: "第三話"),
            Case(name: "第2巻", series: nil, volume: 2, chapter: nil, title: "第2巻"),
        ])
    }

    func testSpecials() {
        check([
            Case(name: "07화 번외편", series: nil, volume: nil, chapter: 7, special: true, title: "07화 번외편"),
            Case(name: "Xi Omake 1", series: "Xi", volume: nil, chapter: nil, special: true, title: "Omake 1"),
            Case(name: "Series SP01 Beach Day", series: "Series", volume: nil, chapter: nil, special: true, title: "SP01 Beach Day"),
            Case(name: "Extra", series: nil, volume: nil, chapter: nil, special: true, title: "Extra"),
        ])
        XCTAssertNil(FolderChapterName("07화 번외편").releaseNumber, "a special is never another release of chapter 7")
        XCTAssertEqual(FolderChapterName("07화").releaseNumber, 7)
    }

    func testWordsThatOnlyLookLikeMarkers() {
        check([
            Case(name: "Part 2", series: nil, volume: nil, chapter: 2, title: "Part 2"),
            Case(name: "Alphabet 3", series: "Alpha", volume: nil, chapter: 3, title: "Alphabet 3"),
        ])
    }

    /// Volume folders, loose chapters, specials and mdownloader's copies in
    /// one series, in reading order.
    func testReadingOrder() {
        func order(_ group: Int, _ name: String, folder: String = "") -> FolderLibraryClient.ChapterOrder {
            .init(group: group, folderKey: folder, sortKey: name, parsed: FolderChapterName(name))
        }
        let shuffled = [order(1, "10화"), order(1, "07화 번외편"), order(1, "02화 (중복 2)"), order(1, "01화"),
                        order(1, "02화"), order(1, "07화"), order(1, "01.1화"), order(1, "Prologue")]
        let sorted = shuffled.sorted(by: FolderLibraryClient.readsBefore).map(\.sortKey)
        XCTAssertEqual(sorted, ["01화", "01.1화", "02화", "02화 (중복 2)", "07화", "07화 번외편", "10화", "Prologue"])
    }
}
