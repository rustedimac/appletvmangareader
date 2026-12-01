import XCTest

/// Ink over the page reader (docs/ANNOTATIONS.md) on the demo series, which
/// reads right to left. UI tests can't draw with an Apple Pencil, so these
/// draw with a finger: on iPhone that is how Annotate works; on iPad
/// `-annotationFingerDraws` lets a finger stand in for the Pencil.
/// Annotations go to memory in UI tests, so every launch starts clean.
final class ReaderAnnotationsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-annotationFingerDraws"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(timeout: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    private func expectStatus(containing text: String, file: StaticString = #filePath, line: UInt = #line) {
        let status = element("reader.annotations.status")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5), .completed,
                       "Expected \(text) in \(status.exists ? (status.value as? String ?? "") : "<no status>")",
                       file: file, line: line)
    }

    /// A stroke while annotating makes Layer 1 and inks the page, and
    /// doesn't turn it, though it crosses the page like a swipe.
    func testStrokeWhileAnnotatingInksThePageWithoutTurning() {
        launch()
        expectPage("1 / 6")
        expectStatus(containing: "layers 0")
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(timeout: 5), "No Annotate button:\n\(app.debugDescription)")
        XCTAssertEqual(annotate.label, "Annotate")
        annotate.tap()
        expectStatus(containing: "annotating on")
        XCTAssertEqual(annotate.label, "Stop Annotating")
        // The page bar gives the bottom to the tool palette.
        XCTAssertTrue(element("reader.chrome.pageNumber").waitForNonExistence(timeout: 3))
        // The palette shows: the ink canvas stays first responder (the
        // reader's key catcher steps aside while annotating).
        // iOS 27 shows a compact palette on iPhone (only the current tool),
        // so look for the palette itself, or its eraser on older systems.
        let palette = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'Drawing-Palette' OR label == 'Eraser'")).firstMatch
        XCTAssertTrue(palette.waitForExistence(timeout: 5), "No tool palette:\n\(app.debugDescription)")

        point(0.25, 0.45).press(forDuration: 0.1, thenDragTo: point(0.8, 0.55))
        expectStatus(containing: "layers 1, active Layer 1, inked pages 1")
        // A tap while annotating draws a dot; it doesn't hide the controls.
        point(0.5, 0.5).tap()
        XCTAssertTrue(annotate.exists, "The controls should stay while annotating")

        annotate.tap()
        expectStatus(containing: "annotating off")
        expectPage("1 / 6")
        XCTAssertTrue(palette.waitForNonExistence(timeout: 5), "The tool palette should hide")
    }

    /// Once Annotate is off, fingers read again: taps and swipes turn.
    func testFingersTurnPagesAfterAnnotating() {
        launch()
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(timeout: 5))
        annotate.tap()
        point(0.3, 0.4).press(forDuration: 0.1, thenDragTo: point(0.7, 0.6))
        expectStatus(containing: "inked pages 1")
        annotate.tap()
        expectPage("1 / 6")

        // Turns leave the controls up, so the page number stays in view.
        point(0.1, 0.5).tap()
        expectPage("2 / 6")
        // Right to left: dragging to the left goes back to the inked page.
        point(0.85, 0.5).press(forDuration: 0.05, thenDragTo: point(0.2, 0.5))
        expectPage("1 / 6")
        expectStatus(containing: "inked pages 1")
    }

    /// Ink is for the page reader only for now; webtoon has no Annotate.
    func testWebtoonHasNoAnnotateButton() {
        launch(["-readerMode", "webtoon"])
        XCTAssertTrue(element("reader.chrome.close").waitForExistence(timeout: 5))
        XCTAssertFalse(element("reader.chrome.annotate").exists)
    }
}
