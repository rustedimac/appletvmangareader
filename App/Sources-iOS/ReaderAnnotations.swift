import SwiftUI
import UIKit
import PencilKit
import MangaCore

/// The open book's annotation overlays on iPhone and iPad
/// (docs/ANNOTATIONS.md). Owns the book's `AnnotationSession`, the shared
/// tool picker, and the ink waiting to be saved; the page overlays
/// (`SpreadInkOverlay`) read and write through it.
///
/// Input rules: on iPad the Apple Pencil draws the moment it touches a page
/// and a finger never draws, so every reader gesture keeps working. On
/// iPhone a finger draws only while Annotate is on.
@MainActor @Observable
final class ReaderAnnotations {
    /// Annotate is on: the tool palette shows (and on iPhone a finger draws).
    var isAnnotating = false {
        didSet { if !isAnnotating { flush() } }
    }
    /// The open book's index. Nil before a chapter loads, in the tutorial,
    /// and outside the page reader.
    private(set) var session: AnnotationSession?
    /// Bumped when layers are added, removed or shown, so overlays reload.
    private(set) var revision = 0

    @ObservationIgnored let toolPicker = PKToolPicker()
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

    struct InkKey: Hashable {
        var layer: UUID
        var page: Int
    }

    /// iPad: the Pencil draws, fingers read. iPhone: fingers draw while
    /// Annotate is on.
    static let isPad = UIDevice.current.userInterfaceIdiom == .pad
    /// UI tests can't draw with a Pencil: `-annotationFingerDraws` lets a
    /// finger draw on iPad while Annotate is on.
    static let fingerDrawsForTests = ProcessInfo.processInfo.arguments.contains("-annotationFingerDraws")

    /// Whether a finger draws now.
    var fingerDraws: Bool { isAnnotating && (!Self.isPad || Self.fingerDrawsForTests) }
    /// Whether the Pencil draws now (John, 2026-11-29: always, the moment it
    /// touches a page).
    var pencilDraws: Bool { Self.isPad }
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
        revision += 1
    }

    func close() {
        flush()
        session = nil
        isAnnotating = false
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
        if !shown {
            guard !drawing.strokes.isEmpty else { return nil }
            let before = current.book
            current.update { target = $0.layerForDrawing().id }
            session = current
            if current.book != before { revision += 1 }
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

    // MARK: Touches

    /// A touch went down on (or lifted from) an ink canvas.
    func inkTouchChanged(down: Bool) {
        if inkTouchesDown != down { inkTouchesDown = down }
        lastInkTouch = Date()
    }

    /// True while an ink canvas has a touch, and just after: the reader's
    /// tap zones, swipes and long press ignore that touch.
    var inkTouchIsRecent: Bool {
        inkTouchesDown || Date().timeIntervalSince(lastInkTouch) < 0.4
    }

    // MARK: Status

    /// For VoiceOver and UI tests: "layers 1, active Layer 1, inked pages 1,
    /// annotating on".
    var statusText: String {
        let book = session?.book
        let layers = book?.layers.count ?? 0
        let active = book?.activeLayer?.name ?? "none"
        var inked = Set(book?.annotatedPages ?? [])
        for (key, drawing) in pending {
            if drawing.strokes.isEmpty { inked.remove(key.page) } else { inked.insert(key.page) }
        }
        return "layers \(layers), active \(active), inked pages \(inked.count), annotating \(isAnnotating ? "on" : "off")"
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
        Color.clear
            .frame(width: 1, height: 1)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Annotations")
            .accessibilityValue(annotations.statusText)
            .accessibilityIdentifier("reader.annotations.status")
    }
}
