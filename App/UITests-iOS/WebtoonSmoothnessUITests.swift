import XCTest

/// Scrolling smoothness of the vertical reader (docs/PERFORMANCE.md): flings
/// the demo strip up and down with the frame-rate meter on and reports its
/// numbers (refresh rate, fps, hitch time ratio) in the log and as an
/// attachment. CI's simulator is a slow shared machine at 60 Hz, so the
/// assertion is loose: the meter must have measured, and the strip must not
/// stall badly. Real numbers come from a device (Settings > Diagnostics).
final class WebtoonSmoothnessUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    func testFlingingTheStripStaysSmooth() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon", "-frameMeter", "1",
                               "-readerTapZones", "disabled"]
        app.launch()
        let strip = element("reader.webtoon.strip")
        XCTAssertTrue(strip.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
        let meter = element("reader.frameMeter")
        XCTAssertTrue(meter.waitForExistence(timeout: 5), "No frame meter:\n\(app.debugDescription)")
        // Let the first pages decode, then fling down the strip and back.
        sleep(2)
        for _ in 0..<5 { strip.swipeUp(velocity: .fast); usleep(700_000) }
        for _ in 0..<3 { strip.swipeDown(velocity: .fast); usleep(700_000) }
        for _ in 0..<3 { strip.swipeUp(velocity: .default); usleep(900_000) }
        sleep(2)

        let report = meter.value as? String ?? ""
        print("FRAME METER: \(report) | \(meter.label)")
        let attachment = XCTAttachment(string: report + "\n" + meter.label)
        attachment.name = "Frame meter"
        attachment.lifetime = .keepAlways
        add(attachment)

        let values = Dictionary(uniqueKeysWithValues: report.split(separator: " ").compactMap { pair -> (String, Double)? in
            let parts = pair.split(separator: "=")
            guard parts.count == 2, let value = Double(parts[1]) else { return nil }
            return (String(parts[0]), value)
        })
        XCTAssertGreaterThan(values["frames"] ?? 0, 30, "The meter measured nothing: \(report)")
        // Generous for a shared CI simulator; a device should be under 5.
        XCTAssertLessThan(values["hitch"] ?? .infinity, 150, "Scrolling stalled: \(report)")
    }
}
