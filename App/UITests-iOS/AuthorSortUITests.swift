import XCTest

/// Sort by Author and the author line under poster titles on iPhone and
/// iPad (John, 2026-12-02). Demo servers with `-demoAuthors`: made-up
/// writers per series, every thirteenth series has none. The poster's
/// VoiceOver label is "title, author" (the line is inside the button),
/// so authors are read from it.
final class AuthorSortUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoAuthors"]
        app.launch()
    }

    func testAuthorSortOrdersByAuthorWithNoAuthorLastPortrait() {
        launch()
        checkAuthorSort("portrait")
    }

    /// The sort is picked in portrait, then the grid is checked in
    /// landscape: on some iPhones the landscape sheet fills the window and
    /// no test gesture closes it reliably (CI, 2026-12-03).
    func testAuthorSortOrdersByAuthorWithNoAuthorLastLandscape() {
        launch()
        checkAuthorSort("landscape", landscapeAfterSort: true)
    }

    func testAuthorLineKeepsRowsEvenAndShowAuthorTurnsItOff() {
        launch()
        openServer("Demo Kavita")
        let first = posters()
        XCTAssertFalse(first.isEmpty, "No posters")
        XCTAssertTrue(first.contains { authorOf($0) != nil }, "No author line under the titles")
        let rowHeights = firstRow().map { $0.frame.height }
        XCTAssertEqual(Set(rowHeights.map { Int($0.rounded()) }).count, 1, "Posters in a row differ in height: \(rowHeights)")
        let withAuthor = rowHeights.first ?? 0

        openOptions("Display")
        let toggle = app.switches["libraryOptions.showsAuthor"]
        XCTAssertTrue(revealInSheet(toggle), "No Show Author switch")
        toggle.switches.firstMatch.exists ? toggle.switches.firstMatch.tap() : toggle.tap()
        closeOptions()
        sleep(1)
        XCTAssertTrue(posters().allSatisfy { authorOf($0) == nil }, "Author line still shows with Show Author off")
        let without = firstRow().first?.frame.height ?? 0
        XCTAssertLessThan(without, withAuthor, "Turning Show Author off didn't drop the line")
    }

    // MARK: Helpers

    private func shot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func checkAuthorSort(_ when: String, landscapeAfterSort: Bool = false) {
        openServer("Demo Kavita")
        openOptions("Sort")
        let author = app.buttons["libraryOptions.sort.authorAscending"]
        XCTAssertTrue(author.waitForExistence(slow: 5), "No Author sort (\(when))")
        author.tap()
        let order = app.buttons["libraryOptions.sort.direction"]
        XCTAssertEqual(order.label, "A to Z", "(\(when))")
        shot("library-sort-\(when)")
        // The order button works for every field, not just Title.
        order.tap()
        XCTAssertTrue(app.buttons["Z to A"].waitForExistence(slow: 5), "The order didn't switch (\(when))")
        order.tap()
        closeOptions()
        if landscapeAfterSort {
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(1)
        }
        // The A–Z index is for title order only.
        XCTAssertTrue(app.descendants(matching: .any)["library.jump"].waitForNonExistence(timeout: 5),
                      "The A–Z index stayed with the Author sort (\(when))")
        sleep(2)
        let names = posters().compactMap { authorOf($0) }
        XCTAssertGreaterThan(names.count, 3, "Too few posters with authors (\(when))")
        let folded = names.map { $0.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }
        XCTAssertEqual(folded, folded.sorted(), "Posters aren't in author order (\(when)): \(names)")
        // Scroll to the end: series without an author come last.
        let grid = app.scrollViews.firstMatch
        for _ in 0..<12 { grid.swipeUp(velocity: .fast) }
        sleep(1)
        let tail = posters()
        if let lastNamed = tail.lastIndex(where: { authorOf($0) != nil }),
           let firstUnnamed = tail.firstIndex(where: { authorOf($0) == nil }) {
            XCTAssertLessThan(lastNamed, firstUnnamed, "A series without an author sits among named ones (\(when))")
        }
    }

    /// Visible posters in reading order (top to bottom, then left to right).
    private func posters() -> [XCUIElement] {
        let window = app.windows.firstMatch.frame
        return app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
            // On screen by frame; `isHittable` can fail to resolve for a
            // poster half under the bar in landscape, so it isn't asked.
            .filter { $0.exists && window.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            .sorted { ($0.frame.minY.rounded(), $0.frame.minX) < ($1.frame.minY.rounded(), $1.frame.minX) }
    }

    private func firstRow() -> [XCUIElement] {
        let all = posters()
        guard let top = all.first?.frame.minY else { return [] }
        return all.filter { abs($0.frame.minY - top) < 2 }
    }

    /// The author part of "title, author"; nil when the label is the title alone.
    private func authorOf(_ poster: XCUIElement) -> String? {
        let parts = poster.label.components(separatedBy: ", ")
        return parts.count > 1 ? parts.dropFirst().joined(separator: ", ") : nil
    }

    private func openServer(_ name: String) {
        let library = tab("Library")
        XCTAssertTrue(library.waitForExistence(slow: 15), "No Library tab")
        library.tap()
        let server = app.buttons["library.server.\(name)"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No server list:\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons["category.all"].waitForExistence(slow: 10), "Library didn't open")
        XCTAssertTrue(app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
            .waitForExistence(slow: 10), "No posters")
    }

    private func openOptions(_ tabName: String) {
        let options = app.buttons["library.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10))
        options.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Sort & View didn't open")
        tabs.buttons[tabName].tap()
    }

    /// Like BrowseBarUITests: drag the sheet down on iPhone, tap outside on
    /// iPad. In iPhone landscape the sheet fills the window from its top
    /// edge, where a drag at y 6 starts in the status bar strip and does
    /// nothing: there Escape closes it (`EscapeDismisses`), else a drag
    /// from the grabber a little lower.
    private func closeOptions() {
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        if UIDevice.current.userInterfaceIdiom == .pad {
            origin.withOffset(CGVector(dx: 12, dy: window.frame.midY)).tap()
        } else {
            let sheet: CGRect = app.descendants(matching: .any)["libraryOptions.sheet"].firstMatch.frame
            let fillsWindow = sheet.minY < 20
            if fillsWindow {
                app.typeKey(XCUIKeyboardKey.escape, modifierFlags: [])
            }
            if !fillsWindow || !tabs.waitForNonExistence(timeout: 2) {
                let grabber = fillsWindow ? max(sheet.minY, tabs.frame.minY - 24) : sheet.minY + 6
                origin.withOffset(CGVector(dx: sheet.midX, dy: grabber))
                    .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: sheet.midX, dy: window.frame.maxY - 10)))
            }
        }
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 5), "Sort & View didn't close")
    }

    private func revealInSheet(_ element: XCUIElement) -> Bool {
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        for _ in 0..<6 {
            if element.waitForExistence(slow: 1) && element.isHittable { return true }
            tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 7))
                .press(forDuration: 0.05, thenDragTo: tabs.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 2)))
        }
        return element.exists && element.isHittable
    }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        let row = app.cells.matching(NSPredicate(format: "label == %@", title)).firstMatch
        if row.exists && row.isHittable { return row }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }
}
