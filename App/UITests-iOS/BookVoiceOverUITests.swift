import XCTest

/// BOK-31 on iPhone and iPad: VoiceOver in the WebKit book reader
/// (App/Sources-iOS/BookWeb/BookWebAccessibility.swift). The page reads as
/// its own blocks of text in the book's order (the chapter title a
/// heading), each link right after the paragraph it sits in; the bars and
/// Reader Options pass Xcode's accessibility audit in Light and Dark, both
/// orientations. The book is the demo Alice with `-readerBookNotes` (a "*"
/// note reference and a link to Chapter III on the first page).
/// XCUITest can't do VoiceOver's three-finger swipe, Read All or the magic
/// tap: those are checked by hand (BOK-31 in docs/TESTING_GUIDE.md).
final class BookVoiceOverUITests: XCTestCase {
    private var app: XCUIApplication!
    /// Every audit issue of a run (all passes), listed at its end.
    private var auditIssues: [String] = []

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }

    private func launch(_ appearance: String) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookNotes",
                               "-uiTestingAppearance", appearance]
        app.launch()
        // A cold simulator's first open can take 15 s (BookOpenSpeedUITests).
        XCTAssertTrue(element("book.block.0").waitForExistence(slow: 30), "The page has no text:\n\(app.debugDescription)")
    }

    func testPageReadsInBlocksInTheBooksOrder() {
        launch("light")
        // The note reference's paragraph, its two links, then the title.
        let order = page.children(matching: .any).allElementsBoundByIndex.map(\.identifier)
        XCTAssertEqual(Array(order.prefix(4)), ["book.block.0", "book.link.0", "book.link.1", "book.block.1"],
                       "Reading order: \(order)")
        XCTAssertEqual(element("book.block.0").label, "* To the Caucus-Race")
        XCTAssertEqual(element("book.block.1").label, "Chapter I. Down the Rabbit-Hole")
        XCTAssertEqual(element("book.link.0").elementType, .link)
    }

    func testReaderPassesTheAccessibilityAuditInLightAndDark() throws {
        for appearance in ["light", "dark"] {
            launch(appearance)
            for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
                XCUIDevice.shared.orientation = orientation
                XCTAssertTrue(element("book.block.0").waitForExistence(slow: 10), "No text after turning to \(orientation.rawValue)")
                XCTAssertTrue(element("book.bar").waitForExistence(slow: 5), "The bars aren't up")
                try audit("page, \(appearance), \(orientation.rawValue)")
                element("reader.chrome.options").tap()
                XCTAssertTrue(element("book.menu").waitForExistence(slow: 5), "Reader Options didn't open")
                try audit("options, \(appearance), \(orientation.rawValue)")
                // A tap outside closes the sheet (iPhone) or popover (iPad).
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.3)).tap()
                XCTAssertTrue(element("book.menu").waitForNonExistence(timeout: 5 * ciSlow), "Reader Options didn't close")
            }
            XCUIDevice.shared.orientation = .portrait
            app.terminate()
        }
        XCTAssertTrue(auditIssues.isEmpty, "Accessibility audit:\n" + auditIssues.joined(separator: "\n"))
    }

    /// Element descriptions, traits, hit regions, clipped text and Dynamic
    /// Type; not contrast, which the page themes set on purpose. Links in
    /// running text are as small as the words: VoiceOver reaches them by
    /// the rotor, not by size. The reader bars stop growing at xxLarge so
    /// two lines fit the 44 pt row, and show the Large Content Viewer
    /// instead (ReaderTouch.swift, ReaderBarMetrics.largestGlyphSize).
    /// Every issue is collected, so one run lists them all.
    private func audit(_ name: String) throws {
        // Every piece of the capped title block, named or not.
        let titleBlock = element("reader.chrome.title").frame.insetBy(dx: -2, dy: -2)
        let optionsPanel = element("reader.options.panel")
        let panel = optionsPanel.exists ? optionsPanel.frame.insetBy(dx: -2, dy: -2) : .null
        try app.performAccessibilityAudit(for: [.sufficientElementDescription, .trait, .hitRegion,
                                                .textClipped, .dynamicType]) { issue in
            let id = issue.element?.identifier ?? ""
            let known = (issue.auditType == .hitRegion && id.hasPrefix("book.link."))
                || (issue.auditType == .dynamicType && (id.hasPrefix("reader.chrome.") || id.hasPrefix("book.bar.")
                                                         || issue.element.map { titleBlock.contains($0.frame) } == true))
                // The title and chapter end in "…" when the bar is narrow; a long
                // press shows them whole (docs/DESIGN_GUIDE.md, "Cut-off text").
                || (issue.auditType == .textClipped && issue.element.map { titleBlock.contains($0.frame) } == true)
                // Options text is cut on purpose: header lines end in "…" (long
                // press shows them), values give way to row names (the menu shows
                // them whole) and rows half scroll past the panel's edge.
                || (issue.auditType == .textClipped && !panel.isNull)
            if !known {
                let frame = issue.element.map { "\($0.frame)" } ?? "-"
                self.auditIssues.append("\(name): \(issue.auditType) \(id) '\(issue.element?.label ?? "")' frame \(frame) panel \(panel) \(issue.compactDescription)")
            }
            // Handled here, so the audit goes on and every issue is listed.
            return true
        }
    }
}
