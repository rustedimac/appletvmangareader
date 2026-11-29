import SwiftUI
#if canImport(LearnerKit)
import LearnerKit   // when built as a package; in the harness the sources are compiled into the app
#endif

@main
struct LearnerHarnessApp: App {
    @StateObject var model = Model()
    var body: some Scene {
        WindowGroup {
            RootView().environmentObject(model).task { await model.start() }
        }
        #if os(macOS)
        .defaultSize(width: 1180, height: 860)
        #endif
    }
}

enum Metrics {
    static func margin(_ width: CGFloat) -> CGFloat { width < 414 ? 16 : 20 }
    static let panelWidth: CGFloat = 400
}

struct RootView: View {
    @EnvironmentObject var model: Model
    @Environment(\.horizontalSizeClass) var hSize
    @State var sheetShown = false

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width >= 700          // iPad / Mac: side panel; iPhone: bottom sheet
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    header(margin: Metrics.margin(geo.size.width))
                    PageView(compact: !wide, sheetOpen: sheetShown && !wide).padding(.horizontal, wide ? 20 : 0)
                }
                if wide {
                    Divider()
                    LearnerPanel(margin: 20).frame(width: min(Metrics.panelWidth, geo.size.width * 0.42))
                        .background(.background.secondary)
                }
            }
            .onChange(of: model.selected?.id) { _, new in sheetShown = !wide && new != nil }
            .sheet(isPresented: Binding(get: { sheetShown && !wide }, set: { sheetShown = $0 })) {
                LearnerPanel(margin: Metrics.margin(geo.size.width))
                    .presentationDetents([.fraction(0.5), .large])
                    .presentationBackgroundInteraction(.enabled(upThrough: .fraction(0.5)))
                    .presentationDragIndicator(.visible)
                    .presentationBackground(.background)
            }
        }
    }

    func header(margin: CGFloat) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(model.pageTitle).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(model.status).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Toggle("Bubbles", isOn: $model.showBoxes).toggleStyle(.button).controlSize(.small)
            #if os(iOS)
            Toggle("Live Text", isOn: $model.liveText).toggleStyle(.button).controlSize(.small)
            #endif
        }
        .padding(.horizontal, margin).padding(.vertical, 8)
        .background(.background)
        .zIndex(1)
    }
}

struct PageView: View {
    @EnvironmentObject var model: Model
    var compact = false
    var sheetOpen = false
    var body: some View {
        GeometryReader { geo in
            if let cg = model.image {
                let size = fit(CGSize(width: cg.width, height: cg.height), in: geo.size)
                // iPhone: the page sits at the top; with the sheet open it slides up so the tapped bubble stays visible
                let visible = sheetOpen ? geo.size.height * 0.44 : geo.size.height
                let bubbleBottom = (model.selected?.box.maxY ?? 0) * size.height + 16
                let lift = compact && sheetOpen ? max(0, bubbleBottom - visible) : 0
                let y0 = compact ? size.height / 2 - lift : geo.size.height / 2
                ZStack(alignment: .topLeading) {
                    #if os(iOS)
                    if model.liveText {
                        LiveTextImage(image: cg).frame(width: size.width, height: size.height)
                    } else { pageImage(cg, size) }
                    #else
                    pageImage(cg, size)
                    #endif
                    if !model.liveText { overlay(size) }
                }
                .frame(width: size.width, height: size.height)
                .position(x: geo.size.width / 2, y: y0)
                .animation(.easeInOut(duration: 0.25), value: lift)
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    func pageImage(_ cg: CGImage, _ size: CGSize) -> some View {
        Image(decorative: cg, scale: 1).resizable().interpolation(.high).frame(width: size.width, height: size.height)
            .contentShape(Rectangle())
            .onTapGesture { p in model.tap(CGPoint(x: p.x / size.width, y: p.y / size.height)) }
    }

    func overlay(_ size: CGSize) -> some View {
        ZStack(alignment: .topLeading) {
            if model.showBoxes {
                ForEach(model.bubbles) { b in
                    let sel = b.id == model.selected?.id
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(sel ? Color.accentColor : Color.accentColor.opacity(0.35), lineWidth: sel ? 2.5 : 1)
                        .background(RoundedRectangle(cornerRadius: 6).fill(sel ? Color.accentColor.opacity(0.14) : .clear))
                        .frame(width: b.box.width * size.width + 8, height: b.box.height * size.height + 8)
                        .offset(x: b.box.minX * size.width - 4, y: b.box.minY * size.height - 4)
                        .allowsHitTesting(false)
                }
            }
            // the tapped word, character boxes
            if let b = model.selected, let i = model.tokenIndex, model.tokens.indices.contains(i) {
                let chars = b.chars
                ForEach(Array(model.tokens[i].range), id: \.self) { ci in
                    if chars.indices.contains(ci), !chars[ci].box.isNull {
                        Rectangle().fill(Color.yellow.opacity(0.4))
                            .frame(width: chars[ci].box.width * size.width, height: chars[ci].box.height * size.height)
                            .offset(x: chars[ci].box.minX * size.width, y: chars[ci].box.minY * size.height)
                            .allowsHitTesting(false)
                    }
                }
            }
        }
    }

    func fit(_ s: CGSize, in box: CGSize) -> CGSize {
        let k = min(box.width / s.width, box.height / s.height)
        return CGSize(width: s.width * k, height: s.height * k)
    }
}

// MARK: - Panel

struct LearnerPanel: View {
    @EnvironmentObject var model: Model
    let margin: CGFloat
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if model.selected == nil {
                    Text("Tap a speech bubble").font(.title3.weight(.semibold))
                    Text("The text is read on the device. Tap a word in the bubble to look it up.").foregroundStyle(.secondary)
                } else {
                    section("Reading") { RubyStrip(spans: model.ruby) }
                    HStack(spacing: 10) {
                        Button { Task { await model.translate() } } label: { Label("Translate sentence", systemImage: "translate") }
                        Button { model.speak(model.selected?.text ?? "") } label: { Label("Speak", systemImage: "speaker.wave.2") }
                    }
                    .buttonStyle(.bordered).controlSize(.small)
                    if model.translating { ProgressView().controlSize(.small) }
                    if let t = model.translation {
                        Text(t).font(.callout).padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(RoundedRectangle(cornerRadius: 10).fill(.fill.tertiary))
                    }
                    section("Words") {
                        FlowLayout(spacing: 6) {
                            ForEach(Array(model.tokens.enumerated()), id: \.offset) { i, t in
                                if t.match != nil {
                                    Button(t.surface) { model.select(i) }
                                        .buttonStyle(.plain).font(.body)
                                        .padding(.horizontal, 10).padding(.vertical, 6)
                                        .background(Capsule().fill(i == model.tokenIndex ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12)))
                                }
                            }
                        }
                    }
                    if let c = model.card { EntryCardView(card: c) }
                    if !model.saved.isEmpty {
                        section("Saved words (\(model.saved.count))") {
                            ForEach(model.saved) { w in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("\(w.word)  \(w.reading)").font(.callout.weight(.medium))
                                    Text(w.meaning).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    Text("\(w.seriesTitle) · p.\(w.page)").font(.caption2).foregroundStyle(.tertiary)
                                }
                            }
                            if let u = model.lastAnkiURL {
                                Text("Anki link ready (\(u.absoluteString.utf8.count) bytes)").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, margin).padding(.vertical, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    func section<V: View>(_ title: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title.uppercased()).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            content()
        }
    }
}

struct EntryCardView: View {
    @EnvironmentObject var model: Model
    let card: EntryCard
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(card.word).font(.system(size: 30, weight: .semibold))
                VStack(alignment: .leading, spacing: 2) {
                    Text(card.reading).font(.title3)
                    if let p = card.pitch.first { PitchView(reading: card.reading, notation: p) }
                }
                Spacer(minLength: 0)
            }
            HStack(spacing: 6) {
                if card.isCommon { tag("common", .green) }
                if let j = card.jlpt { tag("JLPT N\(j)", .blue) }
                ForEach(card.senses.first?.pos.prefix(2) ?? [], id: \.self) { tag($0, .gray) }
            }
            if !card.inflection.isEmpty {
                Text("\(card.surface) = \(card.word) + " + card.inflection.joined(separator: " → "))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(card.senses.prefix(4).enumerated()), id: \.offset) { i, s in
                    Text("\(i + 1). " + s.glosses.joined(separator: "; ")).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
            if !card.kanji.isEmpty {
                Divider()
                ForEach(card.kanji, id: \.literal) { k in
                    HStack(alignment: .top, spacing: 10) {
                        Text(k.literal).font(.title2).frame(width: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(k.meanings.prefix(4).joined(separator: ", ")).font(.footnote)
                            Text(([k.on.prefix(3).joined(separator: "・"), k.kun.prefix(3).joined(separator: "・")].filter { !$0.isEmpty }).joined(separator: "  /  "))
                                .font(.caption).foregroundStyle(.secondary)
                            Text([k.strokes.map { "\($0) strokes" }, k.grade.map { "grade \($0)" }].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                }
            }
            HStack(spacing: 10) {
                Button { model.speak(card.word) } label: { Label("Speak", systemImage: "speaker.wave.2") }
                Button { model.saveWord() } label: { Label("Save word", systemImage: "bookmark") }
            }
            .buttonStyle(.borderedProminent).controlSize(.small)
        }
        .padding(14).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(.background).shadow(color: .black.opacity(0.08), radius: 6, y: 2))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.quaternary))
    }

    func tag(_ s: String, _ c: Color) -> some View {
        Text(s).font(.caption2.weight(.medium)).padding(.horizontal, 7).padding(.vertical, 3)
            .background(Capsule().fill(c.opacity(0.18))).foregroundStyle(c == .gray ? Color.secondary : c)
    }
}

/// Pitch accent: mora row with a high/low line above (Tokyo accent, from the downstep position).
struct PitchView: View {
    let reading: String
    let notation: String
    var body: some View {
        let morae = Kana.morae(reading)
        let accent: Int = notation.hasSuffix("￣") ? 0 : (notation.firstIndex(of: "＼").map { Kana.morae(String(notation[..<$0])).count } ?? 0)
        let pattern = Pitch.pattern(moraCount: morae.count, accent: accent)
        HStack(spacing: 0) {
            ForEach(Array(morae.enumerated()), id: \.offset) { i, m in
                Text(m).font(.caption).frame(minWidth: 14)
                    .padding(.top, 5)
                    .overlay(alignment: .top) {
                        Rectangle().fill(Color.orange).frame(height: 1.5).offset(y: pattern[i] ? 0 : 3)
                    }
                    .overlay(alignment: .topTrailing) {
                        if i + 1 < pattern.count, pattern[i] != pattern[i + 1] { Rectangle().fill(Color.orange).frame(width: 1.5, height: 4.5) }
                        else if accent == morae.count, i == morae.count - 1 { Rectangle().fill(Color.orange).frame(width: 1.5, height: 4.5) }
                    }
            }
            Text(accent == 0 ? " 平板 0" : " ↓\(accent)").font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// "Reading strip": the bubble text laid out horizontally with furigana above the kanji.
struct RubyStrip: View {
    let spans: [RubySpan]
    var body: some View {
        FlowLayout(spacing: 0, lineSpacing: 2) {
            ForEach(Array(spans.enumerated()), id: \.offset) { _, s in
                VStack(spacing: 0) {
                    Text(s.ruby ?? " ").font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                    Text(s.text).font(.system(size: 20)).lineLimit(1).fixedSize()
                }
            }
        }
    }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    var lineSpacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(proposal.width ?? .infinity, subviews)
        return CGSize(width: proposal.width ?? rows.map(\.width).max() ?? 0, height: rows.last.map { $0.y + $0.height } ?? 0)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for row in arrange(bounds.width, subviews) {
            for (i, x) in row.items { subviews[i].place(at: CGPoint(x: bounds.minX + x, y: bounds.minY + row.y), proposal: .unspecified) }
        }
    }
    struct Row { var items: [(Int, CGFloat)] = []; var y: CGFloat = 0; var height: CGFloat = 0; var width: CGFloat = 0 }
    func arrange(_ maxWidth: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        var x: CGFloat = 0
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            if x + s.width > maxWidth, !rows[rows.count - 1].items.isEmpty {
                let last = rows[rows.count - 1]
                rows.append(Row(y: last.y + last.height + lineSpacing)); x = 0
            }
            rows[rows.count - 1].items.append((i, x))
            rows[rows.count - 1].height = max(rows[rows.count - 1].height, s.height)
            x += s.width + spacing
            rows[rows.count - 1].width = x - spacing
        }
        return rows
    }
}

#if os(iOS)
import VisionKit

/// Live Text (ImageAnalysisInteraction) on the page, for comparison with the bubble route.
struct LiveTextImage: UIViewRepresentable {
    let image: CGImage
    func makeUIView(context: Context) -> UIImageView {
        let v = UIImageView(image: UIImage(cgImage: image))
        v.contentMode = .scaleAspectFit; v.isUserInteractionEnabled = true
        let interaction = ImageAnalysisInteraction()
        interaction.preferredInteractionTypes = .textSelection
        v.addInteraction(interaction)
        Task { @MainActor in
            var cfg = ImageAnalyzer.Configuration([.text]); cfg.locales = ["ja-JP"]
            if let analysis = try? await ImageAnalyzer().analyze(UIImage(cgImage: image), configuration: cfg) {
                interaction.analysis = analysis
                interaction.selectableItemsHighlighted = true
            }
        }
        return v
    }
    func updateUIView(_ uiView: UIImageView, context: Context) {}
}
#endif
