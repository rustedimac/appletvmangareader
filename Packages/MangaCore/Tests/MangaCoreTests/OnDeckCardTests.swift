import XCTest
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import MangaCore

/// The reader opening out of and closing into the On Deck bar as a card
/// (`OnDeckCard`, docs/ON_DECK.md).
final class OnDeckCardTests: XCTestCase {
    /// iPhone portrait: the full screen and the bar above the tab bar.
    private let phone = OnDeckCard(reader: CGRect(x: 0, y: 0, width: 402, height: 874),
                                   bar: CGRect(x: 20, y: 730, width: 361, height: 64), readerRadius: 55)
    /// iPad 13-inch landscape: the bar at the bottom left.
    private let pad = OnDeckCard(reader: CGRect(x: 0, y: 0, width: 1376, height: 1032),
                                 bar: CGRect(x: 20, y: 956, width: 400, height: 56), readerRadius: 18)

    private func assertEqual(_ a: CGRect, _ b: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(a.minX, b.minX, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(a.minY, b.minY, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(a.width, b.width, accuracy: 0.001, file: file, line: line)
        XCTAssertEqual(a.height, b.height, accuracy: 0.001, file: file, line: line)
    }

    func testStartsAsTheBarAndEndsAsTheReader() {
        for card in [phone, pad] {
            assertEqual(card.frame(0), card.bar)
            assertEqual(card.frame(1), card.reader)
            XCTAssertEqual(card.radius(0), card.bar.height / 2, accuracy: 0.001)
            XCTAssertEqual(card.radius(1), card.readerRadius, accuracy: 0.001)
            XCTAssertEqual(card.scale(1), 1, accuracy: 0.001)
            assertEqual(card.content(1), card.reader)
        }
    }

    func testOutOfRangeProgressStaysAtTheEnds() {
        assertEqual(phone.frame(-0.5), phone.bar)
        assertEqual(phone.frame(1.5), phone.reader)
    }

    /// The card rises before it widens: halfway, its top is halfway up but
    /// its sides are still nearer the bar's.
    func testRisesBeforeItWidens() {
        for card in [phone, pad] {
            let half = card.frame(0.5)
            XCTAssertEqual(half.minY, (card.bar.minY + card.reader.minY) / 2, accuracy: 0.001)
            XCTAssertLessThan(half.width, (card.bar.width + card.reader.width) / 2)
            XCTAssertGreaterThanOrEqual(half.width, card.bar.width)
        }
    }

    /// The reader inside keeps its shape: scaled to the card's width,
    /// pinned to its top, and never narrower than the card.
    func testContentKeepsTheReadersShape() {
        for card in [phone, pad] {
            for p in stride(from: 0.0, through: 1.0, by: 0.1) {
                let frame = card.frame(p), content = card.content(p)
                XCTAssertEqual(content.minY, frame.minY, accuracy: 0.001)
                XCTAssertEqual(content.width, frame.width, accuracy: 0.001)
                XCTAssertEqual(content.width / content.height, card.reader.width / card.reader.height, accuracy: 0.001)
            }
        }
    }

    func testCornersNeverPassHalfTheCard() {
        for card in [phone, pad] {
            for p in stride(from: 0.0, through: 1.0, by: 0.05) {
                let frame = card.frame(p)
                XCTAssertLessThanOrEqual(card.radius(p), min(frame.width, frame.height) / 2 + 0.001)
            }
        }
    }

    func testBarFadesOutEarly() {
        XCTAssertEqual(OnDeckCard.barOpacity(0), 1, accuracy: 0.001)
        XCTAssertGreaterThan(OnDeckCard.barOpacity(0.1), 0.5)
        XCTAssertEqual(OnDeckCard.barOpacity(OnDeckCard.barFadeEnd), 0, accuracy: 0.001)
        XCTAssertEqual(OnDeckCard.barOpacity(1), 0, accuracy: 0.001)
    }

    /// The reader in the card is gone before the card is down to the bar's
    /// size, and all there from about half way.
    func testReaderFadesBeforeTheCardLands() {
        XCTAssertEqual(OnDeckCard.readerOpacity(0), 0, accuracy: 0.001)
        XCTAssertEqual(OnDeckCard.readerOpacity(OnDeckCard.readerFadeStart), 0, accuracy: 0.001)
        XCTAssertEqual(OnDeckCard.readerOpacity(OnDeckCard.readerFadeEnd), 1, accuracy: 0.001)
        XCTAssertEqual(OnDeckCard.readerOpacity(1), 1, accuracy: 0.001)
        XCTAssertGreaterThan(phone.frame(OnDeckCard.readerFadeStart).height, phone.bar.height)
    }

    /// The spring starts at 0, overshoots a little, and has settled by
    /// `springLength`.
    func testSpringSettles() {
        XCTAssertEqual(OnDeckCard.spring(0), 0, accuracy: 0.0001)
        XCTAssertEqual(OnDeckCard.spring(OnDeckCard.springLength), 1, accuracy: 0.01)
        let peak = stride(from: 0.0, through: OnDeckCard.springLength, by: 0.005).map { OnDeckCard.spring($0) }.max()!
        XCTAssertGreaterThan(peak, 1)
        XCTAssertLessThan(peak, 1.03)
        XCTAssertEqual(OnDeckCard.spring(0.8, damping: 1), 1, accuracy: 0.01)
    }
}
