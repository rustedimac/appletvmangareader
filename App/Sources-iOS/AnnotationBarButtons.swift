import SwiftUI

/// The top bar's buttons while annotating, in the bookmark's place (John,
/// 2026-12-05): Undo, Redo and Layers, the quick layer panel
/// (`AnnotationLayersPanel`) as a popover. Undo and Redo go through the
/// same history as Apple's tool picker and the two- and three-finger taps.
///
/// On an iPhone (compact width) the Look splits them (the mockup's
/// "Annotating" frame): Undo and Redo at the top bar's start, Layers at its
/// end beside Done (`parts`).
struct AnnotationBarButtons: View {
    /// The page's scheme (`readerChrome`), for the Layers popover.
    @Environment(\.readerScheme) private var readerScheme
    enum Parts {
        case all
        case undoRedo
        case layers
    }

    let annotations: ReaderAnnotations
    var parts: Parts = .all
    @State private var canUndo = false
    @State private var canRedo = false
    @State private var showsLayers = false

    var body: some View {
        HStack(spacing: 0) {
            if parts != .layers {
                button("arrow.uturn.backward", label: "Undo", id: "reader.annotations.undo", enabled: canUndo) {
                    annotations.undo()
                    refresh()
                }
                button("arrow.uturn.forward", label: "Redo", id: "reader.annotations.redo", enabled: canRedo) {
                    annotations.redo()
                    refresh()
                }
            }
            if parts != .undoRedo {
                button("square.3.layers.3d", label: "Layers", id: "reader.annotations.layers") {
                    showsLayers = true
                }
                .accessibilityValue(annotations.layersSummary)
                .popover(isPresented: $showsLayers, arrowEdge: .top) {
                    AnnotationLayersPanel(annotations: annotations, dismiss: { showsLayers = false })
                        .presentationCompactAdaptation(.popover)
                        .preferredColorScheme(readerScheme)
                }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidCloseUndoGroup)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange)) { _ in refresh() }
        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange)) { _ in refresh() }
        .onChange(of: annotations.revision, initial: true) { _, _ in refresh() }
        // The canvas becomes first responder just after Annotate turns on.
        .task { refresh() }
    }

    /// The same look as the bar's other grouped buttons (`ReaderTouchChrome`).
    private func button(_ symbol: String, label: String, id: String, enabled: Bool = true,
                        action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(panelName: symbol)
                .font(AppFont.ui(.body, weight: .semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .accessibilityShowsLargeContentViewer()
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
        .disabled(!enabled)
        // The system leaves a disabled one black here.
        .opacity(enabled ? 1 : 0.4)
    }

    private func refresh() {
        let manager = annotations.undoManager
        canUndo = manager?.canUndo ?? false
        canRedo = manager?.canRedo ?? false
    }
}
