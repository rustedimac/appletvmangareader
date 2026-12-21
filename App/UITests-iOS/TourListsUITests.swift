import XCTest

/// Checklist tour: Lists (#282). Collection > Lists with the demo lists
/// (`-demoLists`: "Weekend Reads" holds series 2, 5 and 1). Steps, as
/// ListsUITests does: make a list ("Rainy Day") with New List; open
/// Weekend Reads; hold a series and Add to List > New List…, then cancel
/// the name prompt; sort by Title; Shuffle; back to the section, where
/// the new list is still there, and Weekend Reads opens again.
/// Pass when: Lists save and reopen; Shuffle opens a random series from it.
final class TourListsUITests: ChecklistTour {
    func testLists() {
        eachLook(["-demoServers", "-demoFavorites", "-demoLists", "-uiTestingTab", "lists"]) { look in
            let weekend = app.buttons["lists.list.Weekend Reads"]
            XCTAssertTrue(weekend.waitForExistence(slow: 15), "No lists (\(look)):\n\(app.debugDescription)")
            checkpoint("lists", look)

            // Make a list: New List, its name, Create.
            let new = app.buttons["lists.new"]
            XCTAssertTrue(new.waitForExistence(slow: 15), "No New List (\(look))")
            new.tap()
            let prompt = app.alerts["New List"]
            XCTAssertTrue(prompt.waitForExistence(slow: 5), "The name prompt didn't open (\(look)):\n\(app.debugDescription)")
            let field = prompt.textFields.firstMatch
            field.tap()
            field.typeText("Rainy Day")
            prompt.buttons["Create"].firstMatch.tap()
            XCTAssertTrue(app.buttons["lists.list.Rainy Day"].waitForExistence(slow: 5), "The new list isn't in the section (\(look))")
            checkpoint("lists-new", look)

            // Weekend Reads: its page lists the series in list order.
            weekend.tap()
            let grid = app.descendants(matching: .any)["list.grid"].firstMatch
            XCTAssertTrue(grid.waitForExistence(slow: 8), "The list's page didn't open (\(look))")
            checkpoint("list-page", look)

            // Add to List from a series: hold it, then Add to List > New List….
            let poster = app.buttons["poster.1"]
            XCTAssertTrue(poster.waitForExistence(slow: 8), "No series in Weekend Reads (\(look))")
            poster.press(forDuration: 1.0)
            let addToList = app.buttons["Add to List"]
            XCTAssertTrue(addToList.waitForExistence(slow: 5), "No Add to List in the series menu (\(look)):\n\(app.debugDescription)")
            addToList.tap()
            let newList = app.buttons["New List…"]
            XCTAssertTrue(newList.waitForExistence(slow: 5), "No New List… under Add to List (\(look))")
            checkpoint("add-to-list", look)
            newList.tap()
            let addPrompt = app.alerts["New List"]
            XCTAssertTrue(addPrompt.waitForExistence(slow: 5), "No name prompt from Add to List (\(look))")
            checkpoint("add-to-list-prompt", look)
            addPrompt.buttons["Cancel"].firstMatch.tap()

            // Sort by Title.
            app.buttons["list.sort.menu"].tap()
            let byTitle = app.buttons["Title"].firstMatch
            XCTAssertTrue(byTitle.waitForExistence(slow: 5), "No Title in the list's Sort menu (\(look))")
            byTitle.tap()
            checkpoint("list-sorted", look)

            // Shuffle: the sort turns to Random.
            XCTAssertTrue(app.buttons["list.shuffle"].waitForExistence(slow: 5), "No Shuffle on the list (\(look))")
            app.buttons["list.shuffle"].tap()
            let random = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == 'random'"),
                                                   object: app.buttons["list.sort.menu"])
            XCTAssertEqual(XCTWaiter().wait(for: [random], timeout: 8 * ciSlow), .completed,
                           "Shuffle didn't switch the list to Random (\(look))")
            checkpoint("list-shuffled", look)

            // Back to the section: the new list was saved; Weekend Reads opens again.
            app.backButton().tap()
            XCTAssertTrue(app.buttons["lists.list.Rainy Day"].waitForExistence(slow: 8), "Rainy Day didn't save (\(look))")
            checkpoint("lists-reopened", look)
            app.buttons["lists.list.Weekend Reads"].tap()
            XCTAssertTrue(app.descendants(matching: .any)["list.grid"].firstMatch.waitForExistence(slow: 8),
                          "Weekend Reads didn't reopen (\(look))")
            checkpoint("list-reopened", look)
        }
    }
}
