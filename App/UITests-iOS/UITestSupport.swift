import XCTest

/// Lookups that differed between iOS versions. The UI tests run on the
/// newest iOS (the Mac and GitHub's Xcode 27 runner); the app needs iOS 26.
/// The iOS 18 fallbacks below are harmless and stay until a test needs
/// them changed.
extension XCUIApplication {
    /// The navigation bar's back button. Newer iOS names it "BackButton".
    /// On iOS 18 it has no identifier here, only the previous page's title
    /// (or "Back") as its label: the bar's first button, at its leading
    /// edge.
    func backButton(timeout: TimeInterval = 5) -> XCUIElement {
        let named = navigationBars.buttons.matching(identifier: "BackButton").firstMatch
        if named.waitForExistence(timeout: timeout) { return named }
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
}
