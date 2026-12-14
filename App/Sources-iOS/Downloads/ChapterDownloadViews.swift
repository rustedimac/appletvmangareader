import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import MangaCore

/// A chapter row's download state, drawn on one ring so every state lines
/// up the same (docs/DOWNLOADS.md §1): a download arrow, a dashed ring
/// while queued, the progress ring with a stop square (a spinning arc for
/// a one-file book, the still dashed ring under Reduce Motion), a check
/// when it's on the device, a red retry arrow when it failed.
struct DownloadStatusGlyph: View {
    enum Style {
        /// Series page: tapping a running download stops (deletes) it.
        case chapter
        /// Downloads screen queue: tapping pauses, and resumes a paused one.
        case queue
    }

    let state: DownloadRowState
    var style: Style = .chapter
    /// The ring's diameter: the size of the leading read mark's glyph, so
    /// both ends of the row weigh the same.
    @ScaledMetric(relativeTo: .body) private var diameter: CGFloat = 20
    @ScaledMetric(relativeTo: .body) private var line: CGFloat = 1.5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ring
            Image(panelName: symbol)
                .font(.system(size: diameter * 0.45, weight: .bold))
                .foregroundStyle(color)
        }
        .frame(width: diameter, height: diameter)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var ring: some View {
        switch state {
        case .downloading(let fraction?):
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: line)
            Circle()
                .trim(from: 0, to: max(0.02, fraction))
                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.easeOut(duration: 0.2), value: fraction)
        case .downloading(nil) where reduceMotion:
            // One file, Reduce Motion: the still queued ring.
            Circle().stroke(Color.secondary, style: StrokeStyle(lineWidth: line, dash: [2.5, 2.5]))
        case .downloading(nil):
            // One file (a book) has no pages to count: a quarter arc goes
            // round the same track, once a second.
            Circle().stroke(Color.secondary.opacity(0.3), lineWidth: line)
            TimelineView(.animation) { context in
                let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1)
                Circle()
                    .trim(from: 0, to: 0.25)
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(turn * 360 - 90))
            }
        case .queued:
            Circle().stroke(Color.secondary, style: StrokeStyle(lineWidth: line, dash: [2.5, 2.5]))
        default:
            Circle().stroke(color, lineWidth: line)
        }
    }

    private var symbol: String {
        switch state {
        case .none: return "arrow.down"
        case .queued, .downloading: return style == .queue ? "pause.fill" : "stop.fill"
        case .paused: return style == .queue ? "play.fill" : "pause.fill"
        case .failed: return "arrow.clockwise"
        case .downloaded: return "checkmark"
        }
    }

    private var color: Color {
        switch state {
        case .downloading(nil) where reduceMotion: return .secondary
        case .none, .downloading: return .accentColor
        case .failed: return AppColor.errorText
        case .queued, .paused, .downloaded: return .secondary
        }
    }
}

/// The download control at a chapter row's trailing edge. Tapping it
/// downloads, stops a queued or running download, or retries a failed
/// one. A downloaded chapter shows the check as plain art: it does
/// nothing, so it isn't a button (Delete Download is in the row's menus).
struct ChapterDownloadButton: View {
    let chapter: Chapter
    let state: DownloadRowState
    let download: () -> Void
    let delete: () -> Void
    let retry: () -> Void
    /// The touch target's width, from the row's trailing end inward
    /// (`RowCardMetrics.trailingTarget`), the row's full height; the glyph
    /// sits `RowCardMetrics.inset` in from the target's trailing edge.
    var target: CGFloat

    var body: some View {
        Group {
            if state == .downloaded {
                glyph
                    .accessibilityElement()
                    .accessibilityLabel("Downloaded")
            } else {
                Button(action: act) { glyph }
                    .buttonStyle(.plain)
                    .accessibilityLabel(label)
            }
        }
        .accessibilityValue(state.accessibilityValue)
        .accessibilityIdentifier("chapterDownload.\(chapter.id)")
    }

    private var glyph: some View {
        DownloadStatusGlyph(state: state)
            .frame(width: Size.icon, height: Size.icon)
            .padding(.trailing, RowCardMetrics.inset)
            .frame(width: target, alignment: .trailing)
            .frame(maxHeight: .infinity)
            // A plain button takes taps only on its pixels otherwise.
            .contentShape(Rectangle())
    }

    private func act() {
        switch state {
        case .none: download()
        case .failed, .paused: retry()
        case .queued, .downloading: delete()
        case .downloaded: break
        }
    }

    private var label: String {
        switch state {
        case .none: return "Download \(chapter.title)"
        case .queued, .downloading: return "Stop Downloading \(chapter.title)"
        case .failed: return "Retry Download of \(chapter.title)"
        case .paused: return "Resume Download of \(chapter.title)"
        case .downloaded: return "Downloaded"
        }
    }
}

/// The series page's round download button beside Continue, like Apple
/// Music's: a circle as tall as the button, with a download arrow, a
/// spinner while chapters come in, or a check once they're on the device
/// (John, 2026-12-04).
struct SeriesDownloadGlyph: View {
    let state: SeriesDownloadState

    var body: some View {
        ZStack {
            Circle().fill(.tint.opacity(0.16))
            switch state {
            case .downloading:
                ProgressView()
            case .downloaded:
                Image(panelName: "checkmark")
            case .ready, .idle:
                Image(panelName: "arrow.down")
            }
        }
        .font(.body.weight(.semibold))
        .foregroundStyle(.tint)
        .frame(width: Size.minTarget, height: Size.minTarget)
        .contentShape(Circle())
        .accessibilityHidden(true)
    }
}

/// The line under the Chapters header: "12 chapters downloaded · 840 MB",
/// and "Offline" while the page shows the saved copy.
struct SeriesDownloadsLine: View {
    let summary: String?
    let isOffline: Bool

    var body: some View {
        if summary != nil || isOffline {
            HStack(spacing: Space.xs) {
                if isOffline {
                    Image(panelName: "wifi.slash").imageScale(.small)
                    Text(summary.map { "Offline · \($0)" } ?? "Offline")
                } else if let summary {
                    Text(summary)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(2) // full-text: long-press menu
            .padding(.horizontal, RowCardMetrics.inset)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("series.downloads")
            .fullTextMenu(isOffline ? (summary.map { "Offline · \($0)" } ?? "Offline") : summary)
        }
    }
}

/// Swipe a chapter row left to show its Download button, or Delete once
/// it's on the device (rows sit in a scroll view, not a List, so
/// `.swipeActions` isn't there). The row slides with the finger; let go
/// past half of `revealWidth` and it stays open with the button showing,
/// short of it the row slides back. Only a tap on the button runs the
/// action: a swipe alone never downloads or deletes anything. A tap on
/// the open row, a swipe back, or `openDuration` closes it.
///
/// Vertical drags belong to the scroll view. The swipe is a UIKit pan
/// (`LeftSwipeRecognizer`) that fails as soon as a drag turns out not to
/// be a leftward swipe, so it never holds the scroll view back. A SwiftUI
/// `DragGesture` here swallowed slow vertical drags on iOS 18 and later:
/// the list only moved on about every other slow drag, while fast flicks
/// worked (John, 2026-12-01).
struct ChapterSwipeAction: ViewModifier {
    /// The full name, for VoiceOver ("Delete Download").
    let title: String
    /// The word under the icon ("Delete").
    let shortTitle: String
    let systemImage: String
    let tint: Color
    let isEnabled: Bool
    /// Set while a swipe runs and when it ends, so the row's own tap
    /// (which fires when the finger lifts) doesn't also open the chapter.
    @Binding var lastSwipe: Date
    let action: () -> Void

    @State private var offset: CGFloat = 0
    @State private var isOpen = false
    /// Counts openings, so an old close timer leaves a newer opening alone.
    @State private var opening = 0
    /// How far the open row sits to the left: the button's width.
    static let revealWidth: CGFloat = 88
    /// How long an open row waits for a tap before it closes.
    static let openDuration: Duration = .seconds(5)

    /// Whether letting go with the row `distance` to the left leaves it open.
    static func opens(at distance: CGFloat) -> Bool { distance >= revealWidth / 2 }

    func body(content: Content) -> some View {
        content
            .overlay {
                // While open, a tap anywhere on the row closes it rather
                // than opening the chapter.
                if isOpen {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { close() }
                        .accessibilityHidden(true)
                }
            }
            .offset(x: offset)
            .background(alignment: .trailing) {
                if offset < 0 {
                    Button {
                        close()
                        action()
                    } label: {
                        VStack(spacing: Space.xxs) {
                            Image(panelName: systemImage)
                                .font(.body.weight(.semibold))
                            Text(shortTitle)
                                .font(.caption2.weight(.semibold))
                                .lineLimit(1) // full-text: one word that scales to fit; VoiceOver reads the full name
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(.white)
                        .frame(width: max(0, -offset), alignment: .center)
                        .frame(maxHeight: .infinity)
                        .background(tint)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!isOpen)
                    .accessibilityLabel(title)
                    .accessibilityHidden(!isOpen)
                    .accessibilityIdentifier("chapterSwipe.action")
                }
            }
            .clipped()
            .gesture(LeftSwipeGesture(isEnabled: isEnabled, allowsRight: isOpen, changed: { dx in
                lastSwipe = Date()
                let base = isOpen ? -Self.revealWidth : 0
                offset = min(0, max(base + dx, -Self.revealWidth * 1.6))
            }, ended: { finished in
                lastSwipe = Date()
                if finished && Self.opens(at: -offset) { open() } else { close() }
            }))
            .onChange(of: isEnabled) { _, enabled in if !enabled { close() } }
            .onChange(of: title) { close() }
            .accessibilityAction(named: Text(title), action)
    }

    private func open() {
        opening += 1
        let mine = opening
        isOpen = true
        withAnimation(.spring(duration: 0.25)) { offset = -Self.revealWidth }
        Task { @MainActor in
            try? await Task.sleep(for: Self.openDuration)
            if isOpen, opening == mine { close() }
        }
    }

    private func close() {
        isOpen = false
        withAnimation(.spring(duration: 0.25)) { offset = 0 }
    }
}

/// The chapter row's swipe as a UIKit pan, so it can step aside for the
/// scroll view (`ChapterSwipeAction`). `changed` gets the horizontal
/// translation; `ended` gets true when the finger lifted, false when the
/// swipe was cancelled.
private struct LeftSwipeGesture: UIGestureRecognizerRepresentable {
    let isEnabled: Bool
    /// True while the row is open: a swipe back to the right closes it.
    let allowsRight: Bool
    let changed: (CGFloat) -> Void
    let ended: (Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> LeftSwipeRecognizer {
        LeftSwipeRecognizer()
    }

    func updateUIGestureRecognizer(_ recognizer: LeftSwipeRecognizer, context: Context) {
        recognizer.isEnabled = isEnabled
        recognizer.allowsRight = allowsRight
    }

    func handleUIGestureRecognizerAction(_ recognizer: LeftSwipeRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed: changed(recognizer.translation(in: nil).x)
        case .ended: ended(true)
        case .cancelled, .failed: ended(false)
        default: break
        }
    }
}

/// A pan that only ever recognizes a leftward, mostly horizontal swipe
/// (and, while its row is open, one to the right that closes it).
/// It decides within the first few points: a drag that goes up, down or
/// right fails at once, leaving the touch to the scroll view (and, going
/// right, to the system's swipe back).
final class LeftSwipeRecognizer: UIPanGestureRecognizer {
    /// How far the finger moves before the direction is judged.
    static let decideDistance: CGFloat = 6
    /// A swipe is horizontal when it moves this many times more across
    /// than up or down (the same rule the SwiftUI version had).
    static let horizontalRatio: CGFloat = 1.5

    /// Set while the row is open, so a swipe right can close it.
    var allowsRight = false
    private var start: CGPoint?

    /// Whether a movement of (dx, dy) from the touch-down point still could
    /// be, or is, a leftward swipe (either way across with `right`). Pure,
    /// for tests.
    static func allows(dx: CGFloat, dy: CGFloat, right: Bool = false) -> Bool {
        guard hypot(dx, dy) >= decideDistance else { return true }
        return (dx < 0 || right) && abs(dx) > abs(dy) * horizontalRatio
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if start == nil { start = touches.first?.location(in: nil) }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let start, let point = touches.first?.location(in: nil),
           !Self.allows(dx: point.x - start.x, dy: point.y - start.y, right: allowsRight) {
            state = .failed
            return
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        super.reset()
        start = nil
    }
}

/// What a chapter row on the series page needs for its download control
/// and menu items; nil where downloads don't exist.
struct ChapterDownloadContext {
    var state: DownloadRowState
    /// A guest, a text book, or the page is the offline copy: no Download.
    var canDownload: Bool
    /// False for a chapter that isn't downloaded while the page shows the
    /// saved copy: it can't open.
    var isAvailable: Bool
    var download: () -> Void
    var delete: () -> Void
    var retry: () -> Void
}

private struct ChapterDownloadKey: EnvironmentKey {
    static let defaultValue: ChapterDownloadContext? = nil
}

extension EnvironmentValues {
    var chapterDownload: ChapterDownloadContext? {
        get { self[ChapterDownloadKey.self] }
        set { self[ChapterDownloadKey.self] = newValue }
    }
}
