import XCTest
@testable import MangaCore

/// Sharing and exporting annotated pages (docs/ANNOTATIONS.md, step 4).
final class AnnotationExportTests: XCTestCase {
    private let key = AnnotationBookKey(series: SeriesRef(serverID: UUID(uuidString: "22222222-2222-2222-2222-222222222222")!,
                                                          seriesID: "9"), chapterID: "3")

    /// Two layers: Layer 1 inks pages 4 and 1, Layer 2 inks pages 1 and 6.
    private func book() -> (AnnotationBook, UUID, UUID) {
        var book = AnnotationBook(key: key)
        let first = book.addLayer()!.id
        let second = book.addLayer()!.id
        book.noteInk(layer: first, page: 4, hasInk: true)
        book.noteInk(layer: first, page: 1, hasInk: true)
        book.noteInk(layer: second, page: 1, hasInk: true)
        book.noteInk(layer: second, page: 6, hasInk: true)
        return (book, first, second)
    }

    func testPagesWithVisibleInkAreInBookOrderWithoutRepeats() {
        let (book, _, _) = book()
        XCTAssertEqual(book.pagesWithVisibleInk, [1, 4, 6])
    }

    func testHiddenLayersAndHiddenAnnotationsLeaveTheirPagesOut() {
        var (book, first, second) = book()
        book.setLayer(second, visible: false)
        XCTAssertEqual(book.pagesWithVisibleInk, [1, 4])
        XCTAssertEqual(book.visibleInkLayers(page: 1).map(\.id), [first])
        XCTAssertEqual(book.visibleInkLayers(page: 6), [], "a hidden layer's page shares as the plain picture")
        book.setLayer(second, visible: true)
        book.showsAnnotations = false
        XCTAssertEqual(book.pagesWithVisibleInk, [])
        XCTAssertEqual(book.visibleInkLayers(page: 1), [])
    }

    func testVisibleInkLayersAreBottomFirst() {
        let (book, first, second) = book()
        XCTAssertEqual(book.visibleInkLayers(page: 1).map(\.id), [first, second])
        XCTAssertEqual(book.visibleInkLayers(page: 4).map(\.id), [first])
        XCTAssertEqual(book.visibleInkLayers(page: 2), [])
    }

    func testClearedPagesDropOut() {
        var (book, first, _) = book()
        book.noteInk(layer: first, page: 4, hasInk: false)
        XCTAssertEqual(book.pagesWithVisibleInk, [1, 6])
    }

    /// Ink drawn in page units lands on the same spot of any picture size.
    func testScaleMapsPageUnitsOntoThePicture() {
        XCTAssertEqual(PageInk.scale(forImageWidth: 2000), 2)
        XCTAssertEqual(PageInk.scale(forImageWidth: 1448), 1.448, accuracy: 1e-9)
        XCTAssertEqual(PageInk.scale(forImageWidth: 0), 0)
        // The canvas of a 1448 × 2048 picture, scaled, covers it exactly.
        let picture = PageSize(width: 1448, height: 2048)
        let canvas = PageInk.canvas(for: picture)
        let scale = PageInk.scale(forImageWidth: picture.width)
        XCTAssertEqual(canvas.width * scale, picture.width, accuracy: 1e-6)
        XCTAssertEqual(canvas.height * scale, picture.height, accuracy: 1e-6)
    }

    func testFileName() {
        XCTAssertEqual(AnnotationExport.fileName(seriesTitle: "Lantern Harbor", chapterTitle: "Chapter 3"),
                       "Lantern Harbor – Chapter 3 annotations.pdf")
        XCTAssertEqual(AnnotationExport.fileName(seriesTitle: "AC/DC: Live", chapterTitle: "Vol. 1\nPart 2"),
                       "AC DC Live – Vol. 1 Part 2 annotations.pdf")
        XCTAssertEqual(AnnotationExport.fileName(seriesTitle: "  Tide  ", chapterTitle: ""), "Tide annotations.pdf")
        XCTAssertEqual(AnnotationExport.fileName(seriesTitle: "/", chapterTitle: " "), "Annotated Pages annotations.pdf")
        let long = AnnotationExport.fileName(seriesTitle: String(repeating: "a", count: 300), chapterTitle: "1")
        XCTAssertLessThan(long.utf8.count, 255)
        XCTAssertTrue(long.hasSuffix(" annotations.pdf"))
    }

    func testTracingFileName() {
        XCTAssertEqual(AnnotationExport.tracingFileName(seriesTitle: "Lantern Harbor", chapterTitle: "Chapter 3", page: 4),
                       "Lantern Harbor – Chapter 3 p5 tracing.png")
        XCTAssertEqual(AnnotationExport.tracingFileName(seriesTitle: "a/b", chapterTitle: "", page: 0), "a b p1 tracing.png")
        XCTAssertEqual(AnnotationExport.tracingFileName(seriesTitle: "", chapterTitle: "", page: 1), "Page p2 tracing.png")
    }

    func testPDFPagesKeepThePageShape() {
        XCTAssertEqual(AnnotationExport.pdfPageSize(for: PageSize(width: 1448, height: 2048)),
                       Extent(width: 595, height: 842))
        XCTAssertEqual(AnnotationExport.pdfPageSize(for: PageSize(width: 2048, height: 1448)),
                       Extent(width: 842, height: 595))
        XCTAssertEqual(AnnotationExport.pdfPageSize(for: PageSize(width: 0, height: 0)),
                       Extent(width: 842, height: 842))
    }
}
