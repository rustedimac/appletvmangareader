import XCTest

/// Group by Volume on the series page. Demo Kavita's series 7
/// (`-demoVolumes`) has 10 chapters: volumes of two for chapters 1-9 and
/// chapter 10 in no volume, so the list shows Volume 1 to Volume 5 and
/// Other Chapters. The series' "…" menu turns grouping off for that series
/// and resets it to the default.
final class VolumeGroupsUITests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ extra: [String] = []) {
        continueAfterFailure = false
        // A landscape test before this one can leave the simulator turned.
        XCUIDevice.shared.orientation = .portrait
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoVolumes",
                               "-uiTestingOpenLink", "series:Demo Kavita:7"] + extra
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    private func header(_ id: String) -> XCUIElement {
        app.descendants(matching: .any)["series.volume.\(id)"]
    }

    private func snapshot(_ name: String) {
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Scrolls until the first volume header is on screen.
    private func scrollToVolumes() {
        let first = header("volume-1-0")
        XCTAssertTrue(first.scrolledIntoView(in: app), "No Volume 1 header")
    }

    /// The Group by Volume item: a Toggle in a Menu keeps its label.
    private var groupItem: XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Group by Volume'")).firstMatch
    }

    private func openMore() {
        let more = app.buttons["series.more"]
        XCTAssertTrue(more.waitForExistence(slow: 5), "No … menu")
        more.tap()
    }

    func testChaptersListUnderTheirVolumes() {
        launch()
        scrollToVolumes()
        XCTAssertTrue(header("volume-1-0").label.contains("Volume 1"))
        XCTAssertTrue(header("volume-1-0").label.contains("2 chapters"))
        snapshot("volumes-light")
        // The list builds rows near the screen only: scroll to the end.
        let other = header("volume-none-5")
        for _ in 0..<8 where !other.exists { app.swipeUp() }
        XCTAssertTrue(other.waitForExistence(slow: 5), "Chapter 10 is in no volume")
        XCTAssertTrue(header("volume-none-5").label.contains("Other Chapters"))
        snapshot("volumes-light-end")
    }

    func testSeriesMenuTurnsGroupingOffAndResets() {
        launch()
        scrollToVolumes()
        openMore()
        XCTAssertTrue(groupItem.waitForExistence(slow: 5), "No Group by Volume item")
        XCTAssertTrue(groupItem.label.contains("Default (On)"), groupItem.label)
        snapshot("volumes-menu")
        groupItem.tap()
        XCTAssertTrue(header("volume-1-0").waitForNonExistence(timeout: 5), "Grouping off: one list")
        XCTAssertTrue(app.buttons["chapter.7-1"].waitForExistence(slow: 5))
        snapshot("volumes-off")

        openMore()
        let reset = app.buttons["series.more.groupByVolume.reset"].exists
            ? app.buttons["series.more.groupByVolume.reset"] : app.buttons["Reset Group by Volume"].firstMatch
        XCTAssertTrue(reset.waitForExistence(slow: 5), "No reset once the series has its own choice")
        reset.tap()
        XCTAssertTrue(header("volume-1-0").waitForExistence(slow: 5), "Back on the default: grouped")
    }

    private func waitFor(_ element: XCUIElement, _ predicate: String, timeout: TimeInterval = 10) -> Bool {
        let expectation = XCTNSPredicateExpectation(predicate: NSPredicate(format: predicate), object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout * ciSlow) == .completed
    }

    /// Mark Volume as Unread from the header's hold menu clears the
    /// volume's places, and Undo brings them back (`-demoProgress`:
    /// chapters 1 and 2 read, chapter 3 at page 6).
    func testMarkVolumeUnreadCanBeUndone() {
        launch(["-demoProgress"])
        scrollToVolumes()
        let first = app.buttons["chapter.7-1"]
        XCTAssertTrue(waitFor(first, "value == 'read'"), "Chapter 1 should start read")
        header("volume-1-0").press(forDuration: 1.2)
        let item = app.buttons["Mark Volume as Unread"].firstMatch
        XCTAssertTrue(item.waitForExistence(slow: 5), "No Mark Volume as Unread")
        item.tap()
        XCTAssertTrue(waitFor(first, "value == 'unread'"), "Volume 1 wasn't marked unread")
        XCTAssertTrue(waitFor(app.buttons["chapter.7-3"], "value == 'in progress'"), "Volume 2 must keep its place")
        // A linked series page is a cover over the tabs, which keep their
        // own (hidden) notice: use the one on screen.
        XCTAssertTrue(app.buttons["undo.button"].firstMatch.waitForExistence(slow: 5), "No Undo notice")
        let texts = app.descendants(matching: .any).matching(identifier: "undo.text").allElementsBoundByIndex
        XCTAssertTrue(texts.contains { $0.label == "Marked Volume 1 unread" }, texts.map(\.label).description)
        let button = app.buttons.matching(identifier: "undo.button").allElementsBoundByIndex.first { $0.isHittable }
        XCTAssertNotNil(button, "The Undo notice is hidden under the series page")
        button?.tap()
        XCTAssertTrue(waitFor(first, "value == 'read'"), "Undo didn't bring back chapter 1")
        XCTAssertTrue(waitFor(app.buttons["chapter.7-2"], "value == 'read'"), "Undo didn't bring back chapter 2")
    }

    func testVolumesInDark() {
        launch(["-uiTestingAppearance", "dark"])
        scrollToVolumes()
        snapshot("volumes-dark")
    }

    /// Sideways (iPad shows the page in its reading column).
    func testVolumesLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        defer { XCUIDevice.shared.orientation = .portrait }
        launch()
        scrollToVolumes()
        snapshot("volumes-landscape")
        launch(["-uiTestingAppearance", "dark"])
        scrollToVolumes()
        snapshot("volumes-landscape-dark")
    }

    func testSeriesWithoutVolumesHasNoMenuItem() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:7"]
        app.launch()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15))
        XCTAssertTrue(app.buttons["chapter.7-1"].waitForExistence(slow: 10))
        XCTAssertFalse(header("volume-1-0").exists)
        openMore()
        XCTAssertTrue(app.buttons["series.more.read"].waitForExistence(slow: 5) || app.buttons["Mark Series as Read"].exists)
        XCTAssertFalse(groupItem.exists, "No Group by Volume on a series without volumes")
    }
}
