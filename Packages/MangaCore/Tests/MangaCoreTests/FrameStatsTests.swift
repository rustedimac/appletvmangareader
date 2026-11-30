import XCTest
@testable import MangaCore

final class FrameStatsTests: XCTestCase {
    private let f120 = 1.0 / 120
    private let f60 = 1.0 / 60

    func testSteady120HzHasNoHitches() {
        var stats = FrameStats()
        for _ in 0..<240 { stats.add(interval: f120, duration: f120) }
        XCTAssertEqual(stats.frames, 240)
        XCTAssertEqual(stats.hitches, 0)
        XCTAssertEqual(stats.droppedFrames, 0)
        XCTAssertEqual(stats.refreshRate, 120)
        XCTAssertEqual(stats.fps, 120, accuracy: 0.5)
        XCTAssertEqual(stats.hitchRatio, 0)
        XCTAssertEqual(stats.rating, .smooth)
    }

    func testAOneFrameStallCountsOneDroppedFrame() {
        var stats = FrameStats()
        for _ in 0..<119 { stats.add(interval: f120, duration: f120) }
        stats.add(interval: 2 * f120, duration: f120)
        XCTAssertEqual(stats.hitches, 1)
        XCTAssertEqual(stats.droppedFrames, 1)
        // One frame of stale screen in about a second of motion.
        XCTAssertEqual(stats.hitchRatio, f120 * 1000 / (121 * f120), accuracy: 0.01)
    }

    func testCappedAt60OnA120HzScreenShowsAs60Hz() {
        // What iPhone did before CADisableMinimumFrameDurationOnPhone:
        // every frame on time, but only 60 of them.
        var stats = FrameStats()
        for _ in 0..<60 { stats.add(interval: f60, duration: f60) }
        XCTAssertEqual(stats.refreshRate, 60)
        XCTAssertEqual(stats.hitches, 0)
    }

    func testLongStallsMakeItChoppy() {
        var stats = FrameStats()
        for i in 0..<120 { stats.add(interval: i % 10 == 0 ? 4 * f120 : f120, duration: f120) }
        XCTAssertEqual(stats.hitches, 12)
        XCTAssertEqual(stats.droppedFrames, 36)
        XCTAssertEqual(stats.rating, .choppy)
        XCTAssertEqual(stats.worstInterval, 4 * f120, accuracy: 1e-9)
    }

    func testAGapBetweenScrollsIsIgnored() {
        var stats = FrameStats()
        stats.add(interval: f120, duration: f120)
        stats.add(interval: 3, duration: f120)
        stats.add(interval: 0, duration: f120)
        XCTAssertEqual(stats.frames, 1)
        XCTAssertEqual(stats.hitches, 0)
    }

    func testReportIsParseable() {
        var stats = FrameStats()
        for _ in 0..<10 { stats.add(interval: f120, duration: f120) }
        XCTAssertTrue(stats.report.hasPrefix("frames=10 "), stats.report)
        XCTAssertTrue(stats.report.contains("hz=120"), stats.report)
        XCTAssertTrue(stats.summary.hasPrefix("120 Hz"), stats.summary)
    }
}
