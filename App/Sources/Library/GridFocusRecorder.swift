import SwiftUI
#if os(tvOS)
import UIKit
#endif
import MangaCore
import os

/// Feeds `GridFocusLog` (Settings > Diagnostics > Grid Focus) from a poster
/// grid on Apple TV: each focus move with the rows the lazy grid had built
/// at that moment, and each gap between frames while the grid is on
/// screen. Off unless the switch on that page is on, or the app was
/// launched with `-gridFocusLog`. Each entry also goes to the system log
/// (subsystem com.rustedimac.MangaReader, category GridFocus), so a Mac can
/// follow it with `log stream` while a simulator or device runs.
enum GridFocusRecording {
    static let defaultsKey = "diagnostics.gridFocusLog"

    static var isOn: Bool {
        UITestingSeed.arguments.contains("-gridFocusLog") || UserDefaults.standard.bool(forKey: defaultsKey)
    }

    static let logger = Logger(subsystem: "com.rustedimac.MangaReader", category: "GridFocus")

    /// Records into the shared log and the system log.
    static func focus(index: Int, columns: Int, built: GridBuiltItems) {
        guard let range = built.range else { return }
        let log = GridFocusLog.shared
        log.recordFocus(index: index, columns: columns, firstBuilt: range.lowerBound, lastBuilt: range.upperBound)
        if let event = log.events.last { logger.notice("\(GridFocusLogText.line(event), privacy: .public)") }
    }

    static func left() {
        let log = GridFocusLog.shared
        log.recordLeft()
        if let event = log.events.last { logger.notice("\(GridFocusLogText.line(event), privacy: .public)") }
    }

    static func stall(seconds: TimeInterval) {
        guard seconds >= GridFocusLog.stallThreshold else { return }
        let log = GridFocusLog.shared
        log.recordStall(seconds: seconds)
        if let event = log.events.last { logger.notice("\(GridFocusLogText.line(event), privacy: .public)") }
    }
}

/// The items a lazy grid has built right now, from each cell's appear and
/// disappear. A reference, so updating it never redraws the grid.
final class GridBuiltItems {
    private var items = Set<Int>()

    func appeared(_ index: Int) { items.insert(index) }
    func disappeared(_ index: Int) { items.remove(index) }

    /// The first and last built item, nil before any.
    var range: ClosedRange<Int>? {
        guard let low = items.min(), let high = items.max() else { return nil }
        return low...high
    }
}

#if os(tvOS)
/// Watches one grid's focus and the screen's frames. Reads focus with
/// `FocusReader`, so a move updates only this view, not the grid.
struct GridFocusRecorder: View {
    var focus: FocusState<SeriesRef?>.Binding
    let series: [SeriesSummary]
    let columns: Int
    let built: GridBuiltItems

    var body: some View {
        FocusReader(focus) {
            Color.clear.onChange(of: $0) { old, ref in
                if let ref, let index = series.firstIndex(where: { $0.ref == ref }) {
                    GridFocusRecording.focus(index: index, columns: columns, built: built)
                } else if let old, series.contains(where: { $0.ref == old }) {
                    GridFocusRecording.left()
                }
            }
        }
        .background(FrameGapWatcher())
    }
}

/// Logs each gap between frames of `GridFocusLog.stallThreshold` or more
/// while it is on screen (a display link on the main thread).
private struct FrameGapWatcher: UIViewRepresentable {
    func makeUIView(context: Context) -> FrameGapView { FrameGapView() }
    func updateUIView(_ uiView: FrameGapView, context: Context) {}
}

private final class FrameGapView: UIView {
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0

    override func didMoveToWindow() {
        super.didMoveToWindow()
        link?.invalidate()
        link = nil
        last = 0
        guard window != nil else { return }
        let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        if last > 0 { GridFocusRecording.stall(seconds: link.timestamp - last) }
        last = link.timestamp
    }
}
#endif

/// The log as text: each row's line, and the whole log to read on a Mac.
enum GridFocusLogText {
    /// "+3.52 s · Down to row 4, column 2 of 6 · 0 rows built below · 420 ms after the last move"
    /// "+3.60 s · Stall · 180 ms without a frame", or
    /// "+3.70 s · Left the posters".
    static func line(_ event: GridFocusEvent) -> String {
        let time = "+" + String(format: "%.2f s", event.at)
        switch event.kind {
        case let .focus(row, column, columns, _, last, since):
            var parts = [time, "\(event.direction ?? "Focus") to row \(row + 1), column \(column + 1) of \(columns)",
                         "\(last - row) rows built below"]
            if let since { parts.append("\(GridFocusLog.format(since)) after the last move") }
            return parts.joined(separator: " · ")
        case let .stall(seconds):
            return [time, "Stall", "\(GridFocusLog.format(seconds)) without a frame"].joined(separator: " · ")
        case .left:
            return [time, "Left the posters"].joined(separator: " · ")
        }
    }

    static func make(_ events: [GridFocusEvent]) -> String {
        events.map(line).joined(separator: "\n")
    }
}
