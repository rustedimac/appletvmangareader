import XCTest
@testable import MangaCore

final class BookCursorTests: XCTestCase {
    func testForwardWithinAndAcrossSections() {
        var c = BookCursor(section: 0, page: 0)
        XCTAssertEqual(c.forward(pageCounts: [0: 2], sectionCount: 3), .moved)
        XCTAssertEqual(c, BookCursor(section: 0, page: 1))
        XCTAssertEqual(c.forward(pageCounts: [0: 2], sectionCount: 3), .needsSection(1, toEnd: false))
        XCTAssertEqual(c, BookCursor(section: 0, page: 1), "doesn't move until the section is laid out")
        XCTAssertEqual(c.forward(pageCounts: [0: 2, 1: 3], sectionCount: 3), .moved)
        XCTAssertEqual(c, BookCursor(section: 1, page: 0))
    }

    func testForwardSkipsEmptySectionsAndStopsAtEnd() {
        var c = BookCursor(section: 0, page: 0)
        XCTAssertEqual(c.forward(pageCounts: [0: 1, 1: 0, 2: 1], sectionCount: 3), .moved)
        XCTAssertEqual(c, BookCursor(section: 2, page: 0))
        XCTAssertEqual(c.forward(pageCounts: [0: 1, 1: 0, 2: 1], sectionCount: 3), .atEnd)
        XCTAssertTrue(c.isAtEnd(pageCounts: [0: 1, 1: 0, 2: 1], sectionCount: 3))
    }

    func testBackwardOpensPreviousSectionOnLastPage() {
        var c = BookCursor(section: 2, page: 0)
        XCTAssertEqual(c.backward(pageCounts: [2: 1]), .needsSection(1, toEnd: true))
        XCTAssertEqual(c.backward(pageCounts: [1: 4, 2: 1]), .moved)
        XCTAssertEqual(c, BookCursor(section: 1, page: 3))
        c = BookCursor(section: 0, page: 0)
        XCTAssertEqual(c.backward(pageCounts: [0: 3]), .atStart)
    }

    func testFractionRoundTripsAcrossRelayout() {
        let c = BookCursor(section: 0, page: 3)
        let f = c.fraction(pageCount: 10)
        XCTAssertEqual(BookCursor.page(forFraction: f, pageCount: 10), 3)
        // Bigger text: twice the pages, same place in the text.
        XCTAssertEqual(BookCursor.page(forFraction: f, pageCount: 20), 6)
        XCTAssertEqual(BookCursor.page(forFraction: 0.99, pageCount: 1), 0)
        XCTAssertEqual(BookCursor.page(forFraction: 1.5, pageCount: 4), 3)
    }

    func testResumeUsesFractionOnlyForSameSection() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        let chapter = Chapter(id: "9", seriesRef: ref, title: "Book", number: 1, pageCount: 12, lastPageRead: 4,
                              format: .epub)
        XCTAssertEqual(BookPositionStore.resume(chapter: chapter, saved: BookPosition(section: 4, fraction: 0.5), sectionCount: 12).fraction, 0.5)
        let other = BookPositionStore.resume(chapter: chapter, saved: BookPosition(section: 2, fraction: 0.5), sectionCount: 12)
        XCTAssertEqual(other.section, 4)
        XCTAssertEqual(other.fraction, 0)
        var read = chapter
        read.isRead = true
        XCTAssertEqual(BookPositionStore.resume(chapter: read, saved: nil, sectionCount: 12).section, 0)
        let end = BookPositionStore.resume(chapter: read, saved: BookPositionStore.end(sectionCount: 12), sectionCount: 12)
        XCTAssertEqual(end.section, 0, "finished: starts over")
        XCTAssertEqual(end.fraction, 0)
        let back = BookPositionStore.resume(chapter: read, saved: BookPosition(section: 3, fraction: 0.5), sectionCount: 12)
        XCTAssertEqual(back.section, 3, "went back after the end")
        XCTAssertEqual(back.fraction, 0.5)
        let saved = BookPosition(section: 3, fraction: 0.5)
        read.lastReadAt = saved.updatedAt.addingTimeInterval(5)
        XCTAssertEqual(BookPositionStore.resume(chapter: read, saved: saved, sectionCount: 12).section, 3, "this device's own save")
        read.lastReadAt = saved.updatedAt.addingTimeInterval(3600)
        XCTAssertEqual(BookPositionStore.resume(chapter: read, saved: saved, sectionCount: 12).section, 0, "finished on another device")
    }

    func testGoingOnToTheNextBookKeepsItsPlace() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        let half = Chapter(id: "9", seriesRef: ref, title: "Book", number: 2, pageCount: 12, lastPageRead: 4, format: .epub)
        XCTAssertEqual(BookPositionStore.goingOn(to: half, leftAt: nil, saved: nil, hasRead: false)?.lastPageRead, 4)
        XCTAssertEqual(BookPositionStore.goingOn(to: half, leftAt: 7, saved: BookPosition(section: 7, fraction: 0.5), hasRead: false)?.lastPageRead, 7, "read on in this session")
        XCTAssertNil(BookPositionStore.goingOn(to: half, leftAt: 0, saved: nil, hasRead: true), "finished in this session")
        XCTAssertNil(BookPositionStore.goingOn(to: half, leftAt: nil, saved: BookPositionStore.end(sectionCount: 1), hasRead: false),
                     "finished, then marked unread, or not tracked")
        var read = half
        read.isRead = true
        XCTAssertNil(BookPositionStore.goingOn(to: read, leftAt: nil, saved: nil, hasRead: false), "finished")
    }

    func testFirstOpenHasNoPlaceAnywhere() {
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        var chapter = Chapter(id: "9", seriesRef: ref, title: "Book", number: 1, pageCount: 12, format: .epub)
        XCTAssertTrue(BookPositionStore.isFirstOpen(chapter: chapter, saved: nil))
        XCTAssertFalse(BookPositionStore.isFirstOpen(chapter: chapter, saved: BookPosition(section: 0, fraction: 0)),
                       "closed on the cover: opens there again")
        chapter.lastPageRead = 2
        XCTAssertFalse(BookPositionStore.isFirstOpen(chapter: chapter, saved: nil))
        chapter.lastPageRead = 0
        chapter.isRead = true
        XCTAssertFalse(BookPositionStore.isFirstOpen(chapter: chapter, saved: nil))
    }

    func testPositionStoreIsPerProfileAndCapped() {
        let store = BookPositionStore(backing: InMemoryKeyValueStore())
        let ref = SeriesRef(serverID: UUID(), seriesID: "1")
        let chapter = Chapter(id: "9", seriesRef: ref, title: "Book", number: 1, pageCount: 12)
        let a = UUID(), b = UUID()
        store.setPosition(BookPosition(section: 3, fraction: 0.25), profile: a, chapter: chapter)
        XCTAssertEqual(store.position(profile: a, chapter: chapter)?.section, 3)
        XCTAssertNil(store.position(profile: b, chapter: chapter))

        let backing = InMemoryKeyValueStore()
        let capped = BookPositionStore(backing: backing)
        for i in 0..<(BookPositionStore.limit + 5) {
            let ch = Chapter(id: "\(i)", seriesRef: ref, title: "", number: 0, pageCount: 1)
            capped.setPosition(BookPosition(section: 0, fraction: 0, updatedAt: Date(timeIntervalSince1970: Double(i))),
                               profile: a, chapter: ch)
        }
        let reloaded = BookPositionStore(backing: backing)
        let newest = Chapter(id: "\(BookPositionStore.limit + 4)", seriesRef: ref, title: "", number: 0, pageCount: 1)
        let oldest = Chapter(id: "0", seriesRef: ref, title: "", number: 0, pageCount: 1)
        XCTAssertNotNil(reloaded.position(profile: a, chapter: newest))
        XCTAssertNil(reloaded.position(profile: a, chapter: oldest))
    }

    /// A profile that gets another id (the first iCloud sync, a restore)
    /// keeps its places in books; other profiles' stay where they are. A
    /// server can get another id with it, or on its own.
    func testPlacesFollowNewIDs() {
        let backing = InMemoryKeyValueStore()
        let store = BookPositionStore(backing: backing)
        let server = UUID(), shared = UUID(), kept = UUID()
        func chapter(_ id: String, on server: UUID) -> Chapter {
            Chapter(id: id, seriesRef: SeriesRef(serverID: server, seriesID: "1|x"), title: "Book", number: 1, pageCount: 12)
        }
        func place(_ section: Int, at time: Double) -> BookPosition {
            BookPosition(section: section, fraction: 0.5, updatedAt: Date(timeIntervalSince1970: time))
        }
        let old = UUID(), new = UUID(), other = UUID()
        store.setPosition(place(1, at: 10), profile: old, chapter: chapter("a", on: server))
        store.setPosition(place(2, at: 20), profile: old, chapter: chapter("newer", on: server))
        store.setPosition(place(3, at: 10), profile: new, chapter: chapter("newer", on: shared))
        store.setPosition(place(4, at: 10), profile: old, chapter: chapter("older", on: server))
        store.setPosition(place(5, at: 20), profile: new, chapter: chapter("older", on: shared))
        store.setPosition(place(6, at: 10), profile: other, chapter: chapter("a", on: server))
        store.setPosition(place(7, at: 10), profile: other, chapter: chapter("a", on: kept))

        store.apply(SyncRemap(servers: [server: shared], profiles: [old: new]))

        let saved = BookPositionStore(backing: backing)
        XCTAssertEqual(saved.position(profile: new, chapter: chapter("a", on: shared)), place(1, at: 10))
        XCTAssertEqual(saved.position(profile: new, chapter: chapter("newer", on: shared))?.section, 2)
        XCTAssertEqual(saved.position(profile: new, chapter: chapter("older", on: shared))?.section, 5)
        XCTAssertEqual(saved.position(profile: other, chapter: chapter("a", on: shared))?.section, 6)
        XCTAssertEqual(saved.position(profile: other, chapter: chapter("a", on: kept))?.section, 7)
        XCTAssertNil(saved.position(profile: old, chapter: chapter("a", on: server)))
    }
}
