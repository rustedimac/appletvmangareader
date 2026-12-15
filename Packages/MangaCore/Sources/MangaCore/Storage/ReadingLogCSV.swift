import Foundation

public extension AppState {
    /// The profile's reading log as CSV, one line per sitting, oldest
    /// first: `Date,Start,End,Minutes,Pages,Chapters,Series,Server`. Only
    /// sittings of series the profile can see by name (`nameableSeries`)
    /// are written, so a hidden or locked series leaves no line, named or
    /// not. Days kept only as totals (from before sittings) have none.
    func readingLogCSV(profile: UUID, gates: [UUID: SeriesGate]) -> String {
        var lines = ["Date,Start,End,Minutes,Pages,Chapters,Series,Server"]
        guard let activity = profileData[profile.uuidString]?.activity else { return lines[0] + "\n" }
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
