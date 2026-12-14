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
    /// scrolls it fully on screen.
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
        for _ in 0..<swipes where found && !isHittable { scroll() }
        return found
    }
}

/// Lookups that differ between the iOS versions the UI tests run on: the
/// newest iOS on the Mac and on GitHub's Xcode 27 runner, iOS 18 on the
/// nightly run (Xcode 16). The app's deployment target is iOS 18.
extension XCUIApplication {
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

    /// The navigation bar's back button. Newer iOS names it "BackButton".
    /// On iOS 18 it has no identifier here, only the previous page's title
    /// (or "Back") as its label: the bar's first button, at its leading
    /// edge.
    func backButton(timeout: TimeInterval = 5) -> XCUIElement {
        let named = navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        if named.waitForExistence(slow: timeout) { return named }
        let first = navigationBars.buttons.element(boundBy: 0)
        if first.exists {
            let frame: CGRect = first.frame
            let bar: CGRect = navigationBars.firstMatch.frame
            if frame.minX - bar.minX <= 20 { return first }
        }
        return named
    }

    /// The frame of the drawn element named `identifier`. A sheet's
    /// identifier also lands on the invisible Escape-key button inside it
    /// on iOS 18, which comes first and has no size.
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
