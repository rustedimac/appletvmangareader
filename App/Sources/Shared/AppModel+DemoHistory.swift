import Foundation
import MangaCore

extension AppModel {
    /// With `-demoServers -demoHistory`, reading on five "Demo Kavita"
    /// series spread over Today, Yesterday, Last 7 Days and Earlier, and a
    /// reading log for the last two weeks (each day's reading on one of
    /// the five series, today's on series 1 and 2) with the five series'
    /// genres, for Collection > History and Stats screenshots and UI tests. Times are relative to launch, so the
    /// groups stay the same whatever day the test runs.
    ///
    /// | Series | Read           | Chapters read |
    /// | ------ | -------------- | ------------- |
    /// | 1      | 2 hours ago    | 3             |
    /// | 2      | yesterday      | 1             |
    /// | 3      | 3 days ago     | 0 (Started)   |
    /// | 4      | 5 days ago     | 6             |
    /// | 5      | 20 days ago    | 2             |
    func installDemoHistory() {
        guard let server = servers.first(where: { $0.name == "Demo Kavita" }) else { return }
        let profile = activeProfile.id
        let now = Date()
        let calendar = Calendar.current
        func summary(_ n: Int) -> SeriesSummary {
            var s = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: String(n)),
                                  title: SampleLibraryServer.title(for: n), coverURL: nil, libraryID: "all")
            s.authors = SampleLibraryServer.authors(for: n)
            s.chapterCount = SampleLibraryServer.chapterCount(for: n)
            return s
        }
        let today = calendar.startOfDay(for: now)
        func at(daysAgo: Int, hour: Int) -> Date {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: today) ?? today
            return calendar.date(byAdding: .hour, value: hour, to: day) ?? day
        }
        // Today's entry stays before now even just after midnight.
        let readings: [(n: Int, when: Date, read: Int)] = [
            (1, max(today, now.addingTimeInterval(-2 * 3600)), 3),
            (2, at(daysAgo: 1, hour: 21), 1),
            (3, at(daysAgo: 3, hour: 19), 0),
            (4, at(daysAgo: 5, hour: 20), 6),
            (5, at(daysAgo: 20, hour: 18), 2),
        ]
        update { s in
            for r in readings {
                for c in 0..<r.read {
                    s.recordProgress(summary(r.n).ref, chapterID: "\(r.n)-\(c + 1)", page: 19, completed: true,
                                     profile: profile, now: r.when, series: summary(r.n))
                }
                s.recordProgress(summary(r.n).ref, chapterID: "\(r.n)-\(r.read + 1)", page: 4, completed: false,
                                 profile: profile, now: r.when, series: summary(r.n))
            }
            // Minutes per day for the chart, the tiles and the calendar:
            // most days of the last two weeks, today included (a streak of
            // 3). Each day's reading belongs to one of the five series, so
            // a day of the calendar lists it; today has two (series 1 for
            // two thirds of the time, then series 2).
            let minutes: [Int: Double] = [0: 18, 1: 42, 2: 25, 4: 12, 5: 55, 6: 8, 8: 30, 9: 20, 11: 64, 13: 15]
            for (daysAgo, m) in minutes {
                let first = daysAgo % 5 + 1
                let parts: [(n: Int, share: Double, hour: Int)] = daysAgo == 0
                    ? [(1, 2.0 / 3, 9), (2, 1.0 / 3, 12)] : [(first, 1, 12)]
                for part in parts {
                    let read = m * part.share
                    s.recordReading(ReadingDay(seconds: read * 60, pages: Int(read * 2.5), chapters: read > 30 ? 2 : 1),
                                    series: summary(part.n).ref, profile: profile, at: at(daysAgo: daysAgo, hour: part.hour),
                                    // Series 2 counts as a book, for Reading Patterns' Books.
                                    text: BookText(words: part.n == 2 ? Int(read * 210) : 0))
                }
            }
            // The five series' genres and tags, as their series pages
            // would have left them, for the Genres and Tags tally.
            // And their languages, for the Languages split: Japanese,
            // Korean and English. And their status and year, 1988 to 2020.
            // `-demoJapaneseGoal`: series 1, read today, is in Japanese too.
            let japanese = ProcessInfo.processInfo.arguments.contains("-demoJapaneseGoal")
            for n in 1...5 {
                s.noteFacets(SampleLibraryServer.genres(for: n) + SampleLibraryServer.tags(for: n), for: summary(n).ref)
                s.noteLanguage(n == 1 && japanese ? "ja" : ["ja", "ko", "en"][n % 3], for: summary(n).ref)
                s.noteRelease(status: SampleLibraryServer.status(for: n).title, year: 1980 + n * 8, for: summary(n).ref)
            }
            // `-demoRatings`: series 2 to 12 have stars, for Your Ratings.
            if ProcessInfo.processInfo.arguments.contains("-demoRatings") {
                for (n, stars) in zip(2..., [5, 5, 4, 4, 4, 4, 3, 3, 2, 5, 1]) {
                    s.setRating(stars, of: summary(n), profile: profile)
                }
            }
        }
    }

    /// With `-demoServers -demoHistory -demoHiddenStats`, one sitting of
    /// 2 hours 10 minutes and 1.2 km scrolled on "Demo Kavita" series 1,
    /// 45 days ago (outside the Week and Month ranges), and the series is
    /// from 1960: Marathon, Webtoon Distance and Time Traveler are unlocked
    /// on Stats, the other hidden stats stay locked. Series 6 is finished, for Finished by Library.
    func installDemoHiddenStats() {
        guard let server = servers.first(where: { $0.name == "Demo Kavita" }) else { return }
        let profile = activeProfile.id
        let when = Calendar.current.startOfDay(for: Date()).addingTimeInterval(-45 * 86_400 + 12 * 3600)
        update { s in
            s.recordReading(ReadingDay(seconds: 130 * 60, pages: 300, chapters: 4),
                            series: SeriesRef(serverID: server.id, seriesID: "1"), profile: profile, at: when,
                            metres: 1200)
            s.noteRelease(status: SampleLibraryServer.status(for: 1).title, year: 1960,
                          for: SeriesRef(serverID: server.id, seriesID: "1"))
            var done = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: "6"),
                                     title: SampleLibraryServer.title(for: 6), coverURL: nil, unreadCount: 0,
                                     libraryID: "all", categoryIDs: ["all", "short"])
            done.chapterCount = SampleLibraryServer.chapterCount(for: 6)
            for c in 1...SampleLibraryServer.chapterCount(for: 6) {
                s.recordProgress(done.ref, chapterID: "6-\(c)", page: 19, completed: true, profile: profile,
                                 now: when, series: done)
            }
        }
    }

    /// With `-demoServers -demoPickUpAgain`, "Demo Kavita" series 6 and 7
    /// were left mid-chapter 70 and 100 days ago, and series 8 was read
    /// 30 days ago: Home's Pick Up Again row lists 6, then 7.
    func installDemoPickUpAgain() {
        guard let server = servers.first(where: { $0.name == "Demo Kavita" }) else { return }
        let profile = activeProfile.id
        let now = Date()
        update { s in
            for (n, daysAgo) in [(6, 70.0), (7, 100.0), (8, 30.0)] {
                let series = SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: String(n)),
                                           title: SampleLibraryServer.title(for: n), coverURL: nil, libraryID: "all")
                s.recordProgress(series.ref, chapterID: "\(n)-1", page: 4, completed: false, profile: profile,
                                 now: now.addingTimeInterval(-daysAgo * 86_400), series: series)
            }
        }
    }
}
