import UIKit
import PencilKit
import MangaCore

/// Draws a page with its annotation layers on top (docs/ANNOTATIONS.md,
/// step 4), for Share Page and Export Annotated Pages. One place, so both
/// give the same picture.
///
/// Ink is in page units (`PageInk`): the whole page is 1000 units wide, so
/// each drawing is scaled by `PageInk.scale(forImageWidth:)` onto the
/// loaded picture, bottom layer first. Ink keeps its own colors: it is
/// drawn in the light appearance, as on paper, whatever the device's
/// setting (PencilKit would otherwise lighten black ink for dark mode).
enum AnnotatedPageRenderer {
    /// The page with `drawings` (bottom first) over it, at the picture's
    /// own pixel size. No drawings: the plain picture.
    /// `paperOnly`: plain white in place of the picture, at its size (the
    /// page hidden for tracing).
    static func image(page: CGImage, drawings: [PKDrawing], paperOnly: Bool = false) -> UIImage {
        let inked = drawings.filter { !$0.strokes.isEmpty }
        guard !inked.isEmpty || paperOnly else { return UIImage(cgImage: page) }
        let size = CGSize(width: page.width, height: page.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        return renderer.image { context in
            if paperOnly {
                UIColor.white.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            } else {
                UIImage(cgImage: page).draw(in: CGRect(origin: .zero, size: size))
            }
            draw(inked, onPageOfSize: size, in: context.cgContext)
        }
    }

    /// Draws ink over a page that fills `size` in the current context.
    static func draw(_ drawings: [PKDrawing], onPageOfSize size: CGSize, in context: CGContext) {
        let scale = PageInk.scale(forImageWidth: Double(size.width))
        guard scale > 0 else { return }
        let canvas = PageInk.canvas(for: PageSize(width: Double(size.width), height: Double(size.height)))
        let units = CGRect(x: 0, y: 0, width: canvas.width, height: canvas.height)
        UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
            for drawing in drawings where !drawing.strokes.isEmpty {
                // Rendered at the picture's resolution, then placed over
                // the whole page.
                let ink = drawing.image(from: units, scale: CGFloat(scale))
                ink.draw(in: CGRect(origin: .zero, size: size))
            }
        }
    }

    /// A PDF with one page per picture, each the page's own shape
    /// (`AnnotationExport.pdfPageSize`), written to `url`.
    static func writePDF(_ pages: [UIImage], to url: URL) throws {
        let first = pages.first.map(pageBounds) ?? CGRect(x: 0, y: 0, width: 595, height: 842)
        let renderer = UIGraphicsPDFRenderer(bounds: first)
        try renderer.writePDF(to: url) { context in
            for page in pages {
                let bounds = pageBounds(page)
                context.beginPage(withBounds: bounds, pageInfo: [:])
                page.draw(in: bounds)
            }
        }
    }

    private static func pageBounds(_ image: UIImage) -> CGRect {
        let pixels = PageSize(width: Double(image.size.width * image.scale),
                              height: Double(image.size.height * image.scale))
        let size = AnnotationExport.pdfPageSize(for: pixels)
        return CGRect(x: 0, y: 0, width: size.width, height: size.height)
    }
}

extension ReaderAnnotations {
    /// Each layer drawn on a page now (visible, with ink there), bottom
    /// first, as PencilKit drawings. Waiting ink is saved first.
    func visibleDrawings(page: Int) -> [PKDrawing] {
        flush()
        guard let book = session?.book else { return [] }
        return book.visibleInkLayers(page: page).map { drawing(layer: $0.id, page: page) }
    }
}
