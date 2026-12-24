import XCTest

/// How much longer waits may take on this machine. GitHub's macOS VMs run
/// UI tests 3 to 9 times slower than the maintainer's Mac (docs/CI.md), so
/// CI sets `TEST_RUNNER_CI_SLOW=3` there; xcodebuild hands it to the tests
/// as `CI_SLOW`. Waits only: a check that something does NOT appear just
/// waits longer, and nothing about what is checked changes.
let ciSlow: TimeInterval = {
    let raw = ProcessInfo.processInfo.environment["CI_SLOW"] ?? ""
    guard let value = TimeInterval(raw), value >= 1 else { return 1 }
    return value
}()

extension XCUIElement {
    /// `waitForExistence(timeout:)`, scaled by `ciSlow` on slow CI machines.
    @discardableResult
    func waitForExistence(slow timeout: TimeInterval) -> Bool {
        waitForExistence(timeout: timeout * ciSlow)
    }

    /// Waits for this element, swiping `app` up between waits: the series
    /// page is a List, which builds only the rows on screen, so a row below
    /// the fold (landscape) doesn't exist until it's scrolled to. Then
    /// scrolls it fully on screen, clear of the tab bar.
    @discardableResult
    func scrolledIntoView(in app: XCUIApplication, swipes: Int = 6) -> Bool {
        // A drag in window coordinates: after a rotation `app.swipeUp()`
        // can go the wrong way and not scroll at all.
        let window = app.windows.firstMatch
        func scroll() {
            window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.3)))
        }
        var found = waitForExistence(slow: 5)
        for _ in 0..<swipes where !found {
            scroll()
            found = waitForExistence(slow: 2)
        }
        // Then drags it to the middle, stopping before letting go: a fling in
        // landscape carried the row past the top, where the List drops it. A
        // row at the bottom edge counts as hittable, but the tab bar gets the tap.
        let screen: CGRect = window.frame
        var last = CGRect.null
        for _ in 0..<swipes where found && exists {
            let row: CGRect = frame
            if isHittable, row.maxY <= screen.maxY * 0.8 || row == last { break }
            last = row
            var move = screen.midY - row.midY
            // Covered in the middle, or no frame yet: on down the page.
            if row.isEmpty || abs(move) < 40 { move = -screen.height }
            move = max(-screen.height / 4, min(screen.height / 4, move))
            let middle = window.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            middle.withOffset(CGVector(dx: 0, dy: -move / 2))
                .press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: 0, dy: move / 2)),
                       withVelocity: .slow, thenHoldForDuration: 0.2)
        }
        return found
    }
}

/// Shared element lookups for the iOS UI tests.
extension XCUIApplication {
    /// Closes the popover `content` is in with a tap beside it, near the
    /// window's leading edge (the middle of the window can be under it).
    func closePopover(_ content: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.03, dy: 0.7)).tap()
        XCTAssertTrue(content.waitForNonExistence(timeout: 5 * ciSlow), "The popover didn't close", file: file, line: line)
    }

    /// Opens the series page's download choices: a tap on the round
    /// button always opens them.
    func openDownloadMenu(file: StaticString = #filePath, line: UInt = #line) {
        let button = buttons["series.download"]
        XCTAssertTrue(button.waitForExistence(slow: 10), "No download button on the series page", file: file, line: line)
        button.tap()
    }

    /// Opens the series page's download choices, then their Download
    /// Settings submenu (Remove After Reading, Keep Next Chapters
    /// Downloaded, Auto-Download New Chapters).
    func openDownloadSettings(file: StaticString = #filePath, line: UInt = #line) {
        openDownloadMenu(file: file, line: line)
        let settings = descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == %@ OR label == %@", "series.download.settings", "Download Settings"))
            .firstMatch
        XCTAssertTrue(settings.waitForExistence(slow: 5), "No Download Settings in the download menu", file: file, line: line)
        settings.tap()
    }

    /// A tab in the iPhone's bar. Scrolling folds the tabs into the open one
    /// and takes the others away: a tap on it brings them back.
    func tabInBar(_ title: String) -> XCUIElement {
        let tab = tabBars.buttons[title]
        let folded = tabBars.buttons.matching(NSPredicate(format: "label != 'Search'")).firstMatch
        if !tab.exists, folded.exists {
            folded.tap()
            _ = tab.waitForExistence(slow: 3)
        }
        return tab
    }

    /// iPhone: Collection's section button in the bar, its value the open
    /// section. iPad: the row of segments.
    var collectionSections: XCUIElement { descendants(matching: .any)["collection.sections"].firstMatch }

    /// An entry of Collection's section menu (iPhone, opened if needed) or a
    /// segment in the bar (iPad). A system menu's items may carry only their
    /// titles, so either name finds it.
    func collectionItem(_ identifier: String, _ title: String,
                        file: StaticString = #filePath, line: UInt = #line) -> XCUIElement {
        XCTAssertTrue(collectionSections.waitForExistence(slow: 10), "No Collection sections", file: file, line: line)
        if UIDevice.current.userInterfaceIdiom == .pad { return descendants(matching: .any)[identifier].firstMatch }
        let item = collectionViews.buttons
            .matching(NSPredicate(format: "identifier == %@ OR label BEGINSWITH %@", identifier, title)).firstMatch
        if !item.exists { collectionSections.tap() }
        return item
    }

    /// Opens a section of Collection by its raw value ("wordList").
    func openCollectionSection(_ section: String, file: StaticString = #filePath, line: UInt = #line) {
        let item = collectionItem("collection.section.\(section)", Self.collectionTitle(section), file: file, line: line)
        XCTAssertTrue(item.waitForExistence(slow: 5), "No \(section) in Collection", file: file, line: line)
        item.tap()
    }

    /// Opens Stats from Collection: the section menu's last entry on iPhone,
    /// the bar's button on iPad.
    func openCollectionStats(file: StaticString = #filePath, line: UInt = #line) {
        let item = collectionItem("collection.stats", "Stats", file: file, line: line)
        XCTAssertTrue(item.waitForExistence(slow: 5), "No Stats in Collection", file: file, line: line)
        // On its side an iPhone is too short for the whole menu: Stats sits
        // right at its lower edge, where a tap closes the menu instead.
        if UIDevice.current.userInterfaceIdiom == .phone, XCUIDevice.shared.orientation.isLandscape {
            collectionViews.containing(NSPredicate(format: "label == 'Stats'")).firstMatch.swipeUp()
        }
        item.tap()
    }

    /// Waits until a section of Collection is the open one.
    func expectCollectionSection(_ section: String, file: StaticString = #filePath, line: UInt = #line) {
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        let element = isPad ? descendants(matching: .any)["collection.section.\(section)"].firstMatch : collectionSections
        let open = isPad ? NSPredicate(format: "isSelected == true")
            : NSPredicate(format: "value == %@", Self.collectionTitle(section))
        let exp = XCTNSPredicateExpectation(predicate: open, object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "\(section) isn't the open section", file: file, line: line)
    }

    private static func collectionTitle(_ section: String) -> String {
        section == "wordList" ? "Word List" : section.capitalized
    }

    /// The navigation bar's back button ("BackButton"), after waiting up to
    /// `timeout` for it.
    func backButton(timeout: TimeInterval = 5) -> XCUIElement {
        let named = navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        _ = named.waitForExistence(slow: timeout)
        return named
    }

    /// The frame of the first element named `identifier` that is drawn
    /// (has a size).
    func drawnFrame(_ identifier: String, file: StaticString = #filePath, line: UInt = #line) -> CGRect {
        let frames: [CGRect] = descendants(matching: .any).matching(identifier: identifier)
            .allElementsBoundByIndex.map(\.frame)
        let drawn = frames.first { $0.width.isFinite && $0.height.isFinite && $0.width > 1 && $0.height > 1 }
        guard let drawn else {
            XCTFail("Nothing drawn is named \(identifier): \(frames)", file: file, line: line)
            return .zero
        }
        return drawn
    }

    /// The frames of every element whose identifier starts with `prefix`,
    /// read from ONE snapshot of the app. Asking each match for its frame
    /// re-queries the whole tree once per element, which on GitHub's slow
    /// runners runs past XCUITest's query time limit ("Failed to get
    /// matching snapshots: Timed out") on a screen full of posters.
    /// `type` keeps only elements of that kind, like `app.buttons`.
    func frames(withIdentifierPrefix prefix: String, type: XCUIElement.ElementType? = nil) -> [CGRect] {
        guard let root = try? snapshot() else { return [] }
        var found: [CGRect] = []
        var stack: [XCUIElementSnapshot] = [root]
        while let node = stack.popLast() {
            if node.identifier.hasPrefix(prefix), type == nil || node.elementType == type {
                found.append(node.frame)
            }
            stack.append(contentsOf: node.children)
        }
        return found
    }
}
