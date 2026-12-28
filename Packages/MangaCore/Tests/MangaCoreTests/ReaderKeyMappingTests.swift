import XCTest
@testable import MangaCore

final class ReaderKeyMappingTests: XCTestCase {
    private func paged(_ key: ReaderKey, shift: Bool = false, _ direction: ReadingDirection) -> ReaderKeyAction? {
        ReaderKeyMapping.action(for: key, shift: shift, mode: .paged, direction: direction)
    }

    private func vertical(_ key: ReaderKey, shift: Bool = false,
                          _ direction: ReadingDirection = .leftToRight) -> ReaderKeyAction? {
        ReaderKeyMapping.action(for: key, shift: shift, mode: .webtoon, direction: direction)
    }

    func testArrowsAreScreenSidesInBothDirections() {
        for direction in ReadingDirection.allCases {
            XCTAssertEqual(paged(.left, direction), .turn(.left))
            XCTAssertEqual(paged(.right, direction), .turn(.right))
        }
    }

    func testForwardKeysGoForwardLeftToRight() {
        for key in [ReaderKey.down, .pageDown, .space, .enter] {
            XCTAssertEqual(paged(key, .leftToRight), .turn(.right), "\(key)")
        }
        for key in [ReaderKey.up, .pageUp] {
            XCTAssertEqual(paged(key, .leftToRight), .turn(.left), "\(key)")
        }
    }

    func testForwardKeysGoForwardRightToLeft() {
        // Manga: forward is the left side of the screen.
        for key in [ReaderKey.down, .pageDown, .space, .enter] {
            XCTAssertEqual(paged(key, .rightToLeft), .turn(.left), "\(key)")
            XCTAssertTrue(ReadingDirection.rightToLeft.isForward(.left))
        }
        for key in [ReaderKey.up, .pageUp] {
            XCTAssertEqual(paged(key, .rightToLeft), .turn(.right), "\(key)")
        }
    }

    func testShiftReversesSpaceAndEnterOnly() {
        XCTAssertEqual(paged(.space, shift: true, .leftToRight), .turn(.left))
        XCTAssertEqual(paged(.enter, shift: true, .leftToRight), .turn(.left))
        XCTAssertEqual(paged(.space, shift: true, .rightToLeft), .turn(.right))
        XCTAssertEqual(paged(.pageDown, shift: true, .leftToRight), .turn(.right))
        XCTAssertEqual(paged(.right, shift: true, .rightToLeft), .turn(.right))
        XCTAssertEqual(vertical(.space, shift: true), .scroll(forward: false))
        XCTAssertEqual(vertical(.down, shift: true), .scroll(forward: true))
    }

    func testVerticalReaderScrollsAndIsNeverMirrored() {
        for direction in ReadingDirection.allCases {
            XCTAssertEqual(vertical(.down, direction), .scroll(forward: true))
            XCTAssertEqual(vertical(.up, direction), .scroll(forward: false))
            XCTAssertEqual(vertical(.pageDown, direction), .scroll(forward: true))
            XCTAssertEqual(vertical(.pageUp, direction), .scroll(forward: false))
            XCTAssertEqual(vertical(.space, direction), .scroll(forward: true))
            XCTAssertEqual(vertical(.enter, direction), .scroll(forward: true))
            XCTAssertEqual(vertical(.right, direction), .jumpPage(forward: true))
            XCTAssertEqual(vertical(.left, direction), .jumpPage(forward: false))
        }
    }

    func testOnlyEscapeWorksWithTheOptionsOpen() {
        for mode in ReadingMode.allCases {
            for key in ReaderKey.allCases {
                let action = ReaderKeyMapping.action(for: key, mode: mode, direction: .rightToLeft, menuOpen: true)
                XCTAssertEqual(action, key == .escape ? .back : nil, "\(key) in \(mode)")
            }
            XCTAssertEqual(ReaderKeyMapping.action(for: .escape, mode: mode, direction: .leftToRight), .back)
        }
    }

    func testEveryKeyDoesSomethingInEveryMode() {
        for mode in ReadingMode.allCases {
            for key in ReaderKey.allCases {
                XCTAssertNotNil(ReaderKeyMapping.action(for: key, mode: mode, direction: .leftToRight))
            }
        }
    }

    func testHomeAndEndOpenTheFirstAndLastPage() {
        XCTAssertEqual(ReaderKeyMapping.action(for: .home, mode: .paged, direction: .rightToLeft), .jumpToEnd(forward: false))
        XCTAssertEqual(ReaderKeyMapping.action(for: .end, mode: .webtoon, direction: .leftToRight), .jumpToEnd(forward: true))
    }

    func testHeldKeysRepeatExceptEscape() {
        XCTAssertNil(ReaderKeyMapping.repeatInterval(for: .back))
        let repeating: [ReaderKeyAction] = [.turn(.left), .scroll(forward: true), .jumpPage(forward: false)]
        for action in repeating {
            let interval = ReaderKeyMapping.repeatInterval(for: action)
            XCTAssertNotNil(interval)
            XCTAssertGreaterThan(interval ?? 0, 0.1)
            XCTAssertLessThan(interval ?? 1, ReaderKeyMapping.repeatDelay)
        }
    }

    func testControlsListNamesTheKeys() {
        for mode in ReadingMode.allCases {
            let entries = ReaderControls.keyboard(for: mode)
            XCTAssertTrue(entries.contains { $0.input.contains("Space") })
            XCTAssertTrue(entries.contains { $0.input.contains("Page Down") })
            XCTAssertTrue(entries.contains { $0.input == "Esc" })
            XCTAssertEqual(Set(entries.map(\.id)).count, entries.count)
        }
        XCTAssertTrue(ReaderControls.keyboard(for: .paged).contains { $0.action.contains("reading direction") })
    }

    func testDpadIsTheArrowKeys() {
        XCTAssertNil(GamepadKeys.dpadKey(x: 0, y: 0))
        XCTAssertNil(GamepadKeys.dpadKey(x: 0.3, y: -0.2))
        XCTAssertEqual(GamepadKeys.dpadKey(x: 1, y: 0), .right)
        XCTAssertEqual(GamepadKeys.dpadKey(x: -1, y: 0), .left)
        XCTAssertEqual(GamepadKeys.dpadKey(x: 0, y: 1), .up)
        XCTAssertEqual(GamepadKeys.dpadKey(x: 0, y: -1), .down)
        XCTAssertEqual(GamepadKeys.dpadKey(x: 0.7, y: -1), .down)
        XCTAssertEqual(GamepadKeys.dpadKey(x: -1, y: 1), .left)
        // B goes back, like Menu on Apple TV.
        XCTAssertEqual(ReaderKeyMapping.action(for: GamepadKeys.buttonB, mode: .webtoon, direction: .leftToRight),
                       .back)
    }
}
