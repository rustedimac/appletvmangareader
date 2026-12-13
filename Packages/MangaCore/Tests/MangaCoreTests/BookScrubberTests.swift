import XCTest
@testable import MangaCore

final class BookScrubberTests: XCTestCase {
    func testPositionRunsOverSections() {
        XCTAssertEqual(BookScrubber.position(section: 0, fraction: 0, sectionCount: 4), 0)
        XCTAssertEqual(BookScrubber.position(section: 1, fraction: 0.5, sectionCount: 4), 0.375, accuracy: 1e-9)
        XCTAssertEqual(BookScrubber.position(section: 3, fraction: 1, sectionCount: 4), 1)
        // Out-of-range input stays on the slider.
        XCTAssertEqual(BookScrubber.position(section: 9, fraction: 2, sectionCount: 4), 1)
        XCTAssertEqual(BookScrubber.position(section: -1, fraction: -1, sectionCount: 4), 0)
        XCTAssertEqual(BookScrubber.position(section: 0, fraction: 0.5, sectionCount: 0), 0)
    }

    func testTargetIsTheInverseOfPosition() {
        for section in 0..<5 {
            for fraction in [0.0, 0.25, 0.6] {
                let p = BookScrubber.position(section: section, fraction: fraction, sectionCount: 5)
                let t = BookScrubber.target(position: p, sectionCount: 5)
                XCTAssertEqual(t.section, section)
                XCTAssertEqual(t.fraction, fraction, accuracy: 1e-9)
            }
        }
    }

    func testTargetAtTheEndsStaysInTheBook() {
        let end = BookScrubber.target(position: 1, sectionCount: 3)
        XCTAssertEqual(end.section, 2)
        XCTAssertEqual(end.fraction, 1, accuracy: 1e-9)
        XCTAssertEqual(BookScrubber.target(position: -0.2, sectionCount: 3).section, 0)
        XCTAssertEqual(BookScrubber.target(position: 7, sectionCount: 3).section, 2)
        XCTAssertEqual(BookScrubber.target(position: 0.5, sectionCount: 0).section, 0)
    }

    func testPercentNeverClaimsTheEndsEarly() {
        XCTAssertEqual(BookScrubber.percent(0), 0)
        XCTAssertEqual(BookScrubber.percent(0.001), 1)
        XCTAssertEqual(BookScrubber.percent(0.354), 35)
        XCTAssertEqual(BookScrubber.percent(0.999), 99)
        XCTAssertEqual(BookScrubber.percent(1), 100)
    }

    func testStopForASection() {
        let toc = [BookTOCEntry(title: "One", section: 1), BookTOCEntry(title: "Two", section: 3)]
        let stops = BookChapterNav.stops(toc: toc, sectionCount: 5)
        XCTAssertEqual(BookScrubber.stop(in: stops, section: 2)?.entry.title, "One")
        XCTAssertEqual(BookScrubber.stop(in: stops, section: 4)?.entry.title, "Two")
        // Before the first chapter (a cover): the first chapter's name.
        XCTAssertEqual(BookScrubber.stop(in: stops, section: 0)?.entry.title, "One")
        XCTAssertNil(BookScrubber.stop(in: [], section: 0))
    }

    func testImageRefsKeepSectionAndBlock() {
        let a = URL(string: "https://example.org/a.jpg")!
        let b = URL(string: "https://example.org/b.jpg")!
        let section = BookSection(index: 4, blocks: [
            .paragraph(runs: [TextRun("Text")], alignment: .natural, anchor: nil),
            .image(url: a, alt: "A map"),
            .rule,
            .image(url: b, alt: ""),
        ])
        XCTAssertEqual(section.imageRefs, [BookImageRef(section: 4, block: 1, url: a, alt: "A map"),
                                           BookImageRef(section: 4, block: 3, url: b, alt: nil)])
        XCTAssertEqual(section.imageRefs.map(\.id), ["4.1", "4.3"])
    }

    func testGalleryKeepsIllustrationsAndFirstUse() {
        XCTAssertTrue(BookGallery.isIllustration(width: 800, height: 1200))
        XCTAssertFalse(BookGallery.isIllustration(width: 600, height: 40))
        XCTAssertFalse(BookGallery.isIllustration(width: 64, height: 64))
        let ornament = URL(string: "https://example.org/ornament.png")!
        let plate = URL(string: "https://example.org/plate.jpg")!
        let refs = [BookImageRef(section: 0, block: 0, url: ornament), BookImageRef(section: 1, block: 2, url: plate),
                    BookImageRef(section: 2, block: 0, url: ornament)]
        XCTAssertEqual(BookGallery.unique(refs).map(\.id), ["0.0", "1.2"])
    }
}
