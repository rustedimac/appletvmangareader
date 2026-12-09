import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import MangaCore

/// The reader's genie into the On Deck bar (`OnDeckGenie`, docs/ON_DECK.md).
final class OnDeckGenieTests: XCTestCase {
    /// iPhone portrait: the full screen into the bar above the tab bar.
    private let phone = OnDeckGenie(source: CGRect(x: 0, y: 0, width: 393, height: 852),
                                    target: CGRect(x: 16, y: 700, width: 361, height: 64))
    /// iPad 13-inch landscape: the bar at the bottom left.
    private let pad = OnDeckGenie(source: CGRect(x: 0, y: 0, width: 1376, height: 1032),
                                  target: CGRect(x: 20, y: 960, width: 400, height: 56))

    private func strips(_ genie: OnDeckGenie, _ progress: Double, count: Int = 40) -> [CGRect] {
        (0..<count).map { genie.strip(from: Double($0) / Double(count), to: Double($0 + 1) / Double(count),
                                      progress: progress) }
    }

    func testStartsAsTheReader() {
        for genie in [phone, pad] {
            let all = strips(genie, 0)
            XCTAssertEqual(all.first!.minY, genie.source.minY, accuracy: 0.001)
            XCTAssertEqual(all.last!.maxY, genie.source.maxY, accuracy: 0.001)
            for strip in all {
                XCTAssertEqual(strip.minX, genie.source.minX, accuracy: 0.001)
                XCTAssertEqual(strip.maxX, genie.source.maxX, accuracy: 0.001)
            }
        }
    }

    func testEndsAsTheBar() {
        for genie in [phone, pad] {
            let all = strips(genie, 1)
            XCTAssertEqual(all.first!.minY, genie.target.minY, accuracy: 0.001)
            XCTAssertEqual(all.last!.maxY, genie.target.maxY, accuracy: 0.001)
            for strip in all {
                XCTAssertEqual(strip.minX, genie.target.minX, accuracy: 0.001)
                XCTAssertEqual(strip.maxX, genie.target.maxX, accuracy: 0.001)
            }
        }
    }

    /// Strips stay in order and touch: no gaps, no overlaps, at any moment.
    func testStripsTileTheShape() {
        for genie in [phone, pad] {
            for step in 0...20 {
                let all = strips(genie, Double(step) / 20)
                for (upper, lower) in zip(all, all.dropFirst()) {
                    XCTAssertEqual(upper.maxY, lower.minY, accuracy: 0.001)
                    XCTAssertGreaterThanOrEqual(upper.height, 0)
                }
            }
        }
    }

    /// Mid-way the bottom is already as narrow as the bar's neck while the
    /// top is still nearly the reader's width: the genie's funnel.
    func testMidwayIsAFunnel() {
        let all = strips(pad, 0.45)
        XCTAssertGreaterThan(all.first!.width, pad.source.width * 0.8)
        XCTAssertLessThan(all.last!.width, pad.target.width)
        XCTAssertLessThan(all.last!.midX, pad.source.midX, "The neck should lean toward the bar at the left")
    }

    /// iPhone's bar is nearly as wide as the screen; the neck still pinches
    /// in mid-way, then opens back out to the bar's width.
    func testPhoneNeckPinchesThenOpens() {
        let mid = phone.edges(atY: Double(phone.target.midY), progress: 0.5)
        XCTAssertGreaterThan(mid.left, Double(phone.target.minX) + 50)
        XCTAssertLessThan(mid.right, Double(phone.target.maxX) - 50)
        let end = phone.edges(atY: Double(phone.target.midY), progress: 1)
        XCTAssertEqual(end.left, Double(phone.target.minX), accuracy: 0.001)
    }

    /// A swipe to close can leave the reader's top below the bar's top:
    /// the sides go straight, nothing divides by zero.
    func testReaderPulledBelowTheBar() {
        let low = OnDeckGenie(source: CGRect(x: 40, y: 720, width: 313, height: 680),
                              target: CGRect(x: 16, y: 700, width: 361, height: 64))
        for step in 0...10 {
            for strip in strips(low, Double(step) / 10) {
                XCTAssertTrue(strip.minX.isFinite && strip.width.isFinite)
            }
        }
        XCTAssertEqual(strips(low, 1).last!.maxY, low.target.maxY, accuracy: 0.001)
    }
}
