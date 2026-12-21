import XCTest

/// Checklist tour: CollectionSwipe (#625 #588). Collection on the demo
/// favorites (`-demoFavorites`). Steps, as CollectionSwipeUITests does: a
/// swipe left on the content turns Favorites to Lists, then to Bookmarks;
/// a swipe right turns back; a tapped section tab turns the pages too; the
/// last section is Word List; tapping Collection's tab again goes back to
/// Favorites. Favorites opens on its default sort, Newly Updated.
/// Pass when: Swipe moves section; Favorites default Newly Updated.
final class TourCollectionSwipeUITests: ChecklistTour {
    func testCollectionSwipe() {
        eachLook(["-demoServers", "-demoFavorites", "-uiTestingTab", "favorites"]) { look in
            let pages = app.descendants(matching: .any)["collection.pages"].firstMatch
            XCTAssertTrue(pages.waitForExistence(slow: 15), "No Collection pages (\(look)):\n\(app.debugDescription)")
            expectOpen("favorites", look)
            XCTAssertTrue(app.descendants(matching: .any)["favorites.sort.menu"].waitForExistence(slow: 10),
                          "No Sort on Favorites (\(look))")
            checkpoint("favorites", look)

            pages.swipeLeft()
            expectOpen("lists", look)
            checkpoint("lists", look)
            pages.swipeLeft()
            expectOpen("bookmarks", look)
            checkpoint("bookmarks", look)
            pages.swipeRight()
            expectOpen("lists", look)

            // A tapped tab turns the pages, and a swipe after it goes on from there.
            app.descendants(matching: .any)["collection.section.favorites"].firstMatch.tap()
            expectOpen("favorites", look)
            pages.swipeLeft()
            expectOpen("lists", look)
            pages.swipeLeft()
            pages.swipeLeft()
            expectOpen("wordList", look)
            checkpoint("word-list", look)

            // Tapping Collection's tab again goes back to Favorites.
            let menuTab = app.buttons["ipadMenu.tab.collection"]
            (menuTab.exists ? menuTab : app.tabBars.buttons["Collection"]).tap()
            expectOpen("favorites", look)
        }
    }

    private func expectOpen(_ section: String, _ look: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = app.descendants(matching: .any)["collection.section.\(section)"].firstMatch
        let open = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isSelected == true"), object: tab)
        XCTAssertEqual(XCTWaiter().wait(for: [open], timeout: 5 * ciSlow), .completed,
                       "\(section) isn't the open section (\(look))", file: file, line: line)
    }
}
