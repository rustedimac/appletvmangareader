import XCTest
@testable import MangaCore

final class ReaderPartTests: XCTestCase {
    private func changed() -> ReaderDefaults {
        var main = ReaderDefaults().main
        main.tapZones = .kindle
        main.zoomScale = 3
        main.showsProgressStrip.toggle()
        main.lookUp.toggle()
        main.brightnessSlide.toggle()
        main.cropBorders.toggle()
        main.fourKoma = main.fourKoma == .off ? .automatic : .off
        var pdf = main
        pdf.cropBorders.toggle()
        return ReaderDefaults(main: main, pdf: pdf)
    }

    func testAllReadersPutsBackOnlyItsOwnRows() {
        let before = changed(), after = before.resetting(.allReaders), factory = ReaderDefaults().main
        XCTAssertEqual(after.main.tapZones, factory.tapZones)
        XCTAssertEqual(after.main.zoomScale, factory.zoomScale)
        XCTAssertEqual(after.main.showsProgressStrip, factory.showsProgressStrip)
        XCTAssertEqual(after.main.lookUp, before.main.lookUp, "Look Up stays")
        XCTAssertEqual(after.main.brightnessSlide, before.main.brightnessSlide, "not on the Mac's page")
        XCTAssertEqual(after.main.fourKoma, before.main.fourKoma)
        XCTAssertEqual(after.main.cropBorders, before.main.cropBorders, "Manga's")
        XCTAssertEqual(after.pdf, before.pdf)
    }

    func testMangaAndPDFLeaveTheRest() {
        let before = changed(), factory = ReaderDefaults().main
        let manga = before.resetting(.manga)
        XCTAssertEqual(manga.main.cropBorders, factory.cropBorders)
        XCTAssertEqual(manga.main.fourKoma, factory.fourKoma)
        XCTAssertEqual(manga.main.tapZones, before.main.tapZones)
        XCTAssertEqual(manga.pdf, before.pdf)
        let pdf = before.resetting(.pdf)
        XCTAssertNil(pdf.pdf)
        XCTAssertEqual(pdf.main, before.main)
    }

    func testBooksKeepWhatASeriesSet() {
        var books = BookSettings()
        books.fontSize = 50
        books.boldText.toggle()
        books.fonts = ["japanese": "mincho"]
        books.wordsPerMinute = 500
        books.justified.toggle()
        books.seriesDirections = ["a": "rightToLeft"]
        books.seriesWordsPerMinute = ["a": 300]
        books.seriesLanguages = ["a": "korean"]
        var expected = BookSettings()
        expected.justified = books.justified
        expected.seriesDirections = books.seriesDirections
        expected.seriesWordsPerMinute = books.seriesWordsPerMinute
        expected.seriesLanguages = books.seriesLanguages
        XCTAssertEqual(books.resettingDefaults(), expected)
    }
}
