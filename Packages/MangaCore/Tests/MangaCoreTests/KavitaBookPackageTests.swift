import XCTest
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
@testable import MangaCore

/// Kavita EPUBs: fixed pages read from the book file through ranges.
final class KavitaBookPackageTests: XCTestCase {
    typealias Page = BookFixedLayout.Page
    let request = URLRequest(url: URL(string: "http://kavita.test/api/Reader/pdf?chapterId=1")!)

    func book(layout: String = "<meta property=\"rendition:layout\">pre-paginated</meta>") -> Data {
        let viewport = "<meta name=\"viewport\" content=\"width=600, height=800\"/>"
        return DownloadedBookTests.storedZip([
            // Pictures come first in the file, so the end holds only the rest.
            ("EPUB/img.jpg", String(repeating: "x", count: 300_000)),
            ("META-INF/container.xml", """
            <container xmlns="urn:oasis:names:tc:opendocument:xmlns:container" version="1.0">
            <rootfiles><rootfile full-path="EPUB/package.opf" media-type="application/oebps-package+xml"/></rootfiles></container>
            """),
            ("EPUB/p1.xhtml", "<html><head>\(viewport)</head><body><img src=\"img.jpg\"/></body></html>"),
            ("EPUB/p2.xhtml", "<html><head></head><body><img src=\"img.jpg\"/></body></html>"),
            ("EPUB/package.opf", """
            <package xmlns="http://www.idpf.org/2007/opf" version="3.0">
            <metadata xmlns:dc="http://purl.org/dc/elements/1.1/"><dc:title>T</dc:title>\(layout)</metadata>
            <manifest><item id="a" href="p1.xhtml" media-type="application/xhtml+xml"/>
            <item id="b" href="p2.xhtml" media-type="application/xhtml+xml"/></manifest>
            <spine page-progression-direction="rtl"><itemref idref="a" properties="page-spread-right"/>
            <itemref idref="b" properties="page-spread-left"/></spine>
            </package>
            """),
        ])
    }

    func testFixedPagesComeFromThePackageWithoutTheWholeFile() async throws {
        let data = book()
        let server = RangeServer(data)
        let fixed = try await KavitaClient.fixedLayout(request: request, transport: server)
        XCTAssertEqual(fixed, KavitaFixedLayout(pages: [Page(width: 600, height: 800, side: .right),
                                                        Page(width: 600, height: 800, side: .left)],
                                                progression: .rightToLeft),
                       "a page that doesn't give its size takes the first page's")
        XCTAssertLessThan(server.served, data.count / 2, "the pictures are never read")
    }

    func testFlowingBooksStayAsTheyAre() async throws {
        let flowing = try await KavitaClient.fixedLayout(request: request, transport: RangeServer(book(layout: "")))
        XCTAssertNil(flowing)
    }

    func testAServerThatIgnoresRangesIsNotRead() async {
        do {
            _ = try await KavitaClient.fixedLayout(request: request, transport: RangeServer(book(), ranges: false))
            XCTFail("a whole-file answer must not be used")
        } catch {}
    }
}
