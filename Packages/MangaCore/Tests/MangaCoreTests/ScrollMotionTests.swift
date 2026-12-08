import XCTest
@testable import MangaCore

final class ScrollMotionTests: XCTestCase {
    private let frame = 1.0 / 60

    /// Runs the follower at 60 fps and returns each frame's movement.
    private func steps(_ f: inout SmoothFollower, target: (Int) -> Double, frames: Int) -> [Double] {
        var out: [Double] = []
        for i in 0..<frames {
            let before = f.position
            f.step(toward: target(i), dt: frame)
            out.append(f.position - before)
        }
        return out
    }

    func testFollowerReachesATargetWithoutOvershootOrSpeedJumps() {
        var f = SmoothFollower(position: 0, smoothTime: 0.16)
        let moves = steps(&f, target: { _ in 500 }, frames: 60)
        XCTAssertEqual(f.position, 500, accuracy: 0.5)
        XCTAssertTrue(moves.allSatisfy { $0 >= 0 }, "went backwards: \(moves)")
        var stats = FrameStats()
        moves.forEach { stats.addMotion(step: $0) }
        XCTAssertEqual(stats.jumps, 0, "\(moves)")
        XCTAssertTrue(f.hasSettled(at: 500))
    }

    func testASecondClickMidGlideKeepsTheSpeedContinuous() {
        var f = SmoothFollower(position: 0, smoothTime: 0.16)
        // Clicks 0.15 s apart, each adding 400 points.
        let moves = steps(&f, target: { i in Double(min(i / 9 + 1, 4)) * 400 }, frames: 120)
        var stats = FrameStats()
        moves.forEach { stats.addMotion(step: $0) }
        XCTAssertEqual(stats.jumps, 0, "\(moves)")
        XCTAssertEqual(f.position, 1600, accuracy: 1)
    }

    func testTheOldEaseOutRestartJumpsAndTheMeterSeesIt() {
        // The old glide: a cubic ease-out restarted by each click.
        var y = 0.0, from = 0.0, target = 400.0, start = 0.0
        var stats = FrameStats()
        for i in 0..<60 {
            let t = Double(i) * frame
            if i == 9 { from = y; target += 400; start = t - frame }
            let p = min(1, (t - start) / 0.25)
            let next = from + (target - from) * (1 - pow(1 - p, 3))
            stats.addMotion(step: next - y)
            y = next
        }
        XCTAssertGreaterThan(stats.jumps, 0)
    }

    func testStopTargetEasesOutWithoutComingBack() {
        var f = SmoothFollower(position: 0, velocity: 1500, smoothTime: 0.16)
        let stop = f.stopTarget
        let moves = steps(&f, target: { _ in stop }, frames: 60)
        XCTAssertTrue(moves.allSatisfy { $0 >= -0.001 }, "came back: \(moves)")
        XCTAssertEqual(f.position, stop, accuracy: 0.5)
        XCTAssertEqual(stop, 120, accuracy: 0.001)
    }

    func testTouchReleaseDropsTheLiftOffRoll() {
        // Dragged 300 points, held still, then rolled 20 back while lifting.
        var samples = (0...30).map { TouchRelease.Sample(time: Double($0) * 0.01, travel: Double($0) * 10) }
        samples += (1...20).map { TouchRelease.Sample(time: 0.3 + Double($0) * 0.01, travel: 300) }
        samples += [TouchRelease.Sample(time: 0.53, travel: 290), TouchRelease.Sample(time: 0.55, travel: 280)]
        let end = TouchRelease.resolve(samples)
        XCTAssertEqual(end.travel, 300)
        XCTAssertEqual(end.velocity, 0)
    }

    func testTouchReleaseKeepsAFlick() {
        let samples = (0...20).map { TouchRelease.Sample(time: Double($0) * 0.01, travel: Double($0) * 30) }
        let end = TouchRelease.resolve(samples)
        XCTAssertEqual(end.travel, 600)
        XCTAssertEqual(end.velocity, 3000, accuracy: 1)
    }

    func testTouchReleaseSlowDragEndsWithoutCoast() {
        let samples = (0...50).map { TouchRelease.Sample(time: Double($0) * 0.02, travel: Double($0) * 2) }
        let end = TouchRelease.resolve(samples)
        XCTAssertEqual(end.velocity, 0)
        XCTAssertEqual(end.travel, 100, accuracy: 10)
    }

    func testFastSlideSpeedRamps() {
        XCTAssertEqual(LibraryFastSlide.rowsPerSecond(slidingFor: 0), LibraryFastSlide.startRate)
        XCTAssertEqual(LibraryFastSlide.rowsPerSecond(slidingFor: 99), LibraryFastSlide.topRate)
        XCTAssertLessThan(LibraryFastSlide.rowsPerSecond(slidingFor: 1), LibraryFastSlide.rowsPerSecond(slidingFor: 2))
    }

    func testFastSlideIndexKeepsTheColumn() {
        XCTAssertEqual(LibraryFastSlide.index(from: 2, rows: 1, columns: 6, count: 100), 8)
        XCTAssertEqual(LibraryFastSlide.index(from: 14, rows: -2, columns: 6, count: 100), 2)
        XCTAssertEqual(LibraryFastSlide.index(from: 3, rows: -1, columns: 6, count: 100), nil)
        XCTAssertEqual(LibraryFastSlide.index(from: 8, rows: -3, columns: 6, count: 100), 2)
        // Into a shorter last row: its last item.
        XCTAssertEqual(LibraryFastSlide.index(from: 5, rows: 1, columns: 6, count: 9), 8)
        // Already on the last row.
        XCTAssertEqual(LibraryFastSlide.index(from: 7, rows: 1, columns: 6, count: 9), nil)
        XCTAssertFalse(LibraryFastSlide.isOffered(titleOrder: true))
    }

    func testMeterJumpsIgnoreStartAndStop() {
        var stats = FrameStats()
        [0, 10, 25, 33, 34, 34, 0, 0, 8, 20, 22].forEach { stats.addMotion(step: Double($0)) }
        XCTAssertEqual(stats.jumps, 0)
        stats.addMotion(step: 60)
        XCTAssertEqual(stats.jumps, 1)
        XCTAssertTrue(stats.report.hasSuffix("jumps=1"), stats.report)
    }
}
