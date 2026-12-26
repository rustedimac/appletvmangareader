import Foundation

// Sharing and exporting annotated pages (docs/ANNOTATIONS.md, step 4): which
// pages and layers to draw, the export file's name and the size of each PDF
// page. The drawing itself is PencilKit's, in the app
// (`AnnotatedPageRenderer`).

public extension AnnotationBook {
    /// Layers drawn on a page now, bottom first: visible (with Show
    /// Annotations on) and holding ink on that page. Empty means the page
    /// shares and exports as the plain picture.
    func visibleInkLayers(page: Int) -> [AnnotationLayer] {
        visibleLayers.filter { hasInk(layer: $0.id, page: page) }
    }

    /// Pages with ink on any layer drawn now, in book order: the pages an
    /// export holds and the Pages strip marks.
    var pagesWithVisibleInk: [Int] {
        Set(visibleLayers.flatMap { inkedPages(layer: $0.id) }).sorted()
    }
}

public extension PageInk {
    /// Image pixels per page unit for a picture of this pixel width: the
    /// whole uncropped page is `unitsWide` units wide, so ink lands on the
    /// same spot of the artwork at any picture size.
    static func scale(forImageWidth width: Double) -> Double {
        width > 0 ? width / unitsWide : 0
    }
}

public enum AnnotationExport {
    /// "<series> – <chapter> annotations.pdf". Characters a file name can't
    /// hold (slashes, colons, control characters) become spaces, runs of
    /// spaces collapse, and a missing title is left out.
    public static func fileName(seriesTitle: String, chapterTitle: String) -> String {
        let parts = [seriesTitle, chapterTitle].map(clean).filter { !$0.isEmpty }
        let base = parts.isEmpty ? "Annotated Pages" : parts.joined(separator: " – ")
        // Keep well under the 255-byte file name limit.
        return "\(String(base.prefix(180))) annotations.pdf"
    }

    /// "<series> – <chapter> p3 tracing.png": Share Page while the page is
    /// hidden (the ink alone on white, John 2026-12-02: for tracing).
    public static func tracingFileName(seriesTitle: String, chapterTitle: String, page: Int) -> String {
        let parts = [seriesTitle, chapterTitle].map(clean).filter { !$0.isEmpty }
        let base = parts.isEmpty ? "Page" : parts.joined(separator: " – ")
        return "\(String(base.prefix(180))) p\(page + 1) tracing.png"
    }

    /// The longest side of an exported PDF page, in PDF points (an A4
    /// page's long side is 842): the picture keeps its full resolution
    /// inside, at about 175 dpi for a 2048-pixel page.
    public static let pdfLongSide: Double = 842

    /// One PDF page for a picture of this shape, with the page's own
    /// proportions.
    public static func pdfPageSize(for picture: PageSize) -> Extent {
        guard picture.width > 0, picture.height > 0 else { return Extent(width: pdfLongSide, height: pdfLongSide) }
        let scale = pdfLongSide / max(picture.width, picture.height)
        return Extent(width: (picture.width * scale).rounded(), height: (picture.height * scale).rounded())
    }

    private static func clean(_ title: String) -> String {
        let banned = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        let replaced = String(String.UnicodeScalarView(title.unicodeScalars.map { banned.contains($0) ? " " : $0 }))
        return replaced.split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }
}
