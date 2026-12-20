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

    func testServerHighlightsDecideForTheOnesTheyKnow() throws {
        var s = AppState.initial()
        let profile = s.profiles[0].id
        let series = SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "1"), title: "Tidewater", coverURL: nil)
        func local(_ start: Int, server: Int? = nil, text: String = "words") -> BookHighlight {
            BookHighlight(series: series, chapterID: "c1", chapterTitle: "One", section: 0, start: start, end: start + 5,
                          text: text, serverID: server)
        }
        let unsent = local(0), kept = local(10, server: 1), gone = local(20, server: 2), moved = local(30, server: 3)
        let otherChapter = BookHighlight(series: series, chapterID: "c2", chapterTitle: "", section: 0, start: 0, end: 4,
                                         text: "else", serverID: 9)
        for h in [unsent, kept, gone, moved, otherChapter] { s.setBookHighlight(h, profile: profile) }
        func remote(_ id: Int, _ text: String = "words", note: String = "") -> ServerBookHighlight {
            ServerBookHighlight(id: id, section: 0, path: "//body/p[1]", endPath: "//body/p[1]", text: text, note: note,
                                color: .pink, createdAt: Date())
        }
        s.mergeServerHighlights([remote(1, note: "From Kavita"), remote(3, "other words"), remote(4)], series: series,
                                chapterID: "c1", chapterTitle: "One", profile: profile)
        let all = s.bookHighlights(profile: profile)
        XCTAssertNotNil(all.first { $0.id == unsent.id }, "not sent yet: stays")
        XCTAssertNil(all.first { $0.id == gone.id }, "removed on the server: removed here")
        XCTAssertNotNil(all.first { $0.id == otherChapter.id }, "another chapter isn't touched")
        let k = try XCTUnwrap(all.first { $0.id == kept.id })
        XCTAssertEqual([k.color.rawValue, k.note], ["pink", "From Kavita"])
        XCTAssertTrue(k.isPlaced, "same words: keeps its place")
        XCTAssertFalse(try XCTUnwrap(all.first { $0.id == moved.id }).isPlaced, "new words: placed again from the page")
        let added = try XCTUnwrap(all.first { $0.serverID == 4 })
        XCTAssertEqual([added.start, added.end], [-1, -1])
        XCTAssertEqual(all.count, 5)
    }

    func testKavitaAnnotationCarriesTheNoteAndSlot() throws {
        let h = BookHighlight(series: SeriesSummary(ref: SeriesRef(serverID: UUID(), seriesID: "7"), title: "T", coverURL: nil),
                              chapterID: "42", chapterTitle: "", section: 3, start: 0, end: 4, text: "tide", color: .yellow,
                              note: "a < b", serverID: 5, path: "//body/p[2]", endPath: "//body/p[3]")
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(KavitaAnnotationDTO(h, volumeID: "9")))
                                 as? [String: Any])
        XCTAssertEqual(json["selectedSlotIndex"] as? Int, 2, "yellow is Kavita's third slot")
        XCTAssertEqual(json["xPath"] as? String, "//body/p[2]")
        XCTAssertEqual(json["commentHtml"] as? String, "<p>a &lt; b</p>")
        XCTAssertEqual(json["comment"] as? String, #"{"ops":[{"insert":"a < b\n"}]}"#)
        XCTAssertEqual([json["chapterId"], json["volumeId"], json["seriesId"], json["pageNumber"]] as? [Int], [42, 9, 7, 3])
        var back = KavitaAnnotationDTO(h, volumeID: "9")
        back.commentPlainText = "a &lt; b &amp;amp; c"
        XCTAssertEqual(back.note, "a < b &amp; c", "Kavita's escapes undone once")
    }
}
