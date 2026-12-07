import Foundation
import QuartzCore

/// Times opening a book, from the reader appearing to its first page on
/// screen (docs/MEASURING.md). With `-turnTimingLog <path>` it appends one
/// line per open: `book-open engine=webkit ms=83.0`. `BookOpenSpeedUITests`
/// reads it and holds the open under its budget.
@MainActor
enum BookOpenTiming {
    private static var started: CFTimeInterval?

    /// The book reader appeared (or another chapter is opening).
    static func begin() {
        started = CACurrentMediaTime()
    }

    /// The first page is on screen.
    static func shown(engine: String) {
        guard let started else { return }
        self.started = nil
        let ms = (CACurrentMediaTime() - started) * 1000
        if let path = PageTurnTiming.logPath {
            PageTurnTiming.append(String(format: "book-open engine=%@ ms=%.1f\n", engine, ms), to: path)
        }
    }
}
