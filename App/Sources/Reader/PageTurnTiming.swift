import Foundation
import QuartzCore
import MangaCore
#if canImport(os)
import os
#endif

/// Times a page turn, from the press or tap to the new spread's images being
/// set on screen (the frame that draws them follows), as the "Page turn"
/// interval under Points of Interest (docs/MEASURING.md). A turn whose pages
/// are still loading when the next turn starts ends then, marked superseded,
/// so a fast run of presses never stacks intervals.
///
/// `-turnTimingLog <path>` also appends one line per turn to that file
/// (`PageTurnSpeedUITests` reads it from the Mac).
@MainActor
final class PageTurnTiming {
    #if canImport(os)
    private var state: OSSignpostIntervalState?
    #endif
    private var waiting: Set<Int> = []
    private var pages: [Int] = []
    private var started: CFTimeInterval = 0

    /// A bare file name lands in the app's Documents folder (a device run,
    /// where the test can't name a path inside the app's container).
    static let logPath: String? = UserDefaults.standard.string(forKey: "turnTimingLog").map { path in
        path.hasPrefix("/") ? path
            : FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent(path).path
    }

    /// A turn landed on `pages` (the new spread).
    func begin(pages: [Int]) {
        end(superseded: true)
        guard !pages.isEmpty else { return }
        self.pages = pages
        waiting = Set(pages)
        started = CACurrentMediaTime()
        #if canImport(os)
        let signposter = Signposts.signposter
        state = signposter.beginInterval("Page turn", id: signposter.makeSignpostID())
        #endif
    }

    /// A page's image is set on screen (cached at once, or after loading).
    func shown(_ page: Int) {
        guard waiting.remove(page) != nil, waiting.isEmpty else { return }
        end(superseded: false)
    }

    /// Ends the open interval, if any (shown, next turn, chapter change).
    func end(superseded: Bool = true) {
        guard !pages.isEmpty else { return }
        let ms = (CACurrentMediaTime() - started) * 1000
        if let path = Self.logPath {
            let line = String(format: "pages=%@ ms=%.1f %@\n",
                              pages.map(String.init).joined(separator: ","), ms,
                              superseded ? "superseded" : "shown")
            Self.append(line, to: path)
        }
        pages = []
        waiting = []
        #if canImport(os)
        if let state {
            Signposts.signposter.endInterval("Page turn", state)
            self.state = nil
        }
        #endif
    }

    static func append(_ line: String, to path: String) {
        let data = Data(line.utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }
}
