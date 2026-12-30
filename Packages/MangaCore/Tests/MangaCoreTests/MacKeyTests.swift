import XCTest
@testable import MangaCore

final class MacKeyTests: XCTestCase {
    /// The menu bar's own, from the running app (docs/MAC.md).
    private let system: Set<String> = ["⌘H", "⌥⌘H", "⌘Q", "⌘W", "⌥⌘W", "⌘M", "⌘Z", "⇧⌘Z", "⌘X", "⌘C", "⌘V", "⌥⇧⌘V", "⌘A",
                                       "⌃⌘S", "⌃⌘F"]

    func testNoTwoCommandsInAWindowShareAKey() {
        for window in [MacKey.Window.main, .reading] {
            let keys = MacKey.allCases.filter { $0.window == window || $0.window == .every }.map(\.keys)
            XCTAssertEqual(Set(keys).count, keys.count, "\(window): \(keys.sorted())")
            XCTAssertTrue(system.isDisjoint(with: keys))
        }
    }

    func testHelpListsEveryKey() {
        let listed = Set(ReaderControls.mac.flatMap(\.entries).flatMap { $0.input.components(separatedBy: " / ") })
        for key in MacKey.allCases where !MacKey.rows.contains(key) {
            XCTAssertTrue(listed.contains(key.keys), key.keys)
        }
        XCTAssertTrue(listed.contains("\(MacKey.rows[0].keys) to \(MacKey.rows.last!.keys)"))
    }
}
