import Foundation

public extension AppState {
    /// The profile's reading log as CSV, one line per sitting, oldest
    /// first: `Date,Start,End,Minutes,Pages,Chapters,Series,Server`. Only
    /// sittings of series the profile can see by name (`nameableSeries`)
    /// are written, so a hidden or locked series leaves no line, named or
    /// not. Days kept only as totals (from before sittings) have none.
    func readingLogCSV(profile: UUID, gates: [UUID: SeriesGate]) -> String {
        var lines = ["Date,Start,End,Minutes,Pages,Chapters,Series,Server"]
        guard let activity = statsActivity(profile: profile) else { return lines[0] + "\n" }
        let names = nameableSeries(profile: profile, gates: gates)
        func clock(_ minute: Int) -> String { String(format: "%02d:%02d", minute / 60, minute % 60) }
        for day in activity.sessions.keys.sorted() {
            for session in activity.sessions(on: day) {
                guard let series = activity.seriesKey(of: session).flatMap({ names[$0] }) else { continue }
                let minutes = String(format: "%.1f", session.seconds / 60)
                lines.append([day, clock(session.start), clock(session.end), minutes, String(session.pages),
                              String(session.chapters), Self.csvField(series.title),
                              Self.csvField(server(series.ref.serverID)?.name ?? "")].joined(separator: ","))
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// The books the profile has finished, in the Goodreads export's columns,
    /// which StoryGraph imports (its help article "Bulk Import Template":
    /// the headings must match exactly; title, author, rating, date added,
    /// shelf and read count can't be empty). Last read first, and only what
    /// `seriesByState` may name. A book is an EPUB, PDF or text file that is
    /// alone in its series: only the series' title is kept here, so the
    /// volumes of a longer one couldn't be told apart.
    func finishedBooksCSV(profile: UUID, gates: [UUID: SeriesGate], now: Date = Date(),
                          calendar: Calendar = Calendar(identifier: .gregorian)) -> String {
        var lines = ["Book Id,Title,Author,Author l-f,Additional Authors,ISBN,ISBN13,My Rating,Average Rating,Publisher,"
            + "Binding,Number of Pages,Year Published,Original Publication Year,Date Read,Date Added,Bookshelves,"
            + "Bookshelves with positions,Exclusive Shelf,My Review,Spoiler,Private Notes,Read Count,Owned Copies"]
        for entry in seriesByState(profile: profile, gates: gates, now: now, calendar: calendar)[.finished] ?? [] {
            let book = entry.series, authors = (book.authors ?? []).filter { !$0.isEmpty }
            guard [.epub, .pdf, .text].contains(book.format), (book.chapterCount ?? entry.chaptersRead) == 1 else { continue }
            let day = ReadingActivity.dayKey(for: entry.readAt, calendar: calendar).replacingOccurrences(of: "-", with: "/")
            lines.append(["", Self.csvField(book.title), Self.csvField(authors.first ?? "Unknown"), "",
                          Self.csvField(authors.dropFirst().joined(separator: ", ")), "", "",
                          String(rating(of: book.ref, profile: profile) ?? 0), "", "", "", "", "", "", day, day, "", "",
                          "read", "", "", "", "1", ""].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// One CSV field: quoted when it holds a comma, quote or line break.
    /// A leading `=`, `+`, `-`, `@`, tab or return gets an apostrophe first, so a
    /// spreadsheet reads a title as text, never as a formula.
    internal static func csvField(_ text: String) -> String {
        var text = text
        if let first = text.first, "=+-@\t\r".contains(first) { text = "'" + text }
        guard text.contains(where: { ",\"\n\r".contains($0) }) else { return text }
        return "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\""
    }
}
