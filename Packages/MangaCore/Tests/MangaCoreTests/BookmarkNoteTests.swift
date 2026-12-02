import XCTest
@testable import MangaCore

/// Notes on bookmarks: saved per profile, kept through server syncs,
/// searchable.
final class BookmarkNoteTests: XCTestCase {
    private let kavita = ServerConfig(kind: .kavita, name: "Kavita", baseURL: URL(string: "http://kavita.local")!)

    private func bookmark(_ chapter: String = "c1", page: Int = 3, title: String = "Chapter 1",
                          note: String = "", needsUpload: Bool = false) -> Bookmark {
        let series = SeriesSummary(ref: SeriesRef(serverID: kavita.id, seriesID: "7"), title: "Harbor Lights",
                                   coverURL: nil)
        return Bookmark(series: series, chapterID: chapter, chapterTitle: title, page: page,
                        needsUpload: needsUpload, note: note)
    }

    func testNoteIsSavedTrimmedToNothingAndCapped() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        let b = bookmark()
        state.setBookmark(b, true, profile: me)
        state.setBookmarkNote("The lighthouse scene\nreread later", bookmarkID: b.id, profile: me)
        XCTAssertEqual(state.bookmarks(profile: me).first?.note, "The lighthouse scene\nreread later")
        state.setBookmarkNote("  \n ", bookmarkID: b.id, profile: me)
        XCTAssertEqual(state.bookmarks(profile: me).first?.note, "")
        state.setBookmarkNote(String(repeating: "a", count: 900), bookmarkID: b.id, profile: me)
        XCTAssertEqual(state.bookmarks(profile: me).first?.note.count, TextLimit.bookmarkNote.max)
    }

    func testNotesBelongToTheProfile() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        let kid = UUID()
        let b = bookmark()
        state.setBookmark(b, true, profile: me)
        state.setBookmark(b, true, profile: kid)
        state.setBookmarkNote("mine", bookmarkID: b.id, profile: me)
        XCTAssertEqual(state.bookmarks(profile: kid).first?.note, "")
    }

    func testServerSyncKeepsTheNote() {
        let local = [bookmark(note: "keep me"), bookmark("c2", page: 0, note: "chapter note")]
        let page = BookmarkSync.merge(local: local,
                                      server: [ServerBookmark(seriesID: "7", chapterID: "c1", page: 3)],
                                      granularity: .page)
        XCTAssertEqual(page.map(\.note), ["keep me"])
        let chapter = BookmarkSync.merge(local: local,
                                         server: [ServerBookmark(seriesID: "7", chapterID: "c2", page: nil)],
                                         granularity: .chapter)
        XCTAssertEqual(chapter.map(\.note), ["chapter note"])
    }

    func testNoteRoundTripsAndOlderDataHasNone() throws {
        let b = bookmark(note: "Ending twist")
        let data = try JSONEncoder().encode(b)
        XCTAssertEqual(try JSONDecoder().decode(Bookmark.self, from: data).note, "Ending twist")
        let plain = try JSONSerialization.jsonObject(with: JSONEncoder().encode(bookmark())) as? [String: Any]
        XCTAssertNil(plain?["note"], "an empty note isn't written")
        XCTAssertEqual(try JSONDecoder().decode(Bookmark.self, from: JSONEncoder().encode(bookmark())).note, "")
    }

    func testNoteTravelsInBackups() throws {
        var source = AppState.initial()
        let me = source.activeProfile!.id
        source.servers.append(kavita)
        let b = bookmark(note: "Panel with the map")
        source.setBookmark(b, true, profile: me)
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))
        var fresh = AppState.initial()
        fresh.profiles = source.profiles
        fresh.activeProfileID = me
        SyncMapper.apply(MangaBackup.restorePatch(state: fresh, backup: backup), to: &fresh)
        XCTAssertEqual(fresh.bookmarks(profile: me).first?.note, "Panel with the map")
    }

    func testSearchMatchesNoteChapterSeriesAndPage() {
        let b = bookmark(title: "Chapter 4: Storm", note: "Café scene with Mira")
        XCTAssertTrue(b.matches(""))
        XCTAssertTrue(b.matches("cafe"), "accents ignored")
        XCTAssertTrue(b.matches("MIRA"), "case ignored")
        XCTAssertTrue(b.matches("storm mira"), "every word, any field")
        XCTAssertTrue(b.matches("harbor"))
        XCTAssertTrue(b.matches("page 4"))
        XCTAssertFalse(b.matches("storm dragon"))
    }

    func testNoteLimit() {
        XCTAssertEqual(TextLimit.bookmarkNote.max, 500)
        XCTAssertTrue(TextLimit.bookmarkNote.showsCounter)
    }
}
