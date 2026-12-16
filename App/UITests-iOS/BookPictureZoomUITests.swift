import XCTest

/// BOK-14 on iPhone and iPad: picture zoom in the WebKit book reader
/// (App/Sources-iOS/BookWeb/BookPictureViewer.swift). A pinch on a picture
/// lifts it out of the page; let go near its own size it goes back, bigger
/// it stays full screen. A hold or a double tap opens it too; a tap puts it
/// back. A pinch on text does nothing. The book is the demo Alice with the
/// code-drawn test plates (`-readerBookImages`): plate 2 is on the last
/// section's first page. Screenshots of the viewer in both orientations,
/// on a Light and a Dark page, are attached for the visual check.
final class BookPictureZoomUITests: XCTestCase {
    private var app: XCUIApplication!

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
    private var picture: XCUIElement { element("book.picture.0") }
    private var viewer: XCUIElement { element("book.pictureViewer.image") }

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-readerBook", "-readerBookImages"]
        app.launch()
        XCTAssertTrue(element("book.bar").waitForExistence(slow: 15), "No book bar:\n\(app.debugDescription)")
        XCTAssertTrue(page.waitForExistence(slow: 15), "The book didn't load")
    }

    /// Opens the page with plate 2 through the Images panel.
    private func openPicturePage() {
        element("book.bar.chapters").tap()
        XCTAssertTrue(element("book.chapters.images").waitForExistence(slow: 5), "No Images in Chapters")
        element("book.chapters.images").tap()
        XCTAssertTrue(element("book.images.picture.2").waitForExistence(slow: 15),
                      "The gallery didn't list the plates:\n\(app.debugDescription)")
        element("book.images.picture.2").tap()
        wait(page, "value BEGINSWITH '3.'")
        wait(element("book.imagesPanel"), "exists == false")
        XCTAssertTrue(picture.waitForExistence(slow: 10), "The plate isn't listed on its page:\n\(app.debugDescription)")
        XCTAssertEqual(picture.elementType, .image, "VoiceOver doesn't read it as a picture")
    }

    private func wait(_ element: XCUIElement, _ format: String, timeout: TimeInterval = 8,
                      file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: format), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: timeout * ciSlow), .completed,
                       "\(element) never matched \(format)", file: file, line: line)
    }

    private func expectViewerOpen(_ how: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(viewer.waitForExistence(slow: 5), "\(how) didn't open the viewer", file: file, line: line)
        wait(element("book.bar"), "exists == false", file: file, line: line)
    }

    /// A tap puts the picture back, and the page is the same.
    private func closeViewer(file: StaticString = #filePath, line: UInt = #line) {
        app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        wait(viewer, "exists == false", file: file, line: line)
        wait(page, "value BEGINSWITH '3.'", file: file, line: line)
    }

    private func shot(_ name: String) {
        let orientation = XCUIDevice.shared.orientation.isLandscape ? "landscape" : "portrait"
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = "\(name)-\(orientation)"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    // MARK: Tests

    /// A pinch out on the picture opens the viewer over the bars; a tap
    /// puts it back on the same page.
    func testPinchOnAPictureOpensTheViewer() {
        launch()
        openPicturePage()
        picture.pinch(withScale: 3, velocity: 3)
        expectViewerOpen("A pinch out")
        closeViewer()
    }

    /// A small, slow pinch lets the picture go back into the page.
    func testSmallPinchPutsThePictureBack() {
        launch()
        openPicturePage()
        picture.pinch(withScale: 1.1, velocity: 0.3)
        sleep(1)
        XCTAssertFalse(viewer.exists, "A small pinch left the viewer open")
        wait(page, "value BEGINSWITH '3.'")
    }

    /// Holding a finger on the picture opens it, and so does a double tap.
    func testHoldAndDoubleTapOpenThePicture() {
        launch()
        openPicturePage()
        picture.press(forDuration: 1)
        expectViewerOpen("A hold")
        closeViewer()
        XCTAssertTrue(picture.waitForExistence(slow: 5))
        picture.doubleTap()
        expectViewerOpen("A double tap")
        // Double tap in the viewer zooms; it stays open.
        viewer.doubleTap()
        sleep(1)
        XCTAssertTrue(viewer.exists, "A double tap in the viewer closed it")
        closeViewer()
    }

    /// Text never zooms: a pinch on a page without pictures opens nothing
    /// and doesn't turn the page.
    func testPinchOnTextDoesNothing() {
        launch()
        wait(page, "value == '1.1'")
        XCTAssertFalse(picture.exists, "The first page has no pictures")
        page.pinch(withScale: 2.5, velocity: 2)
        sleep(1)
        XCTAssertFalse(viewer.exists, "A pinch on text opened the viewer")
        wait(page, "value == '1.1'")
    }

    /// The viewer on a Light and a Dark page, upright and sideways, for
    /// the visual check; turning while it's open keeps it open.
    func testViewerScreenshotsLightAndDark() {
        launch()
        openPicturePage()
        for theme in ["Light", "Dark"] {
            if theme == "Dark" {
                let options = app.buttons["reader.chrome.options"]
                if !options.exists { app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap() }
                XCTAssertTrue(options.waitForExistence(slow: 5), "No options button")
                options.tap()
                let row = app.buttons["book.menu.theme"]
                XCTAssertTrue(row.waitForExistence(slow: 5), "No theme row")
                row.tap()
                app.buttons["Dark"].firstMatch.tap()
                app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.3)).tap()
                wait(element("book.menu"), "exists == false")
                XCTAssertTrue(picture.waitForExistence(slow: 10), "The plate is gone after the theme change")
            }
            shot("book-picture-\(theme.lowercased())-page")
            picture.pinch(withScale: 3, velocity: 3)
            expectViewerOpen("A pinch out (\(theme))")
            sleep(1)
            shot("book-picture-\(theme.lowercased())-viewer")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            XCTAssertTrue(viewer.exists, "Turning sideways closed the viewer")
            shot("book-picture-\(theme.lowercased())-viewer")
            closeViewer()
            sleep(1)
            shot("book-picture-\(theme.lowercased())-page")
            XCUIDevice.shared.orientation = .portrait
            sleep(2)
        }
    }
}
