import XCTest

extension XCUIApplication {
    static func launched(seed: String? = nil, tab: String? = nil, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        var args = ["-uiTesting"]
        if let seed { args += ["-uiTestingSeed", seed] }
        if let tab { args += ["-uiTestingTab", tab] }
        args += extra
        app.launchArguments = args
        app.launch()
        return app
    }

    /// Any element with this accessibility identifier or label.
    func element(_ id: String) -> XCUIElement {
        descendants(matching: .any).matching(identifier: id).firstMatch
    }
}

/// Moves focus with the Siri Remote until `element` has it. Tries `direction`
/// first, then the opposite way, so tests don't depend on where focus starts.
@discardableResult
func focus(_ element: XCUIElement, _ direction: XCUIRemote.Button = .down, maxPresses: Int = 24,
           file: StaticString = #filePath, line: UInt = #line) -> Bool {
    XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) doesn't exist", file: file, line: line)
    let opposite: XCUIRemote.Button
    switch direction {
    case .down: opposite = .up
    case .up: opposite = .down
    case .left: opposite = .right
    default: opposite = .left
    }
    var trail: [String] = []
    for d in [direction, opposite] {
        for _ in 0..<maxPresses {
            // Let the focus animation settle before reading focus.
            Thread.sleep(forTimeInterval: 0.4)
            if isFocused(element) { return true }
            trail.append(focusedDescription())
            XCUIRemote.shared.press(d)
        }
    }
    Thread.sleep(forTimeInterval: 0.4)
    let ok = isFocused(element)
    XCTAssertTrue(ok, "Couldn't focus \(element) frame=\(element.frame). Focus trail: \(trail.joined(separator: " > "))",
                  file: file, line: line)
    return ok
}

func focusedDescription() -> String {
    let all = XCUIApplication().descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
    return all.map { "\($0.identifier.isEmpty ? $0.label : $0.identifier)@\(Int($0.frame.minY))" }.joined(separator: "+")
}

/// True when `element` or the row containing it has focus. In a tvOS List
/// the focus lands on the cell, not on the button inside it.
func isFocused(_ element: XCUIElement) -> Bool {
    if element.hasFocus { return true }
    if !element.identifier.isEmpty,
       XCUIApplication().descendants(matching: .any)
           .matching(NSPredicate(format: "hasFocus == true AND identifier == %@", element.identifier)).count > 0 {
        return true
    }
    let focused = XCUIApplication().descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
    guard focused.exists else { return false }
    let f = focused.frame, e = element.frame
    guard !f.isEmpty, !e.isEmpty else { return false }
    // The cell and the button inside it don't line up exactly, so compare
    // the button's center against the focused cell.
    return f.contains(CGPoint(x: e.midX, y: e.midY))
}

/// Search: once text is typed, picks the suggestions' first row,
/// "Search “…”", so the results show (typing alone shows suggestions).
func submitSearch(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
    let row = app.element("search.submitRow")
    XCTAssertTrue(row.waitForExistence(timeout: 10), "no Search row under the typed text", file: file, line: line)
    select(row, .down, file: file, line: line)
}

/// Focuses `element` and clicks it.
func select(_ element: XCUIElement, _ direction: XCUIRemote.Button = .down, maxPresses: Int = 24,
            file: StaticString = #filePath, line: UInt = #line) {
    if focus(element, direction, maxPresses: maxPresses, file: file, line: line) {
        XCUIRemote.shared.press(.select)
    }
}

/// Opens a server from its card in the Library. Down from the tab bar lands
/// on the nearest thing in the card's top row, so Left reaches the name.
func selectServer(_ name: String, file: StaticString = #filePath, line: UInt = #line) {
    let server = XCUIApplication().buttons["library.server.\(name)"]
    XCTAssertTrue(server.waitForExistence(timeout: 15), "No card for \(name)", file: file, line: line)
    for _ in 0..<14 {
        Thread.sleep(forTimeInterval: 0.4)
        if isFocused(server) { return XCUIRemote.shared.press(.select) }
        let focused = XCUIApplication().descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true")).firstMatch
        guard focused.exists else { continue }
        let gap = server.frame.midY - focused.frame.midY
        XCUIRemote.shared.press(abs(gap) < 30 ? .left : gap > 0 ? .down : .up)
    }
    XCTFail("Couldn't focus \(name). Focus: \(focusedDescription())", file: file, line: line)
}

/// Focuses one of the icon buttons on a library's server-name row (Sort &
/// View, collections, Choose Libraries). They sit above the category
/// chips at the top right, so Up reaches the row and Right/Left the icon.
@discardableResult
func focusLibraryOption(_ element: XCUIElement,
                        file: StaticString = #filePath, line: UInt = #line) -> Bool {
    XCTAssertTrue(element.waitForExistence(timeout: 10), "\(element) doesn't exist", file: file, line: line)
    for _ in 0..<6 {
        Thread.sleep(forTimeInterval: 0.4)
        if isFocused(element) { return true }
        let focused = XCUIApplication().descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true")).firstMatch
        // On the icon row once the focused element shares its line.
        if focused.exists, abs(focused.frame.midY - element.frame.midY) < 20 { break }
        XCUIRemote.shared.press(.up)
    }
    return focus(element, .right, maxPresses: 6, file: file, line: line)
}

/// Focuses a library row icon button and clicks it.
func selectLibraryOption(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
    if focusLibraryOption(element, file: file, line: line) {
        XCUIRemote.shared.press(.select)
    }
}

/// Moves focus down onto the first poster that takes it, opens it, waits
/// for the series screen and returns the series id (without "poster.").
@discardableResult
func openFocusedPoster(_ app: XCUIApplication, maxPresses: Int = 6,
                       file: StaticString = #filePath, line: UInt = #line) -> String {
    let focused = app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'poster.' AND hasFocus == true")).firstMatch
    var presses = 0
    while !focused.exists && presses < maxPresses {
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 0.5)
        presses += 1
    }
    XCTAssertTrue(focused.exists, "no poster took focus", file: file, line: line)
    let id = String(focused.identifier.dropFirst("poster.".count))
    XCUIRemote.shared.press(.select)
    XCTAssertTrue(app.element("series.title").waitForExistence(timeout: 10), file: file, line: line)
    return id
}

extension XCUIRemote {
    /// Holds Play/Pause, the route to the reader options in every reader
    /// (docs/READER_CONTROLS.md section 10, `ReaderRemoteCatcher`).
    func holdPlayPause() {
        press(.playPause, forDuration: 1.0)
    }
}
