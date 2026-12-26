import XCTest
@testable import MangaCore

/// On Deck: when the reader leaves an entry, what its second line says,
/// and how entries are kept per profile (docs/ON_DECK.md).
final class OnDeckTests: XCTestCase {
    private let ref = SeriesRef(serverID: UUID(uuidString: "00000000-0000-0000-0000-0000000000D1")!, seriesID: "7")

    private func chapter(_ title: String, number: Double? = nil, format: ContentFormat? = nil,
                         pages: Int = 30) -> Chapter {
        Chapter(id: "c", seriesRef: ref, title: title, number: 1, pageCount: pages, format: format,
                chapterNumber: number)
    }

    func testOnlyTheEndOfTheLastChapterClearsIt() {
        XCTAssertTrue(OnDeckRule.keeps(chapterFinished: false, isLastChapter: false))
        XCTAssertTrue(OnDeckRule.keeps(chapterFinished: true, isLastChapter: false))
        XCTAssertTrue(OnDeckRule.keeps(chapterFinished: false, isLastChapter: true))
        XCTAssertFalse(OnDeckRule.keeps(chapterFinished: true, isLastChapter: true))
    }

    /// The bar's hold menu > Mark as Read: on to the next chapter from its
    /// start, or off after the last one.
    func testMarkReadMovesOnOrClears() {
        let chapters = [1.0, 2, 3].map { n in
            Chapter(id: "c\(Int(n))", seriesRef: ref, title: "Chapter \(Int(n))", number: n, pageCount: 20,
                    chapterNumber: n)
        }
        let entry = OnDeckEntry(series: ref, title: "Series", author: "A", coverURL: nil, chapterID: "c2",
                                label: "Page 5 of 20", format: nil, closedAt: Date(timeIntervalSince1970: 0))
        let next = OnDeckRule.next(after: entry, chapters: chapters)
        XCTAssertEqual(next?.chapterID, "c3")
        XCTAssertEqual(next?.label, "Chapter 3")
        XCTAssertEqual(next?.title, "Series")
        var last = entry
        last.chapterID = "c3"
        XCTAssertNil(OnDeckRule.next(after: last, chapters: chapters))
        last.chapterID = "gone"
        XCTAssertNil(OnDeckRule.next(after: last, chapters: chapters))
    }

    /// Mark as Read with sync on queues a finished change: if the server
    /// call fails, the server's older unread copy doesn't win when the
    /// series loads again, and the change is pushed later.
    func testQueuedReadMarkBeatsTheServersOlderCopy() {
        let profile = UUID()
        var state = AppState()
        let now = Date(timeIntervalSince1970: 2_000_000)
        state.queuePending(PendingProgress(chapterID: "c3", page: 19, completed: true, at: now), for: ref, profile: profile)
        var serverCopy = Chapter(id: "c3", seriesRef: ref, title: "Chapter 3", number: 3, pageCount: 20, chapterNumber: 3)
        serverCopy.isRead = false
        serverCopy.lastPageRead = 4
        serverCopy.lastReadAt = now.addingTimeInterval(-3600)
        let detail = SeriesDetail(summary: SeriesSummary(ref: ref, title: "Series", coverURL: nil), synopsis: nil, authors: [], genres: [],
                                  status: nil, chapters: [serverCopy])
        let resolved = ProgressSync.reconcile(detail, pending: state.pending(ref, profile: profile))
        XCTAssertEqual(resolved.detail.chapters.first?.isRead, true)
        XCTAssertEqual(resolved.push.map(\.chapterID), ["c3"])
    }

    /// An offline Mark Previous as Read queues many finished marks: none is
    /// dropped for room, and a page change queued before stays too.
    func testFinishedMarksDontPushOutQueuedPages() {
        let profile = UUID()
        var state = AppState()
        let start = Date(timeIntervalSince1970: 1_000_000)
        state.queuePending(PendingProgress(chapterID: "c50", page: 7, completed: false, at: start), for: ref, profile: profile)
        for n in 1...40 {
            state.queuePending(PendingProgress(chapterID: "c\(n)", page: 19, completed: true, at: start.addingTimeInterval(1)),
                               for: ref, profile: profile)
        }
        let pending = state.pending(ref, profile: profile)
        XCTAssertEqual(pending.count, 41)
        XCTAssertTrue(pending.contains { $0.chapterID == "c50" && $0.page == 7 })
        // Page changes alone still keep only the newest 30.
        for n in 51...90 {
            state.queuePending(PendingProgress(chapterID: "c\(n)", page: 1, completed: false, at: start.addingTimeInterval(2)),
                               for: ref, profile: profile)
        }
        let after = state.pending(ref, profile: profile)
        XCTAssertEqual(after.filter { !$0.completed }.count, AppState.maxPendingPerSeries)
        XCTAssertEqual(after.filter(\.completed).count, 40)
        XCTAssertFalse(after.contains { $0.chapterID == "c50" })
    }

    func testNumberedChapters() {
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Whatever", number: 12), chapterCount: 40, page: 3, pageCount: 30),
                       "Chapter 12")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Chapter 10.5: Rain"), chapterCount: 40, page: 0, pageCount: 30),
                       "Chapter 10.5")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Vol.3 Ch.20 - The Bridge"), chapterCount: 40, page: 0,
                                        pageCount: 30), "Vol. 3 · Ch. 20")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Volume 2", number: 14), chapterCount: 40, page: 0, pageCount: 30),
                       "Vol. 2 · Ch. 14")
        // The same numbers trackers and Folder servers read.
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("第12話"), chapterCount: 40, page: 0, pageCount: 30), "Chapter 12")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("제5화"), chapterCount: 40, page: 0, pageCount: 30), "Chapter 5")
    }

    func testANumberTooBigForAChapterStillHasALabel() {
        let odd = chapter("The Storm", number: 1e20)
        XCTAssertEqual(OnDeckLabel.make(chapter: odd, chapterCount: 40, page: 0, pageCount: 30), "Chapter 1e+20")
        XCTAssertEqual(ChapterProgressStrip.label(for: odd, at: 0), "1e+20")
    }

    func testVolumesWithoutChapterNumbers() {
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Volume 3"), chapterCount: 8, page: 0, pageCount: 200),
                       "Volume 3")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Vol. 4"), chapterCount: 8, page: 0, pageCount: 200),
                       "Volume 4")
    }

    /// John's question (2026-12-05): a single book with no number shows the
    /// place in it instead.
    func testSingleBooksShowTheirPlace() {
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("The Lantern Keeper", pages: 180), chapterCount: 1, page: 41,
                                        pageCount: 180), "Page 42 of 180")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Notes", format: .pdf, pages: 12), chapterCount: 1, page: 99,
                                        pageCount: 12), "Page 12 of 12")
        let epub = chapter("A Quiet Harbor", format: .epub, pages: 20)
        XCTAssertEqual(OnDeckLabel.make(chapter: epub, chapterCount: 1, page: 4, pageCount: 20, percent: 42,
                                        sectionTitle: "The Storm"), "The Storm")
        XCTAssertEqual(OnDeckLabel.make(chapter: epub, chapterCount: 1, page: 4, pageCount: 20, percent: 42,
                                        sectionTitle: "  "), "42% read")
    }

    func testOtherTitlesShowAsTheyAre() {
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Special"), chapterCount: 20, page: 0, pageCount: 10),
                       "Special")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Extra 2"), chapterCount: 20, page: 0, pageCount: 10), "Extra 2")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("Level 99"), chapterCount: 20, page: 0, pageCount: 10), "Level 99")
        XCTAssertEqual(OnDeckLabel.make(chapter: chapter("12화 번외편"), chapterCount: 20, page: 0, pageCount: 10),
                       "12화 번외편")
    }

    func testAuthorLineKeepsTwoDistinctNames() {
        XCTAssertNil(OnDeckEntry.authorLine(nil))
        XCTAssertNil(OnDeckEntry.authorLine([" "]))
        XCTAssertEqual(OnDeckEntry.authorLine(["Mina Sato", "mina sato"]), "Mina Sato")
        XCTAssertEqual(OnDeckEntry.authorLine(["Mina Sato", "Ren Ito", "Third"]), "Mina Sato, Ren Ito")
    }

    /// The entry and the switch follow a profile, and the entry a server,
    /// that gets another id.
    func testEntryAndSwitchFollowNewIDs() {
        let me = UUID(), mine = UUID(), kid = UUID(), child = UUID(), server = UUID(), shared = UUID()
        let entry = OnDeckEntry(series: SeriesRef(serverID: server, seriesID: "1"), title: "Harbor Lights", author: nil,
                                coverURL: nil, chapterID: "c", label: "Chapter 3", format: nil,
                                closedAt: Date(timeIntervalSince1970: 0))
        let store = OnDeckStore(backing: InMemoryKeyValueStore())
        store.setEntry(entry, profile: me)
        store.setEnabled(false, profile: kid)
        store.apply(SyncRemap(servers: [server: shared], profiles: [me: mine, kid: child]))
        XCTAssertEqual(store.entry(profile: mine)?.series, SeriesRef(serverID: shared, seriesID: "1"))
        XCTAssertNil(store.entry(profile: me))
        XCTAssertFalse(store.isEnabled(profile: child))
        XCTAssertTrue(store.isEnabled(profile: mine))
    }

    func testStoreKeepsOneEntryPerProfileAndTheSwitch() {
        let backing = InMemoryKeyValueStore()
        let me = UUID(), kid = UUID()
        let entry = OnDeckEntry(series: ref, title: "Harbor Lights", author: "Mina Sato", coverURL: nil,
                                chapterID: "c", label: "Chapter 3", format: .epub, closedAt: Date(timeIntervalSince1970: 0))
        let store = OnDeckStore(backing: backing)
        XCTAssertTrue(store.isEnabled(profile: me))
        store.setEntry(entry, profile: me)
        XCTAssertEqual(OnDeckStore(backing: backing).entry(profile: me), entry, "kept across launches")
        XCTAssertNil(store.entry(profile: kid))
        XCTAssertTrue(entry.isEPUB)

        store.setEnabled(false, profile: me)
        let reloaded = OnDeckStore(backing: backing)
        XCTAssertFalse(reloaded.isEnabled(profile: me))
        XCTAssertNil(reloaded.entry(profile: me), "turning it off puts the entry away")
        XCTAssertTrue(reloaded.isEnabled(profile: kid))
    }

    func testSavedCoverLosesTheLoginKey() throws {
        let backing = InMemoryKeyValueStore()
        let me = UUID()
        var entry = OnDeckEntry(series: ref, title: "Harbor Lights", author: "Mina Sato",
                                coverURL: KeyedCovers.series("7").coverURL, chapterID: "c", label: "Chapter 3",
                                format: nil, closedAt: Date(timeIntervalSince1970: 0))
        OnDeckStore(backing: backing).setEntry(entry, profile: me)
        XCTAssertTrue(KeyedCovers.holdsKey(try XCTUnwrap(backing.data(forKey: OnDeckStore.key))))

        entry.coverURL = URL(string: "http://kavita.local:5000/api/Image/series-cover?seriesId=7")
        XCTAssertEqual(OnDeckStore(backing: backing).entry(profile: me), entry, "only the key goes")
        XCTAssertFalse(KeyedCovers.holdsKey(try XCTUnwrap(backing.data(forKey: OnDeckStore.key))))
    }

    func testUnreadableEntryCostsOnlyThatEntry() throws {
        let backing = InMemoryKeyValueStore()
        let me = UUID(), kid = UUID()
        let good = OnDeckEntry(series: ref, title: "Harbor Lights", author: nil, coverURL: nil, chapterID: "c",
                               label: "Chapter 3", format: nil, closedAt: Date(timeIntervalSince1970: 0))
        let store = OnDeckStore(backing: backing)
        store.setEntry(good, profile: me)
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: XCTUnwrap(backing.data(forKey: OnDeckStore.key)))
            as? [String: Any])
        var entries = try XCTUnwrap(json["entries"] as? [String: Any])
        entries[kid.uuidString] = ["title": 5]
        json["entries"] = entries
        backing.set(try JSONSerialization.data(withJSONObject: json), forKey: OnDeckStore.key)
        let reloaded = OnDeckStore(backing: backing)
        XCTAssertEqual(reloaded.entry(profile: me), good)
        XCTAssertNil(reloaded.entry(profile: kid))
    }

    /// John's rule (2026-12-06): Back re-reads the sentence; again within
    /// about 2 s of that press goes to the one before. A sentence starting
    /// on its own doesn't start the window.
    func testReadAloudBackRestartsThenGoesToThePreviousSentence() {
        let t = Date(timeIntervalSince1970: 1000)
        XCTAssertEqual(ReadAloudBackRule.window, 2)
        XCTAssertEqual(ReadAloudBackRule.action(lastPress: nil, now: t), .restartSentence, "first press")
        XCTAssertEqual(ReadAloudBackRule.action(lastPress: t, now: t + 0.4), .previousSentence, "double press")
        XCTAssertEqual(ReadAloudBackRule.action(lastPress: t, now: t + 1.9), .previousSentence)
        XCTAssertEqual(ReadAloudBackRule.action(lastPress: t, now: t + 2), .restartSentence, "the window's end restarts")
        XCTAssertEqual(ReadAloudBackRule.action(lastPress: t, now: t + 30), .restartSentence)
        XCTAssertEqual(ReadAloudBackRule.action(lastPress: t + 5, now: t), .restartSentence, "clock went back")
    }
}
