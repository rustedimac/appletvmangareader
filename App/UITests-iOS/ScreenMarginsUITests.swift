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
    /// iPhone in landscape: where a system Form's cards start (measured in
    /// Settings), the line every screen's content and title must use.
    private var phoneLandscapeLine: CGFloat?

    override func setUp() {
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoFavorites"]
        app.launch()
        XCTAssertTrue(tab("Home").waitForExistence(timeout: 15), "No Home tab:\n\(app.debugDescription)")
    }

    // MARK: Browse screens: first content edge = large title edge

    func testBrowseScreensLineUpWithTheTitle() {
        checkBrowseScreens()
    }

    /// The same in landscape. On an iPhone beside the Dynamic Island the
    /// bar's own margin (38 pt) is far from the content (safe area + 16 pt,
    /// like system forms), so the title, the content and the system form
    /// cards in Settings must all start on one line; on an iPhone SE (no
    /// side safe area) that line is 20 pt.
    func testBrowseScreensLineUpWithTheTitleInLandscape() {
        XCUIDevice.shared.orientation = .landscapeLeft
        addTeardownBlock { XCUIDevice.shared.orientation = .portrait }
        sleep(2)
        if UIDevice.current.userInterfaceIdiom == .phone {
            // The system's own line in this orientation: a Form's card edge.
            open("Settings")
            XCTAssertTrue(app.descendants(matching: .any)["settings.readerDefaults"].waitForExistence(timeout: 10),
                          "No Settings rows")
            sleep(1)
            let snap = snapshot()
            let card = Self.first(in: snap) { $0.elementType == .cell && $0.frame.width > 1 }
            XCTAssertNotNil(card, "No form rows in Settings")
            phoneLandscapeLine = card?.frame.minX
            open("Home")
        }
        checkBrowseScreens()
    }

    private func checkBrowseScreens() {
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

        open("Collection")
        XCTAssertTrue(poster.waitForExistence(timeout: 10), "No favorites")
        checkLeadingEdge(title: "Collection", content: { snap in
            Self.first(in: snap) { $0.elementType == .button && $0.identifier.hasPrefix("poster.") }
        })
        if UIDevice.current.userInterfaceIdiom == .pad {
            // iPad: the sections are centered in the top bar (the floating
            // tab menu left it free), not a second row under it.
            let sections = app.descendants(matching: .any)["collection.sections"]
            XCTAssertTrue(sections.waitForExistence(timeout: 5), "No Collection sections")
            let bar: CGRect = app.navigationBars.firstMatch.frame
            let frame: CGRect = sections.frame
            XCTAssertEqual(frame.midX, bar.midX, accuracy: 2, "Sections aren't centered in the bar: \(frame) in \(bar)")
            XCTAssertTrue(bar.contains(CGPoint(x: frame.midX, y: frame.midY)), "Sections aren't in the bar: \(frame) in \(bar)")
        } else {
            // The section tabs' track starts on the same line as the posters.
            // On a narrow iPhone the five tabs scroll sideways past the edge.
            checkLeadingEdge(title: "Collection", content: { snap in
                Self.first(in: snap) { $0.identifier == "collection.sections" }
            }, scrolls: true)
        }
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
        // The category chips are the only thing in the strip on iPhone and
        // iPad (Sort & View is in the bar).
        let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).firstMatch
        XCTAssertTrue(chip.waitForExistence(timeout: 5), "No category chip")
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
        // The Settings tab has no title (the profile card is the top of
        // the screen): its column is centered on a wide window, and
        // otherwise starts at the margin the rule gives this window.
        checkCenteredForm(title: "Settings")

        readerDefaults.tap()
        XCTAssertTrue(app.navigationBars["Default Reader Settings"].waitForExistence(timeout: 5))
        // Pushed from Settings: a small title in the bar (#211), so the
        // card starts at the margin the rule gives this window.
        checkForm(title: "Default Reader Settings", pushed: true)
        app.navigationBars.buttons.element(boundBy: 0).tap()

        let servers = app.descendants(matching: .any)["settings.servers"]
        XCTAssertTrue(scrollTo(servers), "No Servers row")
        servers.tap()
        let add = app.descendants(matching: .any)["settings.addServer"]
        XCTAssertTrue(scrollTo(add), "No Add Server row")
        add.tap()
        let name = app.textFields["serverEditor.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5), "Add Server didn't open")
        // Rows sit inside their card, not at the screen edge. A text
        // field's accessibility frame is its whole row cell on some iOS
        // versions, so it only shows the cell sits inside the side margins.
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
        // The picker's own frame can be its whole row cell too (iOS 18), so
        // the edge is measured on its first segment, which sits on the
        // track. The track has no card behind it (#211, like Apple TV): it
        // starts at the side margin, on the cards' edge.
        // On an iPhone in portrait the type is a menu row. The whole row
        // is the menu's button (a tap on its name opens it too), so the
        // button is as wide as its card: inside the side margins.
        let menu = app.buttons["serverEditor.kind"]
        if menu.exists {
            let menuFrame: CGRect = menu.frame
            XCTAssertGreaterThanOrEqual(menuFrame.minX - window.minX, 16 - Self.tolerance,
                                        "Server type menu row at the screen edge: \(menuFrame)")
            XCTAssertLessThanOrEqual(menuFrame.maxX, window.maxX - 16 + Self.tolerance,
                                     "Server type menu row runs to the trailing edge: \(menuFrame)")
            return
        }
        let segments = app.segmentedControls["serverEditor.kind"].buttons
        XCTAssertGreaterThan(segments.count, 1, "No server type segments:\n\(app.debugDescription)")
        let firstSegment: CGRect = segments.element(boundBy: 0).frame
        XCTAssertEqual(firstSegment.minX - window.minX, expectedMargin(window), accuracy: Self.tolerance,
                       "Server type picker isn't on the cards' edge: \(firstSegment)")
    }

    // MARK: A bar title that starts the row

    /// With one server the Library tab is that server's library, its name
    /// the first thing in the bar: the name starts on the content line, the
    /// same as the chips and posters below (the bar put it 10 pt from the
    /// edge on iPad, John 2026-12-01). In both orientations.
    func testLibraryRootTitleLinesUpWithTheContent() {
        app.terminate()
        app.launchArguments = ["-uiTesting", "-demoServers", "-demoOneServer"]
        app.launch()
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(2)
            open("Library")
            let chip = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'category.'")).firstMatch
            XCTAssertTrue(chip.waitForExistence(timeout: 10), "No category chip:\n\(app.debugDescription)")
            let title = app.staticTexts.matching(identifier: "browseBar.title").firstMatch
            XCTAssertTrue(title.waitForExistence(timeout: 5), "No server name in the bar")
            let titles = app.staticTexts.matching(identifier: "browseBar.title").allElementsBoundByIndex
                .filter { $0.frame.width > 1 && $0.isHittable }
            XCTAssertEqual(titles.count, 1, "More than one title in the bar: \(titles.map(\.label))")
            sleep(1)
            let titleX: CGFloat = title.frame.minX
            let chipX: CGFloat = chip.frame.minX
            XCTAssertEqual(titleX, chipX, accuracy: Self.tolerance,
                           "\(orientation.rawValue): the name starts at \(titleX), the chips at \(chipX)")
        }
        XCUIDevice.shared.orientation = .portrait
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
    /// When the title text isn't inside the navigation bar element, it
    /// falls back to the tallest text with that label.
    private static func titleEdge(_ title: String, in snap: XCUIElementSnapshot) -> CGFloat? {
        // Titles are taller than a tab bar's label of the same name (the
        // iPad top tab bar can sit in the navigation bar).
        let isTitle = { (e: XCUIElementSnapshot) in e.elementType == .staticText && e.label == title && e.frame.height > 28 }
        if let bar = first(in: snap, where: { $0.elementType == .navigationBar }),
           let text = first(in: bar, where: isTitle) {
            return text.frame.minX
        }
        let texts = all(in: snap, where: isTitle)
        return texts.max { $0.frame.height < $1.frame.height }?.frame.minX
    }

    /// Content edge (minus `inset`, the gap a row card has to its text) =
    /// title edge, within 1 pt.
    private func checkLeadingEdge(title: String, content: (XCUIElementSnapshot) -> XCUIElementSnapshot?,
                                  inset: CGFloat = 0, readableColumn: Bool = false, scrolls: Bool = false,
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
        XCTAssertEqual(x, titleX, accuracy: Self.tolerance,
                       "\(title): content starts at \(x), the title at \(titleX)", file: file, line: line)
        if let formLine = phoneLandscapeLine {
            XCTAssertEqual(titleX, formLine, accuracy: Self.tolerance,
                           "\(title): title and content start at \(titleX), system forms at \(formLine)",
                           file: file, line: line)
        }
        if readableColumn && Self.isWide(window, leading: titleX, margin: expectedMargin(window)) {
            // Wide window: the column starts under the title and is at most
            // `readableColumn` wide; the spare width is on the trailing side.
            let width: CGFloat = element.frame.width + 2 * inset
            XCTAssertLessThanOrEqual(width, Self.readableColumn + Self.tolerance,
                                     "\(title): column is \(width) wide", file: file, line: line)
        }
        // A sideways strip may run off the trailing edge; it scrolls.
        if !scrolls {
            XCTAssertLessThanOrEqual(element.frame.maxX, snap.frame.maxX + Self.tolerance,
                                     "\(title): content ends past the window", file: file, line: line)
        }
    }

    /// A form: its first card starts at the title edge, is at most
    /// `readableColumn` wide on wide windows, and no card reaches past the
    /// window.
    /// `pushed`: a page pushed from Settings, whose title is small in the
    /// bar; the card starts at the content margin.
    private func checkForm(title: String, pushed: Bool = false, file: StaticString = #filePath, line: UInt = #line) {
        sleep(1)
        let snap = snapshot()
        let window: CGRect = snap.frame
        guard let titleX = pushed ? expectedMargin(window) : Self.titleEdge(title, in: snap) else {
            XCTFail("No large title \(title):\n\(app.debugDescription)", file: file, line: line)
            return
        }
        let cells: [XCUIElementSnapshot] = Self.all(in: snap) {
            $0.elementType == .cell && $0.frame.width > 1 && $0.frame.maxX > titleX
        }
        guard let first = cells.first else {
            XCTFail("No form rows on \(title)", file: file, line: line)
            return
        }
        let card: CGRect = first.frame
        // A page whose title is inline (centered in the bar) has no large
        // title edge; use the margin the rule gives this window instead.
        let largeTitle: Bool = titleX < window.midX / 2
        let margin: CGFloat = largeTitle ? titleX : expectedMargin(window)
        for cell in cells {
            XCTAssertLessThanOrEqual(cell.frame.maxX, window.maxX + Self.tolerance,
                                     "\(title): a row ends past the window at \(cell.frame.maxX)", file: file, line: line)
        }
        XCTAssertEqual(card.minX, margin, accuracy: Self.tolerance,
                       "\(title): form card starts at \(card.minX), the title edge at \(margin)", file: file, line: line)
        if Self.isWide(window, leading: margin, margin: expectedMargin(window)) {
            XCTAssertLessThanOrEqual(card.width, Self.readableColumn + Self.tolerance,
                                     "\(title): form is \(card.width) wide on a \(window.width) window", file: file, line: line)
        }
    }

    /// A tab root with no title: on a window wider than the column and its
    /// margins the cards are centered and at most the column wide;
    /// otherwise they start at the rule's margin.
    private func checkCenteredForm(title: String, file: StaticString = #filePath, line: UInt = #line) {
        sleep(1)
        let snap = snapshot()
        let window: CGRect = snap.frame
        let cells: [XCUIElementSnapshot] = Self.all(in: snap) { $0.elementType == .cell && $0.frame.width > 1 }
        guard let first = cells.first else {
            XCTFail("No form rows on \(title)", file: file, line: line)
            return
        }
        let card: CGRect = first.frame
        let margin = expectedMargin(window)
        // `Layout.centeredColumnInset`: each side at least the margin plus
        // half the readable slack (24 pt on touch).
        if window.width >= Self.readableColumn + 2 * margin + 24 {
            XCTAssertEqual(card.midX, window.midX, accuracy: Self.tolerance,
                           "\(title): column isn't centered: \(card) in \(window)", file: file, line: line)
            XCTAssertLessThanOrEqual(card.width, Self.readableColumn + Self.tolerance,
                                     "\(title): form is \(card.width) wide on a \(window.width) window", file: file, line: line)
        } else {
            XCTAssertEqual(card.minX, margin, accuracy: Self.tolerance,
                           "\(title): form card starts at \(card.minX), the margin is \(margin)", file: file, line: line)
        }
    }

    /// `Layout.contentMargin`: 20 pt from 414 pt wide (and on every iPad
    /// window that wide), 16 pt below; an iPhone in landscape with a side
    /// safe area has 16 pt from it (the system form line, measured, as
    /// the safe area isn't visible to UI tests).
    private func expectedMargin(_ window: CGRect) -> CGFloat {
        if let phoneLandscapeLine { return phoneLandscapeLine }
        return window.width >= 414 ? 20 : 16
    }

    /// The content area is wide enough that the readable column is capped
    /// (`Layout.readableTrailingInset`: the spare width past the column is
    /// at least 24 pt more than the margin). The area starts `margin`
    /// before the content's `leading` edge: the window's edge, or the iPad
    /// sidebar's.
    private static func isWide(_ window: CGRect, leading: CGFloat, margin: CGFloat) -> Bool {
        let available: CGFloat = window.maxX - (leading - margin)
        let spare: CGFloat = available - margin - readableColumn
        return spare >= margin + 24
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
