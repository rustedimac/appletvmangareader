import XCTest
@testable import MangaCore

final class BookFixedLayoutTests: XCTestCase {
    typealias Page = BookFixedLayout.Page

    private func screens(_ pages: [Page?], landscape: Bool = true, rtl: Bool = false) -> [[Int]] {
        var result: [[Int]] = []
        for index in pages.indices {
            let screen = BookFixedLayout.screen(of: index, pages: pages, landscape: landscape, rightToLeft: rtl)
            if result.last != screen { result.append(screen) }
        }
        return result
    }

    func testSpreadsPairInLandscapeOnly() {
        let pages = Array(repeating: Page(), count: 4) as [Page?]
        XCTAssertEqual(screens(pages), [[0, 1], [2, 3]])
        XCTAssertEqual(screens(pages, landscape: false), [[0], [1], [2], [3]])
        let both = Array(repeating: Page(spread: .both), count: 2) as [Page?]
        XCTAssertEqual(screens(both, landscape: false), [[0, 1]])
        let none = Array(repeating: Page(spread: .none), count: 2) as [Page?]
        XCTAssertEqual(screens(none), [[0], [1]])
    }

    func testPageSidesDecideThePairs() {
        // A cover on the right stands alone; then left-right pairs.
        let ltr: [Page?] = [Page(side: .right), Page(side: .left), Page(side: .right), Page(side: .center), Page()]
        XCTAssertEqual(screens(ltr), [[0], [1, 2], [3], [4]])
        // Right to left: a spread is a right page then a left page.
        let rtl: [Page?] = [Page(side: .left), Page(side: .right), Page(side: .left), Page()]
        XCTAssertEqual(screens(rtl, rtl: true), [[0], [1, 2], [3]])
        XCTAssertEqual(screens(rtl, rtl: false), [[0, 1], [2, 3]])
    }

    func testReflowableSectionsNeverPair() {
        let pages: [Page?] = [nil, Page(), Page(), nil]
        XCTAssertEqual(screens(pages), [[0], [1, 2], [3]])
        XCTAssertEqual(BookFixedLayout.screen(of: 9, pages: pages, landscape: true, rightToLeft: false), [9])
    }

    func testSlotsFollowTheDirection() {
        XCTAssertEqual(BookFixedLayout.slots(of: [4, 5], rightToLeft: false), [4: .left, 5: .right])
        XCTAssertEqual(BookFixedLayout.slots(of: [4, 5], rightToLeft: true), [4: .right, 5: .left])
        XCTAssertEqual(BookFixedLayout.slots(of: [4], rightToLeft: true), [4: .alone])
    }

    func testPlacementFitsAndMeetsInTheMiddle() {
        let page = Page(width: 600, height: 800)
        let alone = BookFixedLayout.placement(of: page, slot: .alone, width: 1000, height: 400)
        XCTAssertEqual(alone.scale, 0.5)
        XCTAssertEqual(alone.x, 350)
        XCTAssertEqual(alone.y, 0)
        let left = BookFixedLayout.placement(of: page, slot: .left, width: 1000, height: 400)
        XCTAssertEqual(left.boxX, 0)
        XCTAssertEqual(left.boxWidth, 500)
        XCTAssertEqual(left.x, 200, "pushed against the middle")
        let right = BookFixedLayout.placement(of: page, slot: .right, width: 1000, height: 400)
        XCTAssertEqual(right.boxX, 500)
        XCTAssertEqual(right.x, 0)
        // Portrait phone: fits the width, centred top to bottom.
        let phone = BookFixedLayout.placement(of: page, slot: .alone, width: 300, height: 600)
        XCTAssertEqual(phone.scale, 0.5)
        XCTAssertEqual(phone.y, 100)
        // A page that doesn't say its size fills its box.
        let unsized = BookFixedLayout.placement(of: Page(), slot: .left, width: 1000, height: 400)
        XCTAssertEqual(unsized.scale, 1)
        XCTAssertEqual(unsized.pageWidth, 500)
    }

    func testPackageReportsFixedPages() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        func write(_ path: String, _ text: String) {
            let url = folder.appendingPathComponent(path)
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
        write("META-INF/container.xml", """
        <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
        <rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
        """)
        let viewport = "<meta name=\"viewport\" content=\"width=600, height=800\"/>"
        write("EPUB/p1.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head>\(viewport)</head><body><p>One</p></body></html>")
        write("EPUB/p2.xhtml", "<html xmlns=\"http://www.w3.org/1999/xhtml\"><head></head><body><p>Two</p></body></html>")
        write("EPUB/package.opf", """
        <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
        <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>T</dc:title>
        <meta property="rendition:layout">pre-paginated</meta></metadata>
        <manifest>
        <item id="a" href="p1.xhtml" media-type="application/xhtml+xml"/>
        <item id="b" href="p2.xhtml" media-type="application/xhtml+xml"/>
        </manifest>
        <spine page-progression-direction="rtl"><itemref idref="a" properties="page-spread-left"/>
        <itemref idref="b" properties="rendition:layout-reflowable"/></spine>
        </package>
        """)
        let manifest = try EPUBPackage(folder: folder).manifest
        XCTAssertEqual(manifest.fixedPages, [Page(width: 600, height: 800, side: .left), nil])
        XCTAssertEqual(manifest.pageProgression, .rightToLeft)
    }
}
