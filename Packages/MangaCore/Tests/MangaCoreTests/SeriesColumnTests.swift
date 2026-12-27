import XCTest
@testable import MangaCore

final class SeriesColumnTests: XCTestCase {
    private func shown(_ held: Set<SeriesColumn>, _ width: CGFloat) -> [SeriesColumn] {
        SeriesColumn.layout(held, in: width).map(\.column)
    }

    func testTheLastColumnsGoFirstAndTheTitleStays() {
        let all: Set<SeriesColumn> = [.author, .unread, .lastRead, .added, .type]
        XCTAssertEqual(shown(all, 1000), [.title, .author, .unread, .lastRead, .added, .type])
        XCTAssertEqual(shown(all, 620), [.title, .author, .unread, .lastRead, .added])
        XCTAssertEqual(shown(all, 400), [.title, .author, .unread])
        XCTAssertEqual(shown(all, 100), [.title])
        XCTAssertEqual(shown([.number, .unread], 240), [.number, .title])
    }

    func testAColumnWithNothingInItIsNotShown() {
        XCTAssertEqual(shown([.unread], 1000), [.title, .unread])
    }

    func testTheColumnsFillTheWidth() {
        for width in [620.0, 1000, 1700] {
            XCTAssertEqual(SeriesColumn.layout([.author, .unread, .added], in: width).reduce(0) { $0 + $1.width }, width, accuracy: 0.01)
        }
    }
}
