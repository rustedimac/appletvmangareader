import SwiftUI
import MangaCore

/// Tap Zones, pushed from its summary row in Default Reader Settings and in
/// the reader options (this series). One diagram, shaped like the screen,
/// stays in view and redraws as each choice changes; every change is saved
/// at once (John, 2026-12-21). The diagram draws MangaCore's `TapZoneGrid`,
/// the same grid the reader's taps and its overlay use.
///
/// iPhone and the reader's popover: the diagram pinned on top, the choices
/// scrolling under it. iPad Settings: the diagram in a column on the
/// leading side. Preview as shows the zones for a left-to-right book, a
/// right-to-left one (mirrored) or the vertical reader; it saves nothing.
/// Invert sits below Layout and goes for Disabled, so nothing above a
/// choice moves when it changes.
struct TapZonesPage: View {
    @Binding var zones: TapZones
    @Binding var invert: TapZoneInvert
    /// The reading mode a saved "Default" layout resolves for.
    let mode: ReadingMode
    /// This series' defaults, for its "follows the default" line and Use
    /// Default. Nil in Default Reader Settings and the tutorial.
    let defaults: ReaderSettings?
    /// In the reader's options: always stacked, on the options' background.
    let inReader: Bool
    @State private var preview: Preview
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(zones: Binding<TapZones>, invert: Binding<TapZoneInvert>, mode: ReadingMode, direction: ReadingDirection,
         defaults: ReaderSettings? = nil, inReader: Bool = false) {
        _zones = zones
        _invert = invert
        self.mode = mode
        self.defaults = defaults
        self.inReader = inReader
        _preview = State(initialValue: Preview(mode: mode, direction: direction))
    }

    enum Preview: String, CaseIterable {
        case leftToRight, rightToLeft, vertical

        init(mode: ReadingMode, direction: ReadingDirection) {
            self = mode == .webtoon ? .vertical : direction == .rightToLeft ? .rightToLeft : .leftToRight
        }

        var title: String {
            switch self {
            case .leftToRight: return "Left to Right"
            case .rightToLeft: return "Right to Left"
            case .vertical: return "Vertical"
            }
        }

        /// One short line, so nothing under it moves (John, 2026-12-21).
        var note: String {
            switch self {
            case .leftToRight: return "Left-to-right book. Preview only."
            case .rightToLeft: return "Right-to-left: zones mirror. Preview only."
            case .vertical: return "Vertical: never mirrored. Preview only."
            }
        }

        func grid(_ zones: TapZones, invert: TapZoneInvert) -> TapZoneGrid {
            TapZoneGrid(zones: zones, mode: self == .vertical ? .webtoon : .paged,
                        direction: self == .rightToLeft ? .rightToLeft : .leftToRight, invert: invert)
        }
    }

    private var layout: TapZones { zones.resolved(for: mode) }
    private var shownInvert: TapZoneInvert { layout.limiting(invert) }

    var body: some View {
        GeometryReader { geo in
            // iPad Settings, and a sideways iPhone, where a stacked diagram
            // would be tiny.
            if !inReader, sizeClass == .regular || heightClass == .compact {
                HStack(alignment: .top, spacing: Space.xxl) {
                    previewPane(height: min(geo.size.height * 0.62, 560), width: geo.size.width * 0.4)
                        .frame(width: geo.size.width * 0.4)
                    ScrollView { controls.padding(.bottom, Space.l) }
                }
                .padding(.top, Space.l)
                .screenMargins()
            } else {
                // The reader's iPhone sheet at half height, or a sideways
                // iPhone or iPad mini: Preview as goes beside the diagram, so
                // the diagram stays readable and the choices show.
                let short = geo.size.height < (inReader ? 600 : 480)
                // In the reader the diagram leaves room for every choice
                // (490: the rest of the page).
                let tall = inReader ? geo.size.height - 490 : geo.size.height * 0.42
                VStack(spacing: 0) {
                    previewPane(height: short ? 130 : min(tall, 340),
                                width: short ? 140 : geo.size.width * 0.8, beside: short)
                        // Only its own height: it took half the page, with
                        // an empty band over the line.
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.vertical, Space.s)
                        .screenMargins()
                    Divider()
                    ScrollView { controls.padding(.vertical, short ? Space.s : Space.l).screenMargins() }
                }
            }
        }
        .modifier(PageBackground(inReader: inReader))
        .navigationTitle(ReaderMenuItem.tapZones.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    // MARK: Diagram

    private func previewPane(height: CGFloat, width: CGFloat, beside: Bool = false) -> some View {
        #if targetEnvironment(macCatalyst)
        // Settings has no page of its own to show the shape of.
        let window = ReadingSpace.onePagePage
        #else
        let window = OnDeckZoom.keyWindow?.bounds.size ?? .zero
        #endif
        let aspect = window.width > 0 && window.height > 0 ? window.width / window.height : 0.5
        // The largest screen shape that fits, sized exactly: no empty band
        // over or under it.
        let fit = min(height * aspect, width)
        let arrangement = beside ? AnyLayout(HStackLayout(spacing: Space.l)) : AnyLayout(VStackLayout(spacing: Space.m))
        return arrangement {
            TapZoneDiagram(grid: preview.grid(layout, invert: shownInvert), labeled: true, compact: beside)
                .frame(width: fit, height: fit / aspect)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: preview.grid(layout, invert: shownInvert))
                .accessibilityIdentifier("tapZones.diagram")
            VStack(spacing: Space.m) {
                Segments(options: Preview.allCases.map { ($0, $0.title) }, selection: preview,
                         identifier: "tapZones.preview") { preview = $0 }
                // Always one line's height, whatever the note, so the choices
                // below never move (John, 2026-12-21).
                ZStack {
                    Text(" ").hidden()
                    Text(preview.note)
                        .lineLimit(1) // full-text: one fixed line, so the choices below never move
                        .minimumScaleFactor(0.7)
                        .accessibilityIdentifier("tapZones.preview.note")
                }
                .font(AppFont.ui(.footnote))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Choices

    private var controls: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SettingsHeader("Layout")
            // All in view: the cards narrow to fit.
            HStack(spacing: Space.s) {
                ForEach(TapZones.choices) { choice in layoutCard(choice) }
            }

            if layout != .disabled {
                SettingsHeader("Invert").padding(.top, Space.m)
                Segments(options: TapZoneInvert.allCases.map { ($0, $0.title) }, selection: shownInvert,
                         isEnabled: { layout.allows($0) }, identifier: "tapZones.invert") { invert = $0 }
                Text("Swaps Previous and Next. Greyed out where it would change nothing.")
                    .font(AppFont.ui(.footnote))
                    .foregroundStyle(.secondary)
            }

            if let defaults {
                seriesLine(defaults).padding(.top, Space.l)
            }
        }
    }

    /// The reader's sheet turns solid white at full height in Light, where
    /// Settings' white cards wouldn't show.
    private var cardFill: Color { Color(uiColor: inReader ? .tertiarySystemFill : .secondarySystemGroupedBackground) }

    private func layoutCard(_ choice: TapZones) -> some View {
        let on = choice == layout
        return Button {
            // A direction the new layout can't mirror goes first, so no
            // greyed-out choice stays picked (John, 2026-12-02).
            let limited = choice.limiting(invert)
            if limited != invert { invert = limited }
            zones = choice
        } label: {
            VStack(spacing: Space.xs) {
                TapZoneDiagram(grid: preview.grid(choice, invert: choice.limiting(invert)), labeled: false)
                    .frame(width: 36, height: 64)
                Text(choice.title)
                    .font(AppFont.ui(.caption))
                    .multilineTextAlignment(.center)
                    .lineLimit(2) // full-text: fixed label
                    .minimumScaleFactor(0.7)
                    .padding(.horizontal, Space.xxs)
                    .frame(height: 32, alignment: .top)
            }
            .frame(maxWidth: 76)
            .padding(.vertical, Space.s)
            .background(cardFill, in: RoundedRectangle(cornerRadius: Radius.inner))
            .overlay {
                RoundedRectangle(cornerRadius: Radius.inner)
                    .strokeBorder(on ? Color.accentColor : .clear, lineWidth: 2)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier("tapZones.layout.\(choice.rawValue)")
    }

    /// This series: whether it follows Default Reader Settings, and Use
    /// Default when it doesn't. The button keeps its room either way.
    private func seriesLine(_ defaults: ReaderSettings) -> some View {
        let own = zones != defaults.tapZones || invert != defaults.tapZoneInvert
        return HStack(spacing: Space.m) {
            Text(own ? DeviceName.words("This series uses its own tap zones.") : "This series follows Default Reader Settings.")
                .font(AppFont.ui(.footnote))
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("tapZones.series")
            Button("Use Default") {
                zones = defaults.tapZones
                invert = defaults.tapZoneInvert
            }
            .font(AppFont.ui(.footnote, weight: .semibold))
            .buttonStyle(.bordered)
            .buttonBorderShape(.capsule)
            .opacity(own ? 1 : 0)
            .disabled(!own)
            .accessibilityHidden(!own)
            .accessibilityIdentifier("tapZones.useDefault")
        }
        .padding(Space.m)
        .background(cardFill, in: RoundedRectangle(cornerRadius: Radius.inner))
    }
}

/// The options' own glass in the reader; the grouped background in Settings.
private struct PageBackground: ViewModifier {
    let inReader: Bool

    func body(content: Content) -> some View {
        if inReader {
            content.containerBackground(.clear, for: .navigation)
        } else {
            content.background(Color(uiColor: .systemGroupedBackground))
        }
    }
}

/// A screen's tap zones as solid labeled areas in a device-shaped frame.
/// Next is a darker green than Previous is red, so the two also differ in
/// lightness (the mockup John approved, 2026-12-21).
struct TapZoneDiagram: View {
    let grid: TapZoneGrid
    /// The big diagram names each area; a layout card's doesn't.
    let labeled: Bool
    /// The big diagram at its smallest, with corners to match.
    var compact = false

    var body: some View {
        let radius: CGFloat = !labeled ? Radius.small : compact ? Radius.inner : Radius.group
        GeometryReader { geo in
            ForEach(Array(grid.areas.enumerated()), id: \.offset) { index, area in
                let frame = CGRect(x: area.x * geo.size.width, y: area.y * geo.size.height,
                                   width: area.width * geo.size.width, height: area.height * geo.size.height)
                Rectangle().fill(Self.fill(area.action))
                    .overlay { Rectangle().strokeBorder(Color(uiColor: .systemBackground), lineWidth: labeled ? 1 : 0.5) }
                    // An overlay, so a name never changes its area's size.
                    // Too small to read: VoiceOver still names it. A narrow
                    // area turns its name sideways.
                    .overlay {
                        if labeled, min(frame.width, frame.height) >= 16 {
                            let sideways = frame.width < 44 && frame.height > frame.width
                            Text(area.action.title)
                                .font(AppFont.ui(.footnote, weight: .semibold))
                                .foregroundStyle(Self.ink(area.action))
                                .lineLimit(1) // full-text: fixed label
                                .minimumScaleFactor(0.5)
                                .padding(.horizontal, Space.xs)
                                .frame(width: sideways ? frame.height : frame.width)
                                .rotationEffect(.degrees(sideways ? -90 : 0))
                        }
                    }
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(area.action.title)
                    .accessibilityIdentifier(labeled ? "tapZones.diagram.area.\(index)" : "")
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: radius))
        .overlay {
            RoundedRectangle(cornerRadius: radius)
                .strokeBorder(Self.frame, lineWidth: labeled ? 3 : 1.5)
        }
        .accessibilityElement(children: labeled ? .contain : .ignore)
        .accessibilityHidden(!labeled)
    }

    static func fill(_ action: TapZoneAction) -> Color {
        switch action {
        case .previous: return Color(uiColor: UIColor(red: 0.965, green: 0.757, blue: 0.741, alpha: 1)) // color-ok: tap zone diagram
        case .next: return Color(uiColor: UIColor(red: 0.137, green: 0.478, blue: 0.227, alpha: 1)) // color-ok: tap zone diagram
        case .menu: return Color(light: UIColor(red: 0.867, green: 0.847, blue: 0.890, alpha: 1), // color-ok: tap zone diagram
                                 dark: UIColor(white: 0.28, alpha: 1))
        }
    }

    /// 4.5:1 or better on each fill (white on the Next green is about 5.4:1).
    static func ink(_ action: TapZoneAction) -> Color {
        switch action {
        case .previous: return Color(uiColor: UIColor(red: 0.431, green: 0.090, blue: 0.071, alpha: 1)) // color-ok: tap zone diagram
        case .next: return .white
        case .menu: return Color(light: UIColor(red: 0.196, green: 0.165, blue: 0.231, alpha: 1), // color-ok: tap zone diagram
                                 dark: .white)
        }
    }

    static let frame = Color(light: UIColor(white: 0.11, alpha: 1), dark: UIColor(white: 0.39, alpha: 1))
}

/// A row of equal segments, like the system's segmented control, that can
/// grey out single choices (Invert where it would change nothing), which
/// SwiftUI's segmented picker can't.
private struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    let selection: Value
    var isEnabled: (Value) -> Bool = { _ in true }
    let identifier: String
    let pick: (Value) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options.indices, id: \.self) { index in
                let value = options[index].0
                let title = options[index].1
                let on = value == selection
                Button { pick(value) } label: {
                    Text(title)
                        .font(AppFont.ui(.footnote, weight: on ? .semibold : .regular))
                        .lineLimit(1) // full-text: fixed label
                        .minimumScaleFactor(0.7)
                        // "Left to Right" met "Right to Left" where it's narrow.
                        .padding(.horizontal, Space.xs)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background {
                            if on {
                                RoundedRectangle(cornerRadius: Radius.small)
                                    .fill(Color(light: .white, dark: UIColor(white: 0.39, alpha: 1)))
                                    .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(isEnabled(value) ? Color.primary : Color.secondary.opacity(0.5))
                .disabled(!isEnabled(value))
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier("\(identifier).\(String(describing: value))")
            }
        }
        .padding(Space.xxs)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: Radius.small + Space.xxs))
        .frame(minHeight: Size.minTarget)
    }
}
