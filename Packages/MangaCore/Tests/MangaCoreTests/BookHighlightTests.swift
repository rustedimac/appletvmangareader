import XCTest
@testable import MangaCore

final class BookHighlightTests: XCTestCase {
    func testHighlightsAreKeptPerChapterInReadingOrderAndEdited() throws {
        var s = AppState.initial()
        let profile = s.profiles[0].id
        let series = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Tidewater", coverURL: nil)
        func mark(_ section: Int, _ start: Int, chapter: String = "c1") -> BookHighlight {
            BookHighlight(series: series, chapterID: chapter, chapterTitle: "One", section: section, start: start,
                          end: start + 5, text: "words")
        }
        let late = mark(2, 10), early = mark(0, 50), within = mark(2, 3), other = mark(0, 0, chapter: "c2")
        for h in [late, early, within, other] { s.setBookHighlight(h, profile: profile) }
        XCTAssertEqual(s.bookHighlights(for: series.ref, chapterID: "c1", profile: profile).map(\.id),
                       [early.id, within.id, late.id])

        var edited = late
        edited.color = .pink
        edited.note = "  \n "
        s.setBookHighlight(edited, profile: profile)
        let saved = try XCTUnwrap(s.bookHighlights(profile: profile).first { $0.id == late.id })
        XCTAssertEqual(saved.color, .pink)
        XCTAssertEqual(saved.note, "", "a blank note is no note")
        XCTAssertEqual(s.bookHighlights(profile: profile).count, 4)

        s.removeBookHighlight(late.id, profile: profile)
        XCTAssertFalse(s.bookHighlights(profile: profile).contains { $0.id == late.id })
    }

    func testAColourFromANewerBuildKeepsTheHighlight() throws {
        let h = BookHighlight(series: SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "T", coverURL: nil),
                              chapterID: "c1", chapterTitle: "", section: 0, start: 0, end: 4, text: "abcd", color: .blue)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(h)) as? [String: Any])
        json["color"] = "teal"
        let decoded = try JSONDecoder().decode(BookHighlight.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(decoded.color, .yellow)
        XCTAssertEqual(decoded.id, h.id)
    }

    func testExportIsMarkdownInReadingOrder() {
        let series = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Tidewater", coverURL: nil)
        let later = BookHighlight(series: series, chapterID: "c1", chapterTitle: "", section: 1, start: 0, end: 9,
                                  text: "line one\nline two", note: "Ferry")
        let first = BookHighlight(series: series, chapterID: "c1", chapterTitle: "", section: 0, start: 40, end: 45, text: "tide")
        let bookmark = Bookmark(series: series, chapterID: "c1", chapterTitle: "", page: 0, needsUpload: false,
                                bookOffset: 10, excerpt: "The harbour")
        XCTAssertEqual(BookNotesExport.markdown(title: "Tidewater", highlights: [later, first], bookmarks: [bookmark]),
                       "# Tidewater\n\nBookmark: \u{201C}The harbour\u{2026}\u{201D}\n\n> tide\n\n> line one\n> line two\n\nFerry\n")
    }
}
