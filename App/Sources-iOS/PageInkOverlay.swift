import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import PencilKit
import MangaCore

/// One page of a spread as the ink overlay sees it: where it is on screen
/// now (zoom and pan applied) and how its ink canvas sits over it.
struct InkPage: Hashable {
    var page: Int
    /// The page's (or half's) frame on screen, in the overlay's points.
    var rect: CGRect
    /// The ink canvas over that frame, at the current zoom.
    var placement: InkPlacement
    /// The page's pixel size, saved with its ink (docs/ANNOTATIONS.md).
    var pageSize: PageSize?
}

/// The ink drawn over a spread (docs/ANNOTATIONS.md): one PencilKit canvas
/// per page and visible layer, each sized to the part of the page on
/// screen and zoomed so ink stays sharp at any reader zoom. Drawings are
/// kept in page units, so nothing is converted when the reader zooms,
/// pans, crops or splits pages.
///
/// Only the input canvas (the active layer, on the spread being read)
/// takes touches, and only the touches that draw: the Pencil on iPad, a
/// finger on iPhone while Annotate is on. Every other touch passes through
/// to the reader, so taps, swipes, pinches and the long press keep working.
struct SpreadInkOverlay: UIViewRepresentable {
    let annotations: ReaderAnnotations
    let pages: [InkPage]
    /// Whether this overlay takes input (false for a spread sliding in).
    let acceptsInput: Bool
    /// Read here so SwiftUI updates the overlay when they change.
    let revision: Int
    let isAnnotating: Bool

    func makeCoordinator() -> InkOverlayCoordinator { InkOverlayCoordinator(annotations: annotations) }

    func makeUIView(context: Context) -> InkOverlayView {
        let view = InkOverlayView()
        view.backgroundColor = .clear
        // Ink sits on the page's paper, not on the dark reader: in a dark
        // trait PencilKit shows black ink as white and white as black (John,
        // 2026-12-05). Exports already render light (AnnotatedPageRenderer).
        view.overrideUserInterfaceStyle = .light
        view.clipsToBounds = true
        view.annotations = annotations
        context.coordinator.attach(to: view)
        return view
    }

    func updateUIView(_ view: InkOverlayView, context: Context) {
        view.acceptsInput = acceptsInput && annotations.takesInput
        context.coordinator.update(view: view, pages: pages, revision: revision,
                                   isAnnotating: isAnnotating, input: view.acceptsInput,
                                   current: acceptsInput)
    }

    static func dismantleUIView(_ view: InkOverlayView, coordinator: InkOverlayCoordinator) {
        coordinator.tearDown()
    }
}

/// Lets through every touch that doesn't draw (`SpreadInkOverlay`).
final class InkOverlayView: UIView {
    weak var annotations: ReaderAnnotations?
    var acceptsInput = false
    /// Called when the view's size changes. The first update can come
    /// before the first layout (a reopened chapter), when every canvas
    /// falls outside the zero bounds and hides; this places them again.
    var onResize: (() -> Void)?
    private var laidOutSize: CGSize = .zero

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.size != laidOutSize else { return }
        laidOutSize = bounds.size
        onResize?()
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard acceptsInput, let annotations, event?.type == .touches,
              let hit = super.hitTest(point, with: event), hit !== self else { return nil }
        if annotations.fingerDraws { return hit }
        guard annotations.pencilDraws else { return nil }
        let touches = event?.allTouches ?? []
        if touches.contains(where: { $0.type == .pencil }) { return hit }
        // Some events don't list the new touch yet. Then the canvas only
        // takes it while Annotate is on (and ignores a finger there).
        return touches.isEmpty && annotations.isAnnotating ? hit : nil
    }
}

/// A page's ink canvas. The lasso's menu loses Insert Space: it makes
/// room in a notes page, which a manga page doesn't have (John,
/// 2026-12-05). Moving, copying and deleting the selection stay.
final class InkCanvasView: PKCanvasView {
    /// No system three-finger editing gestures here: the app's own
    /// three-finger tap is Redo (`InkUndoGestures`), and the system's tap
    /// puts its undo/copy/paste bar over the reader's top bar, where it
    /// takes the next tap.
    override var editingInteractionConfiguration: UIEditingInteractionConfiguration { .none }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if NSStringFromSelector(action).lowercased().contains("insertspace") { return false }
        return super.canPerformAction(action, withSender: sender)
    }
}

/// Watches touches on the ink canvases without taking them, so the
/// reader's own gestures can leave those touches alone.
private final class InkTouchWatcher: UIGestureRecognizer {
    var onChange: (_ down: Bool, _ pencil: Bool) -> Void = { _, _ in }
    private var down = 0
    private var pencil = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        down += touches.count
        if touches.contains(where: { $0.type == .pencil }) { pencil = true }
        onChange(true, pencil)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches.count) }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches.count) }

    private func lift(_ count: Int) {
        down = max(0, down - count)
        guard down == 0 else { return }
        pencil = false
        onChange(false, false)
        state = .failed
    }

    override func reset() {
        super.reset()
        if down > 0 { onChange(false, false) }
        down = 0
        pencil = false
    }
}

@MainActor
final class InkOverlayCoordinator: NSObject, PKCanvasViewDelegate, UIPencilInteractionDelegate,
    UIGestureRecognizerDelegate {
    let annotations: ReaderAnnotations

    /// One canvas: a page's ink on a layer. `layer` is nil on the input
    /// canvas until the first stroke makes the book's first layer. Whether
    /// a canvas takes strokes is not part of its key: the active layer
    /// keeps the same canvas when Annotate or the options switch input on
    /// or off, so its ink never blinks out while a new canvas draws it
    /// (John, 2026-12-05).
    private struct CanvasKey: Hashable {
        var page: Int
        var layer: UUID?
    }

    private final class Canvas {
        var key: CanvasKey
        let view: PKCanvasView
        var pageSize: PageSize?
        var revision = -1
        var input = false
        init(key: CanvasKey, view: PKCanvasView) {
            self.key = key
            self.view = view
        }
    }

    private var canvases: [CanvasKey: Canvas] = [:]
    private weak var container: InkOverlayView?
    private let pencil = UIPencilInteraction()
    /// Two- and three-finger taps while annotating (`InkUndoGestures`).
    private lazy var undoGestures = InkUndoGestures(
        onUndo: { [weak self] in self?.gestureUndo(redo: false) },
        onRedo: { [weak self] in self?.gestureUndo(redo: true) })
    /// Set while the overlay itself changes a drawing, so that isn't saved.
    private var loading = false
    private var firstResponder: PKCanvasView?

    init(annotations: ReaderAnnotations) {
        self.annotations = annotations
    }

    func attach(to view: InkOverlayView) {
        container = view
        view.onResize = { [weak self] in self?.resized() }
        let watcher = InkTouchWatcher(target: nil, action: nil)
        watcher.cancelsTouchesInView = false
        watcher.delaysTouchesBegan = false
        watcher.delaysTouchesEnded = false
        watcher.delegate = self
        watcher.onChange = { [weak self] down, pencil in
            self?.annotations.inkTouchChanged(down: down, pencil: pencil)
        }
        view.addGestureRecognizer(watcher)
        pencil.delegate = self
        view.addInteraction(pencil)
    }

    // MARK: Layout

    /// `input`: this overlay takes strokes now. `current`: it is the spread
    /// being read (not one sliding in), so the Pencil's double-tap and
    /// squeeze can turn Annotate on even while the Pencil doesn't draw.
    func update(view: InkOverlayView, pages: [InkPage], revision: Int, isAnnotating: Bool, input: Bool,
                current: Bool) {
        self.current = current
        let bounds = view.bounds
        let layers = annotations.visibleLayers.map(\.id)
        // A hidden active layer (or every layer, with Show Annotations off)
        // gets a blank input canvas: its ink stays off the page until a
        // stroke shows the layer again (`ReaderAnnotations.inkChanged`).
        let active = annotations.activeLayerID.flatMap { layers.contains($0) ? $0 : nil }
        var wanted: [(key: CanvasKey, page: InkPage, input: Bool)] = []
        for page in pages {
            for layer in layers {
                wanted.append((CanvasKey(page: page.page, layer: layer), page, input && layer == active))
            }
            // Kept on the spread being read even while Annotate is off, so
            // Annotate only switches it to input: a canvas made at that
            // moment missed a stroke started right away (the first stroke
            // of a book, before it has a layer).
            if current, active == nil {
                wanted.append((CanvasKey(page: page.page, layer: nil), page, input))
            }
        }
        placedPages = Dictionary(pages.map { ($0.page, $0) }, uniquingKeysWith: { a, _ in a })
        let keys = Set(wanted.map(\.key))
        for (key, canvas) in canvases where !keys.contains(key) {
            remove(canvas)
        }
        var inputCanvas: PKCanvasView?
        // Bottom layer first, the input canvas on top.
        for (key, page, takesInput) in wanted.sorted(by: { !$0.input && $1.input }) {
            let canvas = canvases[key] ?? makeCanvas(key)
            canvas.pageSize = page.pageSize
            setInput(canvas, takesInput)
            place(canvas.view, page: page, in: bounds)
            if canvas.revision != revision {
                canvas.revision = revision
                load(canvas)
            }
            if takesInput {
                canvas.view.drawingPolicy = annotations.fingerDraws ? .anyInput : .pencilOnly
                if inputCanvas == nil { inputCanvas = canvas.view }
            }
            view.bringSubviewToFront(canvas.view)
        }
        // While annotating the tool picker answers the Pencil's double-tap
        // and squeeze itself (Settings > Apple Pencil).
        pencil.isEnabled = current && annotations.session != nil && !isAnnotating
        undoGestures.update(window: view.window, active: current && isAnnotating && annotations.session != nil)
        activate(isAnnotating && input ? inputCanvas : nil)
        reportInk()
    }

    /// Tells the probe how many canvases show strokes, after this update.
    private func reportInk() {
        guard current else { return }
        let count = canvases.values.filter { !$0.view.isHidden && !$0.view.drawing.strokes.isEmpty }.count
        DispatchQueue.main.async { [annotations] in annotations.noteCanvasesShowingInk(count) }
    }

    /// The spread being read (`update`'s `current`). Only its overlay reports.
    private var current = false
    /// The last update's pages, to place the canvases again on a resize.
    private var placedPages: [Int: InkPage] = [:]

    /// The view was laid out at a new size: place every canvas again.
    private func resized() {
        guard let bounds = container?.bounds else { return }
        for canvas in canvases.values {
            if let page = placedPages[canvas.key.page] { place(canvas.view, page: page, in: bounds) }
        }
        reportInk()
    }

    private func remove(_ canvas: Canvas) {
        if firstResponder === canvas.view {
            canvas.view.resignFirstResponder()
            firstResponder = nil
        }
        if annotations.activeCanvas === canvas.view { annotations.activeCanvas = nil }
        annotations.unregisterInputCanvas(canvas.view)
        canvas.view.delegate = nil
        canvas.view.removeFromSuperview()
        if canvases[canvas.key] === canvas { canvases[canvas.key] = nil }
    }

    /// Switches a canvas between taking strokes and showing them, keeping
    /// the view (and the ink it already draws).
    private func setInput(_ canvas: Canvas, _ input: Bool) {
        guard canvas.input != input else { return }
        canvas.input = input
        canvas.view.isUserInteractionEnabled = input
        if input {
            annotations.registerInputCanvas(canvas.view)
        } else {
            if firstResponder === canvas.view {
                canvas.view.resignFirstResponder()
                firstResponder = nil
            }
            if annotations.activeCanvas === canvas.view { annotations.activeCanvas = nil }
            annotations.unregisterInputCanvas(canvas.view)
        }
    }

    private func makeCanvas(_ key: CanvasKey) -> Canvas {
        let view = InkCanvasView()
        view.backgroundColor = .clear
        view.isOpaque = false
        view.isScrollEnabled = false
        view.bounces = false
        view.bouncesZoom = false
        view.pinchGestureRecognizer?.isEnabled = false
        view.panGestureRecognizer.isEnabled = false
        view.showsVerticalScrollIndicator = false
        view.showsHorizontalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.minimumZoomScale = 0.01
        view.maximumZoomScale = 100
        view.isUserInteractionEnabled = false
        view.accessibilityElementsHidden = true
        // Every canvas reports changes: an undo can reach a canvas that no
        // longer takes strokes (the options opened after drawing).
        view.delegate = self
        container?.addSubview(view)
        let canvas = Canvas(key: key, view: view)
        canvases[key] = canvas
        return canvas
    }

    /// Sizes the canvas to the part of the page on screen and zooms its
    /// page-unit drawing onto it.
    private func place(_ view: PKCanvasView, page: InkPage, in bounds: CGRect) {
        let visible = page.rect.intersection(bounds)
        guard !visible.isNull, visible.width >= 1, visible.height >= 1, page.placement.scale > 0 else {
            view.isHidden = true
            return
        }
        view.isHidden = false
        if view.frame != visible { view.frame = visible }
        let scale = CGFloat(page.placement.scale)
        // Locked at the page's scale: the canvas never zooms its ink on its
        // own; the reader zooms page and ink together.
        view.minimumZoomScale = min(view.minimumZoomScale, scale)
        view.maximumZoomScale = max(view.maximumZoomScale, scale)
        if abs(view.zoomScale - scale) > 0.0001 { view.zoomScale = scale }
        view.minimumZoomScale = scale
        view.maximumZoomScale = scale
        view.pinchGestureRecognizer?.isEnabled = false
        let size = CGSize(width: page.placement.width, height: page.placement.height)
        if view.contentSize != size { view.contentSize = size }
        // The canvas's top-left in the frame is (originX, originY), zero or
        // negative; the visible part starts that much further in.
        let offset = CGPoint(x: visible.minX - page.rect.minX - CGFloat(page.placement.originX),
                             y: visible.minY - page.rect.minY - CGFloat(page.placement.originY))
        if view.contentOffset != offset { view.contentOffset = offset }
    }

    private func load(_ canvas: Canvas) {
        let drawing = canvas.key.layer.map { annotations.drawing(layer: $0, page: canvas.key.page) } ?? PKDrawing()
        guard canvas.view.drawing != drawing else { return }
        loading = true
        canvas.view.drawing = drawing
        loading = false
    }

    /// While annotating, the input canvas is first responder, so Undo and
    /// Redo (and ⌘Z on a keyboard) reach its strokes. 
    /// Apple's tool picker shows for it, only when it becomes the canvas
    /// being drawn on: once the person hides the picker, it stays hidden
    /// until Annotate turns on again or the page changes (showing it on
    /// every update fought the person, the glitch of 2026-12-03).
    private func activate(_ canvas: PKCanvasView?) {
        let tools = annotations.tools
        if let canvas {
            if annotations.activeCanvas !== canvas { annotations.activeCanvas = canvas }
            guard firstResponder !== canvas else { return }
            if let previous = firstResponder { tools.hide(for: previous) }
            firstResponder = canvas
            tools.show(for: canvas)
            // For the picker, which the Mac doesn't have: there the reader keeps the keys.
            if !Platform.isMac { canvas.becomeFirstResponder() }
        } else if let previous = firstResponder {
            tools.hide(for: previous)
            previous.resignFirstResponder()
            if annotations.activeCanvas === previous { annotations.activeCanvas = nil }
            firstResponder = nil
        }
    }

    func tearDown() {
        activate(nil)
        undoGestures.update(window: nil, active: false)
        for canvas in canvases.values {
            annotations.unregisterInputCanvas(canvas.view)
            canvas.view.delegate = nil
        }
        canvases = [:]
        annotations.flush()
    }

    /// A two- or three-finger tap. The touch counts as ink, so the reader's
    /// tap zones leave it alone.
    private func gestureUndo(redo: Bool) {
        annotations.inkTouchChanged(down: false)
        if redo { annotations.redo() } else { annotations.undo() }
    }

    // MARK: PKCanvasViewDelegate

    func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
        guard !loading, let canvas = canvases.values.first(where: { $0.view === canvasView }) else { return }
        let layer = annotations.inkChanged(canvasView.drawing, layer: canvas.key.layer,
                                           page: canvas.key.page, pageSize: canvas.pageSize)
        // The first stroke made the first layer (or showed a hidden one):
        // this canvas is now its.
        if let layer, canvas.key.layer != layer {
            canvases[canvas.key] = nil
            canvas.key.layer = layer
            if let other = canvases[canvas.key], other !== canvas { remove(other) }
            canvases[canvas.key] = canvas
        }
        reportInk()
    }

    // MARK: UIPencilInteractionDelegate

    /// A double-tap or squeeze while not annotating turns Annotate on and
    /// shows the tools. While annotating this interaction is off and the
    /// tool picker does what Settings > Apple Pencil says.
    func pencilInteraction(_ interaction: UIPencilInteraction,
                           didReceiveTap tap: UIPencilInteraction.Tap) {
        annotations.isAnnotating = true
    }

    func pencilInteraction(_ interaction: UIPencilInteraction,
                           didReceiveSqueeze squeeze: UIPencilInteraction.Squeeze) {
        if squeeze.phase == .ended { annotations.isAnnotating = true }
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
