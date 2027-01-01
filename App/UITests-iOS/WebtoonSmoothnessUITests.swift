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
        XCTAssertTrue(strip.waitForExistence(slow: 15), "Reader did not appear:\n\(app.debugDescription)")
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

    /// Page changes in the real app, with Home and its posters behind the
    /// reader and a heavy reader's saved state (John, 2026-12-08: every
    /// page change felt "like a car running over a bump"). The meter counts
    /// the frames right after each page change apart (`pages=`,
    /// `pagehitches=`, `pageworstms=`); the numbers are printed as
    /// `FRAME METER (app):` to compare runs on the same Mac.
    func testPageChangesOverTheAppStaySmooth() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoProgress", "-uiTestingSeed", "heavyReader",
                               "-uiTestingReaderMode", "webtoon", "-frameMeter", "1"]
        app.launch()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "No posters on Home:\n\(app.debugDescription)")
        poster.tap()
        let read = element("series.continue")
        XCTAssertTrue(read.waitForExistence(slow: 10), "No Continue button:\n\(app.debugDescription)")
        read.tap()
        let strip = element("reader.webtoon.strip")
        XCTAssertTrue(strip.waitForExistence(slow: 15), "Webtoon reader did not open:\n\(app.debugDescription)")
        func meterReport() -> String? {
            let value = strip.value as? String ?? ""
            return value.range(of: "meter: ").map { String(value[$0.upperBound...]) }
        }
        XCTAssertNotNil(meterReport(), "Frame meter is off: \(strip.value ?? "")")
        sleep(2)
        // Steady swipes that each cross a page or two, down the chapter and back.
        for _ in 0..<8 { strip.swipeUp(velocity: .default); usleep(900_000) }
        for _ in 0..<4 { strip.swipeDown(velocity: .default); usleep(900_000) }
        sleep(3)

        let report = meterReport() ?? ""
        print("FRAME METER (app): \(report)")
        let attachment = XCTAttachment(string: report)
        attachment.name = "Frame meter over the app"
        attachment.lifetime = .keepAlways
        add(attachment)
        let values = Dictionary(uniqueKeysWithValues: report.split(separator: " ").compactMap { pair -> (String, Double)? in
            let parts = pair.split(separator: "=")
            guard parts.count == 2, let value = Double(parts[1]) else { return nil }
            return (String(parts[0]), value)
        })
        XCTAssertGreaterThan(values["frames"] ?? 0, 30, "The meter measured nothing: \(report)")
        XCTAssertGreaterThan(values["pages"] ?? 0, 2, "The swipes never changed page: \(report)")
    }

    /// The screen doesn't dim or lock while the vertical reader is open,
    /// also when nothing scrolls on its own.
    func testTheScreenStaysOnWhileReading() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon", "-screenAwakeProbe"]
        app.launch()
        XCTAssertTrue(element("reader.webtoon.strip").waitForExistence(slow: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
        let screen = element("reader.screenAwake")
        XCTAssertTrue(screen.waitForExistence(slow: 5), "No probe")
        sleep(2)
        XCTAssertEqual(screen.value as? String, "on")
    }

    /// Settings > Display > Keep Screen On set to Off leaves the screen to
    /// Auto-Lock while the reader is open (HIG D8; John, 2026-12-24).
    func testKeepScreenOnOffLetsTheScreenSleep() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerMode", "webtoon", "-screenAwakeProbe",
                               "-mangareader.readerKeepScreenOn", "0"]
        app.launch()
        XCTAssertTrue(element("reader.webtoon.strip").waitForExistence(slow: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
        let screen = element("reader.screenAwake")
        XCTAssertTrue(screen.waitForExistence(slow: 5), "No probe")
        sleep(2)
        XCTAssertEqual(screen.value as? String, "off")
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
        let middle = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        var barsBefore = false
        // On a slow machine the tap can come after the strip came to rest,
        // where it does toggle the bars: then once more.
        for up in [true, false, true] {
            barsBefore = element("reader.chrome.options").exists
            if up { strip.swipeUp(velocity: .fast) } else { strip.swipeDown(velocity: .fast) }
            middle.tap()
            let stopped = offset()
            XCTAssertTrue(!up || stopped > 0, "The swipe didn't scroll: \(strip.value ?? "")")
            sleep(1)
            let later = offset()
            XCTAssertLessThanOrEqual(abs(later - stopped), 2, "The strip kept coasting after the tap: \(stopped) -> \(later)")
            if element("reader.chrome.options").exists == barsBefore { break }
        }
        XCTAssertEqual(element("reader.chrome.options").exists, barsBefore, "The stopping tap toggled the bars")
    }
}
