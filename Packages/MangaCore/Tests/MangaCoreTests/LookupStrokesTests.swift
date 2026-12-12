import XCTest
@testable import MangaCore

/// The kanji page's stroke order: the file the app downloads, and the SVG
/// path data KanjiVG writes each stroke in.
final class LookupStrokesTests: XCTestCase {
    func testTheStrokeFileReadsBackInWritingOrder() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("strokes-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let writer = try LookupStrokeWriter(path: path)
        try writer.add("二", strokes: ["M30,30 L80,29", "M20,60c20,-1 50,-1 70,-2"])
        try writer.finish()

        let strokes = try LookupStrokeDictionary(path: path)
        XCTAssertEqual(strokes.strokes("二"), ["M30,30 L80,29", "M20,60c20,-1 50,-1 70,-2"])
        XCTAssertNil(strokes.strokes("三"))
    }

    func testAnOldStrokeFileIsRefused() throws {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("strokes-\(UUID().uuidString).sqlite").path
        defer { try? FileManager.default.removeItem(atPath: path) }
        let db = try SQLiteDatabase(path: path, readOnly: false)
        try db.exec(LookupStrokeSchema.create + "INSERT INTO meta VALUES ('schema', 'k0');")
        XCTAssertThrowsError(try LookupStrokeDictionary(path: path))
    }

    func testPathDataBecomesAbsoluteSegments() {
        typealias P = StrokePath.Point
        // KanjiVG's usual shape: an absolute move, then relative curves.
        XCTAssertEqual(StrokePath.parse("M11,54.25c3.5,0.75,9.25,0.5,13.125,0.75"),
                       [.move(P(11, 54.25)), .curve(P(14.5, 55), P(20.25, 54.75), P(24.125, 55))])
        // Numbers run together ("-1.5-2", ".5.5"), and pairs after M are lines.
        XCTAssertEqual(StrokePath.parse("M1,1 2,2l-1.5-2 .5.5"),
                       [.move(P(1, 1)), .line(P(2, 2)), .line(P(0.5, 0)), .line(P(1, 0.5))])
        // S mirrors the last curve's second control point; H and V keep the other axis.
        XCTAssertEqual(StrokePath.parse("M0,0 C0,10 10,10 10,0 S20,-10 20,0 H25 v5 Z"),
                       [.move(P(0, 0)), .curve(P(0, 10), P(10, 10), P(10, 0)),
                        .curve(P(10, -10), P(20, -10), P(20, 0)),
                        .line(P(25, 0)), .line(P(25, 5)), .close])
        // Repeated curves after one C, and exponents.
        XCTAssertEqual(StrokePath.parse("M0 0c1 1 2 2 3 3 1 1 2 2 3 3L1e1,2E-1").count, 4)
        XCTAssertEqual(StrokePath.parse("M0 0L1e1,2E-1").last, .line(P(10, 0.2)))
        // Something it doesn't draw (an arc) ends the stroke there.
        XCTAssertEqual(StrokePath.parse("M1,1 L2,2 A1,1 0 0 1 3,3 L4,4"), [.move(P(1, 1)), .line(P(2, 2))])
        XCTAssertEqual(StrokePath.start("M30,30 L80,29"), P(30, 30))
        XCTAssertNil(StrokePath.start(""))
    }
}
