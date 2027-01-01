import XCTest

/// BOK-03 on iPhone and iPad: fonts per language, text color per theme,
/// and Reader Options readable over Light and Sepia pages (John,
/// 2026-12-04). Screenshots of each state are attached (kept) for the
/// visual check on iPhone, iPad and iPad mini in both orientations.
final class BookTypographyUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func open(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 20), "The book didn't load")
        let options = app.buttons["reader.chrome.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10), "No options button")
        options.tap()
        XCTAssertTrue(element("book.menu").waitForExistence(slow: 5), "Options didn't open")
        sleep(1)
    }

    /// Opens a row's pop-up menu and picks a choice by its title.
    private func pick(_ row: String, _ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let button = app.buttons["book.menu.\(row)"]
        for _ in 0..<4 where !button.isHittable { scrollPanel() }
        XCTAssertTrue(button.waitForExistence(timeout: 5), "No \(row) row", file: file, line: line)
        button.tap()
        let choice = app.buttons[title].firstMatch
        XCTAssertTrue(choice.waitForExistence(timeout: 5), "No \(title) in \(row)", file: file, line: line)
        choice.tap()
        expectValue(row, title, file: file, line: line)
    }

    private func expectValue(_ row: String, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value),
                                            object: app.buttons["book.menu.\(row)"])
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "\(row) is \(String(describing: app.buttons["book.menu.\(row)"].value)), not \(value)",
                       file: file, line: line)
    }

    private func scrollPanel() {
        let edges = element("reader.options.panel")
        let win = app.windows.firstMatch.frame
        let visible = edges.frame.intersection(win)
        guard !visible.isEmpty else { return }
        func point(_ y: CGFloat) -> XCUICoordinate {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: (visible.midX - win.minX) / win.width,
                                                                            dy: (y - win.minY) / win.height))
        }
        point(visible.maxY - 40).press(forDuration: 0.05, thenDragTo: point(max(visible.minY + 80, visible.maxY - 260)),
                                       withVelocity: .fast, thenHoldForDuration: 0.2)
        sleep(1)
    }

    private func shot(_ name: String) {
        let orientation = XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait"
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(orientation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    private func eachOrientation(_ body: () -> Void) {
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(1)
            body()
        }
        XCUIDevice.shared.orientation = .portrait
        sleep(1) // a tap placed while the screen still turns lands outside it
    }

    /// English book: Latin fonts, text colors only where they read well,
    /// kept per theme.
    func testLatinFontsAndTextColorPerTheme() {
        open()
        expectValue("language", "Automatic")
        expectValue("font", "Serif")
        pick("theme", "Sepia")
        pick("color", "Brown")
        // Brown isn't offered on Dark, and Dark keeps its own color.
        pick("theme", "Dark")
        expectValue("color", "Theme")
        pick("theme", "Sepia")
        expectValue("color", "Brown")
        pick("font", "Georgia")
        eachOrientation { shot("book-sepia-options") }
        pick("theme", "Light")
        eachOrientation { shot("book-light-options") }
    }

    /// A Japanese book (no declared language) reads as Japanese: the Font
    /// row lists Japanese faces, and the Latin pick is kept apart.
    /// Book Direction Automatic follows a Japanese book that declares
    /// right-to-left pages: a tap on the left turns forward.
    func testJapaneseBookAutomaticDirection() {
        open(["-readerBookJapanese"])
        expectValue("direction", "Default: Left to Right")
        pick("direction", "Automatic")
        eachOrientation { shot("book-direction-options") }
        // A tap outside closes the options without turning.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.25)).tap()
        XCTAssertTrue(element("book.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        let page = element("book.page")
        XCTAssertEqual(page.value as? String, "1.1")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5)).tap()
        // Forward is the next page, or the next chapter when the first
        // one fits on one page at this size.
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == '1.2' OR value BEGINSWITH '2.'"),
                                               object: page)
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: 8 * ciSlow), .completed,
                       "A left tap didn't turn forward: \(String(describing: page.value))")
    }

    /// A chapter file that doesn't name its encoding is read as UTF-8.
    func testAChapterThatNamesNoEncodingReadsRight() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookJapanese", "-readerBookNoCharset"]
        app.launch()
        XCTAssertTrue(element("book.page").waitForExistence(slow: 20), "The book didn't load")
        let line = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier BEGINSWITH 'book.block.' AND label CONTAINS '吾輩は猫である'")).firstMatch
        XCTAssertTrue(line.waitForExistence(slow: 10), "The page's letters are garbled:\n\(app.debugDescription)")
    }

    /// Character and Word Spacing (John, 2026-12-14): both under Line
    /// Spacing in Layout, applied to the page while the options are open.
    /// In dark mode, for the pictures.
    func testTextSpacing() {
        open(["-uiTestingAppearance", "dark"])
        pick("theme", "Dark")
        pick("characterSpacing", "Wide")
        pick("wordSpacing", "Wider")
        eachOrientation { shot("book-spacing-options") }
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.3)).tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element("book.menu"))
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, "Options didn't close")
        sleep(1)
        eachOrientation { shot("book-spacing-page") }
    }

    private func closeOptions() {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.3)).tap()
        XCTAssertTrue(element("book.menu").waitForNonExistence(timeout: 5), "Options didn't close")
        sleep(1)
    }

    /// Bold Text, Publisher Styles, Margins, First-line Indent, Hyphenation
    /// and the Gray and Black themes for this series, on a book with a
    /// stylesheet of its own: the pictures show it applied and dropped.
    func testBookStyleForThisSeries() {
        open(["-readerBookStyled"])
        expectValue("publisherStyles", "Default: On")
        closeOptions()
        shot("book-style-publisher")
        app.buttons["reader.chrome.options"].tap()
        XCTAssertTrue(element("book.menu").waitForExistence(timeout: 5), "Options didn't open")
        pick("publisherStyles", "Off")
        pick("theme", "Gray")
        pick("margins", "Wide")
        pick("firstLineIndent", "On")
        pick("hyphenation", "Off")
        eachOrientation { shot("book-style-options") }
        closeOptions()
        eachOrientation { shot("book-style-gray-wide-indent") }
        app.buttons["reader.chrome.options"].tap()
        XCTAssertTrue(element("book.menu").waitForExistence(timeout: 5), "Options didn't open")
        pick("boldText", "On")
        pick("publisherStyles", "Default: On")
        pick("theme", "Black")
        pick("margins", "Narrow")
        closeOptions()
        eachOrientation { shot("book-style-black-narrow-bold") }
    }

    /// A heading isn't stretched to both edges with the justified text, and one
    /// the book centers is centered again when its styles come back on.
    func testHeadingAlignment() {
        func frames() -> (heading: CGRect, text: CGRect) {
            closeOptions()
            let heading = app.staticTexts["Chapter I. Down the Rabbit-Hole"].firstMatch
            let text = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Alice was beginning")).firstMatch
            XCTAssertTrue(heading.waitForExistence(timeout: 10), "No heading")
            XCTAssertTrue(text.waitForExistence(timeout: 10), "No first paragraph")
            defer { app.buttons["reader.chrome.options"].tap() }
            return (heading.frame, text.frame)
        }
        open(["-readerBookStyled"])
        let centered = frames().heading
        XCTAssertTrue(element("book.menu").waitForExistence(timeout: 5), "Options didn't open")
        pick("publisherStyles", "Off")
        let plain = frames()
        XCTAssertEqual(plain.heading.minX, plain.text.minX, accuracy: 2, "The heading doesn't start with the text")
        XCTAssertLessThan(plain.heading.maxX, plain.text.maxX - 2, "The heading is stretched to both edges")
        XCTAssertGreaterThan(centered.minX, plain.heading.minX + 2, "The book's centered heading isn't centered")
        XCTAssertTrue(element("book.menu").waitForExistence(timeout: 5), "Options didn't open")
        pick("publisherStyles", "Default: On")
        XCTAssertEqual(frames().heading.minX, centered.minX, accuracy: 2, "The heading isn't centered again")
    }

    /// Publisher Styles off keeps a vertical Japanese book vertical, with
    /// its furigana; there's no Hyphenation row for it.
    func testVerticalBookWithoutPublisherStyles() {
        open(["-readerBookJapanese", "-readerBookVertical"])
        pick("publisherStyles", "Off")
        pick("firstLineIndent", "On")
        pick("margins", "Wide")
        XCTAssertFalse(app.buttons["book.menu.hyphenation"].exists)
        closeOptions()
        eachOrientation { shot("book-style-vertical") }
    }

    /// Settings > Default Reader Settings > Books: the defaults for the
    /// same rows. A fixed theme takes Light and Dark Theme away.
    func testBookStyleDefaults() {
        for appearance in ["light", "dark"] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings", "-uiTestingAppearance", appearance]
            app.launch()
            let row = app.buttons["settings.readerDefaults"]
            XCTAssertTrue(row.waitForExistence(timeout: 20), "No Default Reader Settings row")
            row.tap()
            element("readerDefaults.books").tap()
            let last = element("readerDefaults.bookHyphenation")
            for _ in 0..<8 where !last.isHittable { app.swipeUp(velocity: .slow) }
            XCTAssertTrue(last.isHittable, "No Books section")
            eachOrientation { shot("book-style-defaults-\(appearance)") }
        }
        let theme = element("readerDefaults.bookTheme")
        // At least once: a row half under the top bar counts as hittable,
        // but a tap on it lands on the bar.
        app.swipeDown(velocity: .slow)
        for _ in 0..<3 where !theme.isHittable { app.swipeDown(velocity: .slow) }
        XCTAssertTrue(element("readerDefaults.bookDarkTheme").exists)
        theme.tap()
        app.buttons["Gray"].firstMatch.tap()
        XCTAssertTrue(element("readerDefaults.bookDarkTheme").waitForNonExistence(timeout: 5))
    }

    /// Default Reader Settings' four pages, and a PDF default that leaves
    /// manga's alone.
    func testPDFDefaultIsItsOwn() {
        for appearance in ["light", "dark"] {
            app = XCUIApplication()
            app.launchArguments = ["-uiTesting", "-demoServers", "-uiTestingTab", "settings", "-uiTestingAppearance", appearance]
            app.launch()
            let row = app.buttons["settings.readerDefaults"]
            XCTAssertTrue(row.waitForExistence(timeout: 20), "No Default Reader Settings row")
            row.tap()
            XCTAssertTrue(element("readerDefaults.pdf").waitForExistence(timeout: 5))
            eachOrientation { shot("defaults-hub-\(appearance)") }
            for page in ["allReaders", "manga", "books", "pdf"] {
                element("readerDefaults.\(page)").tap()
                sleep(1)
                eachOrientation { shot("defaults-\(page)-\(appearance)") }
                if page != "pdf" { app.navigationBars.buttons.element(boundBy: 0).tap() }
            }
        }
        let direction = element("readerDefaults.direction")
        XCTAssertTrue(direction.label.contains("Left to Right") || (direction.value as? String)?.contains("Left to Right") == true,
                      "PDFs start left to right: \(direction.label)")
        XCTAssertFalse(element("readerDefaults.fourKoma").exists)
        let background = element("readerDefaults.background")
        for _ in 0..<4 where !background.isHittable { app.swipeUp(velocity: .slow) }
        background.tap()
        app.buttons["White"].firstMatch.tap()
        sleep(1)
        shot("defaults-pdf-white")
        app.navigationBars.buttons.element(boundBy: 0).tap()
        element("readerDefaults.manga").tap()
        for _ in 0..<4 where !background.isHittable { app.swipeUp(velocity: .slow) }
        XCTAssertFalse(background.label.contains("White") || (background.value as? String)?.contains("White") == true,
                       "Manga's background followed the PDF default")
    }

    /// Japanese runs words together, so there's no Word Spacing row;
    /// Character Spacing is still there.
    func testJapaneseBookHasNoWordSpacing() {
        open(["-readerBookJapanese"])
        pick("characterSpacing", "Wider")
        XCTAssertFalse(app.buttons["book.menu.wordSpacing"].exists)
    }

    func testJapaneseBookGetsJapaneseFonts() {
        open(["-readerBookJapanese"])
        expectValue("language", "Automatic")
        // The app's own Koburi Mincho is the default.
        expectValue("font", "Koburi Mincho")
        pick("font", "Gothic")
        // Set by hand to English, the Latin font comes back.
        pick("language", "Western")
        expectValue("font", "Serif")
        pick("language", "Automatic")
        expectValue("font", "Gothic")
        pick("font", "Shippori Mincho")
        pick("theme", "Sepia")
        eachOrientation { shot("book-japanese-sepia-options") }
        XCTAssertTrue(element("book.menu.font.hint").label.contains("Japanese"))
        // The page itself, without the panel: a tap above the iPhone sheet
        // and left of the iPad popover closes it.
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.3)).tap()
        let closed = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element("book.menu"))
        XCTAssertEqual(XCTWaiter().wait(for: [closed], timeout: 5), .completed, "Options didn't close")
        sleep(1)
        eachOrientation { shot("book-japanese-sepia-page") }
    }
}
