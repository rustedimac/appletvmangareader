import SwiftUI
import MangaCore

/// The kanji page's stroke order (docs/LOOKUP.md, "Kanji page"): KanjiVG's
/// strokes drawn one after another, each numbered where it starts, with a
/// replay button. The stroke being drawn is in the accent colour; the whole
/// character waits underneath in a faint grey so the eye knows where it's
/// going. Reduce Motion shows the finished, numbered drawing at once.
struct LookupStrokeOrderView: View {
    let strokes: [String]
    let text: LookupText
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// Strokes drawn so far: 2.5 is two whole strokes and half of the third.
    @State private var progress: Double = 0
    /// Grows with text size, like the large character above it.
    @ScaledMetric(relativeTo: .largeTitle) private var side: CGFloat = 160

    /// One stroke's drawing time, in seconds.
    private static let strokeTime = 0.45

    private var segments: [[StrokePath.Segment]] { strokes.map(StrokePath.parse) }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .bottom, spacing: Space.m) {
                drawing
                    .frame(width: side, height: side)
                    .accessibilityElement()
                    .accessibilityLabel(text(.kanjiStrokeOrder))
                    .accessibilityValue("\(strokes.count)")
                    .accessibilityIdentifier("lookup.kanjiDetail.strokes")
                Spacer(minLength: 0)
                Button {
                    play()
                } label: {
                    Label(text(.replay), systemImage: "arrow.counterclockwise")
                        .labelStyle(.iconOnly)
                }
                .buttonStyle(.bordered)
                .buttonBorderShape(.circle)
                .controlSize(.large)
                .accessibilityIdentifier("lookup.kanjiDetail.replay")
            }
            // KanjiVG's licence asks for its credit where the drawings show.
            Text(verbatim: "KanjiVG © Ulrich Apel, CC BY-SA 3.0")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, Space.xs)
        .onAppear(perform: play)
    }

    private var drawing: some View {
        let parsed = segments
        let lineWidth = side * 3.2 / LookupStrokeSchema.gridSize
        let style = StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round)
        return ZStack(alignment: .topLeading) {
            // The square the character sits in, with KanjiVG's centre lines.
            RoundedRectangle(cornerRadius: Radius.card)
                .strokeBorder(Color.secondary.opacity(0.35), lineWidth: 1)
            GuideLines()
                .stroke(Color.secondary.opacity(0.25), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            StrokesShape(segments: parsed, progress: Double(parsed.count), mode: .done)
                .stroke(Color.secondary.opacity(0.22), style: style)
            StrokesShape(segments: parsed, progress: progress, mode: .done)
                .stroke(Color.primary, style: style)
            StrokesShape(segments: parsed, progress: progress, mode: .current)
                .stroke(Color.accentColor, style: style)
            numbers(parsed)
        }
    }

    /// Each started stroke's number, just above and to the left of its start.
    private func numbers(_ parsed: [[StrokePath.Segment]]) -> some View {
        let scale = side / LookupStrokeSchema.gridSize
        return ZStack(alignment: .topLeading) {
            ForEach(Array(parsed.enumerated()), id: \.offset) { index, stroke in
                if case .move(let start) = stroke.first, Double(index) < progress {
                    Text("\(index + 1)")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .position(x: max(6, start.x * scale - 6), y: max(6, start.y * scale - 6))
                }
            }
        }
        .frame(width: side, height: side, alignment: .topLeading)
        .accessibilityHidden(true)
    }

    private func play() {
        let total = Double(strokes.count)
        if reduceMotion { progress = total; return }
        progress = 0
        withAnimation(.linear(duration: Self.strokeTime * total)) { progress = total }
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
/// of the one being drawn (`.current`). Animatable, so a change of progress
/// draws the strokes in.
private struct StrokesShape: Shape {
    enum Mode { case done, current }
    let segments: [[StrokePath.Segment]]
    var progress: Double
    let mode: Mode

    var animatableData: Double {
        get { progress }
        set { progress = newValue }
    }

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
