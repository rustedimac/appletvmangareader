import SwiftUI
import UIKit
import PencilKit

// The annotation tool palette (docs/ANNOTATIONS.md): the app's own
// floating bar instead of the system's PKToolPicker. The system palette
// can't be placed: on iPhone it only docks at the bottom (and iOS 27 keeps
// morphing it between a pill, a circle and the full bar while it's
// dragged), and on iPad it only snaps to edges and corners. This one stays
// exactly where it is dropped, remembers that place for portrait and for
// landscape, and never leaves the area between the top bar and the
// bottom bar's line (John, 2026-12-03).

/// The tool new ink is drawn with. Saved, so the next book opens with the
/// same pen.
struct AnnotationTool: Codable, Equatable {
    enum Kind: String, Codable, CaseIterable, Identifiable {
        case pen, marker, eraser, lasso
        var id: String { rawValue }

        var isInking: Bool { self == .pen || self == .marker }

        var title: String {
            switch self {
            case .pen: "Pen"
            case .marker: "Marker"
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

    enum Width: Int, Codable, CaseIterable, Identifiable {
        case thin, medium, thick
        var id: Int { rawValue }
        var title: String {
            switch self {
            case .thin: "Thin"
            case .medium: "Medium"
            case .thick: "Thick"
            }
        }
    }

    var kind: Kind = .pen
    /// The inking tool to go back to from the eraser or lasso (and for the
    /// Pencil's "switch to previous tool").
    var lastInking: Kind = .pen
    /// The tool before the current one, for the Pencil's double-tap.
    var previous: Kind = .eraser
    /// sRGB red, green, blue, alpha.
    var rgba: [Double] = [0, 0, 0, 1]
    var width: Width = .medium

    var uiColor: UIColor {
        let c = rgba.count == 4 ? rgba : [0, 0, 0, 1]
        return UIColor(red: c[0], green: c[1], blue: c[2], alpha: c[3])
    }

    var color: Color { Color(uiColor: uiColor) }

    mutating func select(_ new: Kind) {
        guard new != kind else { return }
        previous = kind
        kind = new
        if new.isInking { lastInking = new }
    }

    mutating func setColor(_ color: UIColor) {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        guard color.getRed(&r, green: &g, blue: &b, alpha: &a) else { return }
        rgba = [r, g, b, a].map { (Double($0) * 1000).rounded() / 1000 }
        // Picking a color means drawing with it.
        if !kind.isInking { select(lastInking) }
    }

    /// Stroke width in canvas points for an inking tool.
    func points(for kind: Kind) -> CGFloat {
        let steps: [CGFloat] = kind == .marker ? [10, 18, 30] : [1.5, 3.5, 7]
        let wanted = steps[width.rawValue]
        let range = kind.inkType.validWidthRange
        return min(max(wanted, range.lowerBound), range.upperBound)
    }

    var pkTool: PKTool {
        switch kind {
        case .eraser: PKEraserTool(.vector)
        case .lasso: PKLassoTool()
        case .pen, .marker: PKInkingTool(kind.inkType, color: uiColor, width: points(for: kind))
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
    /// How long a finger holds the palette before it moves with the
    /// finger (John, 2026-12-05: no handle; hold, then drag).
    static let holdToMove: Double = 0.3
    /// Gap below the top bar's capsule: 8 pt, the gap between the bars'
    /// own controls and the page bar's rows.
    static let topGap: CGFloat = Space.s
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
/// it is given (between the reader's bars) and places itself in it.
struct AnnotationPaletteArea: View {
    let annotations: ReaderAnnotations
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var area: CGSize = .zero
    @State private var paletteSize: CGSize = .zero
    /// The fraction when the drag began; nil while not dragging.
    @State private var dragStart: CGPoint?

    private var isLandscape: Bool { area.width > area.height }

    /// The bars' side margin, so a palette at an edge lines up with them.
    private var insets: EdgeInsets {
        let side = Layout.contentMargin(width: area.width, sizeClass: sizeClass)
        return EdgeInsets(top: AnnotationPaletteMetrics.topGap, leading: side, bottom: 0, trailing: side)
    }

    var body: some View {
        ClampedPlacement(fraction: annotations.palettePlacement.point(landscape: isLandscape), insets: insets) {
            AnnotationPalette(annotations: annotations, drag: drag)
                // Lifted while it moves.
                .scaleEffect(annotations.paletteMoving ? 1.04 : 1)
                .animation(.easeOut(duration: 0.15), value: annotations.paletteMoving)
                // Its own glass group: in the bars' group it would melt
                // into the top bar when dragged near it.
                .glassGroup(spacing: 0)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { paletteSize = $0 }
        }
        .onGeometryChange(for: CGSize.self) { $0.size } action: { area = $0 }
        // A drag moves the palette with the finger, nothing animated in
        // between (the flicker John saw was the system palette animating).
        .transaction { if dragStart != nil { $0.animation = nil } }
    }

    /// Hold anywhere on the palette (but its two menus), then drag. The
    /// buttons ignore the release that ends a move (`paletteMoving`).
    private var drag: some Gesture {
        LongPressGesture(minimumDuration: AnnotationPaletteMetrics.holdToMove)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .global))
            .onChanged { state in
                guard case .second(true, let drag) = state else { return }
                if !annotations.paletteMoving {
                    annotations.paletteMoving = true
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                guard let value = drag else { return }
                let landscape = isLandscape
                let start = dragStart ?? annotations.palettePlacement.point(landscape: landscape)
                if dragStart == nil { dragStart = start }
                let room = ClampedPlacement.room(for: paletteSize, in: CGRect(origin: .zero, size: area),
                                                 insets: insets)
                let point = CGPoint(x: room.width > 0 ? start.x + value.translation.width / room.width : start.x,
                                    y: room.height > 0 ? start.y + value.translation.height / room.height : start.y)
                var transaction = Transaction(animation: nil)
                transaction.disablesAnimations = true
                withTransaction(transaction) {
                    annotations.palettePlacement.set(point, landscape: landscape)
                }
            }
            .onEnded { _ in
                dragStart = nil
                annotations.savePalettePlacement()
                // After the buttons have seen the release.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { annotations.paletteMoving = false }
            }
    }
}

/// The palette itself: a glass capsule with the tools, the ink (color and
/// width), layers, undo and redo, and collapse; hold it anywhere but the
/// eraser and layers menus, then drag, to move it. Collapsed, a round
/// button with the current tool; a tap opens it again.
private struct AnnotationPalette<Drag: Gesture>: View {
    let annotations: ReaderAnnotations
    let drag: Drag
    @State private var showsInk = false
    @State private var canUndo = false
    @State private var canRedo = false

    private var tool: AnnotationTool { annotations.tool }

    var body: some View {
        Group {
            if annotations.paletteCollapsed {
                collapsed
            } else {
                expanded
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
    }

    private var expanded: some View {
        HStack(spacing: 0) {
            toolButton(.pen)
            toolButton(.marker)
            // The lasso is a long-press on the eraser, which frees a slot for
            // Layers on a 361 pt iPhone (John, 2026-12-03).
            eraserButton
            inkButton
            layersButton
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
                annotations.setPaletteCollapsed(true)
            }
        }
        .padding(.vertical, ReaderBarMetrics.inset)
        .padding(.horizontal, ReaderBarMetrics.groupedEndInset)
        .fixedSize()
        .frame(height: AnnotationPaletteMetrics.height)
        // The gaps between buttons move it too.
        .background { Capsule().fill(Color.clear).contentShape(Capsule()).simultaneousGesture(drag) }
        .glassChrome(in: Capsule(), fallback: .ultraThinMaterial)
        .contentShape(Capsule())
    }

    /// Not a Button: a button would also fire when a drag that began on
    /// it ends, since the button moves with the finger.
    private var collapsed: some View {
        Image(systemName: tool.kind.symbol)
            .font(.body.weight(.semibold))
            .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
            .foregroundStyle(tool.kind.isInking ? AnyShapeStyle(tool.color) : AnyShapeStyle(.primary))
            .frame(width: AnnotationPaletteMetrics.height, height: AnnotationPaletteMetrics.height)
            .glassChrome(in: Circle(), fallback: .ultraThinMaterial)
            .contentShape(Circle())
            .onTapGesture { annotations.setPaletteCollapsed(false) }
            .simultaneousGesture(drag)
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel("Show Tools")
            .accessibilityValue(tool.kind.title)
            .accessibilityAction { annotations.setPaletteCollapsed(false) }
            .accessibilityIdentifier("reader.annotations.expand")
    }

    private func toolButton(_ kind: AnnotationTool.Kind) -> some View {
        let selected = tool.kind == kind
        return Button {
            guard !annotations.paletteMoving else { return }
            if selected, kind.isInking {
                showsInk = true
            } else {
                annotations.selectTool(kind)
            }
        } label: {
            Image(systemName: kind.symbol)
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .foregroundStyle(selected && kind.isInking ? AnyShapeStyle(tool.color) : AnyShapeStyle(.primary))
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
        .accessibilityIdentifier("reader.annotations.tool.\(kind.rawValue)")
        .simultaneousGesture(drag)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// Eraser, or Lasso while the lasso is the tool. A tap picks the tool
    /// shown; touch and hold for the other one. The small tick in the
    /// corner says there is more under it, as in Apple's own palettes.
    private var eraserButton: some View {
        let shown: AnnotationTool.Kind = tool.kind == .lasso ? .lasso : .eraser
        let selected = tool.kind == shown
        return Menu {
            Button { annotations.selectTool(.eraser) } label: { Label("Eraser", systemImage: "eraser") }
            Button { annotations.selectTool(.lasso) } label: { Label("Lasso", systemImage: "lasso") }
        } label: {
            Image(systemName: shown.symbol)
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: ReaderBarMetrics.groupedWidth - 4, height: ReaderBarMetrics.groupedWidth - 4)
                .background {
                    if selected { Circle().fill(.primary.opacity(0.18)) }
                }
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "arrowtriangle.down.fill")
                        .font(.system(size: 5, weight: .bold))
                        .rotationEffect(.degrees(-45))
                        .opacity(0.7)
                        .offset(x: -3, y: -3)
                        .accessibilityHidden(true)
                }
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        } primaryAction: {
            annotations.selectTool(shown)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel(shown.title)
        .accessibilityHint("Touch and hold for the \(shown == .eraser ? "lasso" : "eraser").")
        .accessibilityIdentifier("reader.annotations.tool.eraser")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    /// The layers, top first, the active one checked and hidden ones with
    /// a crossed-out eye; "Layers…" opens the layers page.
    private var layersButton: some View {
        let _ = annotations.revision
        let layers = annotations.layers
        return Menu {
            if layers.isEmpty {
                Text("No layers yet. Your first stroke makes Layer 1.")
            } else {
                Picker("Draw On", selection: Binding(get: { annotations.activeLayerID },
                                                     set: { if let id = $0 { annotations.setActiveLayer(id) } })) {
                    ForEach(layers.reversed()) { layer in
                        Label(layer.name, systemImage: layer.isVisible ? "eye" : "eye.slash")
                            .tag(Optional(layer.id))
                    }
                }
                .pickerStyle(.inline)
            }
            Divider()
            Button { annotations.layersPageRequested = true } label: {
                Label("Layers…", systemImage: "square.3.layers.3d")
            }
        } label: {
            Image(systemName: "square.3.layers.3d")
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .accessibilityLabel("Layers")
        .accessibilityValue(annotations.layersSummary)
        .accessibilityIdentifier("reader.annotations.layers")
    }

    /// The ink's color, sized by its width; opens the color and width
    /// choices.
    private var inkButton: some View {
        Button {
            guard !annotations.paletteMoving else { return }
            showsInk = true
        } label: {
            Circle()
                .fill(tool.color)
                .overlay { Circle().strokeBorder(.primary.opacity(0.6), lineWidth: 1.5) }
                .frame(width: [14, 18, 22][tool.width.rawValue], height: [14, 18, 22][tool.width.rawValue])
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Color and Width")
        .accessibilityValue(tool.width.title)
        .accessibilityIdentifier("reader.annotations.ink")
        .simultaneousGesture(drag)
        .popover(isPresented: $showsInk) {
            AnnotationInkChoices(annotations: annotations)
                .presentationCompactAdaptation(.popover)
                .preferredColorScheme(.dark)
        }
    }

    private func button(_ symbol: String, label: String, id: String, action: @escaping () -> Void) -> some View {
        Button {
            guard !annotations.paletteMoving else { return }
            action()
        } label: {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .simultaneousGesture(drag)
    }

    private func refreshUndo() {
        let manager = annotations.undoManager
        canUndo = manager?.canUndo ?? false
        canRedo = manager?.canRedo ?? false
    }
}

/// Color swatches, a custom color and the three widths.
private struct AnnotationInkChoices: View {
    let annotations: ReaderAnnotations

    var body: some View {
        let tool = annotations.tool
        VStack(alignment: .leading, spacing: Space.m) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(32), spacing: Space.s), count: 5),
                      alignment: .leading, spacing: Space.s) {
                ForEach(AnnotationTool.swatches) { swatch in
                    let selected = tool.rgba == swatch.rgba
                    Button {
                        annotations.setInkColor(UIColor(red: swatch.rgba[0], green: swatch.rgba[1],
                                                        blue: swatch.rgba[2], alpha: swatch.rgba[3]))
                    } label: {
                        Circle()
                            .fill(Color(red: swatch.rgba[0], green: swatch.rgba[1], blue: swatch.rgba[2]))
                            .overlay { Circle().strokeBorder(.primary.opacity(0.35), lineWidth: 1) }
                            .padding(selected ? 4 : 0)
                            .overlay { if selected { Circle().strokeBorder(.primary, lineWidth: 2) } }
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(swatch.name)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                ColorPicker("Custom Color", selection: Binding(
                    get: { annotations.tool.color },
                    set: { annotations.setInkColor(UIColor($0)) }))
                    .labelsHidden()
                    .frame(width: 32, height: 32)
            }
            Picker("Width", selection: Binding(get: { annotations.tool.width },
                                               set: { annotations.setInkWidth($0) })) {
                ForEach(AnnotationTool.Width.allCases) { width in
                    Text(width.title).tag(width)
                }
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("reader.annotations.width")
        }
        .padding(Space.l)
        .frame(width: 5 * 32 + 4 * Space.s + 2 * Space.l)
    }
}
