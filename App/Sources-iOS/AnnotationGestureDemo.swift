import SwiftUI
import MangaCore

/// The annotation gesture demo (docs/ANNOTATIONS.md, John 2026-12-03):
/// one step per input (`AnnotationDemo.steps`), each animated over a drawn
/// sample page, with the reader tutorial's caption card under it (symbol,
/// "Step 2 of 8", the input, what it does). With Reduce Motion the
/// pictures hold still.
///
/// Paged like a system walkthrough (John, 2026-12-05: Skip was hard to
/// read): swipe sideways between steps, page dots under the card, swipe
/// down anywhere to close. The last step adds a Got It button so the way
/// out is visible too. VoiceOver: the dots page, Escape closes.
///
/// Shown the first time a profile turns Annotate on, and again from the
/// reader options' Annotations group, the layers page and Settings >
/// Controls (`AnnotationDemoRecord`).
struct AnnotationGestureDemo: View {
    let onClose: () -> Void
    @State private var index = 0
    /// How far a swipe down has pulled the demo.
    @State private var pull: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let steps = AnnotationDemo.steps(pad: Platform.isPad, mac: Platform.isMac)
    /// A swipe down this far (or flicked) closes the demo.
    private static let closeDistance: CGFloat = 90

    var body: some View {
        ZStack {
            Color.black.opacity(0.55 * (1 - min(1, pull / 300)))
                .ignoresSafeArea()
                .accessibilityHidden(true)
            TabView(selection: $index) {
                ForEach(Array(steps.enumerated()), id: \.element.id) { i, step in
                    page(step, at: i)
                        .tag(i)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .indexViewStyle(.page(backgroundDisplayMode: .interactive))
            .frame(maxWidth: 460)
            .offset(y: pull)
            .opacity(1 - Double(min(1, pull / 400)))
        }
        .environment(\.colorScheme, .dark)
        .simultaneousGesture(closeSwipe)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.annotations.demo")
        .accessibilityValue(steps[index].id)
        .accessibilityAction(.escape) { onClose() }
    }

    /// One step: the picture, the card, and on the last step Got It. The
    /// bottom room keeps the page dots under the card.
    private func page(_ step: AnnotationDemo.Step, at i: Int) -> some View {
        VStack(spacing: Space.m) {
            Spacer(minLength: 0)
            DemoPage(motion: step.motion, still: reduceMotion || i != index)
                .accessibilityHidden(true)
            card(step, at: i)
            if Platform.isMac, i < steps.count - 1 {
                // A click can't swipe to the next step, or down to close.
                HStack(spacing: Space.m) {
                    Button("Close", action: onClose).borderedButtonStyle()
                    Button("Next") { withAnimation(reduceMotion ? nil : .default) { index = i + 1 } }.filledButtonStyle()
                }
                .frame(minHeight: Size.minTarget)
            } else {
            Button("Got It", action: onClose)
                .filledButtonStyle()
                .frame(minHeight: Size.minTarget)
                .accessibilityIdentifier("reader.annotations.demo.close")
                .opacity(i == steps.count - 1 ? 1 : 0)
                .accessibilityHidden(i != steps.count - 1)
                .disabled(i != steps.count - 1)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l)
        .padding(.bottom, Space.xxl + Space.s)
    }

    /// Down, mostly straight down: follows the finger, closes past
    /// `closeDistance` or on a flick, springs back otherwise.
    private var closeSwipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { value in
                let t = value.translation
                guard t.height > 0, t.height > abs(t.width) * 1.5 else { return }
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) { pull = t.height }
            }
            .onEnded { value in
                let t = value.translation
                let flick = value.predictedEndTranslation.height > Self.closeDistance * 2.5
                if t.height > abs(t.width) * 1.5, t.height > Self.closeDistance || flick {
                    onClose()
                } else {
                    withAnimation(reduceMotion ? .easeOut(duration: 0.15) : .spring(duration: 0.3, bounce: 0)) {
                        pull = 0
                    }
                }
            }
    }

    /// The reader tutorial's caption card, at touch sizes.
    private func card(_ step: AnnotationDemo.Step, at i: Int) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(panelName: step.symbol)
                .font(.system(size: 34))
                .symbolRenderingMode(.hierarchical)
                .frame(width: 48)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Step \(i + 1) of \(steps.count)")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                Text(step.input)
                    .font(AppFont.ui(.headline))
                Text(step.caption)
                    .font(AppFont.ui(.callout))
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(Space.m)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(i == index ? "reader.annotations.demo.step" : "")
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
        let image = gc.resolve(Image(panelName: name))
        var copy = gc
        copy.addFilter(.colorMultiply(color))
        copy.draw(image, in: CGRect(x: point.x - size / 2, y: point.y - size / 2, width: size, height: size))
    }

    /// A small capsule of tool or bar glyphs at `origin`.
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
        case .toolSettings:
            let origin = CGPoint(x: size.width / 2 - 70, y: size.height - 60)
            palette(gc, origin: origin, glyphs: ["pencil.tip", "highlighter", "eraser", "lasso"],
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
            // The top bar's Undo, Redo and Layers, with the layer panel below.
            let origin = CGPoint(x: size.width - 122, y: 16)
            palette(gc, origin: origin, glyphs: ["arrow.uturn.backward", "arrow.uturn.forward", "square.3.layers.3d"],
                    highlight: 2)
            if t > 0.35 {
                let menu = CGRect(x: size.width - 146, y: origin.y + 46, width: 130, height: 100)
                gc.fill(RoundedRectangle(cornerRadius: Radius.small).path(in: menu), with: .color(.black.opacity(0.85)))
                for (i, name) in ["Layer 2", "Layer 1", "Layers…"].enumerated() {
                    let text = gc.resolve(Text(name).font(AppFont.ui(.caption)).foregroundColor(.white))
                    gc.draw(text, at: CGPoint(x: menu.minX + 14, y: menu.minY + 18 + CGFloat(i) * 30), anchor: .leading)
                }
                symbol(gc, "checkmark", at: CGPoint(x: menu.maxX - 18, y: menu.minY + 18), size: 12, color: .white)
            }
            symbol(gc, "hand.point.up.left.fill", at: CGPoint(x: origin.x + 23 + 60 + 8, y: origin.y + 42))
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
