import XCTest
@testable import MangaCore

final class FullScreenBarsTests: XCTestCase {
    func testBarsFollowThePointerAndAClickKeepsThem() {
        var bars = FullScreenBars(pointer: .zero)
        XCTAssertNil(bars.pointerMoved(to: CGPoint(x: 3, y: 2)), "A hand's twitch brings nothing")
        XCTAssertEqual(bars.pointerMoved(to: CGPoint(x: 40, y: 0)), true)

        let page = CGPoint(x: 100, y: 100)
        XCTAssertNil(bars.rested(at: page, onBar: true), "They stay under the pointer")
        XCTAssertEqual(bars.rested(at: page, onBar: false), false)
        XCTAssertNil(bars.pointerMoved(to: CGPoint(x: 103, y: 101)), "Counted from where they went")

        XCTAssertTrue(bars.clicked(at: page))
        XCTAssertNil(bars.rested(at: page, onBar: false), "Kept through a rest and a page turn")
        XCTAssertFalse(bars.clicked(at: page))
        XCTAssertNil(bars.pointerMoved(to: page))
    }
}
