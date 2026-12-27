import Foundation
import MangaCore

extension AppModel {
    /// With `-demoServers -demoFavorites`, favorites four "Demo Kavita"
    /// series with known sort values and adds two bookmarks, for the
    /// Favorites sort and Bookmarks UI tests.
    ///
    /// | Series                 | Favorited | Updated | Last read | Unread |
    /// | ---------------------- | --------- | ------- | --------- | ------ |
    /// | 1 Ember Chronicles 1   | 3rd       | oldest  | 2nd       | 4      |
    /// | 2 Harbor Chronicles 2  | newest    | 2nd     | never     | 1      |
    /// | 3 Lantern Chronicles 3 | oldest    | 3rd     | newest    | 9      |
    /// | 4 Meadow Chronicles 4  | 2nd       | newest  | never     | 6      |
    ///
    /// Bookmarks: series 1, Chapter 2, page 5; series 2, Chapter 1, page 1.
    /// With `-demoBookmarkNote` the first one also carries a note long
    /// enough to wrap past two lines on Apple TV, for the read-only note tests.
    /// `-demoLockedSince` adds one in series 3, whose library ("Every Third")
    /// is Blurred and Locked: only the server knows the series is in it.
    func installDemoFavoritesAndBookmarks() {
        guard let server = servers.first(where: { $0.name == "Demo Kavita" }) else { return }
        let profile = activeProfile.id
        let base = Date(timeIntervalSince1970: 1_750_000_000)
        func summary(_ n: Int) -> SeriesSummary {
            var s = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: String(n)),
                                  title: SampleLibraryServer.title(for: n),
                                  coverURL: SampleLibraryServer.coverBase?.appendingPathComponent("\(n).jpg"), libraryID: "all")
            s.authors = SampleLibraryServer.authors(for: n)
            return s
        }
        let favorited: [Int: Double] = [1: 2, 2: 4, 3: 1, 4: 3]
        let updated: [Int: Double] = [1: 1, 2: 3, 3: 2, 4: 4]
        let unread: [Int: Int] = [1: 4, 2: 1, 3: 9, 4: 6]
        update { s in
            for n in 1...4 {
                s.setFavorite(summary(n), true, profile: profile, now: base.addingTimeInterval(favorited[n]! * 3600))
                let detail = SeriesDetail(summary: summary(n), synopsis: nil, authors: SampleLibraryServer.authors(for: n), genres: [], status: nil,
                                          chapters: (0..<unread[n]!).map {
                                              Chapter(id: "\(n)-\($0 + 1)", seriesRef: summary(n).ref,
                                                      title: "Chapter \($0 + 1)", number: Double($0 + 1), pageCount: 20,
                                                      updatedAt: base.addingTimeInterval(updated[n]! * 86_400))
                                          })
                s.updateFavorite(from: detail, profile: profile, now: Date())
                // Due at once, so the new chapters load from the demo server.
                if ProcessInfo.processInfo.arguments.contains("-demoUpdates") {
                    s.markFavoriteRefreshed(summary(n).ref, profile: profile, now: .distantPast)
                }
            }
            s.recordProgress(summary(1).ref, chapterID: "1-1", page: 3, completed: false, profile: profile,
                             now: base.addingTimeInterval(10 * 86_400))
            s.recordProgress(summary(3).ref, chapterID: "3-1", page: 3, completed: false, profile: profile,
                             now: base.addingTimeInterval(20 * 86_400))
            s.setBookmark(Bookmark(series: summary(1), chapterID: "1-2", chapterTitle: "Chapter 2", chapterNumber: 2,
                                   page: 4, createdAt: base,
                                   note: ProcessInfo.processInfo.arguments.contains("-demoBookmarkNote") ? Self.demoBookmarkNote : ""),
                          true, profile: profile)
            s.setBookmark(Bookmark(series: summary(2), chapterID: "2-1", chapterTitle: "Chapter 1", chapterNumber: 1,
                                   page: 0, createdAt: base.addingTimeInterval(60)), true, profile: profile)
            if ProcessInfo.processInfo.arguments.contains("-demoLockedSince") {
                s.setBookmark(Bookmark(series: summary(3), chapterID: "3-1", chapterTitle: "Chapter 1", chapterNumber: 1,
                                       page: 1, createdAt: base.addingTimeInterval(120)), true, profile: profile)
                var rules = s.contentRules ?? ContentRules()
                rules.setLevel(.blurred, category: "short", server: server.id)
                s.setContentRules(rules)
            }
            // Every profile has the same bookmarks (ProfileSwitchUITests).
            for other in s.profiles where other.id != profile {
                for bookmark in s.bookmarks(profile: profile) { s.setBookmark(bookmark, true, profile: other.id) }
            }
        }
    }

    /// With `-demoServers -demoLists`, makes two lists from "Demo Kavita"
    /// series for UI tests and screenshots: "Weekend Reads" (series 2, 5
    /// and 1, in that order; 5 is not a favorite) and "Try Next" (series 6),
    /// and the smart list "Long Unread" (favorites with 5 or more unread
    /// chapters: series 4 and 3 with `-demoFavorites`, newest favorite first).
    func installDemoLists() {
        guard let server = servers.first(where: { $0.name == "Demo Kavita" }) else { return }
        let profile = activeProfile.id
        let base = Date(timeIntervalSince1970: 1_750_000_000)
        func summary(_ n: Int) -> SeriesSummary {
            SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: String(n)),
                          title: SampleLibraryServer.title(for: n), coverURL: nil, libraryID: "all")
        }
        update { s in
            guard let weekend = s.createReadingList(named: "Weekend Reads", profile: profile, now: base),
                  let next = s.createReadingList(named: "Try Next", profile: profile, now: base.addingTimeInterval(60))
            else { return }
            for (i, n) in [2, 5, 1].enumerated() {
                s.setSeries(summary(n), inReadingList: weekend.id, true, profile: profile,
                            now: base.addingTimeInterval(Double(i + 1) * 3600))
            }
            s.setSeries(summary(6), inReadingList: next.id, true, profile: profile, now: base.addingTimeInterval(7200))
            s.createSmartList(named: "Long Unread",
                              rules: SmartListRules(rules: [SmartListRule(field: .unread, comparison: .atLeast, number: 5)]),
                              profile: profile, now: base.addingTimeInterval(120))
            // List Order, so tests see the order the series were added in.
            s.setReadingListSort(ReadingListSort(key: .listOrder, ascending: true), list: weekend.id, profile: profile)
        }
    }

    /// With `-demoServers -demoHighlights`, a highlight in a book of each
    /// demo server, "Marked on <server>", for RemoveServerUITests.
    func installDemoHighlights() {
        let profile = activeProfile.id
        for server in servers {
            let series = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: "1"),
                                       title: SampleLibraryServer.title(for: 1), coverURL: nil, libraryID: "all")
            update {
                $0.setBookHighlight(BookHighlight(series: series, chapterID: "1-1", chapterTitle: "Chapter 1", section: 0,
                                                  start: 0, end: 6, text: "Marked on \(server.name)"), profile: profile)
            }
        }
    }

    #if os(iOS)
    /// With `-demoServers -demoWords`, saves 悩む from "Demo Kavita" series 1
    /// and 魚 from series 2 in the Word List, and marks 悩む sent to Anki.
    func installDemoWords() {
        guard let server = servers.first(where: { $0.name == "Demo Kavita" }) else { return }
        WordListModel.shared.bind(self)
        for (n, text, reading, meaning) in [(1, "悩む", "なやむ", "to be worried"), (2, "魚", "さかな", "fish")] {
            let series = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: String(n)),
                                       title: SampleLibraryServer.title(for: n), coverURL: nil, libraryID: "all")
            WordListModel.shared.save(.word(entryID: n, text: text, reading: reading, meanings: [meaning], meaningLanguage: "eng"),
                                      at: WordAppearance(series: series, chapterID: "\(n)-2", chapterTitle: "Chapter 2",
                                                         page: 0, sentence: text))
        }
        if let id = WordListModel.shared.list.entries.first(where: { $0.text == "悩む" })?.id {
            WordListModel.shared.markSentToAnki(id)
        }
    }
    #endif

    /// The note `-demoBookmarkNote` puts on the first demo bookmark.
    static let demoBookmarkNote = "Test note written on iPhone. It runs on well past two lines so the Apple TV row "
        + "has to grow to show all of it when the row is focused, and stay at two lines when it isn't. "
        + "A third sentence makes sure of that even on the widest screen, since a row there fits about a "
        + "hundred characters a line. The full text should read to the last word, ending here."
}
