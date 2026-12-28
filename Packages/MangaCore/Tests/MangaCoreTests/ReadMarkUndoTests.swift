import XCTest
@testable import MangaCore

final class ReadMarkUndoTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(), seriesID: "1")
    private let profile = UUID()
    private var chapters: [Chapter] = []
    private var state = AppState()

    override func setUp() {
        chapters = (1...3).map { Chapter(id: "\($0)", seriesRef: ref, title: "Chapter \($0)", number: Double($0), pageCount: 20) }
        chapters[1].lastPageRead = 7
        state = AppState()
        state.markRead(ref, chapterIDs: ["1"], profile: profile)
    }

    private func mark(_ kind: ReadMarkUndo.Kind = .read) -> ReadMarkUndo {
        ReadMarkUndo(kind, chapters: Array(chapters[1...]), of: ref, in: state, profile: profile)
    }

    private func still(_ undo: ReadMarkUndo) -> Bool { undo.isStill(in: state, of: ref, profile: profile) }

    func testTheMarkItselfKeepsIt() {
        for (kind, make) in [(ReadMarkUndo.Kind.read, { (s: inout AppState) in s.markRead(self.ref, chapterIDs: ["2", "3"], profile: self.profile) }),
                             (.unread, { $0.markUnread(self.ref, chapterIDs: ["2", "3"], profile: self.profile) }),
                             (.seriesUnread, { $0.markSeriesUnread(self.ref, profile: self.profile) })] {
            setUp()
            let undo = mark(kind)
            XCTAssertTrue(still(undo), "not saved yet")
            make(&state)
            XCTAssertTrue(still(undo))
        }
    }

    func testReadingOnEndsIt() {
        let undo = mark()
        state.markRead(ref, chapterIDs: ["2", "3"], profile: profile)
        state.markRead(ref, chapterIDs: ["4"], profile: profile)
        XCTAssertFalse(still(undo))
    }

    func testAnotherPageEndsIt() {
        let undo = mark()
        state.markRead(ref, chapterIDs: ["2", "3"], profile: profile)
        var progress = state.progress(ref, profile: profile)!
        (progress.chapterID, progress.page) = ("3", 1)
        state.restoreProgress(ref, progress, profile: profile)
        XCTAssertFalse(still(undo))
    }

    func testTheSameMarksFromASyncDoNot() {
        let undo = mark()
        state.markRead(ref, chapterIDs: ["2", "3"], profile: profile)
        state.markRead(ref, chapterIDs: ["2"], profile: profile, now: .distantFuture)
        XCTAssertTrue(still(undo))
    }

    func testAnotherProfileDoesNotCount() {
        let undo = mark()
        state.markRead(ref, chapterIDs: ["2", "3"], profile: profile)
        state.markRead(ref, chapterIDs: ["9"], profile: UUID())
        XCTAssertTrue(still(undo))
    }

    func testTheServersCopy() {
        var server = chapters
        XCTAssertTrue(mark().isStill(on: server), "the mark hasn't arrived")
        server[1].isRead = true
        server[2].isRead = true
        XCTAssertTrue(mark().isStill(on: server))
        XCTAssertFalse(mark(.unread).isStill(on: server), "read again elsewhere")
        server[1].isRead = false
        server[1].lastPageRead = 12
        XCTAssertFalse(mark().isStill(on: server), "read on elsewhere")
        XCTAssertFalse(mark().isStill(on: []), "gone there")
    }
}
