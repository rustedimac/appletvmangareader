import XCTest
@testable import MangaCore

final class MacColumnTests: XCTestCase {
    private func shown(_ columns: [MacColumn], _ width: CGFloat) -> [MacColumn] {
        MacColumn.layout(columns, in: width).map(\.column)
    }

    func testTheLastColumnsGoFirstAndTheTitleStays() {
        let all: [MacColumn] = [.title, .author, .unread, .lastRead, .added, .type]
        XCTAssertEqual(shown(all, 1000), all)
        XCTAssertEqual(shown(all, 620), [.title, .author, .unread, .lastRead, .added])
        XCTAssertEqual(shown(all, 400), [.title, .author, .unread])
        XCTAssertEqual(shown(all, 100), [.title])
        XCTAssertEqual(shown([.number, .title, .unread], 240), [.number, .title])
    }

    func testTheColumnsFillTheWidth() {
        for columns: [MacColumn] in [[.title, .author, .unread], [.series, .read, .lastRead], [.word, .reading, .meaning, .from]] {
            for width in [700.0, 1000, 1700] {
                XCTAssertEqual(MacColumn.layout(columns, in: width).reduce(0) { $0 + $1.width }, width, accuracy: 0.01)
            }
        }
    }

    func testADraggedColumnKeepsItsWidth() {
        let laid = MacColumn.layout([.title, .author, .unread], in: 700, dragged: [.author: 200])
        XCTAssertEqual(laid.map(\.width), [428, 200, 72])
        XCTAssertEqual(MacColumn.layout([.title, .author, .unread], in: 700, dragged: [.author: 200, .unread: 90]).map(\.width), [410, 200, 90])
        XCTAssertEqual(MacColumn.layout([.title, .author, .unread], in: 700, dragged: [.author: 480]).map(\.column), [.title, .author])
        XCTAssertEqual(MacColumn.layout([.title, .author, .unread, .lastRead], in: 750, dragged: [.unread: 77, .lastRead: 107]).count, 4, "the others follow the window")
        let words: [MacColumn: CGFloat] = [.reading: 130, .meaning: 200, .from: 150, .added: 112]
        XCTAssertEqual(MacColumn.layout([.word, .reading, .meaning, .from, .added], in: 900, dragged: words).map(\.width), [308, 130, 200, 150, 112])
    }

    func testANameDraggedAsFarAsItGoesKeepsEveryColumn() {
        let columns: [MacColumn] = [.title, .author, .unread], shown = MacColumn.layout(columns, in: 440)
        let author = shown[0].width + shown[1].width - MacColumn.title.narrowest
        XCTAssertEqual(MacColumn.layout(columns, in: 440, dragged: [.author: author, .unread: shown[2].width]).map(\.column), columns)
    }

    private struct Entry: Identifiable { let id: Int; let day: Date }

    func testDayHeadingsOnlyWhenSortedByDay() {
        let now = Date(), calendar = Calendar.current
        let entries = [0, 0, 1, 3, 40].enumerated().map { Entry(id: $0, day: calendar.date(byAdding: .day, value: -$1, to: now)!) }
        func headings(_ lines: [TableLine<Entry>]) -> [String] { lines.compactMap { if case .heading(let title) = $0 { title } else { nil } } }
        XCTAssertEqual(headings(TableLine.make(entries)), [])
        XCTAssertEqual(headings(TableLine.make(entries, day: \.day)), ["Today", "Yesterday", "Last 7 Days", "Earlier"])
        XCTAssertEqual(headings(TableLine.make(entries.reversed(), day: \.day)), ["Earlier", "Last 7 Days", "Yesterday", "Today"])
        let indices = TableLine.make(entries, day: \.day).compactMap { if case .row(_, let index) = $0 { index } else { nil } }
        XCTAssertEqual(indices, [0, 1, 2, 3, 4], "the headings don't count")
    }

    func testTheYearOnlyFromAnotherOne() {
        let calendar = Calendar.current, now = calendar.date(from: DateComponents(year: 2026, month: 6, day: 20, hour: 12))!
        func text(_ year: Int, _ month: Int, _ day: Int) -> String {
            TableDay.text(calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 23))!, now: now)
        }
        XCTAssertEqual(text(2026, 6, 20), "Today")
        XCTAssertEqual(text(2026, 6, 19), "Yesterday")
        XCTAssertFalse(text(2026, 6, 15).contains("15"), "a weekday")
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now)!, older = calendar.date(byAdding: .day, value: -30, to: now)!
        XCTAssertTrue(TableDay.text(yesterday, underHeading: true, now: now).contains("12"), "the time")
        XCTAssertEqual(TableDay.text(older, underHeading: true, now: now), TableDay.text(older, now: now))
        XCTAssertFalse(text(2026, 3, 3).contains("2026"))
        XCTAssertTrue(text(2025, 12, 23).contains("2025"))
    }

    private func word(_ text: String, saved: TimeInterval, seen: TimeInterval) -> WordListEntry {
        var entry = WordListEntry.word(entryID: Int(saved), text: text, reading: nil, meanings: [], meaningLanguage: "eng",
                                       now: Date(timeIntervalSince1970: saved))
        entry.updatedAt = Date(timeIntervalSince1970: seen)
        return entry
    }

    func testRecentKeepsItsOrderAndDateSavedTurnsAround() {
        // Recent has the latest lookup first, whenever the word was first seen.
        let recent = [word("a", saved: 1, seen: 90), word("b", saved: 3, seen: 80), word("c", saved: 2, seen: 70)]
        XCTAssertEqual(recent.sorted(by: nil, ascending: true).map(\.text), ["a", "b", "c"])
        XCTAssertEqual(recent.sorted(by: .added, ascending: false).map(\.text), ["b", "c", "a"])
        XCTAssertEqual(recent.sorted(by: .added, ascending: true).map(\.text), ["a", "c", "b"])
        XCTAssertEqual(recent.sorted(by: .reading, ascending: false).map(\.text), ["c", "b", "a"])
        XCTAssertEqual(recent.sorted(by: .from, ascending: false).map(\.text), ["a", "b", "c"], "the same place: as they came")
    }

    func testSeveralWordsComeBackAsTheyWere() {
        var list = WordList()
        list.merge([word("a", saved: 1, seen: 90), word("b", saved: 3, seen: 80), word("c", saved: 2, seen: 70)])
        let old = list, removed = [old.entries[2], old.entries[0]]
        removed.forEach { list.remove($0.id) }
        XCTAssertEqual(list.entries.map(\.text), ["b"])
        list.restore(removed)
        XCTAssertEqual(list, old)
    }

    /// A header with an arrow says how the rows are ordered: only where the
    /// server does that.
    func testHeadersOnlyWhereTheServerSorts() {
        XCTAssertTrue(MacColumn.sortable(on: .kavita).contains(.lastRead))
        for kind in ServerKind.allCases where kind != .kavita && kind != .suwayomi {
            XCTAssertFalse(MacColumn.sortable(on: kind).contains(.lastRead), kind.rawValue)
        }
        XCTAssertEqual(MacColumn.sortable(on: .opds), [], "a feed has its own order")
    }

    /// A bookmark's small picture never changes a server's read marks, loads a
    /// source site, or fetches a whole book.
    func testWhichServersMayBeAskedForOnePage() {
        func chapter(_ format: ContentFormat? = nil, onServer: Bool? = nil) -> Chapter {
            Chapter(id: "1", seriesRef: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Chapter 1", number: 1, pageCount: 20,
                    format: format, isDownloaded: onServer)
        }
        for kind in [ServerKind.opds, .calibre, .folder] {
            XCTAssertFalse(kind.givesSinglePages(), kind.rawValue)
            XCTAssertFalse(kind.givesSinglePages(of: chapter(onServer: true)), kind.rawValue)
        }
        XCTAssertTrue(ServerKind.suwayomi.givesSinglePages())
        XCTAssertTrue(ServerKind.suwayomi.givesSinglePages(of: chapter(onServer: true)))
        XCTAssertFalse(ServerKind.suwayomi.givesSinglePages(of: chapter(onServer: false)))
        XCTAssertFalse(ServerKind.suwayomi.givesSinglePages(of: chapter()), "not said: not asked")
        XCTAssertTrue(ServerKind.kavita.givesSinglePages(of: chapter()))
        XCTAssertFalse(ServerKind.kavita.givesSinglePages(of: chapter(.epub)))
        XCTAssertFalse(ServerKind.komga.givesSinglePages(of: chapter(.pdf)))
    }

    /// In Santiago the clock jumps at midnight: 6 September 2026 has 23 hours.
    func testYesterdayIsYesterdayAfterADayThatStartsLate() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Santiago"))
        func at(_ day: Int, _ hour: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 9, day: day, hour: hour))! }
        XCTAssertEqual(TableDay.heading(at(6, 20), now: at(7, 9), calendar: calendar), "Yesterday")
        XCTAssertEqual(TableDay.heading(at(5, 23), now: at(6, 2), calendar: calendar), "Yesterday")
        XCTAssertEqual(TableDay.heading(at(6, 2), now: at(6, 23), calendar: calendar), "Today")
        XCTAssertEqual(TableDay.heading(at(6, 20), now: at(12, 9), calendar: calendar), "Last 7 Days")
        XCTAssertEqual(TableDay.heading(at(5, 20), now: at(12, 9), calendar: calendar), "Earlier")
    }
}
