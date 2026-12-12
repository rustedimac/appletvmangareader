import SwiftUI
import MangaCore
#if os(iOS)
import UIKit
#endif

/// The 。 ring that marks a finished chapter or series, with its motion
/// (MangaCore `CompletionMotion`; docs/DESIGN_GUIDE.md "Chapter finished").
/// It plays once each time `isActive` turns true: the arc draws, lands with
/// a swell and one soft haptic (iPhone), and dots (a chapter) or eight ticks
/// (a series) fly off. It is pure decoration: nothing waits for it, and if
/// the view goes away mid-motion the motion and its haptic are cut.
/// Reduce Motion: the whole ring from the start, still; the haptic stays.
///
/// The ring keeps the logo's proportions at any size (the line is 14/72 of
/// the width), and the dots and ticks scale with it. Flat orange, no glow.
struct CompletionRing: View {
    var kind: CompletionMotion.Kind = .chapter
    /// Outer width of the ring; 40 pt on iPhone and iPad.
    var diameter: CGFloat = 40
    /// The motion plays when this turns true (the card came on screen),
    /// and stops when it turns false.
    var isActive = true
    /// Reading progress orange, always on a dark ground here.
    var color: Color = CompletionRing.orange

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var startedAt: Date?
    @State private var dots: [CompletionMotion.Dot] = []
    @State private var finished = false
    @State private var landed = false

    /// Brand orange #FEA765: reading progress, on the dark card only.
    static let orange = Color(red: 254 / 255, green: 167 / 255, blue: 101 / 255) // color-ok: AppColor.progress (#FEA765) once the Colours PR lands

    var body: some View {
        TimelineView(.animation(paused: startedAt == nil || finished)) { context in
            let time = elapsed(at: context.date)
            Color.clear
                .frame(width: diameter, height: diameter)
                // The dots and ticks fly past the ring's frame.
                .overlay {
                    Canvas { canvas, size in draw(in: &canvas, size: size, time: time) }
                        .frame(width: diameter * 1.8, height: diameter * 1.8)
                }
                .onChange(of: time >= CompletionMotion.landing) { _, didLand in
                    if didLand { land() }
                }
        }
        .accessibilityHidden(true)
        .onChange(of: isActive, initial: true) { _, active in
            if active { play() } else { stop() }
        }
        .onDisappear { stop() }
    }

    /// Seconds into the motion; the end state when it isn't playing.
    private func elapsed(at date: Date) -> Double {
        // Reduce Motion draws the still ring whatever the time; the clock
        // still runs while playing, so the haptic lands at 700 ms.
        guard let startedAt else { return reduceMotion ? CompletionMotion.total : 0 }
        return finished ? CompletionMotion.total : max(0, date.timeIntervalSince(startedAt))
    }

    private func play() {
        guard startedAt == nil else { return }
        if kind == .chapter {
            if let seed = Self.testSeed {
                var generator = SeededGenerator(seed: seed)
                dots = CompletionMotion.dots(using: &generator)
            } else {
                var generator = SystemRandomNumberGenerator()
                dots = CompletionMotion.dots(using: &generator)
            }
        }
        landed = false
        finished = false
        startedAt = Date()
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(CompletionMotion.total))
            if startedAt != nil { finished = true }
        }
    }

    private func stop() {
        startedAt = nil
        finished = false
    }

    /// The ring closes: one soft tap, once per play.
    private func land() {
        guard startedAt != nil, !landed else { return }
        landed = true
        #if os(iOS)
        if UIDevice.current.userInterfaceIdiom == .phone {
            UIImpactFeedbackGenerator(style: .soft).impactOccurred()
        }
        #endif
    }

    private func draw(in canvas: inout GraphicsContext, size: CGSize, time: Double) {
        let unit = diameter / CompletionMotion.diameter
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let still = reduceMotion
        let fraction = still ? 1 : CompletionMotion.drawn(at: time)
        guard fraction > 0 else { return }
        let scale = still ? 1 : CompletionMotion.scale(at: time)
        // The whole ring scales in the swell, line included, so the ratio holds.
        let radius = CompletionMotion.ringRadius * unit * scale
        var arc = Path()
        if fraction >= 1 {
            arc.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
        } else {
            // From 12 o'clock, clockwise on screen.
            arc.addArc(center: center, radius: radius, startAngle: .degrees(-90),
                       endAngle: .degrees(-90 + 360 * fraction), clockwise: false)
        }
        canvas.stroke(arc, with: .color(color),
                      style: StrokeStyle(lineWidth: CompletionMotion.lineWidth * unit * scale, lineCap: .butt))
        guard !still else { return }
        switch kind {
        case .chapter:
            for dot in dots {
                guard let state = dot.state(at: time), state.opacity > 0 else { continue }
                let r = dot.radius * unit
                let point = CGPoint(x: center.x + cos(dot.angle) * state.distance * unit,
                                    y: center.y + sin(dot.angle) * state.distance * unit)
                canvas.fill(Path(ellipseIn: CGRect(x: point.x - r, y: point.y - r, width: r * 2, height: r * 2)),
                            with: .color(color.opacity(state.opacity)))
            }
        case .series:
            guard let ticks = CompletionMotion.ticks(at: time) else { return }
            var lines = Path()
            for index in 0..<CompletionMotion.tickCount {
                let angle = CompletionMotion.tickAngle(index)
                lines.move(to: CGPoint(x: center.x + cos(angle) * ticks.inner * unit,
                                       y: center.y + sin(angle) * ticks.inner * unit))
                lines.addLine(to: CGPoint(x: center.x + cos(angle) * ticks.outer * unit,
                                          y: center.y + sin(angle) * ticks.outer * unit))
            }
            canvas.stroke(lines, with: .color(color.opacity(ticks.opacity)),
                          style: StrokeStyle(lineWidth: CompletionMotion.tickWidth * unit, lineCap: .butt))
        }
    }

    /// `-completionSeed <n>`: the same dots every time (UI tests, screenshots).
    static let testSeed: UInt64? = {
        let args = ProcessInfo.processInfo.arguments
        guard let i = args.firstIndex(of: "-completionSeed"), i + 1 < args.count else { return nil }
        return UInt64(args[i + 1])
    }()
}
