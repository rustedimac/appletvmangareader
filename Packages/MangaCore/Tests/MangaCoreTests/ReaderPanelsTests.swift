import XCTest
@testable import MangaCore

final class ReaderPanelsTests: XCTestCase {
    func testPanelsBesideThePageByWindowWidth() {
        func beside(_ open: [ReaderPanel], _ width: Double) -> [ReaderPanel] { ReaderPanel.beside(open, width: width) }
        XCTAssertEqual(beside([.contents], 699), [])
        XCTAssertEqual(beside([.contents], 700), [.contents])
        XCTAssertEqual(beside([.options], 759), [])
        XCTAssertEqual(beside([.options], 760), [.options])
        XCTAssertEqual(beside([.contents, .options], 980), [.contents, .options])
        XCTAssertEqual(beside([.contents, .options], 979), [.options], "the older one closes")
        XCTAssertEqual(beside([.options, .contents], 979), [.contents])
        XCTAssertEqual(beside([.contents, .options], 720), [.contents], "no room for the newer one")
    }

    func testDraggedWidthsLeaveThePageItsRoom() {
        func widths(_ open: [ReaderPanel], _ window: Double, _ contents: Double, _ options: Double) -> [ReaderPanel: Double] {
            ReaderPanel.widths(open, window: window) { $0 == .contents ? contents : options }
        }
        XCTAssertEqual(widths([.contents, .options], 1400, 300, 400), [.contents: 300, .options: 400])
        XCTAssertEqual(widths([.contents], 1400, 900, 280), [.contents: 360])
        XCTAssertEqual(widths([.contents], 1400, 10, 280), [.contents: 200])
        XCTAssertEqual(widths([.contents], 700, 360, 280), [.contents: 220], "the page keeps 480")
        XCTAssertEqual(widths([.contents, .options], 980, 360, 400), [.contents: 220, .options: 280])
        XCTAssertEqual(widths([.contents, .options], 1100, 360, 400), [.contents: 220, .options: 400], "the newer one first")
        XCTAssertEqual(ReaderPanel.contents.width(wanted: 360, others: 400, window: 1100), 220)
    }

    func testPanelsKeepTwoPages() {
        let panels = ReaderPanel.contents.width + ReaderPanel.options.width
        XCTAssertFalse(ReaderTouch.isOnePageWindow(width: 1280 - panels, height: 744, strip: false, panels: panels))
        XCTAssertTrue(ReaderTouch.isOnePageWindow(width: 1280 - panels, height: 744, strip: false), "a window that narrow")
    }

    func testCounter() {
        XCTAssertEqual(PageScrubber.counter(pages: [12], count: 32), "13 of 32")
        XCTAssertEqual(PageScrubber.counter(pages: [12, 13], count: 32), "13–14 of 32")
        XCTAssertEqual(PageScrubber.counter(pages: [13, 12], count: 32), "13–14 of 32", "right to left")
        XCTAssertEqual(PageScrubber.counter(pages: [], count: 0), "")
    }
}
