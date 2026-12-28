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
/// Widths follow the page, as in Photos' Markup: each canvas's zoom is
/// locked to the page's scale (`SpreadInkOverlay`), so PencilKit already
/// keeps a stroke as thick on the page at any reader zoom (checked against
/// Photos on iOS 27.2, 2026-12-05). Nothing is scaled here.
@MainActor
final class AnnotationToolPicker {
    let picker = PKToolPicker()

    init() {
        picker.stateAutosaveName = Self.autosaveName
        // Colors as picked: the ink overlay is drawn light, so the picker
        // mustn't swap black and white for a dark page.
        picker.colorUserInterfaceStyle = .light
        picker.showsDrawingPolicyControls = false
        startRed()
    }

    /// The first tool is a red pen (John, 2026-12-07): white or black ink
    /// gets lost in manga's white paper and black linework. Set once; after
    /// that the picker remembers the person's own choice.
    private func startRed() {
        let key = "\(Self.autosaveName).redDefault"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        let red = UIColor.systemRed.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        picker.selectedTool = PKInkingTool(.pen, color: red)
        UserDefaults.standard.set(true, forKey: key)
    }

    /// UI tests start from the picker's defaults.
    private static var autosaveName: String {
        ProcessInfo.processInfo.arguments.contains("-uiTesting") ? "annotations.toolPicker.uiTesting"
                                                                 : "annotations.toolPicker"
    }

    #if targetEnvironment(macCatalyst)
    // The palette never shows here: the bar's own tools draw (`MacInkRow`).
    var selectedTool: PKTool { MacInk.shared.tool }

    func observe(_ canvas: PKCanvasView) {
        canvas.tool = selectedTool
    }

    func stopObserving(_ canvas: PKCanvasView) {}
    func show(for canvas: PKCanvasView) {}
    func hide(for canvas: PKCanvasView) {}
    #else
    var selectedTool: PKTool { picker.selectedTool }

    func observe(_ canvas: PKCanvasView) {
        canvas.tool = picker.selectedTool
        picker.addObserver(canvas)
    }

    func stopObserving(_ canvas: PKCanvasView) {
        picker.removeObserver(canvas)
    }

    func show(for canvas: PKCanvasView) {
        picker.setVisible(true, forFirstResponder: canvas)
    }

    func hide(for canvas: PKCanvasView) {
        picker.setVisible(false, forFirstResponder: canvas)
    }
    #endif
}
