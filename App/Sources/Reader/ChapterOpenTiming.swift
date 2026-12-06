import Foundation
import QuartzCore
import MangaCore
#if canImport(os)
import os
#endif

/// Times opening a chapter, from the reader appearing (the tap) or a
/// chapter change to its opening page set on screen, as the "Chapter open"
/// interval under Points of Interest, with "Page list" inside it
/// (docs/MEASURING.md). With `-turnTimingLog <path>` it also appends one line
/// per open: the page list's time, then the opening page's.
@MainActor
final class ChapterOpenTiming {
    #if canImport(os)
    private var state: OSSignpostIntervalState?
    private var listState: OSSignpostIntervalState?
    #endif
    private var started: CFTimeInterval?
    private var listed: CFTimeInterval?
    private var page: Int?
    /// Named moments inside the open, logged as ms since `begin`.
    private var marks: [(String, CFTimeInterval)] = []

    func mark(_ name: String, at time: CFTimeInterval = CACurrentMediaTime()) {
        guard started != nil else { return }
        marks.append((name, time))
    }

    var isTiming: Bool { started != nil }

    /// The reader appeared or another chapter is opening. `at` backdates the
    /// logged time to the tap (the signpost can only start now).
    func begin(at time: CFTimeInterval = CACurrentMediaTime()) {
        end(reason: "superseded")
        started = time
        #if canImport(os)
        let signposter = Signposts.signposter
        state = signposter.beginInterval("Chapter open", id: signposter.makeSignpostID())
        listState = signposter.beginInterval("Page list", id: signposter.makeSignpostID())
        #endif
    }

    /// The page list arrived; the chapter opens on `page`.
    func listed(openingOn page: Int) {
        guard started != nil, listed == nil else { return }
        listed = CACurrentMediaTime()
        self.page = page
        #if canImport(os)
        if let listState { Signposts.signposter.endInterval("Page list", listState) }
        listState = nil
        #endif
    }

    /// A page's image is set on screen.
    func shown(_ page: Int) {
        guard page == self.page else { return }
        end(reason: "shown")
    }

    func end(reason: String = "superseded") {
        guard let started else { return }
        let now = CACurrentMediaTime()
        // The init's open replaced by the tap time is not an open of its own.
        if let path = PageTurnTiming.logPath, reason == "shown" || listed != nil {
            let list = listed.map { String(format: "%.1f", ($0 - started) * 1000) } ?? "-"
            let steps = marks.map { String(format: " %@_ms=%.1f", $0.0, ($0.1 - started) * 1000) }.joined()
            let line = String(format: "open page=%@ list_ms=%@%@ ms=%.1f %@\n",
                              page.map(String.init) ?? "-", list, steps, (now - started) * 1000, reason)
            PageTurnTiming.append(line, to: path)
        }
        #if canImport(os)
        if let listState { Signposts.signposter.endInterval("Page list", listState) }
        if let state { Signposts.signposter.endInterval("Chapter open", state) }
        listState = nil
        state = nil
        #endif
        self.started = nil
        marks = []
        listed = nil
        page = nil
    }
}
