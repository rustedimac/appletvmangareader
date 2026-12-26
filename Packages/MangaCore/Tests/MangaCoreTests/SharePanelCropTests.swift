import XCTest
@testable import MangaCore

/// Share Panel's crop geometry (docs/LOOKUP.md, "Share Panel").
final class SharePanelCropTests: XCTestCase {
    private let bubble = TextBox(x: 0.6, y: 0.2, width: 0.1, height: 0.15)

    func testAPagedPageShowsWhole() {
        let region = SharePanelCrop.region(bubble: bubble, pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertEqual(region, TextBox(x: 0, y: 0, width: 1, height: 1))
    }

    func testATallStripShowsAWindowAroundTheBubble() {
        // A 1000 x 10000 strip: the window is 1.5 widths tall, centred on the bubble.
        let strip = TextBox(x: 0.4, y: 0.5, width: 0.2, height: 0.02)
        let region = SharePanelCrop.region(bubble: strip, pixelWidth: 1000, pixelHeight: 10000)
        XCTAssertEqual(region.height, 0.15, accuracy: 1e-9)
        XCTAssertEqual(region.midY, strip.midY, accuracy: 1e-9)
        // Near the top it stays on the page.
        let top = SharePanelCrop.region(bubble: TextBox(x: 0.4, y: 0, width: 0.2, height: 0.01),
                                        pixelWidth: 1000, pixelHeight: 10000)
        XCTAssertEqual(top.y, 0)
    }

    func testTheFirstCropHoldsTheBubbleWithRoomAround() {
        let region = TextBox(x: 0, y: 0, width: 1, height: 1)
        let crop = SharePanelCrop.initial(bubble: bubble, region: region, pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertLessThan(crop.x, bubble.x)
        XCTAssertGreaterThan(crop.maxX, bubble.maxX)
        XCTAssertLessThan(crop.y, bubble.y)
        XCTAssertGreaterThan(crop.maxY, bubble.maxY)
        // At least 0.08 of the page's width (80 px; half the bubble's shorter
        // side is only 50 px) on every side, in pixels.
        let left = (bubble.x - crop.x) * 1000, top = (bubble.y - crop.y) * 1500
        XCTAssertGreaterThanOrEqual(left, 80 - 1e-6)
        XCTAssertGreaterThanOrEqual(top, 80 - 1e-6)
    }

    func testAWideLineGetsATightFrame() {
        // A speech line across most of the page, one line tall: the frame
        // hugs it rather than growing by its length.
        let line = TextBox(x: 0.1, y: 0.6, width: 0.7, height: 0.06)
        let region = TextBox(x: 0, y: 0, width: 1, height: 1)
        let crop = SharePanelCrop.initial(bubble: line, region: region, pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertEqual(crop.width, 0.86, accuracy: 1e-6)
        XCTAssertEqual(crop.height * 1500, 400, accuracy: 1e-6)
        XCTAssertGreaterThanOrEqual(crop.x, 0)
        XCTAssertLessThanOrEqual(crop.maxX, 1 + 1e-9)
    }

    func testTheFirstCropStaysOnThePageAtAnEdge() {
        let corner = TextBox(x: 0.92, y: 0.9, width: 0.08, height: 0.1)
        let region = TextBox(x: 0, y: 0, width: 1, height: 1)
        let crop = SharePanelCrop.initial(bubble: corner, region: region, pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertEqual(crop.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(crop.maxY, 1, accuracy: 1e-9)
        XCTAssertLessThanOrEqual(crop.x, corner.x)
        XCTAssertLessThanOrEqual(crop.y, corner.y)
    }

    func testDraggingACornerKeepsTheOppositeOne() {
        let region = TextBox(x: 0, y: 0, width: 1, height: 1)
        let crop = TextBox(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let moved = SharePanelCrop.moving(crop, corner: .topLeading, to: 0.1, y: 0.05, region: region,
                                          pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertEqual(moved.x, 0.1, accuracy: 1e-9)
        XCTAssertEqual(moved.y, 0.05, accuracy: 1e-9)
        XCTAssertEqual(moved.maxX, crop.maxX, accuracy: 1e-9)
        XCTAssertEqual(moved.maxY, crop.maxY, accuracy: 1e-9)
    }

    func testACornerCantCrossOrLeaveTheWindow() {
        let region = TextBox(x: 0, y: 0, width: 1, height: 1)
        let crop = TextBox(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let crossed = SharePanelCrop.moving(crop, corner: .bottomTrailing, to: 0, y: 0, region: region,
                                            pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertEqual(crossed.width, SharePanelCrop.minSide, accuracy: 1e-9)
        XCTAssertEqual(crossed.height * 1500, SharePanelCrop.minSide * 1000, accuracy: 1e-6)
        let out = SharePanelCrop.moving(crop, corner: .bottomTrailing, to: 3, y: 3, region: region,
                                        pixelWidth: 1000, pixelHeight: 1500)
        XCTAssertEqual(out.maxX, 1, accuracy: 1e-9)
        XCTAssertEqual(out.maxY, 1, accuracy: 1e-9)
    }

    func testSlidingStopsAtTheEdge() {
        let region = TextBox(x: 0, y: 0, width: 1, height: 1)
        let crop = TextBox(x: 0.2, y: 0.2, width: 0.4, height: 0.4)
        let slid = SharePanelCrop.moved(crop, dx: 1, dy: -1, region: region)
        XCTAssertEqual(slid.x, 0.6, accuracy: 1e-9)
        XCTAssertEqual(slid.y, 0, accuracy: 1e-9)
        XCTAssertEqual(slid.width, 0.4, accuracy: 1e-9)
    }

    func testPixelsStayInsideThePicture() {
        let px = SharePanelCrop.pixels(TextBox(x: -0.1, y: 0.5, width: 1.5, height: 0.6), pixelWidth: 100, pixelHeight: 200)
        XCTAssertEqual(px.x, 0)
        XCTAssertEqual(px.y, 100)
        XCTAssertEqual(px.width, 100)
        XCTAssertEqual(px.height, 100)
    }
}

/// The feature gate: every build answers "unlocked".
final class FeatureAccessTests: XCTestCase {
    func testEveryBuildUnlocksEverything() {
        let access = FeatureAccessChoice.make(arguments: ["MangaReader"])
        XCTAssertTrue(access is AlwaysUnlocked)
        for feature in GatedFeature.allCases { XCTAssertTrue(access.isUnlocked(feature), "\(feature) is locked") }
    }

    func testOnlyTheTestArgumentLocks() {
        XCTAssertTrue(FeatureAccessChoice.make(arguments: ["x", "-featureGate", "unlocked"]) is AlwaysUnlocked)
        XCTAssertTrue(FeatureAccessChoice.make(arguments: ["x", "-featureGate"]) is AlwaysUnlocked)
        let locked = FeatureAccessChoice.make(arguments: ["x", "-featureGate", "locked"])
        XCTAssertFalse(locked.isUnlocked(.sharePanel))
    }
}
