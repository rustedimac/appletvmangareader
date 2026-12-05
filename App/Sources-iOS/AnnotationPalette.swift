import SwiftUI
import UIKit
import PencilKit
import MangaCore

// The annotation tool palette (docs/ANNOTATIONS.md): the app's own
// floating bar instead of the system's PKToolPicker. The system palette
// can't be placed: on iPhone it only docks at the bottom (and iOS 27 keeps
// morphing it between a pill, a circle and the full bar while it's
// dragged), and on iPad it only snaps to edges and corners. This one stays
// exactly where it is dropped, remembers that place for portrait and for
// landscape, and never leaves the area between the top bar and the
// bottom bar's line (John, 2026-12-03).

/// The tools and each one's own settings, saved, so the next book opens
/// with the same pen. The pen and the marker each keep their own color and
/// width, and the eraser its own mode and width (John, 2026-12-05).
struct AnnotationTool: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case pen, marker, eraser, lasso
        var id: String { rawValue }

        var isInking: Bool { self == .pen || self == .marker }
        /// Tapping the tool while it is the tool opens its settings.
        var hasSettings: Bool { self != .lasso }

        var title: String {
            switch self {
            case .pen: "Pen"
            case .marker: "Highlighter"
            case .eraser: "Eraser"
            case .lasso: "Lasso"
            }
        }

        var symbol: String {
            switch self {
            case .pen: "pencil.tip"
            case .marker: "highlighter"
            case .eraser: "eraser"
            case .lasso: "lasso"
            }
        }

        fileprivate var inkType: PKInkingTool.InkType {
            switch self {
            case .marker: .marker
            default: .pen
            }
        }
    }

    /// What the eraser takes off: every stroke it touches, or only the
    /// part of a stroke it is rubbed over.
    enum EraserMode: String, Codable, CaseIterable, Identifiable {
        case stroke, partial
        var id: String { rawValue }
        var title: String {
            switch self {
            case .stroke: "Whole Stroke"
            case .partial: "Partial"
            }
        }
    }

    /// An inking tool's own color (sRGB red, green, blue, alpha) and
    /// stroke width in canvas points (John, 2026-12-05: a slider, not
    /// three steps).
    struct Ink: Codable, Equatable {
        var rgba: [Double]
        var size: Double

        var uiColor: UIColor {
            let c = rgba.count == 4 ? rgba : [0, 0, 0, 1]
            return UIColor(red: c[0], green: c[1], blue: c[2], alpha: c[3])
        }

        var color: Color { Color(uiColor: uiColor) }
    }

    /// The slider's range for a tool, in canvas points, inside what
    /// PencilKit accepts.
    static func sizeRange(for kind: Kind) -> ClosedRange<Double> {
        let wanted: ClosedRange<Double> = switch kind {
        case .pen: 1...16
        case .marker: 6...40
        default: 4...48
        }
        guard kind.isInking else { return wanted }
        let valid = kind.inkType.validWidthRange
        return max(wanted.lowerBound, Double(valid.lowerBound))...min(wanted.upperBound, Double(valid.upperBound))
    }

    /// The old Thin, Medium and Thick, for settings saved before the slider.
    private static func legacySize(step: Int, kind: Kind) -> Double {
        let steps: [Double] = kind == .marker ? [10, 18, 30] : kind == .eraser ? [8, 16, 32] : [1.5, 3.5, 7]
        return steps[min(max(step, 0), 2)]
    }

    var kind: Kind = .pen
    /// The inking tool to go back to from the eraser or lasso (and for the
    /// Pencil's "switch to previous tool").
    var lastInking: Kind = .pen
    /// The tool before the current one, for the Pencil's double-tap.
    var previous: Kind = .eraser
    var pen = Ink(rgba: [0, 0, 0, 1], size: 3.5)
    /// Yellow, the highlighter's usual color.
    var marker = Ink(rgba: [1, 0.8, 0, 1], size: 18)
    var eraserMode: EraserMode = .stroke
    /// The partial eraser's width in canvas points.
    var eraserSize: Double = 16

    init() {}

    private enum CodingKeys: String, CodingKey {
        case kind, lastInking, previous, pen, marker, eraserMode, eraserSize
    }

    /// Ink as saved before the slider: a width step instead of a size.
    private struct SteppedInk: Decodable {
        var rgba: [Double]
        var width: Int
    }

    /// Before 2026-12-05 every inking tool shared one color and width.
    private enum SharedInkKeys: String, CodingKey { case rgba, width }

    init(from decoder: Decoder) throws {
        let fallback = AnnotationTool()
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decodeIfPresent(Kind.self, forKey: .kind)) ?? fallback.kind
        lastInking = (try? c.decodeIfPresent(Kind.self, forKey: .lastInking)) ?? fallback.lastInking
        previous = (try? c.decodeIfPresent(Kind.self, forKey: .previous)) ?? fallback.previous
        eraserMode = (try? c.decodeIfPresent(EraserMode.self, forKey: .eraserMode)) ?? fallback.eraserMode
        eraserSize = (try? c.decodeIfPresent(Double.self, forKey: .eraserSize)) ?? fallback.eraserSize
        var pen = fallback.pen, marker = fallback.marker
        let shared = try decoder.container(keyedBy: SharedInkKeys.self)
        if let rgba = try? shared.decodeIfPresent([Double].self, forKey: .rgba), rgba.count == 4 { pen.rgba = rgba }
        if let step = try? shared.decodeIfPresent(Int.self, forKey: .width) {
            pen.size = Self.legacySize(step: step, kind: .pen)
            marker.size = Self.legacySize(step: step, kind: .marker)
        }
        func ink(_ key: CodingKeys, _ kind: Kind, _ fallback: Ink) -> Ink {
            if let ink = try? c.decodeIfPresent(Ink.self, forKey: key) { return ink }
            if let old = try? c.decodeIfPresent(SteppedInk.self, forKey: key) {
                return Ink(rgba: old.rgba, size: Self.legacySize(step: old.width, kind: kind))
            }
            return fallback
        }
        self.pen = ink(.pen, .pen, pen)
        self.marker = ink(.marker, .marker, marker)
    }

    /// The pen's or the marker's ink (the pen's for the other tools).
    func ink(for kind: Kind) -> Ink { kind == .marker ? marker : pen }

    mutating func editInk(for kind: Kind, _ edit: (inout Ink) -> Void) {
        if kind == .marker { edit(&marker) } else { edit(&pen) }
    }

    mutating func select(_ new: Kind) {
        guard new != kind else { return }
        previous = kind
        kind = new
        if new.isInking { lastInking = new }
    }

    static func rgba(of color: UIColor) -> [Double]? {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return nil }
        return [r, g, b, a].map { (Double($0) * 1000).rounded() / 1000 }
    }

    /// Stroke width in canvas points for a tool, inside its range.
    func points(for kind: Kind) -> CGFloat {
        let range = Self.sizeRange(for: kind)
        let wanted = kind.isInking ? ink(for: kind).size : eraserSize
        return CGFloat(min(max(wanted, range.lowerBound), range.upperBound))
    }

    var pkTool: PKTool {
        switch kind {
        case .eraser:
            switch eraserMode {
            case .stroke: PKEraserTool(.vector)
            case .partial: PKEraserTool(.bitmap, width: points(for: .eraser))
            }
        case .lasso: PKLassoTool()
        case .pen, .marker: PKInkingTool(kind.inkType, color: ink(for: kind).uiColor, width: points(for: kind))
        }
    }

    struct Swatch: Identifiable {
        let name: String
        let rgba: [Double]
        var id: String { name }
    }

    static let swatches: [Swatch] = [
        Swatch(name: "Black", rgba: [0, 0, 0, 1]),
        Swatch(name: "Gray", rgba: [0.56, 0.56, 0.58, 1]),
        Swatch(name: "White", rgba: [1, 1, 1, 1]),
        Swatch(name: "Red", rgba: [1, 0.23, 0.19, 1]),
        Swatch(name: "Orange", rgba: [1, 0.58, 0, 1]),
        Swatch(name: "Yellow", rgba: [1, 0.8, 0, 1]),
        Swatch(name: "Green", rgba: [0.2, 0.78, 0.35, 1]),
        Swatch(name: "Blue", rgba: [0, 0.48, 1, 1]),
        Swatch(name: "Purple", rgba: [0.69, 0.32, 0.87, 1]),
    ]
}

/// Where the palette sits, as fractions of the room it has to move in
/// (0 = left/top edge, 1 = right/bottom edge), one for portrait and one
/// for landscape. Fractions, not points, so a place stays on screen when
/// the window changes size, and an edge stays an edge when the palette
/// collapses to its button.
struct AnnotationPalettePlacement: Codable, Equatable {
    var portrait = CGPoint(x: 0.5, y: 1)
    var landscape = CGPoint(x: 0.5, y: 1)

    func point(landscape isLandscape: Bool) -> CGPoint { isLandscape ? landscape : portrait }

    mutating func set(_ point: CGPoint, landscape isLandscape: Bool) {
        let clamped = CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
        if isLandscape { landscape = clamped } else { portrait = clamped }
    }
}

/// Saved palette state: tool, place and whether it is collapsed.
enum AnnotationPaletteStore {
    private static let toolKey = "annotations.palette.tool"
    private static let placementKey = "annotations.palette.placement"
    private static let collapsedKey = "annotations.palette.collapsed"

    private static var defaults: UserDefaults { .standard }

    /// UI tests start from the defaults unless they ask to keep them;
    /// once per launch, before the first load.
    private static let reset: Void = resetForUITestsIfNeeded()

    private static func resetForUITestsIfNeeded() {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-uiTesting"), !args.contains("-annotationPaletteKeep") else { return }
        for key in [toolKey, placementKey, collapsedKey] { defaults.removeObject(forKey: key) }
    }

    static func loadTool() -> AnnotationTool { _ = reset; return decode(toolKey) ?? AnnotationTool() }
    static func save(_ tool: AnnotationTool) { encode(tool, toolKey) }
    static func loadPlacement() -> AnnotationPalettePlacement {
        _ = reset
        return decode(placementKey) ?? AnnotationPalettePlacement()
    }
    static func save(_ placement: AnnotationPalettePlacement) { encode(placement, placementKey) }
    static func loadCollapsed() -> Bool { _ = reset; return defaults.bool(forKey: collapsedKey) }
    static func save(collapsed: Bool) { defaults.set(collapsed, forKey: collapsedKey) }

    private static func decode<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }

    private static func encode<T: Encodable>(_ value: T, _ key: String) {
        if let data = try? JSONEncoder().encode(value) { defaults.set(data, forKey: key) }
    }
}

enum AnnotationPaletteMetrics {
    /// As tall as the reader's bars, so it reads as one of them.
    static let height: CGFloat = ReaderBarMetrics.height
    /// Gap below the top bar's capsule: 8 pt, the gap between the bars'
    /// own controls and the page bar's rows.
    static let topGap: CGFloat = Space.s
    /// How much the palette grows while it is held to move, as a lifted
    /// thing would.
    static let liftScale: CGFloat = 1.05
}

/// Places its one subview at `fraction` of the room inside `insets`,
/// sized to fit, never outside. Layout-time placement: no stored sizes, so
/// the palette never shows a frame in the wrong place.
private struct ClampedPlacement: SwiftUI.Layout {
    var fraction: CGPoint
    var insets: EdgeInsets

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let palette = subviews.first else { return }
        let size = palette.sizeThatFits(.unspecified)
        let origin = Self.origin(fraction: fraction, size: size, in: bounds, insets: insets)
        palette.place(at: origin, anchor: .topLeading, proposal: ProposedViewSize(size))
    }

    static func room(for size: CGSize, in bounds: CGRect, insets: EdgeInsets) -> CGSize {
        CGSize(width: max(0, bounds.width - insets.leading - insets.trailing - size.width),
               height: max(0, bounds.height - insets.top - insets.bottom - size.height))
    }

    static func origin(fraction: CGPoint, size: CGSize, in bounds: CGRect, insets: EdgeInsets) -> CGPoint {
        let room = room(for: size, in: bounds, insets: insets)
        let fx = min(max(fraction.x, 0), 1), fy = min(max(fraction.y, 0), 1)
        // Too narrow for the palette and its margins: centered.
        let x = room.width > 0 ? bounds.minX + insets.leading + (room.width * fx).rounded()
            : bounds.midX - size.width / 2
        let y = room.height > 0 ? bounds.minY + insets.top + (room.height * fy).rounded()
            : bounds.maxY - insets.bottom - size.height
        return CGPoint(x: x, y: y)
    }
}

/// The floating tool palette, shown while Annotate is on. Fills the area
/// it is given (between the reader's bars) and places itself in it. Touch
/// and hold anywhere on it, then drag, to move it
/// (`AnnotationPaletteMoveGesture`).
struct AnnotationPaletteArea: View {
    let annotations: ReaderAnnotations
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var area: CGSize = .zero
    @State private var paletteSize: CGSize = .zero
    /// The fraction when the hold began; nil while not moving.
    @State private var moveStart: CGPoint?
    /// The collapsed button was held without moving: its quick settings
    /// are up (John, 2026-12-05).
    @State private var showsQuickSettings = false

    private var isLandscape: Bool { area.width > area.height }

    /// The bars' side margin, so a palette at an edge lines up with them.
    private var insets: EdgeInsets {
        let side = Layout.contentMargin(width: area.width, sizeClass: sizeClass)
        return EdgeInsets(top: AnnotationPaletteMetrics.topGap, leading: side, bottom: 0, trailing: side)
    }

    private var fraction: CGPoint { annotations.palettePlacement.point(landscape: isLandscape) }

    /// The palette's frame in this view, for the hold-to-move gesture.
    private var paletteFrame: CGRect {
        let bounds = CGRect(origin: .zero, size: area)
        return CGRect(origin: ClampedPlacement.origin(fraction: fraction, size: paletteSize, in: bounds, insets: insets),
                      size: paletteSize)
    }

    var body: some View {
        ClampedPlacement(fraction: fraction, insets: insets) {
            AnnotationPalette(annotations: annotations, isMoving: moveStart != nil,
                              showsQuickSettings: $showsQuickSettings)
                // Its own glass group: in the bars' group it would melt
                // into the top bar when dragged near it.
                .glassGroup(spacing: 0)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { paletteSize = $0 }
                .scaleEffect(moveStart != nil && !reduceMotion ? AnnotationPaletteMetrics.liftScale : 1)
                .animation(reduceMotion ? nil : .snappy(duration: 0.2), value: moveStart != nil)
        }
        .background {
            AnnotationPaletteMoveInstaller(frame: paletteFrame, onBegan: beginMove, onMoved: move, onEnded: { endMove(moved: $0) })
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { area = $0 }
        // A move follows the finger, nothing animated in between.
        .transaction { if moveStart != nil { $0.animation = nil } }
    }

    private func beginMove() {
        moveStart = fraction
    }

    private func move(by travel: CGSize) {
        guard let start = moveStart else { return }
        let room = ClampedPlacement.room(for: paletteSize, in: CGRect(origin: .zero, size: area), insets: insets)
        let point = CGPoint(x: room.width > 0 ? start.x + travel.width / room.width : start.x,
                            y: room.height > 0 ? start.y + travel.height / room.height : start.y)
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            annotations.palettePlacement.set(point, landscape: isLandscape)
        }
    }

    private func endMove(moved: Bool) {
        guard moveStart != nil else { return }
        moveStart = nil
        if moved {
            annotations.savePalettePlacement()
        } else if annotations.paletteCollapsed {
            showsQuickSettings = true
        }
    }
}

/// The palette itself: a glass capsule with the tools, Layers, undo and
/// redo, and collapse. Tapping the tool in use opens its own settings
/// (color and width; the eraser's mode and width). Collapsed, a round
/// button with the current tool; a tap opens it again. Collapsing and
/// expanding morph one into the other.
private struct AnnotationPalette: View {
    let annotations: ReaderAnnotations
    let isMoving: Bool
    @Binding var showsQuickSettings: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var glass
    /// The tool whose settings popover is up.
    @State private var settingsFor: AnnotationTool.Kind?
    @State private var showsLayers = false
    @State private var canUndo = false
    @State private var canRedo = false

    private var tool: AnnotationTool { annotations.tool }

    var body: some View {
        ZStack {
            if annotations.paletteCollapsed {
                collapsed
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.5).combined(with: .opacity))
            } else {
                expanded
                    .transition(reduceMotion ? .opacity : .scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .environment(\.colorScheme, .dark)
        .foregroundStyle(Glass.isAvailable ? AnyShapeStyle(.primary) : AnyShapeStyle(.white))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.annotations.palette")
        .accessibilityValue(annotations.paletteCollapsed ? "collapsed" : "expanded")
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidCloseUndoGroup)) { _ in refreshUndo() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { _ in refreshUndo() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { _ in refreshUndo() }
        .onChange(of: annotations.revision, initial: true) { _, _ in refreshUndo() }
        .onChange(of: isMoving) { _, moving in
            if moving {
                settingsFor = nil
                showsLayers = false
                showsQuickSettings = false
            }
        }
    }

    private func setCollapsed(_ collapsed: Bool) {
        settingsFor = nil
        showsLayers = false
        showsQuickSettings = false
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .snappy(duration: 0.32)) {
            annotations.setPaletteCollapsed(collapsed)
        }
    }

    private var expanded: some View {
        HStack(spacing: 0) {
            // Where the handle was (John, 2026-12-05): the quick layer
            // panel, the manga page among the layers.
            layersButton
            toolButton(.pen)
            toolButton(.marker)
            toolButton(.eraser)
            toolButton(.lasso)
            button("arrow.uturn.backward", label: "Undo", id: "reader.annotations.undo") {
                annotations.undo()
                refreshUndo()
            }
            .disabled(!canUndo)
            button("arrow.uturn.forward", label: "Redo", id: "reader.annotations.redo") {
                annotations.redo()
                refreshUndo()
            }
            .disabled(!canRedo)
            button("arrow.down.right.and.arrow.up.left", label: "Collapse Tools", id: "reader.annotations.collapse") {
                setCollapsed(true)
            }
        }
        .padding(.vertical, ReaderBarMetrics.inset)
        .padding(.horizontal, ReaderBarMetrics.groupedEndInset)
        .fixedSize()
        .frame(height: AnnotationPaletteMetrics.height)
        .glassChrome(in: Capsule(), fallback: .ultraThinMaterial)
        .glassMorphID("palette", in: glass)
        .contentShape(Capsule())
        .accessibilityHint("Touch and hold, then drag, to move the tools.")
    }

    private var collapsed: some View {
        Button {
            setCollapsed(false)
        } label: {
            glyph(tool.kind)
                .frame(width: AnnotationPaletteMetrics.height, height: AnnotationPaletteMetrics.height)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassChrome(in: Circle(), fallback: .ultraThinMaterial)
        .glassMorphID("palette", in: glass)
        .accessibilityLabel("Show Tools")
        .accessibilityValue(tool.kind.title)
        .accessibilityHint("Touch and hold for the tool and its settings; hold and drag to move it.")
        .accessibilityAction(named: "Tool Settings") { showsQuickSettings = true }
        .accessibilityIdentifier("reader.annotations.expand")
        .popover(isPresented: $showsQuickSettings) {
            AnnotationQuickSettings(annotations: annotations)
                .presentationCompactAdaptation(.popover)
                .preferredColorScheme(.dark)
        }
    }

    /// A tool's glyph with its own ink under it: a thin line for the pen,
    /// and for the highlighter a broad, see-through band behind the glyph,
    /// so it reads as a highlighter and not a second pen (John,
    /// 2026-12-05). Outlined, so black ink shows on the dark glass.
    private func glyph(_ kind: AnnotationTool.Kind) -> some View {
        let ink = tool.ink(for: kind)
        return Image(systemName: kind.symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
            .background(alignment: .bottom) {
                if kind == .marker {
                    Capsule()
                        .fill(ink.color.opacity(0.6))
                        .overlay { Capsule().strokeBorder(.primary.opacity(0.35), lineWidth: 0.5) } // chrome-ok: ink sample inside a tool button
                        .frame(width: 22, height: 8)
                        .offset(y: 4)
                }
            }
            .overlay(alignment: .bottom) {
                if kind == .pen {
                    Capsule()
                        .fill(ink.color)
                        .overlay { Capsule().strokeBorder(.primary.opacity(0.5), lineWidth: 0.5) } // chrome-ok: ink sample inside a tool button
                        .frame(width: 14, height: 3)
                        .offset(y: 6)
                }
            }
    }

    private func toolButton(_ kind: AnnotationTool.Kind) -> some View {
        let selected = tool.kind == kind
        return Button {
            if selected, kind.hasSettings {
                settingsFor = kind
            } else {
                annotations.selectTool(kind)
            }
        } label: {
            glyph(kind)
                .frame(width: ReaderBarMetrics.groupedWidth - 4, height: ReaderBarMetrics.groupedWidth - 4)
                .background {
                    if selected {
                        Circle().fill(.primary.opacity(0.18))
                    }
                }
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(kind.title)
        .accessibilityHint(selected && kind.hasSettings ? "Tap again for its settings." : "")
        .accessibilityIdentifier("reader.annotations.tool.\(kind.rawValue)")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .popover(isPresented: Binding(get: { settingsFor == kind },
                                      set: { if !$0, settingsFor == kind { settingsFor = nil } })) {
            Group {
                if kind == .eraser {
                    AnnotationEraserChoices(annotations: annotations)
                } else {
                    AnnotationInkChoices(annotations: annotations, kind: kind)
                }
            }
            .presentationCompactAdaptation(.popover)
            .preferredColorScheme(.dark)
        }
    }

    /// Opens the quick layer panel (`AnnotationLayersPanel`).
    private var layersButton: some View {
        Button {
            showsLayers = true
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Layers")
        .accessibilityValue(annotations.layersSummary)
        .accessibilityIdentifier("reader.annotations.layers")
        .popover(isPresented: $showsLayers) {
            AnnotationLayersPanel(annotations: annotations, dismiss: { showsLayers = false })
                .presentationCompactAdaptation(.popover)
                .preferredColorScheme(.dark)
        }
    }

    private func button(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func refreshUndo() {
        let manager = annotations.undoManager
        canUndo = manager?.canUndo ?? false
        canRedo = manager?.canRedo ?? false
    }
}

private enum AnnotationChoicesMetrics {
    static let swatch: CGFloat = 32
    static let columns = 5
    static var width: CGFloat { CGFloat(columns) * swatch + CGFloat(columns - 1) * Space.s + 2 * Space.l }
}

/// The pen's or the highlighter's own color swatches, custom color and
/// width.
private struct AnnotationInkChoices: View {
    let annotations: ReaderAnnotations
    let kind: AnnotationTool.Kind

    var body: some View {
        let ink = annotations.tool.ink(for: kind)
        VStack(alignment: .leading, spacing: Space.m) {
            Text(kind.title)
                .font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(AnnotationChoicesMetrics.swatch), spacing: Space.s),
                                     count: AnnotationChoicesMetrics.columns),
                      alignment: .leading, spacing: Space.s) {
                ForEach(AnnotationTool.swatches) { swatch in
                    let selected = ink.rgba == swatch.rgba
                    Button {
                        annotations.setInkColor(UIColor(red: swatch.rgba[0], green: swatch.rgba[1],
                                                        blue: swatch.rgba[2], alpha: swatch.rgba[3]), for: kind)
                    } label: {
                        Circle()
                            .fill(Color(red: swatch.rgba[0], green: swatch.rgba[1], blue: swatch.rgba[2]))
                            .overlay { Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1) }
                            .padding(selected ? 4 : 0)
                            .overlay { if selected { Circle().strokeBorder(.primary, lineWidth: 2) } }
                            .frame(width: AnnotationChoicesMetrics.swatch, height: AnnotationChoicesMetrics.swatch)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                ColorPicker("Custom Color", selection: Binding(
                    get: { annotations.tool.ink(for: kind).color },
                    set: { annotations.setInkColor(UIColor($0), for: kind) }))
                    .labelsHidden()
                    .frame(width: AnnotationChoicesMetrics.swatch, height: AnnotationChoicesMetrics.swatch)
            }
            AnnotationWidthSlider(kind: kind, color: ink.color,
                                  value: Binding(get: { annotations.tool.ink(for: kind).size },
                                                 set: { annotations.setInkSize($0, for: kind) }))
                .accessibilityIdentifier("reader.annotations.width")
        }
        .padding(Space.l)
        .frame(width: AnnotationChoicesMetrics.width)
        .accessibilityIdentifier("reader.annotations.settings.\(kind.rawValue)")
    }
}

/// The eraser's mode (whole strokes, or only the part rubbed over) and,
/// for the partial eraser, its width.
private struct AnnotationEraserChoices: View {
    let annotations: ReaderAnnotations

    var body: some View {
        let tool = annotations.tool
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Eraser")
                .font(.headline)
            Picker("Erase", selection: Binding(get: { annotations.tool.eraserMode },
                                               set: { annotations.setEraserMode($0) })) {
                ForEach(AnnotationTool.EraserMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("reader.annotations.eraserMode")
            AnnotationWidthSlider(kind: .eraser, color: .primary,
                                  value: Binding(get: { annotations.tool.eraserSize },
                                                 set: { annotations.setEraserSize($0) }))
                .disabled(tool.eraserMode == .stroke)
                .opacity(tool.eraserMode == .stroke ? 0.4 : 1)
            .accessibilityIdentifier("reader.annotations.eraserWidth")
            Text(tool.eraserMode == .stroke ? "Takes off every stroke it touches."
                                            : "Takes off only what you rub over.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Space.l)
        .frame(width: AnnotationChoicesMetrics.width)
        .accessibilityIdentifier("reader.annotations.settings.eraser")
    }
}

/// The palette's quick layer panel (John, 2026-12-05): the layers top
/// first, each with its eye (hide or show) and a tap to draw on it (the
/// active one checked), then the manga page itself, which can be hidden
/// for tracing (back on the next page), then Add Layer and the full
/// layers page.
private struct AnnotationLayersPanel: View {
    let annotations: ReaderAnnotations
    let dismiss: () -> Void

    private static let eyeWidth: CGFloat = 28

    var body: some View {
        let _ = annotations.revision
        let layers = annotations.layers
        VStack(alignment: .leading, spacing: 0) {
            Text("Layers")
                .font(.headline)
                .padding(.bottom, Space.s)
            if layers.isEmpty {
                Text("Your first stroke makes Layer 1.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(minHeight: Size.minTarget, alignment: .leading)
            }
            ForEach(layers.reversed()) { layer in
                layerRow(layer)
            }
            pageRow
            Divider()
                .padding(.vertical, Space.xs)
            Button {
                annotations.addLayer()
            } label: {
                Label("Add Layer", systemImage: "plus")
                    .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(annotations.canAddLayer ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            .disabled(!annotations.canAddLayer)
            .accessibilityIdentifier("reader.annotations.addLayer")
            Button {
                dismiss()
                annotations.layersPageRequested = true
            } label: {
                Label("Layers…", systemImage: "slider.horizontal.3")
                    .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .accessibilityLabel("Layers…")
        }
        .padding(Space.l)
        .frame(width: AnnotationChoicesMetrics.width)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.annotations.layersPanel")
    }

    private func eye(shown: Bool, label: String, id: String, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            Image(systemName: shown ? "eye" : "eye.slash")
                .foregroundStyle(shown ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: Self.eyeWidth, height: Size.minTarget, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shown ? "Hide \(label)" : "Show \(label)")
        .accessibilityValue(shown ? "Shown" : "Hidden")
        .accessibilityIdentifier(id)
    }

    private func layerRow(_ layer: AnnotationLayer) -> some View {
        let active = annotations.activeLayerID == layer.id
        return HStack(spacing: Space.s) {
            eye(shown: layer.isVisible, label: layer.name, id: "reader.annotations.layerEye.\(layer.name)") {
                annotations.setLayer(layer.id, visible: !layer.isVisible)
            }
            Button {
                annotations.setActiveLayer(layer.id)
                dismiss()
            } label: {
                HStack {
                    Text(layer.name)
                        .lineLimit(1)
                        .foregroundStyle(layer.isVisible ? .primary : .secondary)
                    Spacer(minLength: Space.s)
                    if active {
                        Image(systemName: "checkmark")
                            .font(.body.weight(.semibold))
                            .foregroundStyle(.tint)
                    }
                }
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(layer.name)
            .accessibilityAddTraits(active ? .isSelected : [])
        }
    }

    /// The manga page: hidden shows plain paper under the ink, until the
    /// next page (`ReaderAnnotations.hidesPage`).
    private var pageRow: some View {
        let shown = !annotations.hidesPage
        return HStack(spacing: Space.s) {
            eye(shown: shown, label: "Page", id: "reader.annotations.pageEye") {
                annotations.hidesPage.toggle()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text("Page")
                    .foregroundStyle(shown ? .primary : .secondary)
                if !shown {
                    Text("Back on the next page")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
        }
    }
}

/// A tool's stroke width as a slider, between a small and a large dot in
/// the tool's color.
private struct AnnotationWidthSlider: View {
    let kind: AnnotationTool.Kind
    let color: Color
    @Binding var value: Double

    var body: some View {
        let range = AnnotationTool.sizeRange(for: kind)
        HStack(spacing: Space.s) {
            dot(4)
            Slider(value: $value, in: range)
            dot(16)
        }
        .frame(minHeight: Size.minTarget)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Width")
        .accessibilityValue("\(Int(value.rounded())) points")
        .accessibilityAdjustableAction { direction in
            let step = (range.upperBound - range.lowerBound) / 10
            switch direction {
            case .increment: value = min(range.upperBound, value + step)
            case .decrement: value = max(range.lowerBound, value - step)
            @unknown default: break
            }
        }
    }

    private func dot(_ size: CGFloat) -> some View {
        Circle()
            .fill(color)
            .overlay { Circle().strokeBorder(.primary.opacity(0.4), lineWidth: 0.5) }
            .frame(width: size, height: size)
            .frame(width: 16)
            .accessibilityHidden(true)
    }
}

/// The collapsed button's settings, on a hold that doesn't move it: the
/// four tools, then the chosen tool's own settings, so the pen and its
/// color change without opening the palette (John, 2026-12-05).
private struct AnnotationQuickSettings: View {
    let annotations: ReaderAnnotations

    var body: some View {
        let kind = annotations.tool.kind
        VStack(alignment: .leading, spacing: 0) {
            Picker("Tool", selection: Binding(get: { annotations.tool.kind },
                                              set: { annotations.selectTool($0) })) {
                ForEach(AnnotationTool.Kind.allCases) { tool in
                    Image(systemName: tool.symbol)
                        .accessibilityLabel(tool.title)
                        .tag(tool)
                }
            }
            .pickerStyle(.segmented)
            .padding([.horizontal, .top], Space.l)
            .accessibilityIdentifier("reader.annotations.quickTool")
            switch kind {
            case .pen, .marker:
                AnnotationInkChoices(annotations: annotations, kind: kind)
            case .eraser:
                AnnotationEraserChoices(annotations: annotations)
            case .lasso:
                Text("Draw around ink to select it, then drag it or use its menu.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(Space.l)
                    .frame(width: AnnotationChoicesMetrics.width, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.annotations.quickSettings")
    }
}
