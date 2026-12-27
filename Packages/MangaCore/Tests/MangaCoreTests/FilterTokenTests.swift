import XCTest
@testable import MangaCore

final class FilterTokenTests: XCTestCase {
    func testWhatIsOnAndTurningItOff() {
        XCTAssertEqual(LibraryFilter.empty.tokens, [])
        var filter = LibraryFilter(statuses: [.hiatus, .ongoing], readProgress: .unfinished, genres: ["Romance", "comedy"])
        XCTAssertEqual(filter.tokens.map(\.title), ["Not Finished", "Ongoing", "On Hiatus", "comedy", "Romance"])
        filter.toggle(.status(.ongoing))
        filter.toggle(.genre("Comedy"))
        filter.toggle(.read(.unfinished))
        XCTAssertEqual(filter.tokens, [.status(.hiatus), .genre("Romance")])
        filter.toggle(.read(.unread))
        XCTAssertEqual(filter.tokens.first, .read(.unread))
        for token in filter.tokens { filter.toggle(token) }
        XCTAssertTrue(filter.isEmpty)
    }
}
