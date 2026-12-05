import UIKit
import PencilKit

/// The annotation tools are Apple's own tool picker, as in Markup (John,
/// 2026-12-05: "Apple already provides all the annotation tools"). It
/// brings the pens, the highlighter, the pixel and object erasers, the
/// lasso, the ruler, widths, opacity, the color grid, spectrum, sliders and
/// eyedropper, and it remembers them (`stateAutosaveName`). Undo, Redo and
/// Layers are on the reader's top bar while annotating
/// (`AnnotationBarButtons`).
///
/// The picker is placed by the system: docked at the bottom on iPhone,
/// floating and snapping to the edges on iPad. The app never shows it again
/// after the person hides it; it shows it only when Annotate turns on or
/// the page being drawn on changes (docs/ANNOTATIONS.md).
///
/// Widths follow the page, not the screen (John, 2026-12-05). PencilKit
/// keeps a tool's width in screen points, so zoomed in it would draw finer
/// lines on the page. Here each canvas gets the picked tool with its width
/// times the reader's zoom, so a stroke is as thick on the page at any zoom
/// as it would be at fit. That is why canvases aren't the picker's own
/// observers: this class passes the tool (and the ruler) on to them.
@MainActor
final class AnnotationToolPicker: NSObject, PKToolPickerObserver {
    let picker = PKToolPicker()
    /// Canvases taking strokes, with the reader zoom each is shown at.
    private let canvases = NSMapTable<PKCanvasView, NSNumber>.weakToStrongObjects()

    override init() {
        super.init()
        picker.stateAutosaveName = Self.autosaveName
        // Colors as picked: the ink overlay is drawn light, so the picker
        // mustn't swap black and white for a dark page.
        picker.colorUserInterfaceStyle = .light
        picker.showsDrawingPolicyControls = false
        picker.addObserver(self)
    }

    /// UI tests start from the picker's defaults.
    private static var autosaveName: String {
        ProcessInfo.processInfo.arguments.contains("-uiTesting") ? "annotations.toolPicker.uiTesting"
                                                                 : "annotations.toolPicker"
    }

    var selectedTool: PKTool { picker.selectedTool }

    func observe(_ canvas: PKCanvasView) {
        if canvases.object(forKey: canvas) == nil { canvases.setObject(1, forKey: canvas) }
        apply(to: canvas)
    }

    func stopObserving(_ canvas: PKCanvasView) {
        canvases.removeObject(forKey: canvas)
    }

    /// The reader zoom `canvas` is shown at (1 = fit).
    func setZoom(_ zoom: Double, for canvas: PKCanvasView) {
        guard let current = canvases.object(forKey: canvas), abs(current.doubleValue - zoom) > 0.0001 else { return }
        canvases.setObject(NSNumber(value: zoom), forKey: canvas)
        apply(to: canvas)
    }

    func show(for canvas: PKCanvasView) {
        picker.setVisible(true, forFirstResponder: canvas)
    }

    func hide(for canvas: PKCanvasView) {
        picker.setVisible(false, forFirstResponder: canvas)
    }

    private func apply(to canvas: PKCanvasView) {
        let zoom = CGFloat(canvases.object(forKey: canvas)?.doubleValue ?? 1)
        canvas.tool = Self.tool(picker.selectedTool, zoomedBy: zoom)
        canvas.isRulerActive = picker.isRulerActive
    }

    private func applyAll() {
        for canvas in canvases.keyEnumerator().allObjects.compactMap({ $0 as? PKCanvasView }) {
            apply(to: canvas)
        }
    }

    /// `tool` drawing as thick on the page at `zoom` as it does at fit.
    static func tool(_ tool: PKTool, zoomedBy zoom: CGFloat) -> PKTool {
        guard zoom > 0, abs(zoom - 1) > 0.0001 else { return tool }
        if let ink = tool as? PKInkingTool {
            return PKInkingTool(ink: ink.ink, width: ink.width * zoom)
        }
        if let eraser = tool as? PKEraserTool, eraser.eraserType == .bitmap {
            return PKEraserTool(.bitmap, width: eraser.width * zoom)
        }
        return tool
    }

    // MARK: PKToolPickerObserver

    nonisolated func toolPickerSelectedToolDidChange(_ toolPicker: PKToolPicker) {
        MainActor.assumeIsolated { applyAll() }
    }

    nonisolated func toolPickerIsRulerActiveDidChange(_ toolPicker: PKToolPicker) {
        MainActor.assumeIsolated { applyAll() }
    }
}
