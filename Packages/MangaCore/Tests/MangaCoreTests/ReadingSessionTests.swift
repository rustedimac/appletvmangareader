import XCTest
@testable import MangaCore

/// The per-series side of the reading log: sittings, what they add up to
/// per series, and who may see which series' name (Collection > Stats).
final class ReadingSessionTests: XCTestCase {
    private var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "America/New_York")!
        return c
    }

    private func date(_ day: Int, _ hour: Int, _ minute: Int = 0, month: Int = 12) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))!
    }

    private let server = ServerConfig(kind: .kavita, name: "Shelf", baseURL: URL(string: "http://shelf.example")!)

    private func series(_ id: String) -> SeriesSummary {
        SeriesSummary(ref: SeriesRef(serverID: server.id, seriesID: id), title: "Series \(id)", coverURL: nil)
    }

    // MARK: Sittings

    func testPageTurnsCloseTogetherAreOneSitting() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 60, pages: 2), series: "s|1", at: date(5, 20, 1), calendar: calendar)
        a.add(ReadingDay(seconds: 120, pages: 3), series: "s|1", at: date(5, 20, 4), calendar: calendar)
        a.add(ReadingDay(seconds: 30, pages: 1, chapters: 1), series: "s|1", at: date(5, 20, 12), calendar: calendar)
        XCTAssertEqual(a.sessions(on: "2026-12-05"),
                       [ReadingSession(series: 0, start: 20 * 60, end: 20 * 60 + 12, seconds: 210, pages: 6, chapters: 1)])
        XCTAssertEqual(a.day("2026-12-05"), ReadingDay(seconds: 210, pages: 6, chapters: 1), "day totals as before")
    }

    func testALongPauseOrAnotherSeriesStartsANewSitting() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 60, pages: 2), series: "s|1", at: date(5, 9, 0), calendar: calendar)
        a.add(ReadingDay(seconds: 60, pages: 2), series: "s|1", at: date(5, 9, 30), calendar: calendar)
        a.add(ReadingDay(seconds: 60, pages: 2), series: "s|2", at: date(5, 9, 32), calendar: calendar)
        let sittings = a.sessions(on: "2026-12-05")
        XCTAssertEqual(sittings.map(\.series), [0, 0, 1])
        XCTAssertEqual(sittings.map(\.start), [539, 569, 571])
        XCTAssertEqual(a.seriesKeys, ["s|1", "s|2"])
    }

    func testASittingStaysInsideItsDay() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 100, pages: 1), series: "s|1", at: date(5, 23, 59), calendar: calendar)
        a.add(ReadingDay(seconds: 100, pages: 1), series: "s|1", at: date(6, 0, 1), calendar: calendar)
        XCTAssertEqual(a.sessions(on: "2026-12-05").count, 1)
        XCTAssertEqual(a.sessions(on: "2026-12-06"), [ReadingSession(series: 0, start: 0, end: 1, seconds: 100, pages: 1)])
    }

    func testReadingWithoutASeriesOnlyCountsTowardTheDay() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 60, pages: 2), at: date(5, 9), calendar: calendar)
        XCTAssertEqual(a.sessions, [:])
        XCTAssertEqual(a.total.pages, 2)
    }

    func testTotalsPerSeriesAndRange() {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 600, pages: 20), series: "s|1", at: date(3, 9), calendar: calendar)
        a.add(ReadingDay(seconds: 300, pages: 10), series: "s|2", at: date(4, 9), calendar: calendar)
        a.add(ReadingDay(seconds: 100, pages: 5), series: "s|1", at: date(5, 9), calendar: calendar)
        XCTAssertEqual(a.readingBySeries(), ["s|1": ReadingDay(seconds: 700, pages: 25),
                                             "s|2": ReadingDay(seconds: 300, pages: 10)])
        XCTAssertEqual(a.readingBySeries(from: "2026-12-04", through: "2026-12-04"),
                       ["s|2": ReadingDay(seconds: 300, pages: 10)])
        XCTAssertEqual(a.longestSession?.day, "2026-12-03")
        XCTAssertEqual(a.longestSession?.session.seconds, 600)
    }

    // MARK: Saving

    func testSittingsSaveAsShortListsAndReadBack() throws {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 61.4, pages: 2, chapters: 1), series: "s|1", at: date(5, 20, 1), calendar: calendar)
        let data = try JSONEncoder().encode(a)
        let json = try XCTUnwrap(String(data: data, encoding: .utf8))
        XCTAssertTrue(json.contains("[[0,1200,1201,61,2,1]]"), json)
        let back = try JSONDecoder().decode(ReadingActivity.self, from: data)
        XCTAssertEqual(back.seriesKeys, ["s|1"])
        XCTAssertEqual(back.sessions(on: "2026-12-05"),
                       [ReadingSession(series: 0, start: 1200, end: 1201, seconds: 61, pages: 2, chapters: 1)])
    }

    func testALogSavedBeforeSittingsStillReads() throws {
        let json = #"{"deviceID":"tv","days":{"2026-11-30":{"tv":{"seconds":5,"pages":1,"chapters":0}}}}"#
        let a = try JSONDecoder().decode(ReadingActivity.self, from: Data(json.utf8))
        XCTAssertEqual(a.sessions, [:])
        XCTAssertEqual(a.seriesKeys, [])
        XCTAssertEqual(a.total.pages, 1)
        let again = try XCTUnwrap(String(data: JSONEncoder().encode(a), encoding: .utf8))
        XCTAssertFalse(again.contains("sessions"), "nothing new is written until there is something to write")
    }

    func testADamagedSittingCostsOnlyItself() throws {
        let json = """
        {"deviceID":"tv","days":{},"seriesKeys":["s|1"],
         "sessions":{"2026-12-05":{"tv":[[0,600,610,300,9,0],[7,600,610,300,9,0],"junk",[0,2000,10,1,1,1]]},
                     "someday":{"tv":[[0,1,2,3,4,5]]},
                     "2026-12-06":{"tv":["junk"]}}}
        """
        let a = try JSONDecoder().decode(ReadingActivity.self, from: Data(json.utf8))
        XCTAssertEqual(a.sessions, ["2026-12-05": ["tv": [
            ReadingSession(series: 0, start: 600, end: 610, seconds: 300, pages: 9),
            ReadingSession(series: 7, start: 600, end: 610, seconds: 300, pages: 9),
        ]]])
        XCTAssertEqual(a.seriesKeys, ["s|1", "", "", "", "", "", "", ""],
                       "a sitting past the end of the list keeps its time as a forgotten series")
        XCTAssertNil(a.seriesKey(of: a.sessions["2026-12-05"]!["tv"]![1]))
        XCTAssertEqual(a.readingBySeries()[""]?.seconds, 300)
    }

    /// Losing the series list (a build that never wrote it, or damage)
    /// keeps every sitting's time; only the names are gone.
    func testALostSeriesListKeepsTheTime() throws {
        let json = """
        {"deviceID":"tv","days":{},"sessions":{"2026-12-05":{"tv":[[0,600,610,300,9,0],[1,700,705,120,4,0]]}}}
        """
        let a = try JSONDecoder().decode(ReadingActivity.self, from: Data(json.utf8))
        XCTAssertEqual(a.seriesKeys, ["", ""])
        XCTAssertEqual(a.readingBySeries(), ["": ReadingDay(seconds: 420, pages: 13)])
        let wild = """
        {"deviceID":"tv","days":{},"sessions":{"2026-12-05":{"tv":[[4000000000,600,610,300,9,0]]}}}
        """
        XCTAssertTrue(try JSONDecoder().decode(ReadingActivity.self, from: Data(wild.utf8)).seriesKeys.isEmpty)
    }

    /// The log lives in UserDefaults, about 1 MB for everything on Apple
    /// TV. A heavy year of reading (six sittings a day over forty series)
    /// has to stay a small part of that.
    func testAHeavyYearStaysSmall() throws {
        var a = ReadingActivity(deviceID: "7D2C1E4F-0000-4A7B-9C3D-0000000000D1")
        let start = date(1, 8, month: 1)
        for day in 0..<365 {
            for sitting in 0..<6 {
                let at = start.addingTimeInterval(Double(day) * 86_400 + Double(sitting) * 7_200)
                a.add(ReadingDay(seconds: 1_500, pages: 60, chapters: 3),
                      series: "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|\((day + sitting) % 40)", at: at, calendar: calendar)
            }
        }
        let bytes = try JSONEncoder().encode(a).count
        XCTAssertLessThan(bytes, 120_000, "\(bytes) bytes")
    }

    /// Three heavy years: the two finished ones save compressed, one block
    /// a year, and every sitting comes back. The same log saves the same
    /// bytes, and a damaged block costs only its own year.
    func testFinishedYearsSaveCompressedAndKeepEverything() throws {
        ReadingActivity.writesArchive = true
        defer { ReadingActivity.writesArchive = false }
        var a = ReadingActivity(deviceID: "7D2C1E4F-0000-4A7B-9C3D-0000000000D1")
        let start = calendar.date(from: DateComponents(year: 2024, month: 1, day: 1, hour: 8))!
        for day in 0..<(365 * 3) {
            for sitting in 0..<6 {
                let at = start.addingTimeInterval(Double(day) * 86_400 + Double(sitting) * 7_200 + Double(day % 17) * 61)
                a.add(ReadingDay(seconds: Double(1_500 + sitting * 37 + day % 13), pages: 60, chapters: 3),
                      series: "5A1D2C3B-AAAA-4E5F-8A9B-00000000000A|\((day * 7 + sitting * 3) % 40)", at: at, calendar: calendar)
            }
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(a)
        let back = try JSONDecoder().decode(ReadingActivity.self, from: data)
        XCTAssertEqual(back, a, "every day and sitting comes back")
        XCTAssertEqual(try encoder.encode(back), data, "the same log saves the same bytes")

        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let archive = try XCTUnwrap(object["archive"] as? [String: String])
        XCTAssertEqual(archive.keys.sorted(), ["2024", "2025"])
        XCTAssertTrue((object["days"] as? [String: Any])?.keys.allSatisfy { $0.hasPrefix("2026") } == true, "the newest year stays plain")
        // Plain, three such years are about 320 KB; each finished year
        // adds about 22 KB on top of the plain newest one (about 108 KB).
        XCTAssertLessThan(data.count, 160_000, "\(data.count) bytes")

        var damaged = object
        damaged["archive"] = ["2024": Data("not lzfse".utf8).base64EncodedString(), "2025": archive["2025"]!]
        let partial = try JSONDecoder().decode(ReadingActivity.self, from: JSONSerialization.data(withJSONObject: damaged))
        XCTAssertFalse(partial.days.keys.contains { $0.hasPrefix("2024") })
        XCTAssertEqual(partial.days.filter { !$0.key.hasPrefix("2024") }, a.days.filter { !$0.key.hasPrefix("2024") })
        XCTAssertEqual(partial.sessions.filter { !$0.key.hasPrefix("2024") }, a.sessions.filter { !$0.key.hasPrefix("2024") })
        XCTAssertEqual(partial.seriesKeys, a.seriesKeys)

        // Switched off (as shipped for now): every year saves plain again,
        // which any build reads.
        ReadingActivity.writesArchive = false
        let plain = try XCTUnwrap(JSONSerialization.jsonObject(with: encoder.encode(back)) as? [String: Any])
        XCTAssertNil(plain["archive"])
        XCTAssertEqual(try JSONDecoder().decode(ReadingActivity.self, from: JSONSerialization.data(withJSONObject: plain)), a)
    }

    // MARK: State

    func testClearingEmptiesTheSittingsToo() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.recordReading(ReadingDay(seconds: 60, pages: 2), series: series("1").ref, profile: me,
                            at: date(5, 9), calendar: calendar)
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.sessions.count, 1)
        state.clearHistoryAndStats(profile: me)
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.sessions, [:])
        XCTAssertEqual(state.profileData[me.uuidString]?.activity?.seriesKeys, [])
    }

    func testRemovingAServerKeepsTheTimeButForgetsTheSeries() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.servers.append(server)
        state.recordReading(ReadingDay(seconds: 60, pages: 2), series: series("1").ref, profile: me,
                            at: date(5, 9), calendar: calendar)
        state.removeServer(server.id)
        let activity = state.profileData[me.uuidString]?.activity
        XCTAssertEqual(activity?.seriesKeys, [""])
        XCTAssertEqual(activity?.readingBySeries(), ["": ReadingDay(seconds: 60, pages: 2)])
    }

    private func stateWithReading() -> (AppState, UUID) {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.servers.append(server)
        for (id, minutes) in [("1", 30.0), ("2", 50.0), ("3", 10.0)] {
            let s = series(id)
            state.recordProgress(s.ref, chapterID: "c1", page: 2, completed: false, profile: me,
                                 now: date(5, 9), series: s)
            state.recordReading(ReadingDay(seconds: minutes * 60, pages: 5), series: s.ref, profile: me,
                                at: date(5, 9 + Int(id)!), calendar: calendar)
        }
        return (state, me)
    }

    func testBreakdownIsMostTimeFirst() {
        let (state, me) = stateWithReading()
        let breakdown = state.readingBreakdown(profile: me, gates: [:], calendar: calendar)
        XCTAssertEqual(breakdown.series.map(\.series.ref.seriesID), ["2", "1", "3"])
        XCTAssertEqual(breakdown.unnamed, .zero)
        XCTAssertEqual(breakdown.total.seconds, 90 * 60)
    }

    /// What You Read's Time on Top 1 and Time on Top 3: of the series
    /// that may be named only, and only with more series than it counts.
    func testShareOfTheLongestRead() {
        var (state, me) = stateWithReading()
        let all = state.readingBreakdown(profile: me, gates: [:], calendar: calendar)
        let top = all.series[0].reading.seconds
        XCTAssertEqual(all.timedSeries.count, 3)
        XCTAssertEqual(all.share(ofTop: 1) ?? 0, top / (90 * 60), accuracy: 0.001)
        XCTAssertNil(all.share(ofTop: 3), "three series read: the top three are all of it")
        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"])))
        let two = state.readingBreakdown(profile: me, gates: [server.id: SeriesGate(hidden: ["2"])], calendar: calendar)
        XCTAssertEqual(two.timedSeries.map(\.series.ref.seriesID), ["1", "3"])
        XCTAssertEqual(two.share(ofTop: 1) ?? 0, two.series[0].reading.seconds / (two.total.seconds - two.unnamed.seconds),
                       accuracy: 0.001, "a hidden series' time is in the share")
        XCTAssertNil(ReadingBreakdown(series: [], unnamed: .zero).share(ofTop: 1))
    }

    /// The rule Stats must never break: a hidden or blurred series is
    /// counted in the totals and named nowhere.
    func testHiddenAndBlurredSeriesAreCountedButNeverNamed() {
        var (state, me) = stateWithReading()
        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Romance"])))
        let gates = [server.id: SeriesGate(hidden: ["2"], blurred: ["3"])]
        XCTAssertTrue(state.readingBreakdown(profile: me, gates: [:], calendar: calendar).series.isEmpty,
                      "fails closed until the server's list of hidden series loads")
        let breakdown = state.readingBreakdown(profile: me, gates: gates, calendar: calendar)
        XCTAssertEqual(breakdown.series.map(\.series.ref.seriesID), ["1"])
        XCTAssertEqual(breakdown.unnamed.seconds, 60 * 60)
        XCTAssertEqual(breakdown.total.seconds, 90 * 60, "the total doesn't change with what may be named")

        let day = state.daySessions(profile: me, gates: gates, on: date(5, 12), calendar: calendar)
        XCTAssertEqual(day.map { $0.series?.ref.seriesID }, ["1", nil, nil])
        XCTAssertEqual(day.map(\.session.start), [10 * 60 - 30, 11 * 60 - 50, 12 * 60 - 10])
    }

    /// The CSV export: a line per sitting of a series that may be named,
    /// none at all for a hidden or blurred one.
    func testCSVListsOnlySittingsThatMayBeNamed() {
        var (state, me) = stateWithReading()
        XCTAssertEqual(state.readingLogCSV(profile: me, gates: [:]), """
            Date,Start,End,Minutes,Pages,Chapters,Series,Server
            2026-12-05,09:30,10:00,30.0,5,0,Series 1,Shelf
            2026-12-05,10:10,11:00,50.0,5,0,Series 2,Shelf
            2026-12-05,11:50,12:00,10.0,5,0,Series 3,Shelf

            """)
        state.setContentRules(ContentRules(filter: ContentFilter(hiddenGenres: ["Horror"], blurredGenres: ["Romance"])))
        let csv = state.readingLogCSV(profile: me, gates: [server.id: SeriesGate(hidden: ["2"], blurred: ["3"])])
        XCTAssertEqual(csv.split(separator: "\n").count, 2, "only the header and series 1: \(csv)")
        XCTAssertTrue(csv.contains("Series 1") && !csv.contains("Series 2") && !csv.contains("Series 3"))

        XCTAssertEqual(AppState.csvField("One, \"Two\""), "\"One, \"\"Two\"\"\"")
        XCTAssertEqual(AppState.csvField("=SUM(A1)"), "'=SUM(A1)")
    }

    /// Only finished books that are alone in their series and may be named
    /// (TESTING_GUIDE FAV-38).
    func testFinishedBooksInGoodreadsColumns() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.addServer(server)
        func read(_ id: String, _ format: ContentFormat?, books: Int?, unread: Int = 0, authors: [String]? = nil) {
            var book = series(id)
            (book.format, book.chapterCount, book.unreadChapters, book.authors) = (format, books, unread, authors)
            state.mutateData(me) {
                $0.progress[book.ref.storageKey] = SeriesProgress(chapterID: "c", page: 9, updatedAt: date(Int(id)!, 12),
                                                                  readChapterIDs: ["c"], series: book)
            }
        }
        read("1", .epub, books: 1, authors: ["Mina Holt", "A. Writer"])
        read("2", .pdf, books: nil)
        read("3", .epub, books: 4)
        read("4", nil, books: 1)
        read("5", .epub, books: 1, unread: 1)
        read("6", .epub, books: 1)
        state.setHidesActivity(true, of: series("6").ref, profile: me)
        state.setRating(4, of: series("1"), profile: me)
        let lines = state.finishedBooksCSV(profile: me, gates: [:], now: date(7, 12), calendar: calendar).split(separator: "\n")
        XCTAssertEqual(lines.dropFirst(), [
            ",Series 2,Unknown,,,,,0,,,,,,,2026/12/02,2026/12/02,,,read,,,,1,",
            ",Series 1,Mina Holt,,A. Writer,,,4,,,,,,,2026/12/01,2026/12/01,,,read,,,,1,",
        ])
        XCTAssertTrue(lines.allSatisfy { $0.filter { $0 == "," }.count == 23 }, "24 columns, as in their template")
    }

    /// Kavita lists pages, with no chapter count or authors: the detail
    /// tells a book alone in its series from one volume of three.
    func testFinishedBooksCountAKavitaSeriesFromItsDetail() {
        for (volumes, line) in [(3, nil), (1, ",Series 1,Mina Holt,,,,,0,,,,,,,2026/12/01,2026/12/01,,,read,,,,1,")] {
            var state = AppState.initial()
            let me = state.activeProfile!.id
            state.addServer(server)
            var book = series("1")
            (book.format, book.pageCount, book.pagesRead) = (.epub, 90, 90)
            state.mutateData(me) {
                $0.progress[book.ref.storageKey] = SeriesProgress(chapterID: "c1", page: 9, updatedAt: date(1, 12),
                                                                  readChapterIDs: ["c1"], series: book)
            }
            let chapters = (1...volumes).map { Chapter(id: "c\($0)", seriesRef: book.ref, title: "Volume \($0)",
                                                       number: Double($0), pageCount: 90 / volumes, isRead: true) }
            let detail = SeriesDetail(summary: book, synopsis: nil, authors: ["Mina Holt"], genres: [], status: nil,
                                      chapters: chapters)
            XCTAssertTrue(state.noteOwnCounts(of: detail, profile: me))
            XCTAssertFalse(state.noteOwnCounts(of: detail, profile: me), "nothing new to save")
            let lines = state.finishedBooksCSV(profile: me, gates: [:], now: date(7, 12), calendar: calendar).split(separator: "\n")
            XCTAssertEqual(lines.dropFirst().map(String.init), [line].compactMap { $0 })
        }
    }

    func testASeriesWithNoSavedTitleIsUnnamed() {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.recordReading(ReadingDay(seconds: 60, pages: 2), series: series("9").ref, profile: me,
                            at: date(5, 9), calendar: calendar)
        let breakdown = state.readingBreakdown(profile: me, gates: [:], calendar: calendar)
        XCTAssertEqual(breakdown.series, [])
        XCTAssertEqual(breakdown.unnamed.pages, 2)
    }

    func testBreakdownFollowsTheDayRange() {
        var (state, me) = stateWithReading()
        state.recordReading(ReadingDay(seconds: 6_000, pages: 5), series: series("3").ref, profile: me,
                            at: date(1, 9), calendar: calendar)
        let week = state.readingBreakdown(profile: me, gates: [:], from: date(4, 0), through: date(5, 23),
                                          calendar: calendar)
        XCTAssertEqual(week.series.map(\.series.ref.seriesID), ["2", "1", "3"])
        let all = state.readingBreakdown(profile: me, gates: [:], calendar: calendar)
        XCTAssertEqual(all.series.first?.series.ref.seriesID, "3")
    }

    // MARK: Sync and backup

    func testEachDeviceDayOfSittingsIsItsOwnRecordNamedByKey() throws {
        var state = AppState.initial()
        let me = state.activeProfile!.id
        state.recordReading(ReadingDay(seconds: 60, pages: 2), series: series("1").ref, profile: me,
                            at: date(5, 9), calendar: calendar)
        let device = try XCTUnwrap(state.profileData[me.uuidString]?.activity?.deviceID)
        let records = SyncMapper.payloads(from: state).filter { $0.value.kind == .readingSessions }
        XCTAssertEqual(Array(records.keys), ["readingSessions/\(me.uuidString)/2026-12-05|\(device)"])
    }

    func testBackupRestoresSittingsIntoThisDevicesOwnSeriesList() throws {
        var source = AppState.initial()
        let me = source.activeProfile!.id
        source.profileData[me.uuidString, default: ProfileData()].activity = ReadingActivity(deviceID: "old-tv")
        source.recordReading(ReadingDay(seconds: 60, pages: 2), series: series("1").ref, profile: me,
                             at: date(5, 9), calendar: calendar)
        source.recordReading(ReadingDay(seconds: 90, pages: 3), series: series("2").ref, profile: me,
                             at: date(5, 13), calendar: calendar)
        let backup = try MangaBackup.parse(MangaBackup.export(state: source))

        var fresh = AppState.initial()
        fresh.profiles = source.profiles
        fresh.activeProfileID = me
        fresh.profileData[me.uuidString, default: ProfileData()].activity = ReadingActivity(deviceID: "new-tv")
        // This device already knows series 2, at another place in its list.
        fresh.recordReading(ReadingDay(seconds: 30, pages: 1), series: series("2").ref, profile: me,
                            at: date(4, 9), calendar: calendar)
        SyncMapper.apply(MangaBackup.restorePatch(state: fresh, backup: backup), to: &fresh)

        let activity = try XCTUnwrap(fresh.profileData[me.uuidString]?.activity)
        XCTAssertEqual(activity.readingBySeries(), [
            series("1").ref.storageKey: ReadingDay(seconds: 60, pages: 2),
            series("2").ref.storageKey: ReadingDay(seconds: 120, pages: 4),
        ])
        XCTAssertEqual(activity.sessions["2026-12-05"]?["old-tv"]?.count, 2)
    }

    func testMergingProfilesRenumbersTheOtherLogsSeries() throws {
        var a = ReadingActivity(deviceID: "tv")
        a.add(ReadingDay(seconds: 60, pages: 2), series: "s|1", at: date(5, 9), calendar: calendar)
        var b = ReadingActivity(deviceID: "ipad")
        b.add(ReadingDay(seconds: 90, pages: 3), series: "s|2", at: date(5, 10), calendar: calendar)
        b.add(ReadingDay(seconds: 30, pages: 1), series: "s|1", at: date(5, 11), calendar: calendar)
        let merged = try XCTUnwrap(ReadingActivity.merged(a, b))
        XCTAssertEqual(merged.readingBySeries(), ["s|1": ReadingDay(seconds: 90, pages: 3),
                                                  "s|2": ReadingDay(seconds: 90, pages: 3)])
    }
}
