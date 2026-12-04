import XCTest
@testable import MangaCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

final class PDFOutlineTests: XCTestCase {
    private let outline = [
        PDFOutlineEntry(title: "Cover", page: 0),
        PDFOutlineEntry(title: "Part One", page: 2, children: [
            PDFOutlineEntry(title: "Chapter 1", page: 2),
            PDFOutlineEntry(title: "Chapter 2", page: 6),
        ]),
        PDFOutlineEntry(title: "Chapter 3", page: 10),
        PDFOutlineEntry(title: "Broken", page: 99),
    ]

    func testStopsDropPagesOutsideTheBook() {
        let stops = PDFOutlineNav.stops(outline, pageCount: 12)
        XCTAssertEqual(stops.map(\.title), ["Cover", "Part One", "Chapter 1", "Chapter 2", "Chapter 3"])
        XCTAssertEqual(stops.map(\.level), [0, 0, 1, 1, 0])
        XCTAssertTrue(PDFOutlineNav.hasChapters(stops))
        XCTAssertFalse(PDFOutlineNav.hasChapters(PDFOutlineNav.stops([PDFOutlineEntry(title: "Only", page: 0)], pageCount: 5)))
    }

    func testCurrentNextPrevious() {
        let stops = PDFOutlineNav.stops(outline, pageCount: 12)
        XCTAssertEqual(PDFOutlineNav.current(in: stops, page: 3)?.title, "Chapter 1")
        XCTAssertEqual(PDFOutlineNav.next(in: stops, page: 3)?.title, "Chapter 2")
        XCTAssertEqual(PDFOutlineNav.next(in: stops, page: 0)?.title, "Part One")
        XCTAssertEqual(PDFOutlineNav.previous(in: stops, page: 3)?.title, "Cover", "Part One shares Chapter 1's page")
        XCTAssertEqual(PDFOutlineNav.previous(in: stops, page: 11)?.title, "Chapter 2")
        XCTAssertNil(PDFOutlineNav.next(in: stops, page: 10))
        XCTAssertNil(PDFOutlineNav.previous(in: stops, page: 1))
    }

    func testOutlineRoundTripsThroughCache() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let loader = PDFOutlineLoader(directory: dir)
        let key = PDFOutlineLoader.key(server: UUID(), chapter: "7")
        let empty = await loader.saved(key)
        XCTAssertNil(empty)
        await loader.save(outline, key: key)
        let saved = await loader.saved(key)
        XCTAssertEqual(saved, outline)
    }

    #if canImport(CoreGraphics)
    /// A five-page PDF with a nested outline, written by CoreGraphics.
    private func makePDF() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        var box = CGRect(x: 0, y: 0, width: 200, height: 300)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        for _ in 0..<5 {
            ctx.beginPDFPage(nil)
            ctx.setFillColor(gray: 0.5, alpha: 1)
            ctx.fill(CGRect(x: 10, y: 10, width: 50, height: 50))
            ctx.endPDFPage()
        }
        let outline: [String: Any] = [
            kCGPDFOutlineChildren as String: [
                [kCGPDFOutlineTitle as String: "Opening", kCGPDFOutlineDestination as String: 1],
                [kCGPDFOutlineTitle as String: "Middle", kCGPDFOutlineDestination as String: 3,
                 kCGPDFOutlineChildren as String: [
                    [kCGPDFOutlineTitle as String: "Inside", kCGPDFOutlineDestination as String: 4],
                 ]],
            ],
        ]
        CGPDFContextSetOutline(ctx, outline as CFDictionary)
        ctx.closePDF()
        return url
    }

    func testReadsAnOutlineCoreGraphicsWrote() throws {
        let url = try makePDF()
        defer { try? FileManager.default.removeItem(at: url) }
        let entries = PDFOutlineEntry.outline(ofPDFAt: url)
        XCTAssertEqual(entries.map(\.title), ["Opening", "Middle"])
        XCTAssertEqual(entries.map(\.page), [0, 2], "CoreGraphics destinations are one-based pages")
        XCTAssertEqual(entries.last?.children.map(\.title), ["Inside"])
        XCTAssertEqual(entries.last?.children.map(\.page), [3])
    }

    func testNoOutlineIsEmpty() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        var box = CGRect(x: 0, y: 0, width: 100, height: 100)
        let ctx = try XCTUnwrap(CGContext(url as CFURL, mediaBox: &box, nil))
        ctx.beginPDFPage(nil); ctx.endPDFPage(); ctx.closePDF()
        XCTAssertEqual(PDFOutlineEntry.outline(ofPDFAt: url), [])
        XCTAssertEqual(PDFOutlineEntry.outline(ofPDFAt: url.appendingPathExtension("missing")), [])
    }

    func testOutlineOfAPDFDrawnOnTheDevice() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appendingPathComponent("p0000.jpg")
        let none = await PDFOutlineLoader.readOnDevice(pageAt: page)
        XCTAssertNil(none, "No book.pdf beside the page")
        let pdf = try makePDF()
        try FileManager.default.moveItem(at: pdf, to: folder.appendingPathComponent(LocalPDFRenderer.fileName))
        let outline = await PDFOutlineLoader.readOnDevice(pageAt: page)
        XCTAssertEqual(outline?.map(\.title), ["Opening", "Middle"])
        let remote = await PDFOutlineLoader.readOnDevice(pageAt: URL(string: "http://x/p0000.jpg")!)
        XCTAssertNil(remote)
    }
    #endif
}
