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
}
