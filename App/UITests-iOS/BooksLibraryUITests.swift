import UIKit
import XCTest

/// IOS-97: a file another app opens in the app (docs/BOOKS-AND-PDF.md,
/// "Books"). The test hands over PDFs it draws itself (a line of "Alice's
/// Adventures in Wonderland", public domain) with `XCUIApplication.open`,
/// the way Files does. Screenshots are attached for the look check.
final class BooksLibraryUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDown() {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ appearance: String = "light") {
        app.launchArguments = ["-uiTesting", "-uiTestingAppearance", appearance]
        app.launch()
        XCTAssertTrue(tab("Library").waitForExistence(slow: 20), "The app didn't start:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }

    private func tab(_ title: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[title]
        return inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == %@", title)).firstMatch
    }

    private func attach(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    private func pdf(_ name: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(name).pdf")
        let page = CGRect(x: 0, y: 0, width: 400, height: 600)
        try UIGraphicsPDFRenderer(bounds: page).writePDF(to: url) { context in
            for number in 1...3 {
                context.beginPage()
                ("\(name), page \(number)\n\nAlice was beginning to get very tired of sitting by her sister on the bank." as NSString)
                    .draw(in: page.insetBy(dx: 40, dy: 60), withAttributes: [.font: UIFont.systemFont(ofSize: 24)])
            }
        }
        return url
    }

    private func showControls() {
        let close = element("reader.chrome.close")
        if !close.waitForExistence(slow: 3) {
            app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        XCTAssertTrue(close.waitForExistence(slow: 5), "No Close button:\n\(app.debugDescription)")
    }

    private func closeReader() {
        showControls()
        element("reader.chrome.close").tap()
        XCTAssertTrue(element("reader.paged").waitForNonExistence(timeout: 5 * ciSlow), "Reader didn't close")
    }

    /// Opens Books from the Library tab, then a book's series page.
    private func openSeries(_ title: String) {
        tab("Library").tap()
        let poster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND label CONTAINS %@", title)).firstMatch
        XCTAssertTrue(poster.waitForExistence(slow: 15), "\(title) isn't in the Library tab:\n\(app.debugDescription)")
        poster.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForExistence(slow: 15), "No series page")
    }

    private var chapter: XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'chapter.f:'")).firstMatch
    }

    func testABookFromAnotherAppOpensAndCanBeDeleted() throws {
        launch()
        app.open(try pdf("Rabbit Hole"))
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 20), "The book didn't open:\n\(app.debugDescription)")
        closeReader()

        openSeries("Rabbit Hole")
        attach("Books series page")
        XCTAssertFalse(app.buttons["series.download"].exists, "A book in Books offers Download")
        XCTAssertTrue(chapter.scrolledIntoView(in: app), "No chapter row:\n\(app.debugDescription)")
        chapter.press(forDuration: 1.2)
        let delete = app.buttons["Delete Book"].firstMatch
        XCTAssertTrue(delete.waitForExistence(slow: 5), "No Delete Book:\n\(app.debugDescription)")
        attach("Books chapter menu")
        delete.tap()
        let confirm = app.alerts.buttons["Delete Book"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(slow: 5), "Delete Book didn't ask first")
        attach("Delete Book asks")
        confirm.tap()
        XCTAssertTrue(app.buttons["series.title"].waitForNonExistence(timeout: 10 * ciSlow), "The series page stayed open")
    }

    /// A book handed over while another is on screen takes its place, also
    /// when that reader was opened from a series page.
    func testABookOpensOverAnOpenReader() throws {
        launch()
        app.open(try pdf("Rabbit Hole"))
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 20), "The book didn't open")
        closeReader()
        openSeries("Rabbit Hole")
        app.buttons["series.continue"].tap()
        XCTAssertTrue(element("reader.paged").waitForExistence(slow: 15), "Reader didn't open")

        app.open(try pdf("Pool of Tears"))
        sleep(UInt32(4 * ciSlow))
        attach("After a second book")
        showControls()
        let title = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Pool of Tears'")).firstMatch
        XCTAssertTrue(title.waitForExistence(slow: 5), "The first book is still on screen:\n\(app.debugDescription)")
        attach("Second book with its controls")
        closeReader()
        attach("After closing it")
        openSeriesFromRoot("Pool of Tears")
    }

    /// The second book is in the Library tab once its reader closes.
    private func openSeriesFromRoot(_ title: String) {
        let back = app.backButton()
        if back.exists { back.tap() }
        openSeries(title)
    }

    func testAFileThatIsNotABookSaysWhy() throws {
        launch()
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("Notes.pdf")
        try Data("Down the rabbit hole".utf8).write(to: file)
        app.open(file)
        let alert = app.alerts["Couldn't Add the Book"]
        XCTAssertTrue(alert.waitForExistence(slow: 10), "No reason shown:\n\(app.debugDescription)")
        attach("Refused")
    }

    func testBooksSettingsPage() throws {
        for appearance in ["light", "dark"] {
            launch(appearance)
            app.open(try pdf("Rabbit Hole"))
            XCTAssertTrue(element("reader.paged").waitForExistence(slow: 20), "The book didn't open")
            closeReader()
            tab("Settings").tap()
            let folders = element("settings.folders")
            XCTAssertTrue(folders.scrolledIntoView(in: app), "No Folders row")
            folders.tap()
            let books = element("settings.folder.Books")
            XCTAssertTrue(books.waitForExistence(slow: 5), "Books isn't in Folders:\n\(app.debugDescription)")
            attach("Folders \(appearance)")
            books.tap()
            XCTAssertTrue(element("books.summary").waitForExistence(slow: 5), "No book count")
            attach("Books settings \(appearance)")
            XCUIDevice.shared.orientation = .landscapeLeft
            sleep(2)
            attach("Books settings \(appearance) landscape")
            XCUIDevice.shared.orientation = .portrait
            element("books.remove").tap()
            let confirm = app.alerts.buttons["Remove and Delete Books"].firstMatch
            XCTAssertTrue(confirm.waitForExistence(slow: 5), "Remove Books didn't ask first")
            attach("Remove Books asks \(appearance)")
            let message = app.alerts.staticTexts.matching(NSPredicate(format: "label CONTAINS 'highlights, drawings, tracker links'"))
            XCTAssertTrue(message.firstMatch.exists, "Remove Books doesn't say what goes with it")
            confirm.tap()
            XCTAssertTrue(books.waitForNonExistence(timeout: 5 * ciSlow), "Books is still in Folders")
        }
    }
}
