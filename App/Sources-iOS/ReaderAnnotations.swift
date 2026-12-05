import SwiftUI
import UIKit
import PencilKit
import MangaCore

/// The open book's annotation overlays on iPhone and iPad
/// (docs/ANNOTATIONS.md). Owns the book's `AnnotationSession`, the tool
/// palette's state (`AnnotationPalette`), and the ink waiting to be saved; the page overlays
/// (`SpreadInkOverlay`) read and write through it.
///
/// Input rules: on iPad the Apple Pencil draws the moment it touches a page
/// (or, with Apple Pencil Draws set to While Annotating, only while
/// Annotate is on) and a finger never draws, so every reader gesture keeps
/// working. On iPhone a finger draws only while Annotate is on.
///
/// The layers page (`ReaderLayersPage`) changes layers only through the
/// methods here: each saves any ink still waiting first, then changes the
/// session and bumps `revision` so the overlays reload.
@MainActor @Observable
final class ReaderAnnotations {
    /// Annotate is on: the tool palette shows (and on iPhone a finger draws).
    var isAnnotating = false {
        didSet {
            if !isAnnotating { flush() }
            // The first Annotate for this profile shows the gestures first.
            if isAnnotating, !oldValue, let profile = session?.profile, AnnotationDemoRecord.shouldShow(profile: profile) {
                AnnotationDemoRecord.markShown(profile: profile)
                showsDemo = true
            }
        }
    }
    /// The gesture demo is up (`AnnotationGestureDemo`): on the first
    /// Annotate for a profile, and when asked to show it again.
    var showsDemo = false
    /// The palette's "Layers…" asks the reader to open the options on the
    /// layers page; the options push it and clear this.
    var layersPageRequested = false
    /// The layers page's Page row is off: plain white paper covers the
    /// page's picture so only the ink shows, for tracing (John,
    /// 2026-12-02). Never saved; back on at the next page or spread, a
    /// chapter change, closing and backgrounding (`ReaderView`).
    var hidesPage = false
    /// The open book's index. Nil before a chapter loads, in the tutorial,
    /// and outside the page reader.
    private(set) var session: AnnotationSession?
    /// Bumped when layers are added, removed or shown, so overlays reload.
    private(set) var revision = 0
    /// The series' Apple Pencil Draws setting (`ReaderSettings.pencilDraws`),
    /// kept current by the reader.
    var pencilSetting: ApplePencilDraws = .always
    /// Ink canvases on screen now that show strokes, counted by the overlays
    /// after each update. For the UI-test probe: Show Annotations off must
    /// take every stroke off the page.
    private(set) var canvasesShowingInk = 0

    /// The tool new ink is drawn with (`AnnotationPalette`), saved.
    private(set) var tool = AnnotationPaletteStore.loadTool()
    /// Where the tool palette sits, per orientation. Changed live while it
    /// is dragged; saved when the drag ends.
    var palettePlacement = AnnotationPaletteStore.loadPlacement()
    /// The palette shows only its round button.
    private(set) var paletteCollapsed = AnnotationPaletteStore.loadCollapsed()
    /// The canvases that take strokes now; each gets `tool`.
    @ObservationIgnored private let inputCanvases = NSHashTable<PKCanvasView>.weakObjects()
    /// The input canvas that is first responder: Undo and Redo use its
    /// undo manager.
    @ObservationIgnored weak var activeCanvas: PKCanvasView? {
        didSet { if let manager = activeCanvas?.undoManager { historyManager = manager } }
    }
    /// The last active canvas's history (the window's), so Clear This Page
    /// registers on it while the options hold first responder.
    @ObservationIgnored private weak var historyManager: UndoManager?
    @ObservationIgnored private var pending: [InkKey: PKDrawing] = [:]
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    /// The open chapter's page count, saved with the first ink.
    @ObservationIgnored private var pageCount: Int?
    /// When an ink canvas last took a touch (pencil, or a finger while
    /// drawing with one), so the reader's own tap and swipe handlers leave
    /// that touch alone.
    @ObservationIgnored private var lastInkTouch: Date = .distantPast
    /// An ink canvas has a touch now. Observed: while it does (or while a
    /// finger draws) the reader's own gestures are switched off, so they
    /// can't take the stroke from the canvas (`blocksReaderGestures`).
    private(set) var inkTouchesDown = false
    /// A Pencil is on an ink canvas now. A two-finger pinch zooms even
    /// while fingers draw (the pinch cancels the finger's stroke), but
    /// never while the Pencil is drawing.
    @ObservationIgnored private(set) var pencilDown = false

    struct InkKey: Hashable {
        var layer: UUID
        var page: Int
    }

    /// iPad: the Pencil draws, fingers read. iPhone: fingers draw while
    /// Annotate is on.
    static let isPad = Platform.isPad
    /// UI tests can't draw with a Pencil: `-annotationFingerDraws` lets a
    /// finger draw on iPad while Annotate is on.
    static let fingerDrawsForTests = ProcessInfo.processInfo.arguments.contains("-annotationFingerDraws")

    /// Whether a finger draws now.
    var fingerDraws: Bool { isAnnotating && (!Self.isPad || Self.fingerDrawsForTests) }
    /// Whether the Pencil draws now: on iPad, the moment it touches a page
    /// (Always, the default, John 2026-11-29), or only while Annotate is on.
    var pencilDraws: Bool { Self.isPad && (pencilSetting == .always || isAnnotating) }
    /// The reader's swipe, pinch, tap zones and long press are off: a
    /// finger draws, or a Pencil is on the page. Ancestor SwiftUI gestures
    /// would otherwise win the touch and cancel the stroke (iOS 18).
    var blocksReaderGestures: Bool { session != nil && (fingerDraws || inkTouchesDown) }
    /// Whether any overlay takes input now.
    var takesInput: Bool { session != nil && (pencilDraws || fingerDraws) }

    // MARK: Opening

    /// Opens the annotations of the chapter on screen. Guests get a store
    /// that lives only as long as their session.
    func open(model: AppModel, reader: ReaderSession) {
        guard !reader.isTutorial, let store = Self.store(for: model) else {
            close()
            return
        }
        let key = AnnotationBookKey(series: reader.series.ref, chapterID: reader.chapter.id)
        if let current = session, current.book.key == key, current.profile == model.activeProfile.id { return }
        flush()
        session = AnnotationSession(store: store, profile: model.activeProfile.id, key: key,
                                    seriesTitle: reader.series.title, chapterTitle: reader.chapter.title,
                                    pageCount: reader.pageCount)
        pageCount = reader.pageCount
        hidesPage = false
        revision += 1
    }

    func close() {
        flush()
        session = nil
        isAnnotating = false
        hidesPage = false
        revision += 1
    }

    // MARK: Reading ink

    /// The layers drawn over the pages now, bottom first.
    var visibleLayers: [AnnotationLayer] { session?.book.visibleLayers ?? [] }

    /// The layer new ink goes to; nil until the first stroke makes one.
    var activeLayerID: UUID? { session?.book.activeLayerID }

    /// A page's ink on a layer, in page units.
    func drawing(layer: UUID, page: Int) -> PKDrawing {
        if let waiting = pending[InkKey(layer: layer, page: page)] { return waiting }
        guard let data = session?.ink(layer: layer, page: page),
              let drawing = try? PKDrawing(data: data) else { return PKDrawing() }
        return drawing
    }

    // MARK: Writing ink

    /// A canvas's ink changed. Makes the first layer when there is none
    /// (and shows a hidden active layer), keeps the drawing, and saves it a
    /// moment after the last change. Returns the layer the ink belongs to.
    @discardableResult
    func inkChanged(_ drawing: PKDrawing, layer: UUID?, page: Int, pageSize: PageSize?) -> UUID? {
        guard var current = session else { return nil }
        var target = layer
        // Drawing on a hidden layer (or with annotations hidden) shows it.
        var shown = false
        if let id = target, let existing = current.book.layer(id) {
            shown = existing.isVisible && current.book.showsAnnotations
        }
        var drawing = drawing
        if !shown {
            guard !drawing.strokes.isEmpty else { return nil }
            let before = current.book
            current.update { target = $0.layerForDrawing().id }
            session = current
            if current.book != before { revision += 1 }
            // The canvas was blank because the layer was hidden: keep the
            // ink it already had on this page under the new strokes.
            if let target {
                let earlier = self.drawing(layer: target, page: page)
                if !earlier.strokes.isEmpty { drawing = earlier.appending(drawing) }
            }
        }
        guard let target else { return nil }
        pending[InkKey(layer: target, page: page)] = drawing
        pendingSizes[InkKey(layer: target, page: page)] = pageSize
        scheduleSave()
        return target
    }

    @ObservationIgnored private var pendingSizes: [InkKey: PageSize?] = [:]

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            self?.flush()
        }
    }

    /// Writes every drawing still waiting. Called a second after the last
    /// stroke, and on page turns, chapter changes, closing and backgrounding.
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard var current = session, !pending.isEmpty else {
            pending = [:]
            pendingSizes = [:]
            return
        }
        for (key, drawing) in pending {
            let data = drawing.strokes.isEmpty ? nil : drawing.dataRepresentation()
            current.setInk(data, layer: key.layer, page: key.page, pageSize: pendingSizes[key] ?? nil,
                           pageCount: pageCount)
        }
        pending = [:]
        pendingSizes = [:]
        session = current
    }

    // MARK: Layers

    /// The open book's layers, in the order they were made (later ones
    /// draw on top).
    var layers: [AnnotationLayer] { session?.book.layers ?? [] }

    /// Off hides every layer without changing their own switches.
    var showsAnnotations: Bool { session?.book.showsAnnotations ?? true }

    var canAddLayer: Bool { session?.book.canAddLayer ?? false }

    /// Pages with ink on a layer drawn now, ink still waiting to be saved
    /// included: the pages the Pages strip marks and an export holds.
    /// Observed through `session` (each save writes it) and `revision`.
    var pagesWithVisibleInk: Set<Int> {
        guard let book = session?.book else { return [] }
        var pages = Set(book.pagesWithVisibleInk)
        let visible = Set(book.visibleLayers.map(\.id))
        for (key, drawing) in pending where visible.contains(key.layer) {
            if !drawing.strokes.isEmpty {
                pages.insert(key.page)
            } else if !book.visibleInkLayers(page: key.page).contains(where: { $0.id != key.layer }) {
                pages.remove(key.page)
            }
        }
        return pages
    }

    /// The Layers row's value in the reader options: the layer new ink goes
    /// to, or None before the first stroke.
    var layersSummary: String { session?.book.activeLayer?.name ?? "None" }

    func setShowsAnnotations(_ on: Bool) {
        change { $0.showsAnnotations = on }
    }

    /// Adds "Layer N" and makes it the active layer. Nil at the limit.
    @discardableResult
    func addLayer() -> UUID? {
        var added: UUID?
        change { added = $0.addLayer()?.id }
        return added
    }

    /// Renames a layer; an empty name is ignored and the rest is cut to
    /// `AnnotationLayer.nameLimit`.
    func renameLayer(_ id: UUID, to name: String) {
        change { $0.renameLayer(id, to: name) }
    }

    func setLayer(_ id: UUID, visible: Bool) {
        change { $0.setLayer(id, visible: visible) }
    }

    func setActiveLayer(_ id: UUID) {
        change { $0.setActiveLayer(id) }
    }

    /// Deletes a layer and all its ink. Can't be undone: the page asks first.
    func deleteLayer(_ id: UUID) {
        flush()
        guard var current = session else { return }
        current.deleteLayer(id)
        session = current
        revision += 1
    }

    /// Whether the active layer has ink on any of these pages, saved or not.
    func activeLayerHasInk(on pages: [Int]) -> Bool {
        guard let book = session?.book, let active = book.activeLayerID else { return false }
        return pages.contains { page in
            if let waiting = pending[InkKey(layer: active, page: page)] { return !waiting.strokes.isEmpty }
            return book.hasInk(layer: active, page: page)
        }
    }

    /// Erases the active layer's ink on these pages (the spread on screen).
    /// The page asks first; while annotating, Undo brings the ink back.
    func clearActiveLayer(pages: [Int]) {
        flush()
        guard var current = session, let active = current.book.activeLayerID else { return }
        var before: [InkKey: PKDrawing] = [:]
        for page in pages where current.book.hasInk(layer: active, page: page) {
            before[InkKey(layer: active, page: page)] = drawing(layer: active, page: page)
            current.setInk(nil, layer: active, page: page)
        }
        session = current
        revision += 1
        if !before.isEmpty { registerRestore(before, named: "Clear Page") }
    }

    /// Registers, on the palette's undo history, putting these pages' ink
    /// back as it was; undoing registers the opposite, so Redo works too.
    private func registerRestore(_ drawings: [InkKey: PKDrawing], named name: String) {
        guard let manager = undoManager ?? (isAnnotating ? historyManager : nil) else { return }
        manager.registerUndo(withTarget: self) { annotations in
            annotations.restore(drawings, named: name)
        }
        manager.setActionName(name)
    }

    /// Puts ink back (an undo or a redo of Clear This Page), saved at once.
    private func restore(_ drawings: [InkKey: PKDrawing], named name: String) {
        guard let book = session?.book else { return }
        var opposite: [InkKey: PKDrawing] = [:]
        for (key, ink) in drawings where book.layer(key.layer) != nil {
            opposite[key] = drawing(layer: key.layer, page: key.page)
            pending[key] = ink
        }
        flush()
        revision += 1
        registerRestore(opposite, named: name)
    }

    /// Whether any layer, shown or hidden, has ink on these pages (saved
    /// or waiting): the quick show/hide button appears only then.
    func hasAnyInk(on pages: [Int]) -> Bool {
        guard let book = session?.book else { return false }
        return pages.contains { page in
            book.layers.contains { layer in
                if let waiting = pending[InkKey(layer: layer.id, page: page)] { return !waiting.strokes.isEmpty }
                return book.hasInk(layer: layer.id, page: page)
            }
        }
    }

    /// Saves waiting ink, then changes the index and reloads the overlays.
    private func change(_ edit: (inout AnnotationBook) -> Void) {
        flush()
        guard var current = session else { return }
        let before = current.book
        current.update(edit)
        guard current.book != before else { return }
        session = current
        revision += 1
    }

    /// The overlays report how many canvases show strokes (probe only).
    func noteCanvasesShowingInk(_ count: Int) {
        if canvasesShowingInk != count { canvasesShowingInk = count }
    }

    // MARK: Touches

    /// A touch went down on (or lifted from) an ink canvas.
    func inkTouchChanged(down: Bool, pencil: Bool = false) {
        if inkTouchesDown != down { inkTouchesDown = down }
        pencilDown = down && pencil
        lastInkTouch = Date()
    }

    /// True while an ink canvas has a touch, and just after: the reader's
    /// tap zones, swipes and long press ignore that touch.
    var inkTouchIsRecent: Bool {
        inkTouchesDown || Date().timeIntervalSince(lastInkTouch) < 0.4
    }

    // MARK: Tools

    /// A canvas that takes strokes appeared (or went away).
    func registerInputCanvas(_ canvas: PKCanvasView) {
        inputCanvases.add(canvas)
        canvas.tool = tool.pkTool
    }

    func unregisterInputCanvas(_ canvas: PKCanvasView) {
        inputCanvases.remove(canvas)
        if activeCanvas === canvas { activeCanvas = nil }
    }

    func selectTool(_ kind: AnnotationTool.Kind) {
        change(tool: { $0.select(kind) })
    }

    /// The pen's or the highlighter's own color.
    func setInkColor(_ color: UIColor, for kind: AnnotationTool.Kind) {
        guard let rgba = AnnotationTool.rgba(of: color) else { return }
        change(tool: { $0.editInk(for: kind) { $0.rgba = rgba } })
    }

    /// The pen's or the highlighter's own width, in canvas points.
    func setInkSize(_ size: Double, for kind: AnnotationTool.Kind) {
        change(tool: { $0.editInk(for: kind) { $0.size = size } })
    }

    func setEraserMode(_ mode: AnnotationTool.EraserMode) {
        change(tool: { $0.eraserMode = mode })
    }

    func setEraserSize(_ size: Double) {
        change(tool: { $0.eraserSize = size })
    }

    private func change(tool edit: (inout AnnotationTool) -> Void) {
        var new = tool
        edit(&new)
        guard new != tool else { return }
        tool = new
        AnnotationPaletteStore.save(new)
        let pk = new.pkTool
        for canvas in inputCanvases.allObjects { canvas.tool = pk }
    }

    /// The Apple Pencil's double-tap or squeeze while annotating, as the
    /// person set it up in Settings > Apple Pencil.
    func pencilAction(_ action: UIPencilPreferredAction) {
        switch action {
        case .switchEraser:
            selectTool(tool.kind == .eraser ? tool.lastInking : .eraser)
        case .switchPrevious:
            selectTool(tool.previous)
        case .showColorPalette, .showInkAttributes, .showContextualPalette:
            setPaletteCollapsed(false)
        default:
            break
        }
    }

    var undoManager: UndoManager? { activeCanvas?.undoManager }

    func undo() { undoManager?.undo() }

    func redo() { undoManager?.redo() }

    func setPaletteCollapsed(_ collapsed: Bool) {
        guard paletteCollapsed != collapsed else { return }
        paletteCollapsed = collapsed
        AnnotationPaletteStore.save(collapsed: collapsed)
    }

    func savePalettePlacement() {
        AnnotationPaletteStore.save(palettePlacement)
    }

    // MARK: Status

    /// For UI tests: "layers 1, active Layer 1, inked pages 1, annotating
    /// on, visible 1, shown on, ink on screen 1, pencil on". `visible` counts
    /// the layers drawn now (none while Show Annotations is off); `ink on
    /// screen` the canvases showing strokes; `pencil` is `pencilDraws`.
    var statusText: String {
        let book = session?.book
        let layers = book?.layers.count ?? 0
        let active = book?.activeLayer?.name ?? "none"
        var inked = Set(book?.annotatedPages ?? [])
        for (key, drawing) in pending {
            if drawing.strokes.isEmpty { inked.remove(key.page) } else { inked.insert(key.page) }
        }
        return "layers \(layers), active \(active), inked pages \(inked.count), annotating \(isAnnotating ? "on" : "off"), "
            + "visible \(visibleLayers.count), shown \(showsAnnotations ? "on" : "off"), "
            + "ink on screen \(canvasesShowingInk), pencil \(pencilDraws ? "on" : "off"), "
            + "page \(hidesPage ? "hidden" : "shown")"
    }

    // MARK: Stores

    /// Real annotations go to files; a guest's to memory that ends with
    /// their session; UI tests to memory unless they pass `-annotationsPersist`.
    static func store(for model: AppModel) -> (any AnnotationStoring)? {
        if model.isGuest {
            let started = model.guestSession?.startedAt
            if guestStore == nil || guestStarted != started {
                guestStore = MemoryAnnotationStore()
                guestStarted = started
            }
            return guestStore
        }
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTesting"), !args.contains("-annotationsPersist") { return testStore }
        return fileStore
    }

    private static var guestStore: MemoryAnnotationStore?
    private static var guestStarted: Date?
    private static let testStore = MemoryAnnotationStore()
    static let fileStore: FileAnnotationStore? = FileAnnotationStore.defaultRoot().map(FileAnnotationStore.init(root:))
}

/// A hidden element with `ReaderAnnotations.statusText`, for UI tests.
struct ReaderAnnotationsProbe: View {
    let annotations: ReaderAnnotations

    var body: some View {
        // Read so the probe follows the session and Annotate.
        let _ = annotations.revision
        let _ = annotations.canvasesShowingInk
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Annotations")
            .accessibilityValue(annotations.statusText)
            .accessibilityIdentifier("reader.annotations.status")
    }
}
