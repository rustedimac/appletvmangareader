import XCTest
@testable import MangaCore

final class CompletionMotionTests: XCTestCase {
    func testTheLineKeepsTheLogoRatio() {
        // 14/72 of the ring's outer width, with the centre line between.
        XCTAssertEqual(CompletionMotion.lineWidth / CompletionMotion.diameter, 14.0 / 72.0, accuracy: 0.001)
        XCTAssertEqual(CompletionMotion.ringRadius + CompletionMotion.lineWidth / 2, CompletionMotion.diameter / 2,
                       accuracy: 0.01)
    }

    func testTheArcDrawsIn700ms() {
        XCTAssertEqual(CompletionMotion.drawn(at: 0), 0)
        XCTAssertEqual(CompletionMotion.drawn(at: 0.35), 0.5, accuracy: 0.0001)
        XCTAssertLessThan(CompletionMotion.drawn(at: 0.1), 0.05, "slow start")
        XCTAssertEqual(CompletionMotion.drawn(at: 0.7), 1)
        XCTAssertEqual(CompletionMotion.drawn(at: 5), 1)
        XCTAssertEqual(CompletionMotion.landing, 0.7)
    }

    func testTheSwellStartsWithNoJumpPeaksNear108AndSettles() {
        XCTAssertEqual(CompletionMotion.scale(at: 0.5), 1)
        XCTAssertEqual(CompletionMotion.scale(at: 0.7), 1)
        XCTAssertEqual(CompletionMotion.scale(at: 0.701), 1, accuracy: 0.002, "no jump at landing")
        let peak = stride(from: 0.7, through: 1.12, by: 0.001).map { CompletionMotion.scale(at: $0) }.max() ?? 0
        XCTAssertEqual(peak, 1.08, accuracy: 0.01)
        XCTAssertEqual(CompletionMotion.scale(at: 1.12), 1)
        XCTAssertEqual(CompletionMotion.scale(at: 2), 1)
    }

    func testDotsAreRandomButASeedRepeatsThem() {
        var a = SeededGenerator(seed: 7), b = SeededGenerator(seed: 7), c = SeededGenerator(seed: 8)
        let first = CompletionMotion.dots(using: &a)
        XCTAssertEqual(first, CompletionMotion.dots(using: &b))
        XCTAssertNotEqual(first, CompletionMotion.dots(using: &c))
        for seed in UInt64(0)..<200 {
            var g = SeededGenerator(seed: seed)
            let dots = CompletionMotion.dots(using: &g)
            XCTAssertTrue((5...9).contains(dots.count))
            for dot in dots {
                XCTAssertTrue((0.9...1.5).contains(dot.radius))
                XCTAssertTrue((4...9).contains(dot.travel))
                XCTAssertTrue((0...0.07).contains(dot.delay))
                XCTAssertTrue((0.38...0.52).contains(dot.life))
            }
        }
    }

    func testADotFliesOutFromTheEdgeAndFades() {
        let dot = CompletionMotion.Dot(angle: 0, radius: 1, travel: 6, delay: 0.02, life: 0.4)
        XCTAssertNil(dot.state(at: 0.7), "nothing before landing")
        XCTAssertNil(dot.state(at: 0.71), "waits for its delay")
        let mid = dot.state(at: 0.92)
        XCTAssertNotNil(mid)
        XCTAssertGreaterThan(mid?.distance ?? 0, 21.5)
        XCTAssertLessThan(mid?.opacity ?? 1, 1)
        let end = dot.state(at: 1.2)
        XCTAssertEqual(end?.distance ?? 0, 27.5, accuracy: 0.001)
        XCTAssertEqual(end?.opacity ?? 1, 0, accuracy: 0.001)
        XCTAssertLessThanOrEqual(0.7 + 0.07 + 0.52, CompletionMotion.total, "every dot has faded by the end")
    }

    func testEightFixedTicksFromTwelveOClock() {
        XCTAssertEqual(CompletionMotion.tickCount, 8)
        XCTAssertEqual(CompletionMotion.tickWidth, 2.2)
        XCTAssertEqual(CompletionMotion.tickAngle(0), -Double.pi / 2, accuracy: 1e-9, "12 o'clock")
        XCTAssertEqual(CompletionMotion.tickAngle(2), 0, accuracy: 1e-9, "3 o'clock, clockwise")
        XCTAssertNil(CompletionMotion.ticks(at: 0.7))
        let start = CompletionMotion.ticks(at: 0.701)
        XCTAssertEqual(start?.inner ?? 0, 22, accuracy: 0.1, "just outside the ring")
        XCTAssertEqual(start?.outer ?? 0, 27, accuracy: 0.1, "5 pt long")
        let late = CompletionMotion.ticks(at: 1.21)
        XCTAssertEqual(late?.inner ?? 0, 26, accuracy: 0.01, "4 pt out")
        XCTAssertLessThan(late?.opacity ?? 1, 0.05)
        XCTAssertNil(CompletionMotion.ticks(at: 1.3), "faded")
    }

    func testTheMotionIsAbout1point3Seconds() {
        XCTAssertEqual(CompletionMotion.total, 1.31, accuracy: 0.001)
        XCTAssertFalse(CompletionMotion.isFinished(at: 1.2))
        XCTAssertTrue(CompletionMotion.isFinished(at: 1.31))
    }
}
