import XCTest

/// Profile PINs and content filters. Seeds are in `UITestingSeed`:
/// "pins" has parental PIN 1111, Me (asks for it on open) and Kid (doesn't;
/// Horror hidden); "filtered" hides Horror (every fifth demo series).
final class ContentFilterUITests: XCTestCase {
    let remote = XCUIRemote.shared

    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting"] + args
        app.launch()
        return app
    }

    /// Enters four of the same digit on the keypad.
    private func enter(_ digit: Int, in app: XCUIApplication, from direction: XCUIRemote.Button = .right) {
        let key = app.element("pin.key.\(digit)")
        XCTAssertTrue(focus(key, direction))
        for _ in 0..<4 {
            remote.press(.select)
            usleep(300_000)
        }
    }

    func testProfileWithPINAsksBeforeOpening() {
        let app = launch(["-uiTestingSeed", "pins", "-uiTestingTab", "settings"])
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 10))
        select(app.element("profilePicker.Me"), .left)
        let title = app.element("pin.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "Enter the Parental PIN")

        enter(2, in: app)
        let message = app.element("pin.message")
        XCTAssertTrue(waitUntil(message, "label BEGINSWITH 'Wrong PIN'"), "wrong PIN wasn't rejected")
        XCTAssertFalse(app.tabBars.buttons["Settings"].exists)

        enter(1, in: app, from: .left)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "right PIN didn't open the profile")
        XCTAssertTrue(app.staticTexts["Me"].waitForExistence(timeout: 5))
    }

    /// On the number pad, Back takes back the last digit; with none typed
    /// it leaves the screen (John 2026-12-08).
    func testBackDeletesTheLastDigit() {
        let app = launch(["-uiTestingSeed", "pins", "-uiTestingTab", "settings"])
        select(app.element("profilePicker.Kid"), .right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "Kid should open without a PIN")
        select(app.element("settings.content"))
        let key = app.element("pin.key.2")
        XCTAssertTrue(focus(key, .right))
        remote.press(.select); usleep(300_000)
        remote.press(.select); usleep(300_000)
        let dots = app.element("pin.dots")
        XCTAssertTrue(waitUntil(dots, "value == '2'"))
        remote.press(.menu)
        XCTAssertTrue(waitUntil(dots, "value == '1'"), "Back didn't take back the last digit")
        XCTAssertTrue(isFocused(key), "Back moved focus off the keypad")
        remote.press(.menu)
        XCTAssertTrue(waitUntil(dots, "value == '0'"))
        XCTAssertTrue(app.element("pin.title").exists, "Back left with a digit still typed")
        remote.press(.menu)
        XCTAssertTrue(app.element("settings.content").waitForExistence(timeout: 10), "Back with nothing typed didn't leave")
        XCTAssertFalse(app.element("pin.title").exists)
    }

    func testKidOpensFreelyButContentSettingsNeedThePIN() {
        let app = launch(["-uiTestingSeed", "pins", "-uiTestingTab", "settings"])
        select(app.element("profilePicker.Kid"), .right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "Kid should open without a PIN")

        select(app.element("settings.content"))
        let title = app.element("pin.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10))
        XCTAssertEqual(title.label, "Enter the Parental PIN")
        enter(1, in: app)

        // Kid has no servers, so there are no genres to list (Horror stays
        // hidden in the filter all the same).
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10), "content settings didn't open")
        XCTAssertFalse(app.element("content.genre.Horror").exists)
    }

    /// One parental PIN for every profile, no admin: on Kid (who opens
    /// without it) shared settings ask for the same parental PIN.
    func testSharedSettingsAskForTheParentalPIN() {
        let app = launch(["-uiTestingSeed", "pins", "-uiTestingTab", "settings"])
        select(app.element("profilePicker.Kid"), .right)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "Kid should open without a PIN")

        select(app.element("settings.manageProfiles"))
        select(app.element("profiles.add"))
        let title = app.element("pin.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Add Profile opened without a PIN")
        XCTAssertEqual(title.label, "Enter the Parental PIN")
        enter(3, in: app)
        XCTAssertTrue(waitUntil(app.element("pin.message"), "label BEGINSWITH 'Wrong PIN'"), "a wrong PIN opened Add Profile")
        enter(1, in: app, from: .left)
        XCTAssertTrue(app.element("profileEditor.add").waitForExistence(timeout: 10), "the parental PIN didn't open Add Profile")

        remote.press(.menu)
        XCTAssertTrue(app.element("profiles.add").waitForExistence(timeout: 10))
        remote.press(.menu)
        select(app.element("settings.icloud"), maxPresses: 24)
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Sync and Backup opened without the PIN")
        XCTAssertEqual(title.label, "Enter the Parental PIN")
    }

    /// Opening the profile with its PIN doesn't open Content & PIN: it asks
    /// on every visit.
    func testContentSettingsAskForThePINEveryVisit() {
        let app = launch(["-uiTestingSeed", "pins", "-uiTestingTab", "settings"])
        XCTAssertTrue(app.staticTexts["Who's reading?"].waitForExistence(timeout: 10))
        select(app.element("profilePicker.Me"), .left)
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10))
        enter(1, in: app)
        XCTAssertTrue(app.tabBars.buttons["Settings"].waitForExistence(timeout: 10), "right PIN didn't open the profile")

        let row = app.element("settings.content")
        select(row)
        let title = app.element("pin.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Content & PIN opened without the PIN")
        XCTAssertEqual(title.label, "Enter the Parental PIN")
        XCTAssertFalse(app.element("content.changePIN").exists)
        enter(1, in: app)
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10), "content settings didn't open")

        remote.press(.menu)
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        select(row)
        XCTAssertTrue(title.waitForExistence(timeout: 10), "the second visit didn't ask again")
        XCTAssertFalse(app.element("content.changePIN").exists)
    }

    /// Forgot Parental PIN: a reader login doesn't reset it; an administrator
    /// login for a Kavita server does, and the new PIN then opens settings.
    /// (UI tests accept admin:admin as the administrator; `-pinResetLogin`
    /// fills the form.)
    func testForgottenPINNeedsAnAdministratorLogin() {
        let kid = launch(["-demoServers", "-uiTestingSeed", "pins", "-uiTestingTab", "settings",
                          "-pinResetLogin", "kid:pw"])
        select(kid.element("profilePicker.Kid"), .right)
        select(kid.element("settings.forgotPIN"))
        select(kid.element("pinReset.signIn"))
        XCTAssertTrue(waitUntil(kid.element("pinReset.error"), "label CONTAINS 'administrator'"),
                      "a reader login reset the PIN")
        kid.terminate()

        let app = launch(["-demoServers", "-uiTestingSeed", "pins", "-uiTestingTab", "settings",
                          "-pinResetLogin", "admin:admin"])
        select(app.element("profilePicker.Kid"), .right)
        select(app.element("settings.forgotPIN"))
        select(app.element("pinReset.signIn"))
        XCTAssertTrue(app.element("pinSetup.continue").waitForExistence(timeout: 10), "the admin login didn't open PIN setup")
        select(app.element("pinSetup.continue"))
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10))
        enter(2, in: app)
        XCTAssertTrue(waitUntil(app.element("pin.title"), "label == 'Enter it again'"))
        enter(2, in: app)

        let row = app.element("settings.content")
        XCTAssertTrue(row.waitForExistence(timeout: 10), "setting the new PIN didn't return to Settings")
        select(row, .up)
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10))
        enter(2, in: app)
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10), "the new PIN didn't open settings")
    }

    /// Play opens a Blurred series as Select does: only Blurred and Locked
    /// asks for the PIN.
    func testPlayOpensABlurredSeriesWithoutThePIN() {
        let app = launch(["-demoServers", "-demoHistory", "-uiTestingSeed", "coverBlurred", "-uiTestingTab", "history"])
        XCTAssertTrue(app.element("history.1").waitForExistence(timeout: 15), "History never showed")
        let row = app.element("history.5")
        XCTAssertTrue(scrollTo(row), "series 5 isn't in History")
        XCTAssertTrue(focus(row, .down))
        remote.press(.playPause)
        XCTAssertTrue(app.element("reader.paged").waitForExistence(timeout: 15), "Play didn't open the reader")
        XCTAssertFalse(app.element("pin.title").exists)
    }

    /// The administrator's login counts until the app is left, as an
    /// entered PIN does.
    func testLeavingTheAppEndsAPINReset() {
        let args = ["-demoServers", "-uiTestingSeed", "pins", "-uiTestingTab", "settings", "-pinResetLogin", "admin:admin"]
        var app = launch(args)
        select(app.element("profilePicker.Kid"), .right)
        select(app.element("settings.forgotPIN"))
        select(app.element("pinReset.signIn"))
        XCTAssertTrue(app.element("pinSetup.continue").waitForExistence(timeout: 10), "the admin login didn't open PIN setup")
        leaveAndReturn(app)
        XCTAssertTrue(app.element("pinReset.signIn").waitForExistence(timeout: 10), "the login still counts")
        XCTAssertFalse(app.element("pinSetup.continue").exists)
        app.terminate()

        // A login typed but not used goes too.
        app = launch(args)
        select(app.element("profilePicker.Kid"), .right)
        select(app.element("settings.forgotPIN"))
        XCTAssertTrue(app.element("pinReset.signIn").waitForExistence(timeout: 10))
        leaveAndReturn(app)
        select(app.element("pinReset.signIn"))
        XCTAssertTrue(app.element("pinReset.error").waitForExistence(timeout: 10), "the typed password was still there")
    }

    /// A page opened from behind the PIN closes when the app is left:
    /// Settings shows its first screen, and the PIN is asked for again.
    func testLeavingTheAppClosesThePagesBehindThePIN() {
        let app = launch(["-uiTestingSeed", "pins", "-uiTestingTab", "settings"])
        select(app.element("profilePicker.Kid"), .right)
        select(app.element("settings.content"))
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10))
        enter(1, in: app)
        select(app.element("content.changePIN"))
        XCTAssertTrue(app.element("pinSetup.continue").waitForExistence(timeout: 10), "Change Parental PIN didn't open")
        leaveAndReturn(app)
        XCTAssertTrue(app.element("settings.content").waitForExistence(timeout: 10), "Settings isn't on its first screen")
        XCTAssertFalse(app.element("pinSetup.continue").exists, "the page is still open")
        select(app.element("settings.content"))
        XCTAssertTrue(waitUntil(app.element("pin.title"), "label == 'Enter the Parental PIN'"), "the PIN isn't asked for again")
    }

    /// The same for a page the first PIN was set on: locking a library
    /// asks to set one, then goes back to that page.
    func testLeavingTheAppClosesAPageTheFirstPINWasSetOn() {
        let app = launch(["-demoServers", "-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        let server = app.element("content.categories.Demo Kavita")
        XCTAssertTrue(focus(server, .down, maxPresses: 30))
        remote.press(.select)
        let all = app.element("content.category.all")
        XCTAssertTrue(all.waitForExistence(timeout: 10))
        XCTAssertTrue(focus(all, .down, maxPresses: 10))
        remote.press(.select)
        let locked = app.element("settingsPicker.option.Blurred and Locked")
        XCTAssertTrue(locked.waitForExistence(timeout: 10))
        select(locked, .down)
        let setPIN = app.alerts.buttons["Set Parental PIN"].firstMatch
        XCTAssertTrue(setPIN.waitForExistence(timeout: 10), "no prompt to set a PIN first")
        select(setPIN)
        select(app.element("pinSetup.continue"))
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10))
        enter(1, in: app)
        XCTAssertTrue(waitUntil(app.element("pin.title"), "label == 'Enter it again'"))
        enter(1, in: app)
        XCTAssertTrue(waitUntil(all, "value == 'Blurred and Locked'"), "the library wasn't locked")
        leaveAndReturn(app)
        XCTAssertTrue(app.element("settings.content").waitForExistence(timeout: 10), "Settings isn't on its first screen")
        XCTAssertFalse(all.exists, "the page is still open")
    }

    private func leaveAndReturn(_ app: XCUIApplication) {
        remote.press(.home)
        // Away long enough for the scene to reach the background.
        _ = app.wait(for: .runningBackgroundSuspended, timeout: 5)
        app.activate()
    }

    func testSetPINOnProfileWithoutOne() {
        let app = launch(["-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        select(app.element("content.setPIN"))
        // The number pad is the default PIN type.
        XCTAssertTrue(app.element("pinSetup.type").waitForExistence(timeout: 10))
        XCTAssertEqual(app.element("pinSetup.type").value as? String, "Number Pad")
        select(app.element("pinSetup.continue"))
        XCTAssertTrue(app.element("pin.title").waitForExistence(timeout: 10))
        enter(1, in: app)
        XCTAssertTrue(waitUntil(app.element("pin.title"), "label == 'Enter it again'"))
        enter(1, in: app)
        XCTAssertTrue(app.element("content.changePIN").waitForExistence(timeout: 10), "PIN wasn't saved")
        XCTAssertTrue(app.element("content.requirePIN").exists)
        XCTAssertEqual(app.element("content.requirePIN").value as? String, "off")

        // Having just set it doesn't leave the screen open for the next person.
        remote.press(.menu)
        let row = app.element("settings.content")
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        select(row)
        let title = app.element("pin.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "Content & PIN opened without the new PIN")
        XCTAssertEqual(title.label, "Enter the Parental PIN")
    }

    func testHiddenGenreLeavesSearchResults() {
        let app = launch(["-demoServers", "-uiTestingSeed", "filtered", "-uiTestingTab", "search"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        remote.press(.down)
        usleep(500_000)
        field.typeText("Lantern")
        submitSearch(app)
        // 11 demo series match "Lantern"; 35 and 75 are Horror.
        let kavita = app.staticTexts["shelf.search.Demo Kavita"]
        XCTAssertTrue(kavita.waitForExistence(timeout: 15))
        XCTAssertEqual(kavita.label, "Demo Kavita (9)")
        XCTAssertEqual(app.staticTexts["shelf.search.Demo Suwayomi"].label, "Demo Suwayomi (9)")
        XCTAssertFalse(app.buttons["poster.35"].exists)
    }

    func testHidingAGenreInSettings() {
        let app = launch(["-demoServers", "-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        XCTAssertTrue(app.element("content.age.none").waitForExistence(timeout: 15), "demo Kavita offers age limits")
        // Genres are the last section, below Libraries and Categories.
        let horror = app.element("content.genre.Horror")
        XCTAssertTrue(scrollTo(horror), "demo genres didn't load")
        XCTAssertEqual(horror.value as? String, "Visible")
        // Each genre is a value row: its choices slide in from the right.
        XCTAssertTrue(focus(horror, .down, maxPresses: 30))
        remote.press(.select)
        let hidden = app.element("settingsPicker.option.Hidden")
        XCTAssertTrue(hidden.waitForExistence(timeout: 10), "the level choices didn't open")
        for level in ["Visible", "Not on Home", "Blurred", "Blurred and Locked"] {
            XCTAssertTrue(app.element("settingsPicker.option.\(level)").exists, "no \(level) choice")
        }
        select(hidden, .down)
        XCTAssertTrue(waitUntil(horror, "value == 'Hidden'"))
    }

    /// Blurred and Locked without a parental PIN asks for one first:
    /// there'd be nothing to ask for when the series opens.
    func testLockingAGenreAsksForAPINFirst() {
        let app = launch(["-demoServers", "-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        let horror = app.element("content.genre.Horror")
        XCTAssertTrue(scrollTo(horror), "demo genres didn't load")
        XCTAssertTrue(focus(horror, .down, maxPresses: 30))
        remote.press(.select)
        let locked = app.element("settingsPicker.option.Blurred and Locked")
        XCTAssertTrue(locked.waitForExistence(timeout: 10))
        select(locked, .down)
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 10), "no prompt to set a PIN first")
        XCTAssertEqual(horror.value as? String, "Visible", "Blurred and Locked applied without a parental PIN")
    }

    /// Blurred (cover only) needs no parental PIN: it applies right away.
    func testBlurringAGenreNeedsNoPIN() {
        let app = launch(["-demoServers", "-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        let horror = app.element("content.genre.Horror")
        XCTAssertTrue(scrollTo(horror), "demo genres didn't load")
        XCTAssertTrue(focus(horror, .down, maxPresses: 30))
        remote.press(.select)
        let blurred = app.element("settingsPicker.option.Blurred")
        XCTAssertTrue(blurred.waitForExistence(timeout: 10))
        select(blurred, .down)
        XCTAssertTrue(waitUntil(horror, "value == 'Blurred'"), "Blurred didn't apply")
        XCTAssertFalse(app.alerts.firstMatch.exists, "Blurred asked for a parental PIN")
    }

    /// Seed "blurred": Horror (every fifth demo series) is Blurred behind
    /// PIN 1111. Search keeps them, blurred; opening one asks for the PIN.
    func testBlurredGenreStaysInSearchAndAsksForThePIN() {
        let app = launch(["-demoServers", "-uiTestingSeed", "blurred", "-uiTestingTab", "search"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        // The field can take a moment to accept text on a slow simulator:
        // type until it holds the query, so a lost keystroke fails here.
        for _ in 0..<3 where !((field.value as? String) ?? "").contains("Lantern") {
            remote.press(.down)
            usleep(800_000)
            field.typeText("Lantern")
            usleep(500_000)
        }
        XCTAssertTrue(((field.value as? String) ?? "").contains("Lantern"), "the search field never took the query")
        submitSearch(app)
        // 11 demo series match "Lantern"; 35 and 75 are Horror, now blurred.
        let kavita = app.staticTexts["shelf.search.Demo Kavita"]
        XCTAssertTrue(kavita.waitForExistence(timeout: 15))
        XCTAssertEqual(kavita.label, "Demo Kavita (11)")
        let poster = app.buttons.matching(identifier: "poster.35").firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 10))
        XCTAssertTrue((poster.value as? String ?? "").hasPrefix("blurred"), "poster 35 isn't blurred")
        let plain = app.buttons.matching(identifier: "poster.43").firstMatch
        XCTAssertFalse((plain.value as? String ?? "").hasPrefix("blurred"))

        // Down onto the Demo Kavita row (3, 11, 19, 27, 35…), then along it.
        let anyPoster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
        for _ in 0..<4 where !anyPoster.exists {
            remote.press(.down)
            usleep(500_000)
        }
        XCTAssertTrue(focus(poster, .right, maxPresses: 8))
        remote.press(.select)
        let title = app.element("pin.title")
        XCTAssertTrue(title.waitForExistence(timeout: 10), "a Blurred series opened without the PIN")
        XCTAssertFalse(app.element("series.title").exists)
        enter(1, in: app)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), "the PIN didn't open the series")
    }

    /// Seed "coverBlurred": Horror is Blurred (cover only). With a parental
    /// PIN set, its series still open without it; they stay off Home.
    func testCoverBlurredGenreOpensWithoutThePIN() {
        let app = launch(["-demoServers", "-uiTestingSeed", "coverBlurred", "-uiTestingTab", "search"])
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        for _ in 0..<3 where !((field.value as? String) ?? "").contains("Lantern") {
            remote.press(.down)
            usleep(800_000)
            field.typeText("Lantern")
            usleep(500_000)
        }
        XCTAssertTrue(((field.value as? String) ?? "").contains("Lantern"), "the search field never took the query")
        submitSearch(app)
        let poster = app.buttons.matching(identifier: "poster.35").firstMatch
        XCTAssertTrue(poster.waitForExistence(timeout: 15))
        let value = poster.value as? String ?? ""
        XCTAssertTrue(value.hasPrefix("blurred"), "poster 35 isn't blurred")
        XCTAssertFalse(value.contains("PIN"), "a cover-only Blurred poster says it needs the PIN")

        let anyPoster = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
        for _ in 0..<4 where !anyPoster.exists {
            remote.press(.down)
            usleep(500_000)
        }
        XCTAssertTrue(focus(poster, .right, maxPresses: 8))
        remote.press(.select)
        XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), "the series didn't open")
        XCTAssertFalse(app.element("pin.title").exists, "a cover-only Blurred series asked for the PIN")
    }

    func testCoverBlurredGenreLeavesHome() {
        let app = launch(["-demoServers", "-uiTestingSeed", "coverBlurred", "-uiTestingTab", "home"])
        XCTAssertTrue(app.buttons.matching(identifier: "poster.89").firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons.matching(identifier: "poster.90").firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(identifier: "poster.85").firstMatch.exists)
    }

    /// Blurred series never show on Home. Demo Recently Updated lists 90,
    /// 89, 88…; 90 and 85 are Horror.
    func testBlurredGenreLeavesHome() {
        let app = launch(["-demoServers", "-uiTestingSeed", "blurred", "-uiTestingTab", "home"])
        XCTAssertTrue(app.buttons.matching(identifier: "poster.89").firstMatch.waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons.matching(identifier: "poster.90").firstMatch.exists)
        XCTAssertFalse(app.buttons.matching(identifier: "poster.85").firstMatch.exists)
    }

    /// Hidden Genres sits below Libraries and Categories and lists only the
    /// genres of ticked libraries. Demo "Every Third" (short) has only
    /// Adventure series, so unticking "All Series" on both demo servers
    /// takes Comedy and Mystery off the list.
    /// A whole library or category has a level too, for
    /// every profile; a Hidden one's genres leave the genre list.
    func testHidingALibraryDropsItsGenres() {
        let app = launch(["-demoServers", "-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        let kavitaRow = app.element("content.categories.Demo Kavita")
        XCTAssertTrue(focus(kavitaRow, .down, maxPresses: 30))
        let comedy = app.element("content.genre.Comedy")
        XCTAssertTrue(scrollTo(comedy), "demo genres didn't load")
        XCTAssertLessThan(kavitaRow.frame.minY, app.element("content.genre.Adventure").frame.minY,
                          "Genres must come after Libraries and Categories")

        for name in ["Demo Kavita", "Demo Suwayomi"] {
            let row = app.element("content.categories.\(name)")
            XCTAssertTrue(focus(row, .down, maxPresses: 30))
            remote.press(.select)
            let all = app.element("content.category.all")
            XCTAssertTrue(all.waitForExistence(timeout: 10))
            XCTAssertEqual(all.value as? String, "Visible")
            XCTAssertTrue(focus(all, .down, maxPresses: 10))
            remote.press(.select)
            let hidden = app.element("settingsPicker.option.Hidden")
            XCTAssertTrue(hidden.waitForExistence(timeout: 10))
            select(hidden, .down)
            XCTAssertTrue(waitUntil(all, "value == 'Hidden'"))
            remote.press(.menu)
            XCTAssertTrue(row.waitForExistence(timeout: 10))
        }

        XCTAssertTrue(waitUntilGone(comedy), "Comedy is only in Hidden libraries but is still listed")
        XCTAssertFalse(app.element("content.genre.Mystery").exists)
        XCTAssertTrue(app.element("content.genre.Adventure").exists)
        XCTAssertTrue(app.element("content.genre.Horror").exists)
    }

    /// A server added only for this profile is listed under Libraries and
    /// Categories with the shared ones, whatever Applies To edits; one the
    /// profile turned off isn't.
    func testOwnServerListsItsLibraries() {
        let app = launch(["-uiTestingSeed", "onlyMe", "-uiTestingTab", "settings"])
        select(app.element("settings.content"))
        XCTAssertTrue(app.element("content.target").waitForExistence(timeout: 10))
        XCTAssertTrue(scrollTo(app.element("content.categories.Test Kavita")),
                      "the profile's own server is missing from Libraries and Categories")
        XCTAssertFalse(app.element("content.categories.Test Suwayomi").exists, "turned off for this profile")
    }

    /// Moves focus down until `element` is on screen (rows below the fold
    /// aren't in the hierarchy yet).
    private func scrollTo(_ element: XCUIElement, maxPresses: Int = 30) -> Bool {
        for _ in 0..<maxPresses {
            if element.waitForExistence(timeout: 1) { return true }
            remote.press(.down)
        }
        return element.waitForExistence(timeout: 5)
    }

    private func waitUntilGone(_ element: XCUIElement, timeout: TimeInterval = 15) -> Bool {
        let gone = XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: element)
        return XCTWaiter().wait(for: [gone], timeout: timeout) == .completed
    }
}
