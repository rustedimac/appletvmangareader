#if targetEnvironment(macCatalyst)
import SwiftUI
import PencilKit

/// What draws in a reading window. Apple's tool palette never shows in this kind
/// of Mac app, so the bar has a pen, a marker and an eraser of its own
/// (`MacInkRow`). The same in every window, kept on this Mac.
@MainActor @Observable
final class MacInk {
    static let shared = MacInk()

    enum Kind: String, CaseIterable {
        case pen, marker, eraser

        var title: String { rawValue.capitalized }
        var widths: [CGFloat] {
            switch self {
            case .pen: [2, 4, 8]
            case .marker: [10, 18, 28]
            case .eraser: [12, 24, 40]
            }
        }
    }

    /// Each at least 3:1 on a white page and on a dark one.
    static let colors: [(name: String, color: UIColor)] = [
        ("Red", UIColor(red: 0xE5 / 255, green: 0x32 / 255, blue: 0x2D / 255, alpha: 1)), // color-ok: ink
        ("Orange", UIColor(red: 0xD9 / 255, green: 0x73 / 255, blue: 0x0D / 255, alpha: 1)), // color-ok: ink
        ("Green", UIColor(red: 0x2C / 255, green: 0x9A / 255, blue: 0x46 / 255, alpha: 1)), // color-ok: ink
        ("Blue", UIColor(red: 0x2F / 255, green: 0x7B / 255, blue: 0xEA / 255, alpha: 1)), // color-ok: ink
        ("Violet", UIColor(red: 0x8E / 255, green: 0x5B / 255, blue: 0xE8 / 255, alpha: 1)), // color-ok: ink
        ("Pink", UIColor(red: 0xDB / 255, green: 0x46 / 255, blue: 0x99 / 255, alpha: 1)), // color-ok: ink
    ]

    private static let defaults = UserDefaults.standard
    var kind = Kind(rawValue: defaults.string(forKey: "mac.ink.kind") ?? "") ?? .pen { didSet { keep() } }
    private var colorIndex: [Kind: Int] = [.pen: defaults.integer(forKey: "mac.ink.color.pen"),
                                           .marker: defaults.integer(forKey: "mac.ink.color.marker")]
    private var widthIndex: [Kind: Int] = Dictionary(uniqueKeysWithValues: Kind.allCases.map {
        ($0, defaults.object(forKey: "mac.ink.width.\($0.rawValue)") as? Int ?? 1)
    })

    /// Of the tool in hand. The eraser has no color.
    var color: Int {
        get { min(colorIndex[kind] ?? 0, Self.colors.count - 1) }
        set { colorIndex[kind] = newValue; keep() }
    }
    var width: Int {
        get { min(widthIndex[kind] ?? 1, kind.widths.count - 1) }
        set { widthIndex[kind] = newValue; keep() }
    }

    var tool: PKTool {
        let width = kind.widths[width], color = Self.colors[color].color
        switch kind {
        case .pen: return PKInkingTool(.pen, color: color, width: width)
        case .marker: return PKInkingTool(.marker, color: color, width: width)
        case .eraser: return PKEraserTool(.bitmap, width: width)
        }
    }

    private func keep() {
        Self.defaults.set(kind.rawValue, forKey: "mac.ink.kind")
        for (kind, color) in colorIndex { Self.defaults.set(color, forKey: "mac.ink.color.\(kind.rawValue)") }
        for (kind, width) in widthIndex { Self.defaults.set(width, forKey: "mac.ink.width.\(kind.rawValue)") }
    }
}

/// The tools in the bottom bar while annotating, before the page's own controls.
struct MacInkRow: View {
    let annotations: ReaderAnnotations
    @State private var ink = MacInk.shared
    @Environment(\.readerBarIsSmall) private var isSmall

    var body: some View {
        HStack(spacing: Space.m) {
            HStack(spacing: Space.xxs) {
                ForEach(MacInk.Kind.allCases, id: \.self) { kind in
                    choice(kind.title, id: "tool.\(kind.rawValue)", isPicked: ink.kind == kind) { ink.kind = kind } label: {
                        icon(kind).foregroundStyle(ink.kind == kind && kind != .eraser ? AnyShapeStyle(Color(uiColor: color)) : AnyShapeStyle(.primary))
                    }
                }
            }
            if isSmall {
                more
            } else {
                if ink.kind != .eraser {
                    HStack(spacing: Space.xxs) {
                        ForEach(MacInk.colors.indices, id: \.self) { index in
                            choice(MacInk.colors[index].name, id: "color.\(index)", isPicked: ink.color == index) { ink.color = index } label: {
                                Circle().fill(Color(uiColor: MacInk.colors[index].color)).frame(width: 14, height: 14)
                            }
                        }
                    }
                }
                HStack(spacing: Space.xxs) {
                    ForEach(ink.kind.widths.indices, id: \.self) { index in
                        choice(Self.widthNames[index], id: "width.\(index)", isPicked: ink.width == index) { ink.width = index } label: {
                            Circle().fill(.primary).frame(width: [4, 8, 13][index], height: [4, 8, 13][index])
                        }
                    }
                }
            }
        }
        .fixedSize()
        .onChange(of: [ink.kind.rawValue, "\(ink.color)", "\(ink.width)"]) { annotations.takeUpTool() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.ink")
    }

    private static let widthNames = ["Thin", "Medium", "Thick"]
    private var color: UIColor { MacInk.colors[ink.color].color }

    /// A small window has no room for the dots.
    private var more: some View {
        Menu {
            if ink.kind != .eraser {
                Picker("Color", selection: $ink.color) {
                    ForEach(MacInk.colors.indices, id: \.self) { Text(MacInk.colors[$0].name).tag($0) }
                }
                .pickerStyle(.inline)
            }
            Picker("Width", selection: $ink.width) {
                ForEach(Self.widthNames.indices, id: \.self) { Text(Self.widthNames[$0]).tag($0) }
            }
            .pickerStyle(.inline)
        } label: {
            Image(panelName: "chevron.up.chevron.down").imageScale(.small)
                .frame(width: ReaderBarMetrics.groupedWidth, height: 28)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Color and Width")
        .accessibilityIdentifier("reader.ink.more")
    }

    @ViewBuilder private func icon(_ kind: MacInk.Kind) -> some View {
        switch kind {
        case .pen: Image(panelName: "pencil")
        case .marker: Image(systemName: "highlighter") // system-symbol: no Panel glyph for a marker yet
        case .eraser: Image(panelName: "eraser")
        }
    }

    private func choice(_ name: String, id: String, isPicked: Bool, pick: @escaping () -> Void,
                        @ViewBuilder label: () -> some View) -> some View {
        Button(action: pick) {
            label()
                .frame(width: 26, height: 26)
                .background(isPicked ? Color(uiColor: .secondarySystemFill) : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
                .contentShape(Rectangle())
                .hoverFill()
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isPicked ? .isSelected : [])
        .accessibilityIdentifier("reader.ink.\(id)")
    }
}
#endif
