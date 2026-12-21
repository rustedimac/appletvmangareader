import XCTest

/// Checklist tour: AZIndex (#261 #237). Steps: Library, Demo Suwayomi's
/// library (checkpoint), Sort & View > Display > List, then the A–Z index
/// (checkpoint): a press on E, sliding from E to T (checkpoint). Navigation
/// and the index touches as in `BrowseBarUITests`
/// (`testIndexJumpsInTheListLayoutByTouch`, `showList`, `indexPoint`).
/// Pass when: Only letters with titles; big letter while sliding; taps on the right poster column open the poster; no bounce.
final class TourAZIndexUITests: ChecklistTour {
    func testAZIndex() {
        eachLook(["-demoServers", "-demoFavorites"]) { look in
            openServer("Demo Suwayomi", look)
            checkpoint("library-grid", look)
            showList(look)
            let index = app.descendants(matching: .any)["library.jump"].firstMatch
            XCTAssertTrue(index.waitForExistence(slow: 5), "No A–Z index (\(look)):\n\(app.debugDescription)")
            checkpoint("library-list", look)
            indexPoint("E").press(forDuration: 0.1, thenDragTo: indexPoint("T"))
            sleep(1)
            checkpoint("library-list-slid", look)
        }
    }

    private func openServer(_ name: String, _ look: String) {
        let inBar = app.tabBars.buttons["Library"]
        let library = inBar.exists ? inBar : app.buttons.matching(NSPredicate(format: "label == 'Library'")).firstMatch
        XCTAssertTrue(library.waitForExistence(slow: 10), "No Library tab (\(look))")
        library.tap()
        let server = app.buttons["library.server.\(name)"]
        XCTAssertTrue(server.waitForExistence(slow: 10), "No server list (\(look)):\n\(app.debugDescription)")
        server.tap()
        XCTAssertTrue(app.buttons["category.all"].waitForExistence(slow: 10), "Library didn't open (\(look))")
    }

    /// Display → List in Sort & View.
    private func showList(_ look: String) {
        let options = app.buttons["library.options"]
        XCTAssertTrue(options.waitForExistence(slow: 10), "No Sort & View button (\(look))")
        options.tap()
        let tabs = app.segmentedControls["libraryOptions.tabs"]
        XCTAssertTrue(tabs.waitForExistence(slow: 5), "Sort & View didn't open (\(look))")
        tabs.buttons["Display"].tap()
        let layout = app.segmentedControls["libraryOptions.layout"]
        XCTAssertTrue(layout.waitForExistence(slow: 5), "No Layout picker (\(look))")
        layout.buttons["List"].tap()
        closeOptionsSheet(tabs, look)
        XCTAssertTrue(app.descendants(matching: .any)["series.list"].waitForExistence(slow: 5), "No list (\(look))")
        sleep(1)
    }

    /// Closes Sort & View like a person: on iPhone drags the sheet down by
    /// its grabber strip, on iPad taps outside the sheet.
    private func closeOptionsSheet(_ tabs: XCUIElement, _ look: String) {
        let window = app.windows.firstMatch
        let origin = window.coordinate(withNormalizedOffset: .zero)
        if UIDevice.current.userInterfaceIdiom == .pad {
            origin.withOffset(CGVector(dx: 12, dy: window.frame.midY)).tap()
        } else {
            let sheet: CGRect = app.drawnFrame("libraryOptions.sheet")
            origin.withOffset(CGVector(dx: sheet.midX, dy: sheet.minY + 6))
                .press(forDuration: 0.1, thenDragTo: origin.withOffset(CGVector(dx: sheet.midX, dy: window.frame.maxY - 10)))
        }
        XCTAssertTrue(tabs.waitForNonExistence(timeout: 5), "Sort & View didn't close (\(look))")
    }

    /// A point on an index letter, 2 pt left of its centre (the centre
    /// itself can fall on the grid's scroll view on iPad).
    private func indexPoint(_ letter: String) -> XCUICoordinate {
        let frame: CGRect = app.descendants(matching: .any)["library.jump.\(letter)"].firstMatch.frame
        return app.windows.firstMatch.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - 2, dy: frame.midY))
    }
}
