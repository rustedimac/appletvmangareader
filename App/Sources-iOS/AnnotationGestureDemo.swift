import SwiftUI
import MangaCore

/// The annotation gesture demo (docs/ANNOTATIONS.md, John 2026-12-03):
/// one step per input (`AnnotationDemo.steps`), each animated over a drawn
/// sample page, with the reader tutorial's caption card under it (symbol,
/// "Step 2 of 8", the input, what it does). Next, Back and Skip; the last
/// step's button is Got It. With Reduce Motion the pictures hold still.
///
/// Shown the first time a profile turns Annotate on, and again from the
/// reader options' Annotations group, the layers page and Settings >
/// Controls (`AnnotationDemoRecord`).
struct AnnotationGestureDemo: View {
    let onClose: () -> Void
    @State private var index = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let steps = AnnotationDemo.steps(pad: Platform.isPad)

    var body: some View {
        let step = steps[index]
        ZStack {
            Color.black.opacity(0.55)
                .ignoresSafeArea()
                .accessibilityHidden(true)
            VStack(spacing: Space.m) {
                DemoPage(motion: step.motion, still: reduceMotion)
                    .id(step.id)
                    .accessibilityHidden(true)
                card(step)
                controls
            }
            .frame(maxWidth: 460)
            .padding(Space.l)
        }
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.25), value: index)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.annotations.demo")
        .accessibilityValue(step.id)
        .accessibilityAction(.escape) { onClose() }
    }

    /// The reader tutorial's caption card, at touch sizes.
    private func card(_ step: AnnotationDemo.Step) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: step.symbol)
                .font(.system(size: 34))
                .symbolRenderingMode(.hierarchical)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Step \(index + 1) of \(steps.count)")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                Text(step.input)
                    .font(.headline)
                Text(step.caption)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.m)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("reader.annotations.demo.step")
    }

    private var controls: some View {
        HStack(spacing: Space.s) {
            Button("Skip", action: onClose)
                .accessibilityIdentifier("reader.annotations.demo.skip")
                .opacity(index == steps.count - 1 ? 0 : 1)
            Spacer(minLength: 0)
            if index > 0 {
                Button("Back") { index -= 1 }
                    .accessibilityIdentifier("reader.annotations.demo.back")
            }
            Button(index == steps.count - 1 ? "Got It" : "Next") {
                if index == steps.count - 1 { onClose() } else { index += 1 }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("reader.annotations.demo.next")
        }
        .frame(minHeight: Size.minTarget)
    }
}

/// A drawn sample page (panel borders and a few lines, no real manga) with
/// the step's motion looping over it.
private struct DemoPage: View {
    let motion: AnnotationDemo.Motion
    let still: Bool

    /// One loop of a motion.
    private static let period: Double = 2.4

    var body: some View {
        TimelineView(.animation(paused: still)) { context in
            let t = still ? 0.7 : context.date.timeIntervalSinceReferenceDate
                .truncatingRemainder(dividingBy: Self.period) / Self.period
            Canvas { gc, size in
                paper(gc, size)
                draw(motion, t: t, in: gc, size: size)
            }
        }
        .aspectRatio(3 / 4, contentMode: .fit)
        .frame(maxHeight: 340)
        .clipShape(RoundedRectangle(cornerRadius: Radius.card))
    }

    private func paper(_ gc: GraphicsContext, _ size: CGSize) {
        gc.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white))
        let m: CGFloat = 12
        let panels = [CGRect(x: m, y: m, width: size.width - 2 * m, height: size.height * 0.38),
                      CGRect(x: m, y: size.height * 0.38 + 2 * m, width: size.width * 0.5 - 1.5 * m,
                             height: size.height * 0.62 - 3 * m),
                      CGRect(x: size.width * 0.5 + m / 2, y: size.height * 0.38 + 2 * m,
                             width: size.width * 0.5 - 1.5 * m, height: size.height * 0.62 - 3 * m)]
        for panel in panels { gc.stroke(Path(panel), with: .color(.black.opacity(0.75)), lineWidth: 2) }
        // A horizon and a hill in the first panel, so there is something to trace.
        var hill = Path()
        hill.move(to: CGPoint(x: panels[0].minX, y: panels[0].maxY - 20))
        hill.addQuadCurve(to: CGPoint(x: panels[0].maxX, y: panels[0].maxY - 30),
                          control: CGPoint(x: panels[0].midX, y: panels[0].minY + 30))
        gc.stroke(hill, with: .color(.gray.opacity(0.6)), lineWidth: 1.5)
    }

    /// The stroke a demo draws: a loose wave across the lower panels.
    private func stroke(_ size: CGSize) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: size.width * 0.15, y: size.height * 0.72))
        p.addCurve(to: CGPoint(x: size.width * 0.85, y: size.height * 0.7),
                   control1: CGPoint(x: size.width * 0.35, y: size.height * 0.55),
                   control2: CGPoint(x: size.width * 0.6, y: size.height * 0.9))
        return p
    }

    private func ink(_ gc: GraphicsContext, _ size: CGSize, upTo end: Double, opacity: Double = 1) {
        gc.stroke(stroke(size).trimmedPath(from: 0, to: end), with: .color(.red.opacity(opacity)),
                  style: StrokeStyle(lineWidth: 4, lineCap: .round))
    }

    private func touches(_ gc: GraphicsContext, count: Int, at center: CGPoint, t: Double) {
        // A press in the first half of the loop.
        let down = t < 0.5
        let r: CGFloat = down ? 16 : 22
        for i in 0..<count {
            let x = center.x + CGFloat(i) * 34 - CGFloat(count - 1) * 17
            let circle = Path(ellipseIn: CGRect(x: x - r, y: center.y - r, width: 2 * r, height: 2 * r))
            gc.fill(circle, with: .color(.blue.opacity(down ? 0.45 : 0.15)))
            gc.stroke(circle, with: .color(.blue.opacity(0.7)), lineWidth: 2)
        }
    }

    private func symbol(_ gc: GraphicsContext, _ name: String, at point: CGPoint, size: CGFloat = 30,
                        color: Color = .black) {
        let image = gc.resolve(Image(systemName: name))
        var copy = gc
        copy.addFilter(.colorMultiply(color))
        copy.draw(image, in: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
    }

    /// A small palette capsule with glyphs, `width` wide at `origin`.
    private func palette(_ gc: GraphicsContext, origin: CGPoint, glyphs: [String], highlight: Int? = nil) {
        let w = CGFloat(glyphs.count) * 30 + 16
        let rect = CGRect(x: origin.x, y: origin.y, width: w, height: 38)
        gc.fill(Capsule().path(in: rect), with: .color(.black.opacity(0.8)))
        for (i, name) in glyphs.enumerated() {
            let c = CGPoint(x: rect.minX + 23 + CGFloat(i) * 30, y: rect.midY)
            if i == highlight {
                gc.fill(Path(ellipseIn: CGRect(x: c.x - 14, y: c.y - 14, width: 28, height: 28)),
                        with: .color(.white.opacity(0.25)))
            }
            symbol(gc, name, at: c, size: 18, color: .white)
        }
    }

    private func draw(_ motion: AnnotationDemo.Motion, t: Double, in gc: GraphicsContext, size: CGSize) {
        let center = CGPoint(x: size.width / 2, y: size.height * 0.62)
        switch motion {
        case .draw:
            let end = min(1, t * 1.4)
            ink(gc, size, upTo: end)
            if let tip = stroke(size).trimmedPath(from: 0, to: max(0.001, end)).currentPoint {
                symbol(gc, Platform.isPad ? "applepencil" : "hand.point.up.left.fill",
                       at: CGPoint(x: tip.x + 12, y: tip.y - 14))
            }
        case .twoFingerTap:
            ink(gc, size, upTo: 1, opacity: t < 0.5 ? 1 : 0.15)
            touches(gc, count: 2, at: center, t: t)
        case .threeFingerTap:
            ink(gc, size, upTo: 1, opacity: t < 0.5 ? 0.15 : 1)
            touches(gc, count: 3, at: center, t: t)
        case .dragPalette:
            let y = size.height - 60
            if t < 0.65 {
                // Held first (the ring fills), then it moves with the finger.
                let hold = 0.15
                let x = 16 + (size.width - 200) * min(1, max(0, t - hold) / (0.55 - hold))
                palette(gc, origin: CGPoint(x: x, y: y), glyphs: ["pencil.tip", "highlighter", "eraser", "arrow.down.right.and.arrow.up.left"])
                let finger = CGPoint(x: x + 60, y: y + 19)
                if t < hold {
                    let ring = Path(ellipseIn: CGRect(x: finger.x - 20, y: finger.y - 20, width: 40, height: 40))
                    gc.stroke(ring.trimmedPath(from: 0, to: t / hold), with: .color(.blue), lineWidth: 3)
                }
                symbol(gc, "hand.point.up.left.fill", at: CGPoint(x: finger.x + 8, y: finger.y + 24))
            } else {
                let c = CGRect(x: size.width - 70, y: y, width: 38, height: 38)
                gc.fill(Path(ellipseIn: c), with: .color(.black.opacity(0.8)))
                symbol(gc, "pencil.tip", at: CGPoint(x: c.midX, y: c.midY), size: 18, color: .white)
            }
        case .toolSettings:
            let origin = CGPoint(x: size.width / 2 - 70, y: size.height - 60)
            palette(gc, origin: origin, glyphs: ["pencil.tip", "highlighter", "eraser", "square.3.layers.3d"],
                    highlight: 0)
            if t > 0.35 {
                let card = CGRect(x: origin.x - 10, y: origin.y - 86, width: 160, height: 76)
                gc.fill(RoundedRectangle(cornerRadius: Radius.small).path(in: card), with: .color(.black.opacity(0.85)))
                let colors: [Color] = [.black, .white, .red, .orange, .blue]
                for (i, color) in colors.enumerated() {
                    let dot = CGRect(x: card.minX + 12 + CGFloat(i) * 28, y: card.minY + 12, width: 22, height: 22)
                    gc.fill(Path(ellipseIn: dot), with: .color(color))
                    gc.stroke(Path(ellipseIn: dot), with: .color(.white.opacity(0.4)), lineWidth: 1)
                }
                let track = CGRect(x: card.minX + 12, y: card.minY + 46, width: card.width - 24, height: 20)
                gc.fill(Capsule().path(in: track), with: .color(.white.opacity(0.2)))
                gc.fill(Capsule().path(in: CGRect(x: track.minX + track.width / 3, y: track.minY + 2,
                                                  width: track.width / 3, height: track.height - 4)),
                        with: .color(.white.opacity(0.5)))
            }
            symbol(gc, "hand.point.up.left.fill", at: CGPoint(x: origin.x + 23 + 8, y: origin.y + 42))
        case .tap:
            let origin = CGPoint(x: size.width / 2 - 70, y: size.height - 60)
            palette(gc, origin: origin, glyphs: ["pencil.tip", "highlighter", "eraser", "square.3.layers.3d"], highlight: 3)
            if t > 0.35 {
                let menu = CGRect(x: origin.x + 40, y: origin.y - 110, width: 130, height: 100)
                gc.fill(RoundedRectangle(cornerRadius: Radius.small).path(in: menu), with: .color(.black.opacity(0.85)))
                for (i, name) in ["Layer 2", "Layer 1", "Layers…"].enumerated() {
                    let text = gc.resolve(Text(name).font(.caption).foregroundColor(.white))
                    gc.draw(text, at: CGPoint(x: menu.minX + 14, y: menu.minY + 18 + CGFloat(i) * 30), anchor: .leading)
                }
                symbol(gc, "checkmark", at: CGPoint(x: menu.maxX - 18, y: menu.minY + 18), size: 12, color: .white)
            }
            symbol(gc, "hand.point.up.left.fill", at: CGPoint(x: origin.x + 23 + 90 + 8, y: origin.y + 42))
        case .pencilTap:
            ink(gc, size, upTo: 1)
            let tip = CGPoint(x: size.width * 0.62, y: size.height * 0.45)
            symbol(gc, "applepencil", at: tip, size: 44)
            for pulse in [0.15, 0.4] where t > pulse && t < pulse + 0.2 {
                let r = CGFloat((t - pulse) / 0.2) * 22 + 8
                gc.stroke(Path(ellipseIn: CGRect(x: tip.x - r, y: tip.y - r, width: 2 * r, height: 2 * r)),
                          with: .color(.blue.opacity(0.8)), lineWidth: 2)
            }
        case .cornerButton:
            let hidden = t > 0.5
            ink(gc, size, upTo: 1, opacity: hidden ? 0 : 1)
            let c = CGRect(x: size.width - 52, y: size.height - 52, width: 36, height: 36)
            gc.fill(Path(ellipseIn: c), with: .color(.black.opacity(0.55)))
            symbol(gc, hidden ? "pencil.slash" : "pencil.tip.crop.circle", at: CGPoint(x: c.midX, y: c.midY),
                   size: 18, color: .white)
            if t > 0.4 && t < 0.6 { symbol(gc, "hand.point.up.left.fill", at: CGPoint(x: c.midX + 6, y: c.midY + 22)) }
        }
    }
}

/// Whether a profile has seen the demo. UI tests skip it unless they pass
/// `-annotationDemo` (which starts from a clean slate each launch).
@MainActor
enum AnnotationDemoRecord {
    private static let defaults: UserDefaults? = {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uiTesting") else { return .standard }
        guard args.contains("-annotationDemo"), let d = UserDefaults(suiteName: "uiTesting.annotationDemo") else {
            return nil
        }
        d.removePersistentDomain(forName: "uiTesting.annotationDemo")
        return d
    }()

    static func shouldShow(profile: UUID) -> Bool {
        guard let defaults else { return false }
        return !defaults.bool(forKey: AnnotationDemo.seenKey(profile: profile))
    }

    static func markShown(profile: UUID) {
        defaults?.set(true, forKey: AnnotationDemo.seenKey(profile: profile))
    }
}
