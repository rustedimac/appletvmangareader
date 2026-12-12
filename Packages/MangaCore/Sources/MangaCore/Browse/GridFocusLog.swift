import Foundation

/// One entry of the poster grid's focus log: focus reaching or leaving a
/// poster, or the screen missing frames while a grid is on screen. Settings >
/// Diagnostics > Grid Focus lists them, to find what a Down press in an
/// Apple TV grid waits on (John 2026-12-09: "it has to wait for the
/// initial row down animation to finish before i can click down", every
/// time, even over rows already seen; Up is quicker).
public struct GridFocusEvent: Sendable, Identifiable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Focus reached the poster at `row`, `column` of a grid `columns`
        /// wide. `firstBuiltRow` and `lastBuiltRow` are the rows the grid
        /// had built at that moment (a lazy grid builds only the rows near
        /// the screen), `sincePrevious` the seconds since the last focus
        /// move in the log, nil for the first.
        case focus(row: Int, column: Int, columns: Int, firstBuiltRow: Int, lastBuiltRow: Int,
                   sincePrevious: TimeInterval?)
        /// The screen showed no new frame for `seconds`.
        case stall(seconds: TimeInterval)
        /// Focus left the grid's posters: to another control on the page,
        /// or to nothing, as when Apple TV's quick scroll takes over and
        /// slides the page on its own (John 2026-12-09: three Up presses
        /// "sent me right back up to the top"). The next focus entry says
        /// where it came back.
        case left
    }

    public let id: Int
    /// Seconds from the start of the log to the entry.
    public let at: TimeInterval
    public let kind: Kind

    /// Which way focus went from the last focus move: "Down", "Up",
    /// "Across" or nil (the first move, or nothing to compare).
    public var direction: String? {
        guard case .focus(let row, _, _, _, _, _) = kind, let previousRow else { return nil }
        if row > previousRow { return "Down" }
        if row < previousRow { return "Up" }
        return "Across"
    }

    /// The row of the focus move before this one (filled in by the log).
    public let previousRow: Int?

    /// Rows built below the focused one when focus arrived: 0 means the
    /// row under it didn't exist yet, so a Down press had nowhere to go.
    public var rowsBuiltBelow: Int? {
        guard case .focus(let row, _, _, _, let last, _) = kind else { return nil }
        return last - row
    }
}

/// The record behind Settings > Diagnostics > Grid Focus. Kept in memory
/// only, for this run of the app; the oldest entries drop off past
/// `capacity`.
public final class GridFocusLog: @unchecked Sendable {
    public static let shared = GridFocusLog()

    /// Entries kept, newest last.
    public let capacity: Int
    /// A gap between frames at least this long is logged as a stall.
    public static let stallThreshold: TimeInterval = 0.05
    private let lock = NSLock()
    private let now: @Sendable () -> Date
    private var started: Date
    private var nextID = 0
    private var stored: [GridFocusEvent] = []
    private var lastFocus: (row: Int, at: Date)?

    public init(capacity: Int = 400, now: @escaping @Sendable () -> Date = { Date() }) {
        self.capacity = capacity
        self.now = now
        self.started = now()
    }

    /// The entries so far, oldest first.
    public var events: [GridFocusEvent] {
        lock.withLock { stored }
    }

    /// The row and column of item `index` in a grid `columns` wide.
    public static func position(of index: Int, columns: Int) -> (row: Int, column: Int) {
        let columns = max(1, columns)
        return (index / columns, index % columns)
    }

    /// Focus reached item `index`; the grid had built items
    /// `firstBuilt...lastBuilt`.
    public func recordFocus(index: Int, columns: Int, firstBuilt: Int, lastBuilt: Int) {
        let time = now()
        let (row, column) = Self.position(of: index, columns: columns)
        let firstRow = Self.position(of: firstBuilt, columns: columns).row
        let lastRow = Self.position(of: lastBuilt, columns: columns).row
        lock.withLock {
            let since = lastFocus.map { time.timeIntervalSince($0.at) }
            append(.focus(row: row, column: column, columns: max(1, columns), firstBuiltRow: firstRow,
                          lastBuiltRow: lastRow, sincePrevious: since),
                   at: time, previousRow: lastFocus?.row)
            lastFocus = (row, time)
        }
    }

    /// The screen showed no new frame for `seconds`; ignored below
    /// `stallThreshold`.
    public func recordStall(seconds: TimeInterval) {
        guard seconds >= Self.stallThreshold else { return }
        let time = now()
        lock.withLock { append(.stall(seconds: seconds), at: time, previousRow: nil) }
    }

    /// Focus left the grid's posters. The next focus move still counts
    /// from the last poster, so its direction shows how far the page went.
    public func recordLeft() {
        let time = now()
        lock.withLock { append(.left, at: time, previousRow: lastFocus?.row) }
    }

    /// Empties the log and counts time from now.
    public func clear() {
        lock.withLock {
            stored = []
            lastFocus = nil
            started = now()
        }
    }

    /// Caller holds the lock.
    private func append(_ kind: GridFocusEvent.Kind, at time: Date, previousRow: Int?) {
        stored.append(GridFocusEvent(id: nextID, at: time.timeIntervalSince(started), kind: kind,
                                     previousRow: previousRow))
        nextID += 1
        if stored.count > capacity { stored.removeFirst(stored.count - capacity) }
    }

    /// Seconds as the log shows them: "0.42 s", or "85 ms" below a second.
    public static func format(_ seconds: TimeInterval) -> String {
        seconds < 1 ? String(format: "%.0f ms", seconds * 1000) : String(format: "%.2f s", seconds)
    }
}
