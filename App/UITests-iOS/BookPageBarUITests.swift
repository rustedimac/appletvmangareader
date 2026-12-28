import XCTest

/// The book reader's bottom bar on iPhone and iPad (App/Sources-iOS/BookPageBar.swift):
/// the image readers' bar with Chapters where they have Pages, plus Images,
/// the position slider, the percent and Reader Options. Chapters and Images
/// slide a panel up above the bar. Also the Pages panel's chapter buttons
/// and search on a PDF with an outline.
final class BookPageBarUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        // A test that failed sideways must not leave the next one sideways.
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
        super.tearDown()
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook"] + extra
        app.launch()
        XCTAssertTrue(element("book.bar").waitForExistence(slow: 15), "No book bar:\n\(app.debugDescription)")
        XCTAssertTrue(element("book.page").waitForExistence(slow: 15), "The book didn't load")
    }

    /// The PDF demo chapter (`-readerDemoPDF 1`) in the image reader, as
    /// ReaderTouchUITests launches it.
    private func launchPDF(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerDemoPDF", "1"] + extra
        app.launch()
        XCTAssertTrue(element("reader.chrome.pageNumber").waitForExistence(slow: 15),
                      "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var page: XCUIElement { element("book.page") }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    // MARK: Tests

    /// BOK-23: a swipe left turns to the next page, a swipe right back; a
    /// short drag springs back and stays.
    func testSwipeTurnsPages() {
        launch()
        wait(page, "value BEGINSWITH '1.1'")
        page.swipeLeft()
        wait(page, "value BEGINSWITH '1.2'")
        page.swipeRight()
        wait(page, "value BEGINSWITH '1.1'")
        let middle = page.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        middle.press(forDuration: 0.05, thenDragTo: middle.withOffset(CGVector(dx: -30, dy: 0)),
                     withVelocity: .slow, thenHoldForDuration: 0.1)
        wait(page, "value BEGINSWITH '1.1'")
    }

    /// BOK-23: swipes from one section into the next and back.
    func testSwipeTurnsBetweenSections() {
        launch()
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapter.next").waitForExistence(slow: 5))
        element("book.chapter.next").tap()
        wait(page, "value BEGINSWITH '2.1'")
        element("book.bar.chapters").tap()
        wait(element("book.chaptersPanel"), "exists == false")
        page.swipeRight()
        wait(page, "value BEGINSWITH '1.'")
        page.swipeLeft()
        wait(page, "value BEGINSWITH '2.1'")
    }

    /// A section that doesn't load is quiet while it's only fetched ahead;
    /// the turn that needs it says so, and a later turn opens it.
    func testTurnIntoASectionThatDidNotLoad() {
        // Part One's second section fails 8 times: when its third section
        // (one page) opens, turned back into from Part Two, then at turns.
        launch(["-readerStartChapter", "2", "-readerPageFaults", "book.1.page=fail8"])
        wait(page, "value BEGINSWITH '1.1'")
        let left = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        left.tap()
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 5), "No start card")
        left.tap()
        wait(page, "value BEGINSWITH '3.1'")
        let notice = element("reader.notice")
        XCTAssertFalse(notice.waitForExistence(timeout: 2 * ciSlow), "It says so before a turn needs it")
        // Looks right after each tap: waitForExistence first looks after a
        // second, and the notice goes after 1.6.
        var told = false
        for _ in 0..<20 where (page.value as? String)?.hasPrefix("3.") == true {
            left.tap()
            if notice.exists { told = true }
        }
        wait(page, "NOT (value BEGINSWITH '3.')")
        XCTAssertTrue(told, "Nothing said the section didn't load")
    }

    /// Turning back into the part before opens it at its end, also when
    /// its section loads only after Try Again.
    func testTryAgainOpensThePartBeforeAtItsEnd() {
        // Part One's third section, its last, fails once.
        launch(["-readerStartChapter", "2", "-readerPageFaults", "book.2.page=fail1"])
        wait(page, "value BEGINSWITH '1.1'")
        let left = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.5))
        left.tap()
        XCTAssertTrue(element("book.edge").waitForExistence(slow: 5), "No start card")
        left.tap()
        let button = app.buttons["Try Again"].firstMatch
        XCTAssertTrue(button.waitForExistence(slow: 15), "No error card:\n\(app.debugDescription)")
        button.tap()
        wait(page, "value BEGINSWITH '3.'")
    }

    /// A turn waits for a section that's slow to load, and Contents opens
    /// another place meanwhile: the reader stays there.
    func testAJumpEndsAWaitingTurn() {
        jumpWhileATurnWaits(to: "book.toc.3", opens: "value BEGINSWITH '3.'")
    }

    /// The same for a place in the section the turn leaves.
    func testAJumpInTheSameSectionEndsAWaitingTurn() {
        jumpWhileATurnWaits(to: "book.toc.0", opens: "value == '1.1'")
    }

    private func jumpWhileATurnWaits(to row: String, opens place: String) {
        // Part One's second section, asked for as the book opens.
        let seconds = 45 * ciSlow, launched = Date()
        launch(["-readerPageFaults", "book.1.page=slow\(Int(seconds))"])
        let opened = Date()
        let label = element("reader.chrome.timeLeft") // " · Page 1 of 5"
        XCTAssertTrue(label.waitForExistence(slow: 5), "No page number in the top bar")
        func isOnLastPage() -> Bool {
            let numbers = label.label.split { !$0.isNumber }
            return numbers.count >= 2 && numbers[0] == numbers[1]
        }
        let right = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5))
        for _ in 0..<15 where !isOnLastPage() {
            right.tap()
            sleep(1)
        }
        XCTAssertTrue(isOnLastPage(), "Not on the first section's last page: \(label.label)")
        right.tap() // This turn waits.
        sleep(1)
        wait(page, "value BEGINSWITH '1.' AND value != '1.1'")
        element("book.bar.chapters").tap()
        XCTAssertTrue(element(row).waitForExistence(slow: 5), "Chapters didn't open")
        element(row).tap()
        wait(page, place)
        // The next turn doesn't wait for the old one.
        let there = page.value as? String ?? ""
        right.tap()
        wait(page, "value != '\(there)'")
        XCTAssertLessThan(Date().timeIntervalSince(launched), seconds, "The section came before the jump: nothing was tested")
        let turned = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '2.'"), object: page)
        let rest = opened.addingTimeInterval(seconds + 5 * ciSlow).timeIntervalSinceNow
        XCTAssertEqual(XCTWaiter().wait(for: [turned], timeout: rest), .timedOut, "The waiting turn undid the jump")
    }

    /// The end was reached and saved, then an earlier page read: the book
    /// opens there again. (The demo book itself never says it's read.)
    func testThePlaceFollowsTheReaderBackFromTheEnd() {
        launch(["-readerDemoCover"])
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.toc.3").waitForExistence(slow: 5), "Chapters didn't open")
        element("book.toc.3").tap()
        wait(page, "value BEGINSWITH '3.'")
        // The place is saved two seconds after a move.
        sleep(4)
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.toc.0").waitForExistence(slow: 5), "Chapters didn't open")
        element("book.toc.0").tap()
        wait(page, "value == '1.1'")
        page.swipeLeft()
        wait(page, "value == '1.2'")
        element("reader.chrome.close").tap()
        let open = element("demo.openReader")
        XCTAssertTrue(open.waitForExistence(slow: 10), "The book didn't close")
        open.tap()
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't open again")
        wait(page, "value == '1.2'")
    }

    /// BOK-32: Slide for Brightness, the page reader's setting, in the
    /// book: off by default (a slide up the edge does nothing); turned on
    /// in the options, up and down on a side edge sets the level and never
    /// turns or closes, and a sideways swipe still turns.
    func testSlideForBrightness() {
        launch(["-readerBrightnessSeconds", "30"])
        wait(page, "value BEGINSWITH '1.1'")
        let level = element("reader.brightness")
        func slide(_ x: CGFloat, from y0: CGFloat, to y1: CGFloat) {
            let window = app.windows.firstMatch
            window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y0))
                .press(forDuration: 0.05, thenDragTo: window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y1)))
        }
        slide(0.9, from: 0.6, to: 0.4)
        sleep(1)
        XCTAssertFalse(level.exists, "Slide for Brightness is off by default")

        if !element("reader.chrome.options").exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap() }
        element("reader.chrome.options").tap()
        let row = element("book.menu.brightnessSlide")
        let panel = element("reader.options.panel").firstMatch
        for _ in 0..<10 where !(row.exists && row.isHittable) {
            panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8))
                .press(forDuration: 0.05, thenDragTo: panel.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.35)))
        }
        XCTAssertTrue(row.isHittable, "No Slide for Brightness row:\n\(app.debugDescription)")
        row.tap()
        wait(row, "value == 'On'")
        shot("book-brightness-row")
        if UIDevice.current.userInterfaceIdiom == .pad {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.6)).tap()
        }
        for _ in 0..<4 where element("book.menu").exists {
            element("book.menu").swipeDown(velocity: .fast)
            sleep(1)
        }
        wait(element("book.menu"), "exists == false")

        slide(0.9, from: 0.6, to: 0.45)
        XCTAssertTrue(level.waitForExistence(slow: 5), "No brightness indicator:\n\(app.debugDescription)")
        XCTAssertGreaterThan(Int((level.value as? String ?? "").dropLast()) ?? -1, 55, "Sliding up should brighten")
        // A long slide down the left edge dims, and never closes the book.
        slide(0.1, from: 0.2, to: 0.85)
        wait(level, "value == '0%'")
        XCTAssertTrue(page.exists, "The slide closed the book")
        wait(page, "value BEGINSWITH '1.1'")
        page.swipeLeft()
        wait(page, "value BEGINSWITH '1.2'")
    }

    /// BOK-24: a hold on text picks the word, dragging stretches it, and
    /// the menu shows on lift; Copy puts it on the pasteboard and drops
    /// the pick; a tap drops it without turning.
    func testHoldPicksTextToCopy() {
        launch()
        wait(page, "value BEGINSWITH '1.1'")
        let start = page.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.45))
        start.press(forDuration: 0.8, thenDragTo: start.withOffset(CGVector(dx: 80, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        let menu = element("book.selection.menu")
        XCTAssertTrue(menu.waitForExistence(slow: 5), "No menu after a hold:\n\(app.debugDescription)")
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "book-selection"
        shot.lifetime = .keepAlways
        add(shot)
        wait(page, "value BEGINSWITH '1.1'")
        element("book.selection.copy").tap()
        wait(menu, "exists == false")

        start.press(forDuration: 0.8)
        XCTAssertTrue(menu.waitForExistence(slow: 5))
        page.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.5)).tap()
        wait(menu, "exists == false")
        wait(page, "value BEGINSWITH '1.1'")
    }

    /// Chapters: Previous Chapter is off on the first chapter, Next Chapter
    /// moves on and the panel stays open to step again.
    func testChaptersPanelPreviousAndNext() {
        launch()
        element("book.bar.chapters").tap()
        let previous = element("book.chapter.previous")
        XCTAssertTrue(previous.waitForExistence(slow: 5), "No Previous Chapter button in the Chapters panel")
        XCTAssertFalse(previous.isEnabled, "Previous Chapter is enabled on the first chapter")
        element("book.chapter.next").tap()
        wait(page, "value BEGINSWITH '2.'")
        XCTAssertTrue(element("book.chaptersPanel").exists, "Next Chapter closed the panel")
        XCTAssertTrue(previous.isEnabled, "Previous Chapter is disabled on section 2")
        previous.tap()
        wait(page, "value == '1.1'")
    }

    /// The list opens on the current chapter; a row opens its chapter and
    /// the panel slides away. The Chapters button closes the panel too.
    func testChaptersPanelOpensAChapter() {
        launch()
        element("book.bar.chapters").tap()
        let row = element("book.toc.0")
        XCTAssertTrue(row.waitForExistence(slow: 5), "Chapters didn't open")
        wait(row, "isSelected == true", timeout: 5)
        wait(element("book.chapters.label"), "label BEGINSWITH '1 of '")
        element("book.toc.3").tap()
        wait(page, "value BEGINSWITH '3.'")
        wait(element("book.chaptersPanel"), "exists == false")
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chaptersPanel").waitForExistence(slow: 5))
        element("book.bar.chapters").tap()
        wait(element("book.chaptersPanel"), "exists == false")
    }

    /// A book with landmarks and a page list (`-readerBookPrintPages`)
    /// opens at the start of its text and shows the printed page; Go to
    /// Page takes one, with the way back, and Chapters starts with Cover
    /// and Start of Text.
    func testPrintPagesAndLandmarks() {
        for look in ["light", "dark"] {
            launch(["-readerBookPrintPages", "-uiTestingAppearance", look])
            wait(page, "value == '2.1'")
            let counter = element("book.bar.page")
            wait(counter, "label == 'p. 7'")
            for (name, side) in [("portrait", UIDeviceOrientation.portrait), ("landscape", .landscapeLeft)] {
                XCUIDevice.shared.orientation = side
                sleep(2)
                shot("book-print-page-\(look)-\(name)")
                element("book.bar.chapters").tap()
                XCTAssertTrue(element("book.toc.Start of Text").waitForExistence(slow: 5), "No Start of Text in Chapters")
                sleep(1)
                shot("book-landmarks-\(look)-\(name)")
                element("book.bar.chapters").tap()
                wait(element("book.chaptersPanel"), "exists == false")
            }
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }

        element("book.bar.page").tap()
        let field = app.alerts.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(slow: 5), "Go to Page didn't open")
        field.typeText("123")
        shot("book-go-to-page")
        app.alerts.buttons["Go"].tap()
        wait(page, "value == '3.1'")
        wait(element("book.bar.page"), "label == 'p. 123'")
        element("book.linkReturn").tap()
        wait(page, "value == '2.1'")

        // Page v starts partway through the first section.
        element("book.bar.page").tap()
        XCTAssertTrue(field.waitForExistence(slow: 5), "Go to Page didn't open")
        field.typeText("v")
        app.alerts.buttons["Go"].tap()
        wait(page, "value BEGINSWITH '1.' AND value != '1.1'")
        wait(element("book.bar.page"), "label == 'p. v'")

        element("book.bar.chapters").tap()
        let cover = element("book.toc.Cover")
        XCTAssertTrue(cover.waitForExistence(slow: 5), "No Cover in Chapters")
        cover.tap()
        wait(page, "value == '1.1'")
        wait(element("book.bar.page"), "label == 'p. iii'")
    }

    /// The chapter list is not in the options any more: they are the
    /// settings alone, and Options sits at the bar's right end.
    func testOptionsHaveNoContentsTab() {
        launch()
        let options = element("reader.chrome.options")
        let bar = element("book.bar")
        XCTAssertTrue(bar.frame.contains(options.frame), "Reader Options \(options.frame) is not in the bottom bar \(bar.frame)")
        options.tap()
        XCTAssertTrue(element("book.menu.size.larger").waitForExistence(slow: 5), "The options didn't open")
        XCTAssertFalse(element("book.menu.tabs").exists, "The options still have tabs")
        XCTAssertFalse(element("book.toc.0").exists, "The options still list chapters")
    }

    /// Images: the book's pictures in reading order without its ornament;
    /// a picture opens its page and the panel slides away.
    func testImagesPanelOpensThePicturesPage() {
        launch(["-readerBookImages"])
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapters.images").waitForExistence(slow: 5), "No Images in Chapters")
        element("book.chapters.images").tap()
        XCTAssertTrue(element("book.images.picture.2").waitForExistence(slow: 15),
                      "The gallery didn't list both plates:\n\(app.debugDescription)")
        wait(element("book.images.label"), "label == '2 pictures'", timeout: 15)
        XCTAssertFalse(element("book.images.picture.3").exists, "The ornament is in the gallery")
        element("book.images.picture.2").tap()
        wait(page, "value BEGINSWITH '3.'")
        wait(element("book.imagesPanel"), "exists == false")
    }

    func testImagesPanelSaysWhenABookHasNoPictures() {
        launch()
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapters.images").waitForExistence(slow: 5), "No Images in Chapters")
        element("book.chapters.images").tap()
        XCTAssertTrue(element("book.images.empty").waitForExistence(slow: 15), "No empty message:\n\(app.debugDescription)")
        // A tap outside closes the panel and doesn't turn the page.
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.9, dy: 0.3)).tap()
        wait(element("book.imagesPanel"), "exists == false")
        XCTAssertEqual(page.value as? String, "1.1", "The tap outside turned the page")
        XCTAssertTrue(element("book.bar").exists, "The tap outside hid the bars")
    }

    /// Search in Book from the Chapters panel's magnifier: it searches as
    /// you type and says when nothing matches; places come with their
    /// chapter; a pick opens its page and closes the panel.
    func testSearchOpensAPlace() {
        launch()
        element("book.bar.chapters").tap()
        element("book.chapters.search").tap()
        let field = element("book.search.field")
        XCTAssertTrue(field.waitForExistence(slow: 5), "No search field")
        if !(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { field.tap() }
        field.typeText("curiouserx")
        wait(element("book.search.status"), "label == 'Not found in this book'")
        shot("book-search-not-found")
        field.typeText(XCUIKeyboardKey.delete.rawValue)
        wait(element("book.search.status"), "label ENDSWITH 'place' OR label ENDSWITH 'places'")
        let hit = element("book.search.hit.1.0")
        XCTAssertTrue(hit.waitForExistence(slow: 5), "No hit in section 2")
        XCTAssertTrue(hit.label.hasPrefix("The Pool of Tears"), "The wrong chapter: \(hit.label)")
        shot("book-search-places")
        hit.tap()
        wait(page, "value BEGINSWITH '2.'")
        XCTAssertTrue(element("book.searchPanel").waitForNonExistence(timeout: 5), "The panel stayed open")
    }

    /// A phrase the book's file breaks over two lines opens too.
    func testAPlaceAcrossALineBreakOpens() {
        launch()
        element("book.bar.chapters").tap()
        element("book.chapters.search").tap()
        let field = element("book.search.field")
        XCTAssertTrue(field.waitForExistence(slow: 5), "No search field")
        if !(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { field.tap() }
        field.typeText("golden key\n")
        wait(element("book.search.status"), "label ENDSWITH 'place' OR label ENDSWITH 'places'")
        let hit = element("book.search.hit.1.0")
        XCTAssertTrue(hit.waitForExistence(slow: 5), "No hit in section 2")
        hit.tap()
        wait(page, "value BEGINSWITH '2.'")
    }

    /// The slider runs over the whole book: its far end is the last
    /// section, its start the first page.
    func testSliderMovesThroughTheBook() {
        launch()
        let slider = element("book.bar.slider")
        XCTAssertTrue(slider.waitForExistence(slow: 5), "No slider")
        XCTAssertEqual(element("book.bar.percent").label, "0%")
        // A finger drag: XCUI's adjust(toNormalizedSliderPosition:) can't
        // drive the custom ReaderPageSlider (it reports no slider geometry).
        func point(_ x: CGFloat) -> XCUICoordinate { slider.coordinate(withNormalizedOffset: CGVector(dx: x, dy: 0.5)) }
        // A drag while the book is still settling can be lost: drag again.
        for _ in 0..<3 {
            point(0.5).press(forDuration: 0.05, thenDragTo: point(1))
            let atEnd = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value BEGINSWITH '3.'"), object: page)
            if XCTWaiter().wait(for: [atEnd], timeout: 4 * ciSlow) == .completed { break }
        }
        wait(page, "value BEGINSWITH '3.'")
        point(0.5).press(forDuration: 0.05, thenDragTo: point(0))
        wait(page, "value == '1.1'")
    }

    /// The Pages panel's header on a PDF with an outline: Previous Chapter
    /// is off on the first chapter, Next Chapter moves on, and the Contents
    /// button opens the options on Contents with the open page's row marked.
    func testPDFPagesPanelChapterButtons() {
        launchPDF()
        sleep(2)
        element("reader.chrome.pages").tap()
        let next = element("reader.scrubber.nextChapter")
        XCTAssertTrue(next.waitForExistence(slow: 10), "No Next Chapter button in the Pages panel:\n\(app.debugDescription)")
        XCTAssertFalse(element("reader.scrubber.previousChapter").isEnabled, "Previous Chapter is enabled on the first chapter")
        next.tap()
        wait(element("reader.chrome.pageNumber"), "label == '3 / 6'")
        // Jumping closes the panel, as picking a thumbnail does.
        element("reader.chrome.pages").tap()
        XCTAssertTrue(element("reader.scrubber.contents").waitForExistence(slow: 5))
        element("reader.scrubber.contents").tap()
        let row = element("reader.menu.outline.1")
        XCTAssertTrue(row.waitForExistence(slow: 5), "Contents didn't open")
        wait(row, "isSelected == true", timeout: 5)
    }

    /// Scrolling the vertical reader out of a PDF into the next chapter:
    /// the PDF's chapters go with it.
    func testAPDFsChaptersEndWithIt() {
        launchPDF(["-readerMode", "webtoon", "-readerStartPage", "5"])
        let strip = element("reader.webtoon.strip"), number = element("reader.chrome.pageNumber")
        XCTAssertTrue(strip.waitForExistence(slow: 10), "No vertical reader")
        wait(number, "label ENDSWITH '/ 6'")
        sleep(2)
        element("reader.chrome.pages").tap()
        let next = element("reader.scrubber.nextChapter")
        XCTAssertTrue(next.waitForExistence(slow: 10), "The PDF's chapters aren't there:\n\(app.debugDescription)")
        element("reader.chrome.pages").tap()
        wait(element("reader.pagesPanel"), "exists == false")
        for _ in 0..<8 where !number.label.hasSuffix("/ 5") {
            strip.swipeUp()
            sleep(1)
        }
        wait(number, "label ENDSWITH '/ 5'")
        element("reader.chrome.pages").tap()
        XCTAssertTrue(element("reader.scrubber.label").waitForExistence(slow: 10), "Pages didn't open")
        XCTAssertFalse(next.exists, "The next chapter has the PDF's chapters")
        XCTAssertFalse(element("reader.scrubber.contents").exists)
    }

    /// Search in the PDF from the Pages panel's magnifier: the demo PDF has
    /// "lighthouse" on pages 4 and 6. Places come with their page; the
    /// Pages button brings the strip back; a pick opens its page and
    /// closes the panel. Keeps a dark-mode picture of the results.
    func testPDFSearchOpensAPage() {
        launchPDF(["-uiTestingAppearance", "dark"])
        sleep(2)
        element("reader.chrome.pages").tap()
        let magnifier = element("reader.scrubber.search")
        XCTAssertTrue(magnifier.waitForExistence(slow: 10), "No search button in the Pages panel:\n\(app.debugDescription)")
        magnifier.tap()
        let field = element("reader.search.field")
        XCTAssertTrue(field.waitForExistence(slow: 5), "No search field")
        if !(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { field.tap() }
        field.typeText("lighthouse\n")
        wait(element("reader.search.status"), "label == '2 places'", timeout: 20)
        XCTAssertTrue(element("reader.search.hit.3.0").exists, "No place on page 4")
        XCTAssertTrue(element("reader.search.hit.5.0").exists, "No place on page 6")
        shot("pdf-search-dark")
        // The Pages button over search brings the strip back.
        element("reader.chrome.pages").tap()
        XCTAssertTrue(magnifier.waitForExistence(slow: 5), "The strip didn't come back")
        XCTAssertFalse(field.exists, "Search stayed open over the strip")
        // Search keeps its places; a pick opens the page and closes the panel.
        magnifier.tap()
        let hit = element("reader.search.hit.3.0")
        XCTAssertTrue(hit.waitForExistence(slow: 5), "The places were lost")
        hit.tap()
        wait(element("reader.chrome.pageNumber"), "label == '4 / 6'")
        XCTAssertTrue(element("reader.pagesPanel").waitForNonExistence(timeout: 5), "The panel stayed open")
        // Closed while typing, the panel gives the keys back to the page.
        element("reader.chrome.pages").tap()
        XCTAssertTrue(magnifier.waitForExistence(slow: 5), "The strip didn't open again")
        magnifier.tap()
        XCTAssertTrue(field.waitForExistence(slow: 5), "No search field")
        field.tap()
        sleep(1) // the panel rises with the keyboard
        let header = element("reader.search.label").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        header.press(forDuration: 0.1, thenDragTo: header.withOffset(CGVector(dx: 0, dy: 250)))
        XCTAssertTrue(element("reader.pagesPanel").waitForNonExistence(timeout: 5), "Dragging down left the panel open")
        app.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: [])
        wait(element("reader.chrome.pageNumber"), "label == '3 / 6' OR label == '5 / 6'")
    }

    func testHoldMenuShots() {
        for look in ["light", "dark"] {
            launch(["-uiTestingAppearance", look])
            wait(page, "value BEGINSWITH '1.1'")
            page.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.55)).press(forDuration: 0.9)
            XCTAssertTrue(element("book.selection.menu").waitForExistence(slow: 5))
            sleep(1)
            shot("book-menu-\(look)")
            app.terminate()
            launchPDF(["-uiTestingAppearance", look])
            let pdfPage = element("reader.page.0")
            XCTAssertTrue(pdfPage.waitForExistence(slow: 10))
            pdfPage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.09)).press(forDuration: 0.9)
            XCTAssertTrue(element("pdf.selection.menu").waitForExistence(slow: 5))
            sleep(1)
            shot("pdf-menu-\(look)")
            app.terminate()
        }
    }

    /// PDF-09: a hold on a PDF page's words picks them from the PDF's own
    /// text (the demo PDF's "Page 1. The ship sails on." near the top),
    /// dragging stretches the pick, and the menu shows on lift; Copy drops
    /// it; Look Up opens the panel; a tap elsewhere drops it without
    /// turning. With Look Up off, as by default here.
    func testPDFHoldPicksText() {
        launchPDF(["-uiTestingAppearance", "dark"])
        wait(element("reader.chrome.pageNumber"), "label == '1 / 6'")
        let pdfPage = element("reader.page.0")
        XCTAssertTrue(pdfPage.waitForExistence(slow: 10), "No page 0:\n\(app.debugDescription)")
        // VoiceOver needs it too; hiding the slot from accessibility loses it.
        XCTAssertGreaterThan(pdfPage.frame.width, 0, "The page has no place on screen")
        let start = pdfPage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.09))
        start.press(forDuration: 0.9, thenDragTo: start.withOffset(CGVector(dx: 60, dy: 0)),
                    withVelocity: .slow, thenHoldForDuration: 0.2)
        let menu = element("pdf.selection.menu")
        XCTAssertTrue(menu.waitForExistence(slow: 5), "No menu after a hold:\n\(app.debugDescription)")
        shot("pdf-selection-dark")
        wait(element("reader.chrome.pageNumber"), "label == '1 / 6'")
        element("pdf.selection.copy").tap()
        wait(menu, "exists == false")

        start.press(forDuration: 0.9)
        XCTAssertTrue(menu.waitForExistence(slow: 5))
        element("pdf.selection.lookUp").tap()
        XCTAssertTrue(element("book.selection.lookUpPanel").waitForExistence(slow: 5), "No Look Up panel")
        app.swipeDown(velocity: .fast)
        XCTAssertTrue(element("book.selection.lookUpPanel").waitForNonExistence(timeout: 5 * ciSlow))

        pdfPage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.6)).tap()
        wait(menu, "exists == false")
        wait(element("reader.chrome.pageNumber"), "label == '1 / 6'")
    }

    /// PDF-10: Highlight in a PDF pick's menu marks the words (yellow at
    /// first) and opens the highlight card; a colour applies at once; a tap
    /// off the card closes it and the mark stays; a hold on the same words
    /// offers Edit Highlight, which opens its card again; Remove takes it
    /// away, and the words offer Highlight again.
    func testPDFHighlight() { pdfHighlight(appearance: "light") }

    func testPDFHighlightDarkLandscape() { pdfHighlight(appearance: "dark", landscape: true) }

    private func pdfHighlight(appearance: String, landscape: Bool = false) {
        launchPDF(["-uiTestingAppearance", appearance])
        if landscape { XCUIDevice.shared.orientation = .landscapeLeft }
        defer { XCUIDevice.shared.orientation = .portrait }
        wait(element("reader.chrome.pageNumber"), "label == '1 / 6'")
        let pdfPage = element("reader.page.0")
        XCTAssertTrue(pdfPage.waitForExistence(slow: 10), "No page 0:\n\(app.debugDescription)")
        let word = pdfPage.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.09))
        let menu = element("pdf.selection.menu"), highlight = element("pdf.selection.highlight")
        word.press(forDuration: 0.9, thenDragTo: word.withOffset(CGVector(dx: 60, dy: 0)),
                   withVelocity: .slow, thenHoldForDuration: 0.2)
        XCTAssertTrue(menu.waitForExistence(slow: 5), "No menu after a hold:\n\(app.debugDescription)")
        XCTAssertEqual(highlight.label, "Highlight")
        highlight.tap()
        let card = element("book.highlight")
        XCTAssertTrue(card.waitForExistence(slow: 5), "No highlight card:\n\(app.debugDescription)")
        XCTAssertTrue(element("book.highlight.color.yellow").isSelected)
        element("book.highlight.color.green").tap()
        wait(element("book.highlight.color.green"), "isSelected == true")
        shot("pdf-highlight-card-\(appearance)")
        // High on the page: on a landscape iPhone the card covers its lower half.
        pdfPage.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.25)).tap()
        wait(card, "exists == false")
        wait(element("reader.chrome.pageNumber"), "label == '1 / 6'")
        shot("pdf-highlight-mark-\(appearance)")

        word.press(forDuration: 0.9)
        XCTAssertTrue(menu.waitForExistence(slow: 5))
        XCTAssertEqual(highlight.label, "Edit Highlight")
        highlight.tap()
        XCTAssertTrue(card.waitForExistence(slow: 5))
        // Escape closes the card, not the book.
        app.typeKey("\u{241B}", modifierFlags: [])
        wait(card, "exists == false")
        XCTAssertTrue(pdfPage.exists, "Escape closed the reader")

        word.press(forDuration: 0.9)
        XCTAssertTrue(menu.waitForExistence(slow: 5))
        highlight.tap()
        XCTAssertTrue(card.waitForExistence(slow: 5))
        XCTAssertTrue(element("book.highlight.color.green").isSelected)
        element("book.highlight.remove").tap()
        wait(card, "exists == false")

        word.press(forDuration: 0.9)
        XCTAssertTrue(menu.waitForExistence(slow: 5))
        XCTAssertEqual(highlight.label, "Highlight")
    }

    private func shot(_ name: String) {
        let orientation = XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait"
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(orientation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testBarFitsInEveryOrientation() {
        launch(["-readerBookImages"])
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            sleep(1)  // let the bar lay out in the new orientation
            let bar = element("book.bar")
            let chapters = element("book.bar.chapters")
            let readAloud = element("book.bar.readAloud")
            let options = element("reader.chrome.options")
            let close = element("reader.chrome.close")
            XCTAssertTrue(bar.exists && chapters.exists && readAloud.exists && options.exists,
                          "Book bar is missing a control (\(orientation.rawValue))")
            let window: CGRect = app.windows.firstMatch.frame
            let barFrame: CGRect = bar.frame
            XCTAssertTrue(window.contains(barFrame), "Bar \(barFrame) is outside the window \(window) (\(orientation.rawValue))")
            XCTAssertGreaterThanOrEqual(chapters.frame.minX, barFrame.minX,
                                        "Chapters is past the bar's leading edge (\(orientation.rawValue))")
            XCTAssertLessThanOrEqual(options.frame.maxX, barFrame.maxX,
                                     "Reader Options is past the bar's trailing edge (\(orientation.rawValue))")
            for control in [readAloud, options, element("book.bar.slider"), element("book.bar.percent")] {
                XCTAssertLessThan(abs(control.frame.midY - chapters.frame.midY), 1,
                                  "\(control) is not on the bar's line (\(orientation.rawValue))")
            }
            // Chapters touches Read Aloud, and the slider keeps a usable length.
            XCTAssertLessThan(abs(readAloud.frame.minX - chapters.frame.maxX), 1,
                              "Chapters and Read Aloud are apart (\(orientation.rawValue))")
            XCTAssertGreaterThan(element("book.bar.slider").frame.width, 120,
                                 "The slider is squeezed (\(orientation.rawValue))")
            // The bar's first glyph starts on the same line as Close above.
            XCTAssertLessThan(abs(chapters.frame.midX - close.frame.midX), 6,
                              "Chapters \(chapters.frame) isn't under Close \(close.frame) (\(orientation.rawValue))")
            // Each panel fits between the bars.
            // Images opens from the Chapters panel's header.
            for (buttons, panel) in [(["book.bar.chapters"], "book.chaptersPanel"),
                                     (["book.bar.chapters", "book.chapters.images"], "book.imagesPanel")] {
                for button in buttons {
                    XCTAssertTrue(element(button).waitForExistence(slow: 5), "No \(button)")
                    element(button).tap()
                }
                let frame = element(panel)
                XCTAssertTrue(frame.waitForExistence(slow: 5), "\(panel) didn't open (\(orientation.rawValue))")
                // Slide-in (from Chapters, the panels swap): wait for a still frame.
                var last = CGRect.null
                for _ in 0..<10 where frame.frame != last { last = frame.frame; usleep(400_000) }
                // Images takes the Chapters panel's place, and XCUI keeps
                // reporting the taller Chapters frame for it (4 pt into the
                // bar on a sideways iPhone, though the glass clears it), so
                // its strip is measured instead.
                let bottom = panel == "book.imagesPanel" ? element("book.images").frame.maxY : frame.frame.maxY
                XCTAssertLessThanOrEqual(bottom, bar.frame.minY + 1,
                                         "\(panel) overlaps the bar (\(orientation.rawValue))")
                XCTAssertGreaterThanOrEqual(frame.frame.minY, element("reader.chrome").frame.maxY - 1,
                                            "\(panel) runs under the top bar (\(orientation.rawValue))")
                // "book.bar" is the content inside the glass's padding, so the
                // panel (the glass's width) is centred on it and a few points
                // wider on each side, never narrower.
                XCTAssertLessThan(abs(frame.frame.midX - barFrame.midX), 1,
                                  "\(panel) \(frame.frame) isn't centred on the bar \(barFrame) (\(orientation.rawValue))")
                XCTAssertTrue(frame.frame.width >= barFrame.width - 1 && frame.frame.width <= barFrame.width + 16,
                              "\(panel) \(frame.frame) isn't as wide as the bar's glass \(barFrame) (\(orientation.rawValue))")
                let shot = XCTAttachment(screenshot: app.screenshot())
                shot.name = "\(panel)-\(orientation.isLandscape ? "landscape" : "portrait")"
                shot.lifetime = .keepAlways
                add(shot)
                // A tap outside closes it: above it, below the top bar.
                let above = (element("reader.chrome").frame.maxY + frame.frame.minY) / 2
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: window.midX, dy: above)).tap()
                wait(frame, "exists == false")
            }
        }
    }
}
