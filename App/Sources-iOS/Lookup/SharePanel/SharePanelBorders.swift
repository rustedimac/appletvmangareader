import CoreGraphics
import Vision
import MangaCore

/// Drawn panel borders for Share Panel (docs/LOOKUP.md, "Share Panel"):
/// Vision's rectangle detection on the crop screen's picture, on the device.
enum SharePanelBorders {
    /// The rectangles in `picture`, which shows the window `region` of the
    /// page, in page fractions. Empty when Vision finds none or fails.
    static func rectangles(in picture: CGImage, region: TextBox) async -> [TextBox] {
        var request = DetectRectanglesRequest()
        request.minimumAspectRatio = 0.1
        request.maximumAspectRatio = 1
        request.quadratureToleranceDegrees = 10
        request.minimumSize = 0.1
        request.minimumConfidence = 0.5
        request.maximumObservations = 16
        guard let found = try? await request.perform(on: picture) else { return [] }
        return found.map { rect in
            let box = PageTextRecognizer.box([rect.topLeft, rect.topRight, rect.bottomRight, rect.bottomLeft])
            return TextBox(x: region.x + box.x * region.width, y: region.y + box.y * region.height,
                           width: box.width * region.width, height: box.height * region.height)
        }
    }
}
