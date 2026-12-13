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
}

/// Shared element lookups for the iOS UI tests.
extension XCUIApplication {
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
