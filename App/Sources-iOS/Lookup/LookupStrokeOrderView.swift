import SwiftUI
import MangaCore

/// The kanji page's stroke order (docs/LOOKUP.md, "Kanji page"): KanjiVG's
/// strokes drawn one after another, each numbered where it starts, with a
/// replay button. The stroke being drawn is in the accent colour; the whole
/// character waits underneath in a faint grey so the eye knows where it's
/// going. Reduce Motion shows the finished, numbered drawing at once.
///
/// The drawing runs on a clock (when it started, how long a stroke takes),
/// like `CompletionRing`, not on an implicit animation of a progress value
/// (John, 2026-12-14: it didn't draw, even after Replay). Replay reset the
/// value to 0 and animated it back to the stroke count in the same update,
/// so SwiftUI saw no change and nothing moved; a clock restarts every time.
struct LookupStrokeOrderView: View {
    let strokes: [String]
    let text: LookupText
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// When the drawing (re)started; nil before the page first shows it.
    @State private var startedAt: Date?
    /// The whole character is drawn, so the clock can stop.
    @State private var finished = false
    /// Grows with text size, like the large character above it.
    @ScaledMetric(relativeTo: .largeTitle) private var side: CGFloat = 160
    /// The strokes' paths, parsed once rather than on every frame.
    private let segments: [[StrokePath.Segment]]

    init(strokes: [String], text: LookupText) {
        self.strokes = strokes
        self.text = text
        segments = strokes.map(StrokePath.parse)
    }

    /// One stroke's drawing time, in seconds. UI tests can slow it down
    /// with `-lookupStrokeTime <seconds>` to watch it from outside.
    static let strokeTime: Double = {
        if UITestingSeed.isUITesting, let value = UITestingSeed.value(after: "-lookupStrokeTime").flatMap({ Double($0) }), value > 0 {
            return value
        }
        return 0.45
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .bottom, spacing: Space.m) {
                TimelineView(.animation(paused: startedAt == nil || finished || reduceMotion)) { context in
                    let drawn = progress(at: context.date)
                    drawing(progress: drawn)
                        .frame(width: side, height: side)
                        .accessibilityElement()
                        .accessibilityLabel(text(.kanjiStrokeOrder))
                        .accessibilityValue("\(strokes.count)")
                        .accessibilityIdentifier("lookup.kanjiDetail.strokes")
                        // Beside the drawing's element, so a test can read it.
                        .overlay(alignment: .topLeading) {
                            if UITestingSeed.isUITesting { probe(drawn) }
                        }
                }
                Spacer(minLength: 0)
                Button {
                    play()
                } label: {
                    Label(text(.replay), panelImage: "arrow.counterclockwise")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityIdentifier("lookup.kanjiDetail.replay")
            }
            // KanjiVG's licence asks for its credit where the drawings show.
            Text(verbatim: "KanjiVG © Ulrich Apel, CC BY-SA 3.0")
                .font(AppFont.ui(.caption2))
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .onAppear {
            if startedAt == nil { play() }
        }
        // Stops the clock once the last stroke is in. A new start (Replay)
        // cancels the wait for the old one.
        .task(id: startedAt) {
            guard startedAt != nil, !finished else { return }
            try? await Task.sleep(for: .seconds(Self.strokeTime * Double(segments.count)))
            guard !Task.isCancelled else { return }
            finished = true
        }
    }

    /// Strokes drawn at `date`: 2.5 is two whole strokes and half of the third.
    private func progress(at date: Date) -> Double {
        let total = Double(segments.count)
        if reduceMotion || finished { return total }
        guard let startedAt else { return 0 }
        return min(total, max(0, date.timeIntervalSince(startedAt) / Self.strokeTime))
    }

    private func drawing(progress: Double) -> some View {
        let lineWidth = side * 3.2 / LookupStrokeSchema.gridSize
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        return ZStack(alignment: .topLeading) {
            // The square the character sits in, with KanjiVG's centre lines.
            RoundedRectangle(cornerRadius: Radius.inner)
                .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            GuideLines()
                .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            StrokesShape(segments: segments, progress: Double(segments.count), mode: .done)
                .stroke(Color.secondary.opacity(0.22), style: style)
            StrokesShape(segments: segments, progress: progress, mode: .done)
                .stroke(Color.primary, style: style)
            StrokesShape(segments: segments, progress: progress, mode: .current)
                .stroke(Color.accentColor, style: style)
            numbers(progress: progress)
        }
    }

    /// Each started stroke's number, just above and to the left of its start.
    private func numbers(progress: Double) -> some View {
        let scale = side / LookupStrokeSchema.gridSize
        return ZStack(alignment: .topLeading) {
            ForEach(Array(segments.enumerated()), id: \.offset) { index, stroke in
                if case .move(let start) = stroke.first, Double(index) < progress {
                    Text("\(index + 1)")
                        .font(AppFont.numbers(.caption2))
                        .foregroundStyle(.secondary)
                        .position(x: max(6, start.x * scale - 6), y: max(6, start.y * scale - 6))
                }
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    /// UI tests only: how many strokes are in so far, as "drawn/total".
    private func probe(_ progress: Double) -> some View {
        Text(verbatim: "\(Int(progress))/\(segments.count)")
            .font(AppFont.ui(.caption2))
            .opacity(0.02)
            .allowsHitTesting(false)
            .accessibilityIdentifier("lookup.kanjiDetail.strokesDrawn")
    }

    private func play() {
        finished = false
        startedAt = Date()
    }
}

/// The dashed centre lines of the writing square.
private struct GuideLines: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY)); path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        path.move(to: CGPoint(x: rect.minX, y: rect.midY)); path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}

/// The strokes up to `progress`: the whole ones (`.done`), or only the part
/// of the one being drawn (`.current`). The view's clock sets the progress
/// on every frame, so the shape itself isn't animatable.
private struct StrokesShape: Shape {
    enum Mode { case done, current }
    let segments: [[StrokePath.Segment]]
    let progress: Double
    let mode: Mode

    func path(in rect: CGRect) -> Path {
        let scale = min(rect.width, rect.height) / LookupStrokeSchema.gridSize
        let whole = min(Int(progress), segments.count)
        var path = Path()
        switch mode {
        case .done:
            for stroke in segments.prefix(whole) { path.addPath(Self.path(stroke, scale: scale)) }
        case .current:
            guard whole < segments.count else { break }
            let fraction = progress - Double(whole)
            if fraction > 0 { path.addPath(Self.path(segments[whole], scale: scale).trimmedPath(from: 0, to: fraction)) }
        }
        return path
    }

    private static func path(_ stroke: [StrokePath.Segment], scale: CGFloat) -> Path {
        func point(_ p: StrokePath.Point) -> CGPoint { CGPoint(x: p.x * scale, y: p.y * scale) }
        var path = Path()
        for segment in stroke {
            switch segment {
            case .move(let p): path.move(to: point(p))
            case .line(let p): path.addLine(to: point(p))
            case .curve(let c1, let c2, let p): path.addCurve(to: point(p), control1: point(c1), control2: point(c2))
            case .close: path.closeSubpath()
            }
        }
        return path
    }
}
