import XCTest

/// Ink over the page reader (docs/ANNOTATIONS.md) on the demo series, which
/// reads right to left. UI tests can't draw with an Apple Pencil, so these
/// draw with a finger: on iPhone that is how Annotate works; on iPad
/// `-annotationFingerDraws` lets a finger stand in for the Pencil.
/// Annotations go to memory in UI tests, so every launch starts clean.
final class ReaderAnnotationsUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(_ extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-readerDemo", "-annotationFingerDraws"] + extra
        app.launch()
        let reader = element(extra.contains("webtoon") ? "reader.webtoon.strip" : "reader.paged")
        XCTAssertTrue(reader.waitForExistence(slow: 15), "Reader did not appear:\n\(app.debugDescription)")
    }

    private func element(_ id: String) -> XCUIElement { app.descendants(matching: .any)[id] }
    private var window: XCUIElement { app.windows.firstMatch }
    private func point(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        window.coordinate(withNormalizedOffset: CGVector(dx: x, dy: y))
    }

    private func expectPage(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let label = element("reader.chrome.pageNumber")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", text), object: label)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text), got \(label.exists ? label.label : "<no page number>")", file: file, line: line)
    }

    private func expectStatus(containing text: String, file: StaticString = #filePath, line: UInt = #line) {
        let status = element("reader.annotations.status")
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value CONTAINS %@", text), object: status)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(text) in \(status.exists ? (status.value as? String ?? "") : "<no status>")",
                       file: file, line: line)
    }

    /// A stroke while annotating makes Layer 1 and inks the page, and
    /// doesn't turn it, though it crosses the page like a swipe.
    func testStrokeWhileAnnotatingInksThePageWithoutTurning() {
        launch()
        expectPage("1 / 6")
        expectStatus(containing: "layers 0")
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(slow: 5), "No Annotate button:\n\(app.debugDescription)")
        XCTAssertEqual(annotate.label, "Annotate")
        annotate.tap()
        expectStatus(containing: "annotating on")
        XCTAssertEqual(annotate.label, "Stop Annotating")
        // Apple's tool picker brings the tools; the top bar swaps the
        // bookmark for Undo, Redo and Layers (AnnotationBarButtons).
        for id in ["reader.annotations.undo", "reader.annotations.redo", "reader.annotations.layers"] {
            XCTAssertTrue(element(id).waitForExistence(slow: 5), "No \(id) on the top bar:\n\(app.debugDescription)")
        }
        XCTAssertFalse(element("reader.chrome.bookmark").exists, "The bookmark makes room while annotating")
        XCTAssertTrue(element("reader.chrome.options").exists, "The options button stays while annotating")
        snap("01-annotating")

        point(0.25, 0.45).press(forDuration: 0.1, thenDragTo: point(0.8, 0.55))
        expectStatus(containing: "layers 1, active Layer 1, inked pages 1")
        // A tap while annotating draws a dot; it doesn't hide the controls.
        point(0.5, 0.5).tap()
        XCTAssertTrue(annotate.exists, "The controls should stay while annotating")

        annotate.tap()
        expectStatus(containing: "annotating off")
        expectPage("1 / 6")
        XCTAssertTrue(element("reader.annotations.undo").waitForNonExistence(timeout: 5), "Undo should go with Annotate")
        XCTAssertTrue(element("reader.chrome.bookmark").waitForExistence(slow: 3), "The bookmark should come back")
    }

    // MARK: Helpers

    /// Closes a popover with a tap outside it, on the top bar's row just
    /// before Undo, above any popover (taps on the page would draw). Not
    /// the bar's middle: on iPhone the annotating bar is three glass shapes
    /// and its element's frame runs down the screen, so its middle landed
    /// inside the Layers panel (on "Layers…").
    private func dismissPopover() {
        let undo = element("reader.annotations.undo").frame
        window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: undo.minX - 4 - window.frame.minX, dy: undo.midY - window.frame.minY)).tap()
        sleep(1)
    }

    /// A screenshot kept in the result bundle, for checking margins by eye.
    private func snap(_ name: String) {
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = "annotate-\(name)"
        shot.lifetime = .keepAlways
        add(shot)
    }

    /// Once Annotate is off, fingers read again: taps and swipes turn.
    func testFingersTurnPagesAfterAnnotating() {
        launch()
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(slow: 5))
        annotate.tap()
        point(0.3, 0.4).press(forDuration: 0.1, thenDragTo: point(0.7, 0.6))
        expectStatus(containing: "inked pages 1")
        annotate.tap()
        expectPage("1 / 6")

        // Turns leave the controls up, so the page number stays in view.
        point(0.1, 0.5).tap()
        expectPage("2 / 6")
        // Right to left: dragging to the left goes back to the inked page.
        point(0.85, 0.5).press(forDuration: 0.05, thenDragTo: point(0.2, 0.5))
        expectPage("1 / 6")
        expectStatus(containing: "inked pages 1")
    }

    /// Ink is for the page reader only for now; webtoon has no Annotate,
    /// and its options have no Annotations group.
    /// The vertical reader inks its pages too: while annotating one finger
    /// draws instead of scrolling; with Annotate off it scrolls again and the
    /// ink stays on its page.
    func testWebtoonStrokeInksThePageWithoutScrolling() {
        launch(["-readerMode", "webtoon"])
        let annotate = element("reader.chrome.annotate")
        if !annotate.waitForExistence(slow: 5) { point(0.5, 0.5).tap() }
        XCTAssertTrue(annotate.waitForExistence(slow: 5), "No Annotate button in webtoon:\n\(app.debugDescription)")
        expectStatus(containing: "layers 0")
        annotate.tap()
        expectStatus(containing: "annotating on")
        let before = stripOffset()
        point(0.3, 0.6).press(forDuration: 0.1, thenDragTo: point(0.6, 0.35))
        expectStatus(containing: "layers 1, active Layer 1, inked pages 1")
        expectStatus(containing: "ink on screen 1")
        XCTAssertEqual(stripOffset(), before, "A stroke while annotating mustn't scroll the strip")
        // Nor do keys (Space, Down) or Play's auto-scroll (as in the page reader).
        app.typeKey(" ", modifierFlags: [])
        app.typeKey(XCUIKeyboardKey.downArrow.rawValue, modifierFlags: [])
        sleep(1)
        XCTAssertEqual(stripOffset(), before, "A key while annotating mustn't scroll the strip")
        snap("30-webtoon-ink")

        annotate.tap()
        expectStatus(containing: "annotating off")
        point(0.5, 0.7).press(forDuration: 0.05, thenDragTo: point(0.5, 0.5))
        let moved = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in self.stripOffset() != before },
                                              object: nil)
        XCTAssertEqual(XCTWaiter().wait(for: [moved], timeout: 5 * ciSlow), .completed,
                       "With Annotate off a drag should scroll the strip")
        expectStatus(containing: "inked pages 1")
    }

    /// The strip's scroll position, from its accessibility value ("offset=N").
    private func stripOffset() -> Int {
        let value = element("reader.webtoon.strip").value as? String ?? ""
        guard let part = value.split(separator: ";").first(where: { $0.contains("offset=") }),
              let n = Int(part.split(separator: "=").last ?? "") else { return -1 }
        return n
    }

    // MARK: Layers page and options

    /// Add a layer, rename it (the name stops at 32 characters), hide it,
    /// then delete it after the confirmation.
    func testLayersPageAddRenameHideDelete() {
        launch()
        openLayers()
        XCTAssertTrue(element("reader.layers.empty").exists, "A fresh chapter should have no layers")
        let add = app.buttons["reader.layers.add"]
        add.tap()
        add.tap()
        let top = layerRow(1)
        XCTAssertTrue(top.waitForExistence(slow: 3), "No second layer:\n\(app.debugDescription)")
        XCTAssertEqual(top.label, "Layer 2")
        XCTAssertEqual(top.value as? String, "active", "A new layer becomes the active one")
        // The newest layer is listed first (it draws on top).
        XCTAssertLessThan(top.frame.minY, layerRow(0).frame.minY)

        // Rename from the context menu; typing stops at the limit.
        top.press(forDuration: 1.2)
        let rename = app.buttons["Rename"].firstMatch
        XCTAssertTrue(rename.waitForExistence(slow: 3), "No context menu:\n\(app.debugDescription)")
        rename.tap()
        let field = app.textFields["reader.layers.name"]
        XCTAssertTrue(field.waitForExistence(slow: 3), "No name field:\n\(app.debugDescription)")
        XCTAssertEqual(field.value as? String, "Layer 2")
        sleep(1)  // the field takes focus once the page has appeared
        if !(field.value(forKey: "hasKeyboardFocus") as? Bool ?? false) { field.tap() }
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: 8))
        field.typeText("Night sketches over the harbor lights")
        let cut = "Night sketches over the harbor l"
        XCTAssertEqual(field.value as? String, cut, "The name should stop at 32 characters")
        XCTAssertTrue(element("reader.layers.name.count").exists, "No character counter near the limit")
        goBack()
        XCTAssertEqual(layerRow(1).label, cut)

        // Hide it: the eye says so and the name stays.
        let eye = element("reader.layers.visibility.1")
        XCTAssertEqual(eye.value as? String, "visible")
        eye.tap()
        expectValue(eye, "hidden")
        XCTAssertEqual(layerRow(1).value as? String, "active", "Hiding a layer doesn't change the active one")

        // Delete it with the swipe action; it asks first. (In an iPad
        // popover on iOS 27 the row can sit outside the visible list.)
        reveal(layerRow(1))
        if UIDevice.current.userInterfaceIdiom == .pad {
            // In an iOS 27 iPad popover XCUI can't swipe a list row ("visible
            // frame is empty"); the context menu deletes the same way.
            layerRow(1).press(forDuration: 1.2)
            let delete = app.buttons["Delete"].firstMatch
            XCTAssertTrue(delete.waitForExistence(slow: 3), "No context menu:\n\(app.debugDescription)")
            delete.tap()
        } else {
            layerRow(1).swipeLeft()
            let delete = app.buttons["reader.layers.delete.1"]
            XCTAssertTrue(delete.waitForExistence(slow: 3), "No swipe actions:\n\(app.debugDescription)")
            delete.tap()
        }
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(slow: 3), "Delete didn't ask first")
        XCTAssertTrue(alert.staticTexts.containing(NSPredicate(format: "label CONTAINS %@", "can't be undone")).firstMatch.exists,
                      "The confirmation should say it can't be undone:\n\(alert.debugDescription)")
        alert.buttons["Delete Layer"].tap()
        XCTAssertTrue(layerRow(1).waitForNonExistence(timeout: 3), "The layer wasn't deleted")
        XCTAssertEqual(layerRow(0).value as? String, "active", "The remaining layer becomes active")

        closeOptions()
        expectStatus(containing: "layers 1, active Layer 1, inked pages 0")
        expectStatus(containing: "visible 1, shown on")
    }

    /// Add Layer stops at three, with the limit in the footer.
    func testLayerLimitIsThree() {
        launch()
        openLayers()
        let add = app.buttons["reader.layers.add"]
        for _ in 0..<3 { add.tap() }
        XCTAssertTrue(layerRow(2).waitForExistence(slow: 3))
        XCTAssertFalse(add.isEnabled, "Add Layer should be off at the limit")
        XCTAssertEqual(app.staticTexts["reader.layers.limit"].label, "Up to 3 layers.")
        closeOptions()
        expectStatus(containing: "layers 3, active Layer 3")
    }

    /// Clear This Page erases the active layer's ink on the page on screen,
    /// after the confirmation.
    func testClearThisPage() {
        launch()
        drawStroke()
        expectStatus(containing: "inked pages 1")
        expectStatus(containing: "ink on screen 1")
        openLayers()
        let clear = app.buttons["reader.layers.clearPage"]
        reveal(clear)
        XCTAssertTrue(clear.waitForExistence(slow: 3), "No Clear This Page:\n\(app.debugDescription)")
        XCTAssertEqual(clear.label, "Clear This Page")
        XCTAssertTrue(clear.isEnabled)
        clear.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(slow: 3), "Clear didn't ask first")
        alert.buttons["Clear Page"].tap()
        let off = XCTNSPredicateExpectation(predicate: NSPredicate(format: "isEnabled == false"), object: clear)
        XCTAssertEqual(XCTWaiter().wait(for: [off], timeout: 3 * ciSlow), .completed, "Nothing left to clear")
        closeOptions()
        expectStatus(containing: "layers 1, active Layer 1, inked pages 0")
        expectStatus(containing: "ink on screen 0")
    }

    /// Show Annotations off takes every stroke off the page and keeps it.
    func testShowAnnotationsOffHidesTheInk() {
        launch()
        drawStroke()
        expectStatus(containing: "visible 1, shown on, ink on screen 1")
        let row = openOptions(scrollTo: "reader.menu.showAnnotations")
        XCTAssertEqual(row.value as? String, "On")
        row.tap()
        expectValue(row, "Off")
        closeOptions()
        expectStatus(containing: "visible 0, shown off, ink on screen 0")
        expectStatus(containing: "inked pages 1")
        openOptions(scrollTo: "reader.menu.showAnnotations").tap()
        closeOptions()
        expectStatus(containing: "visible 1, shown on, ink on screen 1")
    }

    /// iPad: Apple Pencil Draws is Always by default; While Annotating
    /// makes the Pencil draw only while Annotate is on. iPhone has no row
    /// (a finger draws there, only while annotating).
    func testApplePencilDrawsSetting() {
        launch()
        let isPad = UIDevice.current.userInterfaceIdiom == .pad
        expectStatus(containing: isPad ? "pencil on" : "pencil off")
        openOptions(scrollTo: "reader.menu.showAnnotations")
        let row = app.buttons["reader.menu.pencilDraws"]
        guard isPad else {
            XCTAssertFalse(row.exists, "Apple Pencil Draws is for iPad only")
            return
        }
        XCTAssertTrue(row.exists, "No Apple Pencil Draws row:\n\(app.debugDescription)")
        XCTAssertEqual(row.value as? String, "Always")
        row.tap()
        let choice = app.buttons["While Annotating"].firstMatch
        XCTAssertTrue(choice.waitForExistence(slow: 3), "No pop-up menu:\n\(app.debugDescription)")
        choice.tap()
        expectValue(row, "While Annotating")
        sleep(2)  // the first tap after a menu closes can be eaten
        closeOptions()
        expectStatus(containing: "pencil off")
        element("reader.chrome.annotate").tap()
        expectStatus(containing: "annotating on")
        expectStatus(containing: "pencil on")
    }

    // MARK: Export and the Pages strip

    /// A page with ink gets the pencil mark in the Pages strip; Export
    /// Annotated Pages makes a PDF and opens the share sheet; hiding the
    /// layer takes the mark away and turns Export off.
    func testPagesStripMarksInkAndExportSharesAPDF() {
        launch()
        drawStroke()
        openPages()
        let first = element("reader.scrubber.page.0")
        XCTAssertTrue(first.waitForExistence(slow: 5), "No thumbnail for page 1:\n\(app.debugDescription)")
        expectValue(first, "Annotated")
        XCTAssertNotEqual(element("reader.scrubber.page.1").value as? String, "Annotated",
                          "Page 2 has no ink")
        closePages()

        openLayers()
        let export = app.buttons["reader.layers.export"]
        reveal(export)
        XCTAssertTrue(export.isEnabled, "Export should be on with ink on a shown layer")
        XCTAssertTrue(app.staticTexts["reader.layers.export.footer"].label.contains("A PDF of the page"),
                      app.staticTexts["reader.layers.export.footer"].label)
        export.tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let shown = sheet.waitForExistence(slow: 10) || app.navigationBars["UIActivityContentView"].waitForExistence(slow: 2)
        XCTAssertTrue(shown || app.buttons["Copy"].exists, "Export didn't open the share sheet:\n\(app.debugDescription)")
        // iOS 27.2 shows the file name as an Other element
        // (LP.CaptionBar.TopCaption), not a StaticText, and only once the
        // sheet has finished sliding in.
        // The PDF's name, from the Export button (the share sheet's own
        // header isn't readable from XCUI on every device).
        // Read once the share sheet is gone: it hides the page behind it.
        dismissShareSheet()
        let exportName = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value ENDSWITH %@", " annotations.pdf"),
                                                   object: app.buttons["reader.layers.export"])
        XCTAssertEqual(XCTWaiter().wait(for: [exportName], timeout: 5 * ciSlow), .completed,
                       "Export should name the PDF: \(app.buttons["reader.layers.export"].value as? String ?? "nil")")

        // Hide the only layer: nothing left to export or mark.
        let eye = element("reader.layers.visibility.0")
        XCTAssertTrue(eye.waitForExistence(slow: 5), "Back on the layers page:\n\(app.debugDescription)")
        eye.tap()
        expectValue(eye, "hidden")
        XCTAssertFalse(export.isEnabled, "Export should be off with no shown ink")
        XCTAssertTrue(app.staticTexts["reader.layers.export.footer"].label.hasPrefix("Nothing to export"))
        closeOptions()
        openPages()
        XCTAssertTrue(first.waitForExistence(slow: 5))
        XCTAssertNotEqual(first.value as? String, "Annotated", "A hidden layer's page shouldn't be marked")
    }

    private func openPages() {
        let pages = element("reader.chrome.pages")
        if !pages.exists { point(0.5, 0.5).tap() }
        XCTAssertTrue(pages.waitForExistence(slow: 5), "No Pages button on the bar")
        pages.tap()
        XCTAssertTrue(element("reader.scrubber").waitForExistence(slow: 5), "Pages didn't open")
        sleep(1)
    }

    private func closePages() {
        element("reader.chrome.pages").tap()
        XCTAssertTrue(element("reader.scrubber").waitForNonExistence(timeout: 5), "Pages didn't close")
    }

    /// Closes the share sheet with its close button, or by dragging it down.
    private func dismissShareSheet() {
        // The sheet's own button first: the reader's Close (under the
        // sheet) has the same label and comes first on iOS 18.
        let header = app.buttons["header.closeButton"].firstMatch
        let close = header.waitForExistence(slow: 2) ? header : app.buttons["Close"].firstMatch
        if close.waitForExistence(slow: 2) {
            close.tap()
        } else {
            app.otherElements["ActivityListView"].firstMatch.swipeDown(velocity: .fast)
        }
        sleep(1)
    }

    // MARK: Undo gestures, corner toggle, top bar layers, hidden page, demo

    /// Annotate on and one stroke, leaving Annotate on.
    private func strokeWhileAnnotating() {
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(slow: 5), "No Annotate button:\n\(app.debugDescription)")
        annotate.tap()
        expectStatus(containing: "annotating on")
        point(0.3, 0.4).press(forDuration: 0.1, thenDragTo: point(0.7, 0.55))
        expectStatus(containing: "inked pages 1")
    }

    /// Two-finger tap undoes and three-finger tap redoes, without drawing a
    /// dot or turning the page; Clear This Page can be undone too.
    func testUndoGesturesAndUndoableClearPage() {
        // The wide page: a multi-finger tap spreads to its element's top
        // and bottom edges, which on the reader or a tall page is under
        // Apple's docked tool picker (iPhone) or on the Home bar, where the
        // finger draws a dot after the undo (iPad).
        launch(["-readerStartPage", "3"])
        strokeWhileAnnotating()
        let page = element("reader.page.3")
        let redo = element("reader.annotations.redo")
        XCTAssertTrue(element("reader.annotations.undo").isEnabled, "Nothing to undo after a stroke")
        XCTAssertFalse(redo.isEnabled, "Something to redo after a first stroke")
        snap("undo")
        page.twoFingerTap()
        // A dot from the tap would leave the page inked.
        expectStatus(containing: "inked pages 0, annotating on")
        expectStatus(containing: "ink on screen 0")
        XCTAssertTrue(redo.isEnabled, "Nothing to redo after an undo")
        snap("redo")
        page.tap(withNumberOfTaps: 1, numberOfTouches: 3)
        expectStatus(containing: "inked pages 1, annotating on")
        expectStatus(containing: "ink on screen 1")

        openLayers()
        let clear = app.buttons["reader.layers.clearPage"]
        reveal(clear)
        clear.tap()
        let alert = app.alerts.firstMatch
        XCTAssertTrue(alert.waitForExistence(slow: 3), "Clear didn't ask first")
        alert.buttons["Clear Page"].tap()
        sleep(1)
        closeOptions()
        expectStatus(containing: "inked pages 0")
        let undo = element("reader.annotations.undo")
        XCTAssertTrue(undo.waitForExistence(slow: 3), "No Undo on the top bar:\n\(app.debugDescription)")
        undo.tap()
        expectStatus(containing: "inked pages 1")
        expectStatus(containing: "ink on screen 1")
    }

    /// The corner show/hide button appears only with ink on the page and
    /// the bars down; it hides the ink and brings it back without turning
    /// the page or bringing the bars up, and goes away with the bars.
    func testCornerToggleHidesAndShowsTheInk() {
        launch()
        let toggle = element("reader.annotations.toggle")
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "Bars didn't hide")
        XCTAssertFalse(toggle.exists, "No ink on the page: no toggle")
        point(0.5, 0.5).tap()
        drawStroke()
        expectStatus(containing: "ink on screen 1")
        XCTAssertFalse(toggle.exists, "The toggle hides while the bars are up")
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "Bars didn't hide")
        XCTAssertTrue(toggle.waitForExistence(slow: 3), "No toggle with ink and the bars down:\n\(app.debugDescription)")
        XCTAssertEqual(toggle.label, "Hide Annotations")
        let screen: CGRect = window.frame, frame: CGRect = toggle.frame
        XCTAssertGreaterThan(frame.midX, screen.midX, "The toggle belongs in the trailing corner")
        XCTAssertGreaterThan(frame.midY, screen.midY, "The toggle belongs in the bottom corner")
        toggle.tap()
        expectStatus(containing: "shown off, ink on screen 0")
        XCTAssertEqual(toggle.label, "Show Annotations")
        XCTAssertFalse(element("reader.chrome").exists, "The toggle's tap mustn't bring the bars up")
        toggle.tap()
        expectStatus(containing: "shown on, ink on screen 1")
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForExistence(slow: 3))
        XCTAssertTrue(toggle.waitForNonExistence(timeout: 3), "The toggle should hide with the bars up")
    }

    /// The top bar's Layers panel picks the active layer, adds and hides
    /// layers and the page, and opens the layers page.
    func testTopBarLayersPanel() {
        launch()
        openLayers()
        let add = app.buttons["reader.layers.add"]
        add.tap()
        add.tap()
        closeOptions()
        expectStatus(containing: "layers 2, active Layer 2")
        element("reader.chrome.annotate").tap()
        expectStatus(containing: "annotating on")
        let layers = element("reader.annotations.layers")
        XCTAssertTrue(layers.waitForExistence(slow: 5), "No Layers on the top bar:\n\(app.debugDescription)")
        layers.tap()
        let first = app.buttons["Layer 1"].firstMatch
        XCTAssertTrue(first.waitForExistence(slow: 3), "No layer menu:\n\(app.debugDescription)")
        first.tap()
        expectStatus(containing: "active Layer 1")
        XCTAssertTrue(element("reader.annotations.layersPanel").waitForNonExistence(timeout: 3),
                      "Picking a layer should close the panel")

        // The panel adds layers and hides them, and the page itself.
        layers.tap()
        let addLayer = element("reader.annotations.addLayer")
        XCTAssertTrue(addLayer.waitForExistence(slow: 3), "No Add Layer:\n\(app.debugDescription)")
        addLayer.tap()
        expectStatus(containing: "layers 3, active Layer 3")
        XCTAssertFalse(addLayer.isEnabled, "Three layers is the limit")
        element("reader.annotations.layerEye.Layer 2").tap()
        expectStatus(containing: "visible 2")
        let pageEye = element("reader.annotations.pageEye")
        XCTAssertEqual(pageEye.value as? String, "Shown")
        pageEye.tap()
        XCTAssertEqual(pageEye.value as? String, "Hidden")
        snap("11-layers-panel")
        pageEye.tap()
        dismissPopover()

        layers.tap()
        let open = app.buttons["Layers…"].firstMatch
        XCTAssertTrue(open.waitForExistence(slow: 3), "No Layers… item:\n\(app.debugDescription)")
        open.tap()
        XCTAssertTrue(app.buttons["reader.layers.add"].waitForExistence(slow: 5),
                      "Layers… didn't open the layers page:\n\(app.debugDescription)")
    }

    /// The Page row hides the page's picture so only the ink shows (and the
    /// corner toggle stays out of a screenshot); Share Page then shares the
    /// tracing; the next page brings the picture back while the layers keep
    /// their own switches.
    func testHiddenPageShowsInkOnlyAndComesBackOnTheNextPage() {
        launch()
        drawStroke()
        openLayers()
        let page = element("reader.layers.page")
        reveal(page)
        XCTAssertEqual(page.value as? String, "Shown")
        page.tap()
        expectValue(page, "Hidden")
        closeOptions()
        expectStatus(containing: "visible 1, shown on, ink on screen 1")
        expectStatus(containing: "page hidden")
        point(0.5, 0.5).tap()
        XCTAssertTrue(element("reader.chrome").waitForNonExistence(timeout: 3), "Bars didn't hide")
        XCTAssertFalse(element("reader.annotations.toggle").exists, "The toggle should stay out of a tracing screenshot")

        openOptions()
        let share = app.buttons["reader.menu.share"]
        XCTAssertTrue(share.waitForExistence(slow: 5))
        share.tap()
        let sheet = app.otherElements["ActivityListView"].firstMatch
        let shown = sheet.waitForExistence(slow: 10) || app.navigationBars["UIActivityContentView"].waitForExistence(slow: 2)
        XCTAssertTrue(shown || app.buttons["Copy"].exists, "Share didn't open the share sheet")
        dismissShareSheet()
        closeOptions()
        expectStatus(containing: "page hidden")

        // Right to left: a swipe to the right turns forward.
        point(0.2, 0.5).press(forDuration: 0.05, thenDragTo: point(0.85, 0.5))
        expectStatus(containing: "page shown")
        point(0.85, 0.5).press(forDuration: 0.05, thenDragTo: point(0.2, 0.5))
        expectStatus(containing: "visible 1, shown on, ink on screen 1")
        expectStatus(containing: "page shown")
    }

    /// The demo shows on the first Annotate only (for a fresh profile with
    /// `-annotationDemo`), pages with a sideways swipe, closes with a swipe
    /// down, and the options row replays it; its last step has Got It.
    func testGestureDemoShowsOnceAndReplays() {
        launch(["-annotationDemo"])
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(slow: 5))
        annotate.tap()
        let demo = element("reader.annotations.demo")
        XCTAssertTrue(demo.waitForExistence(slow: 5), "No demo on the first Annotate:\n\(app.debugDescription)")
        expectValue(demo, "draw")
        XCTAssertFalse(app.buttons["Skip"].exists, "No Skip button (John, 2026-12-05)")
        XCTAssertFalse(app.buttons["Next"].exists, "No Next button: swipe")
        XCTAssertTrue(app.pageIndicators.firstMatch.exists, "No page dots:\n\(app.debugDescription)")
        snap("20-demo")
        demo.swipeLeft()
        expectValue(demo, "undo")
        demo.swipeRight()
        expectValue(demo, "draw")
        demo.swipeDown(velocity: .fast)
        XCTAssertTrue(demo.waitForNonExistence(timeout: 3), "A swipe down should close the demo")
        annotate.tap()
        expectStatus(containing: "annotating off")
        annotate.tap()
        expectStatus(containing: "annotating on")
        XCTAssertFalse(demo.waitForExistence(slow: 2), "The demo shows on the first Annotate only")
        annotate.tap()

        openOptions(scrollTo: "reader.menu.annotationGestures").tap()
        XCTAssertTrue(demo.waitForExistence(slow: 5), "The options row should replay the demo")
        let close = app.buttons["reader.annotations.demo.close"]
        for _ in 0..<10 where !close.isHittable { demo.swipeLeft() }
        XCTAssertEqual(close.label, "Got It")
        snap("21-demo-last")
        close.tap()
        XCTAssertTrue(demo.waitForNonExistence(timeout: 3))
    }

    /// Opening the options while annotating lands on the Annotations group.
    func testOptionsOpenAtAnnotationsWhileAnnotating() {
        launch()
        element("reader.chrome.annotate").tap()
        expectStatus(containing: "annotating on")
        openOptions()
        let header = element("reader.menu.annotations")
        XCTAssertTrue(header.waitForExistence(slow: 3))
        let panel: CGRect = element("reader.options.panel").frame
        let near = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hittable == true"), object: header)
        XCTAssertEqual(XCTWaiter().wait(for: [near], timeout: 3 * ciSlow), .completed, "Annotations isn't on screen")
        XCTAssertLessThan(header.frame.minY - panel.minY, panel.height * 0.35,
                          "Annotations should sit near the top: \(header.frame) in \(panel)")
    }

    private func expectLabel(_ element: XCUIElement, _ label: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(label), got \(element.label)", file: file, line: line)
    }

    /// Scrolls the layers page until `element` can be tapped: the iPhone's
    /// half-height sheet and iPad popovers hide rows below (or above).
    private func reveal(_ element: XCUIElement) {
        let list = app.collectionViews.firstMatch
        for _ in 0..<8 where !(element.exists && element.isHittable) {
            if element.exists, element.frame.maxY < list.frame.midY { list.swipeDown() } else { list.swipeUp() }
            sleep(1)
        }
    }

    // MARK: Helpers for the options

    private func layerRow(_ index: Int) -> XCUIElement { app.buttons["reader.layers.layer.\(index)"] }

    private func expectValue(_ element: XCUIElement, _ value: String, file: StaticString = #filePath, line: UInt = #line) {
        let exp = XCTNSPredicateExpectation(predicate: NSPredicate(format: "value == %@", value), object: element)
        XCTAssertEqual(XCTWaiter().wait(for: [exp], timeout: 5 * ciSlow), .completed,
                       "Expected \(value), got \(element.value as? String ?? "nil")", file: file, line: line)
    }

    /// Annotate on, one stroke across the page, Annotate off.
    private func drawStroke() {
        let annotate = element("reader.chrome.annotate")
        XCTAssertTrue(annotate.waitForExistence(slow: 5), "No Annotate button:\n\(app.debugDescription)")
        annotate.tap()
        expectStatus(containing: "annotating on")
        point(0.3, 0.4).press(forDuration: 0.1, thenDragTo: point(0.7, 0.55))
        expectStatus(containing: "layers 1, active Layer 1, inked pages 1")
        annotate.tap()
        expectStatus(containing: "annotating off")
    }

    /// Opens the reader options and, given a row, drags the panel until
    /// that row is on screen (`swipeUp` fails on some iPad sims).
    @discardableResult
    private func openOptions(scrollTo id: String? = nil) -> XCUIElement {
        if !element("reader.chrome.options").exists { point(0.5, 0.5).tap() }
        let options = element("reader.chrome.options")
        XCTAssertTrue(options.waitForExistence(slow: 5), "No options button:\n\(app.debugDescription)")
        options.tap()
        XCTAssertTrue(element("reader.menu").waitForExistence(slow: 5), "Options didn't open")
        sleep(1)  // let the sheet / popover settle
        guard let id else { return element("reader.menu") }
        let row = app.buttons[id]
        for _ in 0..<10 where !(row.exists && row.isHittable) {
            let panel: CGRect = element("reader.options.panel").frame
            let origin = window.coordinate(withNormalizedOffset: .zero)
            let from = origin.withOffset(CGVector(dx: panel.midX, dy: panel.minY + panel.height * 0.8))
            let to = origin.withOffset(CGVector(dx: panel.midX, dy: panel.minY + panel.height * 0.35))
            from.press(forDuration: 0.05, thenDragTo: to)
            sleep(1)
        }
        XCTAssertTrue(row.isHittable, "\(id) isn't on screen:\n\(app.debugDescription)")
        return row
    }

    /// Opens the layers page from the options' Layers row.
    private func openLayers() {
        openOptions(scrollTo: "reader.menu.layers").tap()
        XCTAssertTrue(app.buttons["reader.layers.add"].waitForExistence(slow: 5),
                      "Layers page didn't open:\n\(app.debugDescription)")
    }

    /// Back one page inside the options.
    private func goBack() {
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(slow: 3), "No back button:\n\(app.debugDescription)")
        back.tap()
        sleep(1)
    }

    /// Back to the options' first page, then closes them like a person:
    /// drags the iPhone sheet down by its top edge, taps outside the iPad
    /// popover (as in TapZonesUITests).
    private func closeOptions() {
        for _ in 0..<3 where !element("reader.menu").exists && app.navigationBars.buttons.firstMatch.exists {
            goBack()
        }
        if UIDevice.current.userInterfaceIdiom == .pad {
            point(0.3, 0.6).tap()
        } else {
            let panel: CGRect = element("reader.options.panel").frame
            let screen: CGRect = window.frame
            let origin: XCUICoordinate = window.coordinate(withNormalizedOffset: .zero)
            let grab = origin.withOffset(CGVector(dx: panel.midX, dy: max(screen.minY + 2, panel.minY - 6)))
            let drop = origin.withOffset(CGVector(dx: panel.midX, dy: screen.maxY - 10))
            grab.press(forDuration: 0.1, thenDragTo: drop)
        }
        for _ in 0..<4 where element("reader.menu").exists {
            sleep(1)
            if element("reader.menu").exists { element("reader.menu").swipeDown(velocity: .fast) }
        }
        XCTAssertTrue(element("reader.menu").waitForNonExistence(timeout: 5), "Options didn't close")
    }
}
