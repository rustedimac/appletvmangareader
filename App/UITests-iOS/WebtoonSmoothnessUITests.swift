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
        // The meter's numbers ride on the strip's value ("…; meter: frames=…").
        func meterReport() -> String? {
            let value = strip.value as? String ?? ""
            return value.range(of: "meter: ").map { String(value[$0.upperBound...]) }
        }
        XCTAssertNotNil(meterReport(), "Frame meter is off: \(strip.value ?? "")")
        // Let the first pages decode, then fling down the strip and back.
        sleep(2)
        for _ in 0..<5 { strip.swipeUp(velocity: .fast); usleep(700_000) }
        for _ in 0..<3 { strip.swipeDown(velocity: .fast); usleep(700_000) }
        for _ in 0..<3 { strip.swipeUp(velocity: .default); usleep(900_000) }
        sleep(2)

        let report = meterReport() ?? ""
        print("FRAME METER: \(report)")
        let attachment = XCTAttachment(string: report)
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

    /// A tap stops a coasting strip, like a scroll view (John, 2026-12-05:
    /// "I have to tap AND slide a bit"), and that tap neither turns nor
    /// shows or hides the bars.
    func testATapStopsAFling() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon"]
        app.launch()
        let strip = element("reader.webtoon.strip")
        XCTAssertTrue(strip.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
        func offset() -> Int {
            let value = strip.value as? String ?? ""
            guard let range = value.range(of: "offset=") else { return -1 }
            return Int(value[range.upperBound...].prefix { $0.isNumber || $0 == "-" }) ?? -1
        }
        sleep(2)
        let barsBefore = element("reader.chrome.options").exists
        strip.swipeUp(velocity: .fast)
        let window = app.windows.firstMatch
        window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let stopped = offset()
        XCTAssertGreaterThan(stopped, 0, "The swipe didn't scroll: \(strip.value ?? "")")
        sleep(1)
        let later = offset()
        XCTAssertLessThanOrEqual(abs(later - stopped), 2, "The strip kept coasting after the tap: \(stopped) -> \(later)")
        XCTAssertEqual(element("reader.chrome.options").exists, barsBefore, "The stopping tap toggled the bars")
    }
}
