import XCTest

/// The iPhone and iPad side margin rule (docs/DESIGN_GUIDE.md "iPhone and
/// iPad layout"): every screen's content starts where its large navigation
/// title starts, nothing reaches past the window, and on a wide iPad forms
/// keep to the readable column. Runs on whatever simulator the scheme is
/// tested on (iPhone in CI; iPhone SE, Pro Max, iPad mini and iPad Pro
/// locally), so it checks the rule at that device's width.
///
/// One accessibility snapshot per screen keeps each check cheap.
final class ScreenMarginsUITests: XCTestCase {
    private var app: XCUIApplication!

    /// `Size.formColumn` on iOS.
    private static let readableColumn: CGFloat = 700
    private static let tolerance: CGFloat = 1

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
        XCTAssertTrue(tab("Home").waitForExistence(timeout: 15), "No Home tab:\n\(app.debugDescription)")
    }

    // MARK: Browse screens: first content edge = large title edge

    func testBrowseScreensLineUpWithTheTitle() {
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.'")).firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15), "No posters on Home")
        checkLeadingEdge(title: "Home", content: { snap in
            Self.first(in: snap) { $0.elementType == .button && $0.identifier.hasPrefix("poster.") }
        })

        open("Library")
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "No server list")
        // The server rows are in a card; the row starts 16 pt inside it.
        checkLeadingEdge(title: "Library", content: { snap in
            Self.first(in: snap) { $0.identifier == "library.server.Demo Kavita" }
        }, inset: 16, readableColumn: true)

        open("Favorites")
        XCTAssertTrue(poster.waitForExistence(timeout: 10), "No favorites")
        checkLeadingEdge(title: "Favorites", content: { snap in
            Self.first(in: snap) { $0.elementType == .button && $0.identifier.hasPrefix("poster.") }
        })
    }

    /// A server's library: the A–Z index starts below the chip strip, so
    /// no letter covers a chip (it sat on "Sort & View" on an iPhone SE).
    func testIndexStartsBelowTheChips() {
        open("Library")
        let server = app.buttons["library.server.Demo Kavita"]
        XCTAssertTrue(server.waitForExistence(timeout: 10), "No server list")
        server.tap()
        let firstLetter = app.buttons["library.jump.#"]
        XCTAssertTrue(firstLetter.waitForExistence(timeout: 10), "No A–Z index:\n\(app.debugDescription)")
        let chip = app.buttons["library.options"]
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "No Sort & View chip")
        sleep(1)
        let letterTop: CGFloat = firstLetter.frame.minY
        let chipBottom: CGFloat = chip.frame.maxY
        XCTAssertGreaterThanOrEqual(letterTop, chipBottom - Self.tolerance,
                                    "The A–Z index starts at \(letterTop), over the chips ending at \(chipBottom)")
    }

    // MARK: Forms: the card edge = large title edge, readable on wide iPads

    func testSettingsFormsLineUpWithTheTitle() {
        open("Settings")
        let readerDefaults = app.descendants(matching: .any)["settings.readerDefaults"]
        XCTAssertTrue(readerDefaults.waitForExistence(timeout: 10), "No Settings rows")
        checkForm(title: "Settings")

        readerDefaults.tap()
        XCTAssertTrue(app.navigationBars["Default Reader Settings"].waitForExistence(timeout: 5))
        checkForm(title: "Default Reader Settings")
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let add = app.descendants(matching: .any)["settings.addServer"]
        XCTAssertTrue(scrollTo(add), "No Add Server row")
        add.tap()
        let name = app.textFields["serverEditor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Add Server didn't open")
        // Rows sit inside their card, not at the screen edge. A text
        // field's accessibility frame is its whole row cell on some iOS
        // versions, so the row insets are checked on the segmented picker,
        // which reports its own track; the field's cell must still sit
        // inside the side margins.
        let snap = snapshot()
        let window = snap.frame
        if let field = Self.first(in: snap, where: { $0.identifier == "serverEditor.name" }) {
            let fieldFrame: CGRect = field.frame
            XCTAssertGreaterThanOrEqual(fieldFrame.minX - window.minX, 16 - Self.tolerance,
                                        "Name field at the screen edge: \(fieldFrame)")
            XCTAssertLessThanOrEqual(fieldFrame.maxX, window.maxX - 16 + Self.tolerance,
                                     "Name field runs to the trailing edge: \(fieldFrame)")
        } else {
            XCTFail("No Name field:\n\(app.debugDescription)")
        }
        guard let kind = Self.first(in: snap, where: { $0.identifier == "serverEditor.kind" }) else {
            XCTFail("No server type picker:\n\(app.debugDescription)")
            return
        }
        let kindFrame: CGRect = kind.frame
        if let card = Self.cell(containing: kind, in: snap) {
            let cardFrame: CGRect = card.frame
            XCTAssertGreaterThan(kindFrame.minX, cardFrame.minX + 8,
                                 "Server type picker at \(kindFrame.minX) isn't inset in its card at \(cardFrame.minX)")
            XCTAssertLessThanOrEqual(cardFrame.maxX, window.maxX + Self.tolerance, "Add Server card past the window")
        } else {
            // No cell in the snapshot: the card edge is the side margin
            // (16-20 pt), so an inset track starts past 28 pt.
            XCTAssertGreaterThanOrEqual(kindFrame.minX - window.minX, 28,
                                        "Server type picker at the screen edge: \(kindFrame)")
        }
    }

    // MARK: Helpers

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        if inBar.exists { return inBar }
        return app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func open(_ title: String) {
        let button = tab(title)
        XCTAssertTrue(button.waitForExistence(timeout: 5), "No \(title) tab")
        button.tap()
    }

    private func scrollTo(_ element: XCUIElement) -> Bool {
        for _ in 0..<6 {
            if element.exists && element.isHittable { return true }
            app.swipeUp()
        }
        return element.exists && element.isHittable
    }

    private func snapshot() -> XCUIElementSnapshot {
        // One snapshot per check. A failed snapshot fails the test.
        guard let snap = try? app.windows.firstMatch.snapshot() else {
            XCTFail("No accessibility snapshot")
            fatalError("No accessibility snapshot")
        }
        return snap
    }

    /// The large title's leading edge: the title text in the navigation bar.
    private static func titleEdge(_ title: String, in snap: XCUIElementSnapshot) -> CGFloat? {
        guard let bar = first(in: snap, where: { $0.elementType == .navigationBar }) else { return nil }
        let text = first(in: bar) { $0.elementType == .staticText && $0.label == title }
        return text?.frame.minX
    }

    /// Content edge (minus `inset`, the gap a row card has to its text) =
    /// title edge, within 1 pt.
    private func checkLeadingEdge(title: String, content: (XCUIElementSnapshot) -> XCUIElementSnapshot?,
                                  inset: CGFloat = 0, readableColumn: Bool = false,
                                  file: StaticString = #filePath, line: UInt = #line) {
        sleep(1)  // let the large title settle
        let snap = snapshot()
        guard let titleX = Self.titleEdge(title, in: snap) else {
            XCTFail("No large title \(title):\n\(app.debugDescription)", file: file, line: line)
            return
        }
        guard let element = content(snap) else {
            XCTFail("No content on \(title)", file: file, line: line)
            return
        }
        let x: CGFloat = element.frame.minX - inset
        let window: CGRect = snap.frame
        if readableColumn && Self.isWide(window, titleX: titleX) {
            // Wide window: a centered column at most `readableColumn` wide.
            let width: CGFloat = element.frame.width + 2 * inset
            XCTAssertLessThanOrEqual(width, Self.readableColumn + Self.tolerance,
                                     "\(title): column is \(width) wide", file: file, line: line)
            let leftGap: CGFloat = x - window.minX
            let rightGap: CGFloat = window.maxX - (element.frame.maxX + inset)
            XCTAssertEqual(leftGap, rightGap, accuracy: 2, "\(title): column isn't centered", file: file, line: line)
        } else {
            XCTAssertEqual(x, titleX, accuracy: Self.tolerance,
                           "\(title): content starts at \(x), the title at \(titleX)", file: file, line: line)
        }
        XCTAssertLessThanOrEqual(element.frame.maxX, snap.frame.maxX + Self.tolerance,
                                 "\(title): content ends past the window", file: file, line: line)
    }

    /// A form: its first card starts at the title edge (narrow windows) or
    /// is centered at most `readableColumn` wide (wide windows), and no card
    /// reaches past the window.
    private func checkForm(title: String, file: StaticString = #filePath, line: UInt = #line) {
        sleep(1)
        let snap = snapshot()
        let window: CGRect = snap.frame
        guard let titleX = Self.titleEdge(title, in: snap) else {
            XCTFail("No large title \(title):\n\(app.debugDescription)", file: file, line: line)
            return
        }
        let cells: [XCUIElementSnapshot] = Self.all(in: snap) { $0.elementType == .cell && $0.frame.width > 1 }
        guard let first = cells.first else {
            XCTFail("No form rows on \(title)", file: file, line: line)
            return
        }
        let card: CGRect = first.frame
        // A page whose title is inline (centered in the bar) has no large
        // title edge; use the margin the rule gives this window instead.
        let largeTitle: Bool = titleX < window.midX / 2
        let margin: CGFloat = largeTitle ? titleX : Self.expectedMargin(window)
        for cell in cells {
            XCTAssertLessThanOrEqual(cell.frame.maxX, window.maxX + Self.tolerance,
                                     "\(title): a row ends past the window at \(cell.frame.maxX)", file: file, line: line)
        }
        let wide: Bool = Self.isWide(window, titleX: margin)
        if wide {
            XCTAssertLessThanOrEqual(card.width, Self.readableColumn + Self.tolerance,
                                     "\(title): form is \(card.width) wide on a \(window.width) window", file: file, line: line)
            let leftGap: CGFloat = card.minX - window.minX
            let rightGap: CGFloat = window.maxX - card.maxX
            XCTAssertEqual(leftGap, rightGap, accuracy: 2, "\(title): form isn't centered", file: file, line: line)
        } else {
            XCTAssertEqual(card.minX, margin, accuracy: Self.tolerance,
                           "\(title): form card starts at \(card.minX), the title edge at \(margin)", file: file, line: line)
        }
    }

    /// `Layout.contentMargin`: 20 pt from 414 pt wide (and on every iPad
    /// window that wide), 16 pt below.
    private static func expectedMargin(_ window: CGRect) -> CGFloat {
        window.width >= 414 ? 20 : 16
    }

    /// The window is wide enough that the readable column is centered
    /// (`Layout.readableInset`: the centered inset is at least 24 pt more
    /// than the margin).
    private static func isWide(_ window: CGRect, titleX: CGFloat) -> Bool {
        let centered: CGFloat = (window.width - readableColumn) / 2
        return centered >= titleX + 24
    }

    private static func first(in snap: XCUIElementSnapshot,
                              where match: (XCUIElementSnapshot) -> Bool) -> XCUIElementSnapshot? {
        if match(snap) { return snap }
        for child in snap.children {
            if let found = first(in: child, where: match) { return found }
        }
        return nil
    }

    private static func all(in snap: XCUIElementSnapshot,
                            where match: (XCUIElementSnapshot) -> Bool) -> [XCUIElementSnapshot] {
        var found: [XCUIElementSnapshot] = match(snap) ? [snap] : []
        for child in snap.children {
            found += all(in: child, where: match)
        }
        return found
    }

    /// The form row (cell) that holds `element`.
    private static func cell(containing element: XCUIElementSnapshot,
                             in snap: XCUIElementSnapshot) -> XCUIElementSnapshot? {
        let cells: [XCUIElementSnapshot] = all(in: snap) { $0.elementType == .cell }
        return cells.first { (cell: XCUIElementSnapshot) -> Bool in
            cell.frame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
        }
    }
}
