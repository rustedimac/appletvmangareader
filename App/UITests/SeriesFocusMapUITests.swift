import XCTest

/// TV-SERIES-FOCUS-MAP: walks the Apple TV series page's focus graph from
/// Continue (every button, then Up, Down, Left and Right from each),
/// prints it ("from -dir-> to", one line each) and checks it (John,
/// 2026-12-20: buttons reachable only one way):
/// - the Chapters line's first button (All Releases, else Chapter
///   Layout) is reached from above and below, Up from any of them is More,
///   and Down from More is the line's first button;
/// - Up from a chapter row or grid tile at the top is the Chapters line,
///   and Down from Continue or Favorite with no bookmark is its first
///   button (not the order arrow at the far right);
/// - Down from the description is Continue, and the cover's Right goes
///   back to Continue after Left from it.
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
    /// element whose frame holds its center, not one of Home's posters,
    /// which are still listed behind the page.
    private func focused() -> String {
        let all = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).allElementsBoundByIndex
        if let named = all.first(where: { !$0.identifier.isEmpty }) { return named.identifier }
        guard let f = all.first?.frame else { return "none" }
        let c = CGPoint(x: f.midX, y: f.midY)
        let ids = app.descendants(matching: .any).matching(NSPredicate(format: "identifier != '' AND NOT identifier BEGINSWITH 'poster.'")).allElementsBoundByIndex
        let hit = ids.filter { $0.frame.contains(c) }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        return hit.map { "~" + $0.identifier } ?? "?\(all.first?.label ?? "")"
    }

    private func settle() { Thread.sleep(forTimeInterval: 0.5) }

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

    /// Identifiers worth walking from: the buttons around the Chapters
    /// line, the cover, the description and the first chapter (a whole
    /// walk took 4 to 9 minutes).
    private func explores(_ id: String, chapters: inout [String]) -> Bool {
        let bare = id.hasPrefix("~") ? String(id.dropFirst()) : id
        if ["series.continue", "series.favorite", "series.more", "series.synopsis", "series.cover",
            "series.release", "series.chapterLayout", "series.sort"].contains(bare)
            || bare.hasPrefix("series.bookmark.") { return true }
        if bare.hasPrefix("chapter.") {
            if chapters.isEmpty { chapters.append(bare) }
            return chapters.first == bare
        }
        return false
    }

    /// "from dir" -> where focus went.
    @discardableResult
    private func walk(_ name: String) -> [String: String] {
        launch()
        let dirs: [(XCUIRemote.Button, String)] = [(.up, "up"), (.down, "down"), (.left, "left"), (.right, "right")]
        var paths: [String: [XCUIRemote.Button]] = ["series.continue": []]
        var queue = ["series.continue"]
        var lines: [String] = []
        var edges: [String: String] = [:]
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
                edges["\(node) \(label)"] = to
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
        return edges
    }

    private func bare(_ id: String?) -> String? { id.map { $0.hasPrefix("~") ? String($0.dropFirst()) : $0 } }

    /// The checks in the header comment, on one walked map.
    private func check(_ edges: [String: String], chapterLine line: [String],
                       file: StaticString = #filePath, line number: UInt = #line) {
        func edge(_ from: String, _ dir: String) -> String? {
            bare(edges.first { $0.key == "\(from) \(dir)" || $0.key == "~\(from) \(dir)" }?.value)
        }
        for button in line {
            let sources = Set(edges.filter { bare($0.value) == button }.map { bare(String($0.key.split(separator: " ").dropLast().joined(separator: " ")))! })
                .subtracting([button])
            // The line's first button from above and below; the rest at
            // least from the one before them.
            XCTAssertGreaterThanOrEqual(sources.count, button == line.first ? 2 : 1, "\(button) is reached only from \(sources)",
                                        file: file, line: number)
            XCTAssertEqual(edge(button, "up"), "series.more", "Up from \(button)", file: file, line: number)
        }
        XCTAssertEqual(edge("series.more", "down"), line.first, "Down from More", file: file, line: number)
        // Up from a chapter at the top (row or tile) is the Chapters line.
        let ups = edges.filter { $0.key.hasPrefix("chapter.") && $0.key.hasSuffix(" up") }
        XCTAssertTrue(ups.contains { line.contains(bare($0.value) ?? "") }, "Up from the chapters: \(ups)",
                      file: file, line: number)
        XCTAssertEqual(edge("series.synopsis", "down"), "series.continue", "Down from the description", file: file, line: number)
        XCTAssertEqual(edge("series.cover", "right"), "series.continue", "Right from the cover", file: file, line: number)
        // Down from Favorite: the bookmark, else the Chapters line's start.
        let down = edge("series.favorite", "down") ?? "nothing"
        XCTAssertTrue(down == line.first || down.hasPrefix("series.bookmark."), "Down from Favorite went to \(down)",
                      file: file, line: number)
    }

    func testMapBookmarkAndReleases() {
        args = ["-uiTesting", "-demoServers", "-uiTestingOpenLink", "series:Demo Suwayomi:1",
                "-demoReleases", "-demoReleaseBookmark"]
        let edges = walk("bookmark+releases")
        check(edges, chapterLine: ["series.release", "series.chapterLayout", "series.sort"])
        XCTAssertEqual(bare(edges["series.bookmark.1-2L.4 right"]), "series.release", "Right from the bookmark")
        XCTAssertEqual(bare(edges["~series.release left"] ?? edges["series.release left"]), "series.bookmark.1-2L.4", "Left from All Releases")
        XCTAssertEqual(bare(edges["series.bookmark.1-2L.4 down"]), "series.release", "Down from the bookmark")
        // Down from the order arrow is the first chapter row, not its "…".
        XCTAssertEqual(edges["series.sort down"], "chapter.1-1L", "Down from the order arrow")
    }

    func testMapGrid() {
        args = ["-uiTesting", "-demoServers", "-demoChapterGrid", "-uiTestingOpenLink", "series:Demo Kavita:7"]
        let edges = walk("grid")
        check(edges, chapterLine: ["series.chapterLayout", "series.sort"])
        XCTAssertEqual(bare(edges["series.continue down"]), "series.chapterLayout", "Down from Continue")
        XCTAssertEqual(bare(edges["series.cover down"]), "series.chapterLayout", "Down from the cover")
    }
}
