import XCTest

/// TV-SERIES-FOCUS-MAP: walks the Apple TV series page's focus graph from
/// Continue (every button, then Up, Down, Left and Right from each) and
/// prints it, one "from -dir-> to" line each, so a run shows every dead
/// end and one-way path at once.
final class SeriesFocusMapUITests: XCTestCase {
    private let remote = XCUIRemote.shared
    private var app: XCUIApplication!
    private var args: [String] = []

    private func launch() {
        app = XCUIApplication()
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.buttons["series.continue"].waitForExistence(timeout: 15), "the series page didn't open")
        Thread.sleep(forTimeInterval: 1.5)
    }

    /// The focused element's identifier. A tvOS `Menu` reports focus on an
    /// inner element with no identifier; then the smallest identified
    /// element whose frame holds its center.
    private func focused() -> String {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
        if let named = all.first(where: { !$0.identifier.isEmpty }) { return named.identifier }
        guard let f = all.first?.frame else { return "none" }
        let c = CGPoint(x: f.midX, y: f.midY)
        let ids = app.descendants(matching: .any).matching(NSPredicate(format: "identifier != ''")).allElementsBoundByIndex
        let hit = ids.filter { $0.frame.contains(c) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        return hit.map { "~" + $0.identifier } ?? "?\(all.first?.label ?? "")"
    }

    private func settle() { Thread.sleep(forTimeInterval: 0.7) }

    /// Back to Continue (Back from anywhere else on the page goes there).
    private func reset() {
        if focused() == "series.continue" { return }
        remote.press(.menu)
        settle()
        if focused() != "series.continue" || !app.buttons["series.title"].exists {
            app.terminate()
            launch()
        }
    }

    /// Identifiers worth walking from: the page's buttons, the first two
    /// chapters and their options, the first bookmark, tags and authors.
    private func explores(_ id: String, chapters: inout [String]) -> Bool {
        let bare = id.hasPrefix("~") ? String(id.dropFirst()) : id
        if bare.hasPrefix("series.") { return true }
        if bare.hasPrefix("chapter.") || bare.hasPrefix("chapterOptions.") {
            let key = bare.components(separatedBy: ".").dropFirst().joined(separator: ".")
            if !chapters.contains(key) { chapters.append(key) }
            return chapters.firstIndex(of: key)! < 2
        }
        return false
    }

    private func walk(_ name: String) {
        launch()
        let dirs: [(XCUIRemote.Button, String)] = [(.up, "up"), (.down, "down"), (.left, "left"), (.right, "right")]
        var paths: [String: [XCUIRemote.Button]] = ["series.continue": []]
        var queue = ["series.continue"]
        var lines: [String] = []
        var chapters: [String] = []
        while !queue.isEmpty, lines.count < 200 {
            let node = queue.removeFirst()
            let path = paths[node]!
            for (button, label) in dirs {
                reset()
                for step in path { remote.press(step); settle() }
                let here = focused()
                guard here == node else { lines.append("\(node) -\(label)-> (couldn't reach; at \(here))"); break }
                remote.press(button)
                settle()
                let to = focused()
                lines.append("\(node) -\(label)-> \(to == node ? "STAYS" : to)")
                if paths[to] == nil, to != "none", explores(to, chapters: &chapters) {
                    paths[to] = path + [button]
                    queue.append(to)
                }
            }
        }
        let text = "FOCUS MAP \(name)\n" + lines.joined(separator: "\n")
        print(text)
        let attachment = XCTAttachment(string: text)
        attachment.name = "focus map \(name)"
        attachment.lifetime = .keepAlways
        add(attachment)
        let shot = XCTAttachment(screenshot: app.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
        app.terminate()
    }

    func testMapPlainSeries() {
        args = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Kavita:3"]
        walk("plain")
    }

    func testMapBookmarkAndReleases() {
        args = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Suwayomi:1",
                "-demoReleases", "-demoReleaseBookmark"]
        walk("bookmark+releases")
    }

    func testMapGrid() {
        args = ["-uiTesting", "-demoServers", "-demoChapterGrid", "-uiTestingOpenLink", "series:Demo Kavita:7"]
        walk("grid")
    }
}
