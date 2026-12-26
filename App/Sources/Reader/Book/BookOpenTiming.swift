import Foundation
import QuartzCore

/// Times opening a book, from the reader appearing to its first page on
/// screen (docs/MEASURING.md). With `-turnTimingLog <path>` it appends one
/// line per open: `book-open engine=webkit manifest_ms=4.1 … ms=83.0`, with
/// the steps on the way (`manifest`, `document`, `loaded`, `measured`;
/// TextKit pages: `text`, when only laying it out is left).
/// `BookOpenSpeedUITests` reads it and holds the open under its budget.
@MainActor
enum BookOpenTiming {
    private static var started: CFTimeInterval?
    private static var marks: [(String, CFTimeInterval)] = []

    /// The book reader appeared (or another chapter is opening).
    static func begin() {
        started = CACurrentMediaTime()
        marks = []
    }

    /// A step on the way to the first page; only the first of each counts.
    static func mark(_ name: String) {
        guard started != nil, !marks.contains(where: { $0.0 == name }) else { return }
        marks.append((name, CACurrentMediaTime()))
    }

    /// The first page is on screen.
    static func shown(engine: String) {
        guard let started else { return }
        self.started = nil
        let now = CACurrentMediaTime()
        let steps = marks.map { String(format: " %@_ms=%.1f", $0.0, ($0.1 - started) * 1000) }.joined()
        marks = []
        if let path = PageTurnTiming.logPath {
            PageTurnTiming.append(String(format: "book-open engine=%@%@ ms=%.1f\n", engine, steps, (now - started) * 1000),
                                  to: path)
        }
    }
}
