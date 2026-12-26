import Foundation

/// The colours a book highlight can take (five, as Apple Books and Kavita
/// have). Drawn as a see-through mark under the text in every theme.
public enum BookHighlightColor: String, Codable, CaseIterable, Sendable {
    case yellow, green, blue, pink, purple

    /// 0-255 red, green and blue.
    public var rgb: (Int, Int, Int) {
        switch self {
        case .yellow: return (255, 208, 0)
        case .green: return (88, 196, 104)
        case .blue: return (84, 156, 255)
        case .pink: return (255, 112, 166)
        case .purple: return (168, 124, 232)
        }
    }

    public var title: String { rawValue.capitalized }

    /// A new highlight's colour: the one used last among `highlights`
    /// (a chapter's), yellow at first.
    public static func next(after highlights: [BookHighlight]) -> BookHighlightColor {
        highlights.max { $0.createdAt < $1.createdAt }?.color ?? .yellow
    }
}

/// A passage marked in a book, with an optional note. Kept per profile in
/// the app (no server stores it yet). `start..<end` counts characters in
/// the section's text without spaces or furigana readings, as
/// `Bookmark.bookOffset` does, so the mark stays on the same words at any
/// text size or orientation; `text` is the passage as it read.
public struct BookHighlight: Codable, Hashable, Identifiable, Sendable {
    public var id: UUID
    public var series: SeriesSummary
    public var chapterID: String
    public var chapterTitle: String
    public var section: Int
    public var start: Int
    public var end: Int
    public var text: String
    public var color: BookHighlightColor
    /// The reader's note (`TextLimit.bookmarkNote`), empty when none.
    public var note: String
    public var createdAt: Date
    /// The server's id for it (Kavita's annotation), nil while only the
    /// app has it.
    public var serverID: Int?
    /// Kavita's XPaths to the blocks the highlight starts and ends in.
    public var path: String
    public var endPath: String

    /// Whether `start..<end` is known. A highlight from the server has
    /// only paths and words until its section is open (`start` is -1).
    public var isPlaced: Bool { start >= 0 && end > start }

    public init(id: UUID = UUID(), series: SeriesSummary, chapterID: String, chapterTitle: String, section: Int,
                start: Int, end: Int, text: String, color: BookHighlightColor = .yellow, note: String = "",
                createdAt: Date = Date(), serverID: Int? = nil, path: String = "", endPath: String = "") {
        self.id = id
        self.series = series
        self.chapterID = chapterID
        self.chapterTitle = chapterTitle
        self.section = section
        self.start = start
        self.end = end
        self.text = text
        self.color = color
        self.note = note
        self.createdAt = createdAt
        self.serverID = serverID
        self.path = path
        self.endPath = endPath
    }

    private enum CodingKeys: String, CodingKey {
        case id, series, chapterID, chapterTitle, section, start, end, text, color, note, createdAt
        case serverID, path, endPath
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        series = try c.decode(SeriesSummary.self, forKey: .series)
        chapterID = try c.decode(String.self, forKey: .chapterID)
        chapterTitle = c.tolerant(.chapterTitle, default: "")
        section = try c.decode(Int.self, forKey: .section)
        start = try c.decode(Int.self, forKey: .start)
        end = try c.decode(Int.self, forKey: .end)
        text = c.tolerant(.text, default: "")
        // A colour from a newer build reads as yellow, never loses the mark.
        color = c.tolerant(.color, default: .yellow)
        note = c.tolerant(.note, default: "")
        createdAt = c.tolerant(.createdAt, default: .distantPast)
        serverID = c.tolerant(.serverID)
        path = c.tolerant(.path, default: "")
        endPath = c.tolerant(.endPath, default: "")
    }
}

public extension BookHighlight {
    /// Whether every word of a Collection search is in the words, the note,
    /// the chapter or the series title.
    func matches(_ query: String) -> Bool {
        let words = query.split(whereSeparator: \.isWhitespace)
        let fields = [text, note, chapterTitle, series.title]
        return words.allSatisfy { word in
            fields.contains { $0.range(of: word, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        }
    }
}

/// A book's highlights, bookmarks and notes as Markdown, in reading order:
/// the book's title, then each highlight as a quote and each bookmark as a
/// line with its first words, a note under either.
public enum BookNotesExport {
    public static func markdown(title: String, highlights: [BookHighlight], bookmarks: [Bookmark]) -> String {
        let marks = highlights.map { ($0.section, $0.start, "> " + $0.text.replacingOccurrences(of: "\n", with: "\n> "), $0.note) }
            + bookmarks.map { ($0.page, $0.bookOffset ?? 0, "Bookmark: " + $0.pageLabel, $0.note) }
        let body = marks.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.map { _, _, line, note in
            note.isEmpty ? line : line + "\n\n" + note
        }
        return (["# " + title] + body).joined(separator: "\n\n") + "\n"
    }
}

public extension AppState {
    /// Every book highlight of a profile, newest first.
    func bookHighlights(profile: UUID) -> [BookHighlight] {
        (profileData[profile.uuidString]?.bookHighlights ?? []).sorted { $0.createdAt > $1.createdAt }
    }

    /// One chapter's highlights in reading order.
    func bookHighlights(for ref: SeriesRef, chapterID: String, profile: UUID) -> [BookHighlight] {
        (profileData[profile.uuidString]?.bookHighlights ?? [])
            .filter { $0.series.ref == ref && $0.chapterID == chapterID }
            .sorted { ($0.section, $0.start) < ($1.section, $1.start) }
    }

    /// Adds a highlight, or replaces the one with its id (colour, note).
    mutating func setBookHighlight(_ highlight: BookHighlight, profile: UUID) {
        var h = highlight
        let trimmed = h.note.trimmingCharacters(in: .whitespacesAndNewlines)
        h.note = trimmed.isEmpty ? "" : String(h.note.prefix(TextLimit.bookmarkNote.max))
        mutateData(profile) { data in
            if let i = data.bookHighlights.firstIndex(where: { $0.id == h.id }) {
                data.bookHighlights[i] = h
            } else {
                data.bookHighlights.append(h)
            }
        }
    }

    mutating func removeBookHighlight(_ id: UUID, profile: UUID) {
        mutateData(profile) { data in data.bookHighlights.removeAll { $0.id == id } }
    }

    /// Takes a chapter's highlights as the server has them: the server
    /// decides for every highlight it has an id for (gone there, gone
    /// here); new ones come in unplaced (`isPlaced` false) until their
    /// section is open. Highlights not sent yet stay.
    mutating func mergeServerHighlights(_ server: [ServerBookHighlight], series: SeriesSummary, chapterID: String,
                                        chapterTitle: String, profile: UUID) {
        let byID = Dictionary(server.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        mutateData(profile) { data in
            var known = Set<Int>()
            data.bookHighlights = data.bookHighlights.compactMap { local in
                guard local.series.ref == series.ref, local.chapterID == chapterID, let id = local.serverID else { return local }
                guard let remote = byID[id] else { return nil }
                known.insert(id)
                var h = local
                h.color = remote.color
                h.note = String(remote.note.prefix(TextLimit.bookmarkNote.max))
                if remote.text != local.text || remote.section != local.section {
                    (h.text, h.section, h.start, h.end) = (remote.text, remote.section, -1, -1)
                }
                return h
            }
            for remote in server where !known.contains(remote.id) {
                data.bookHighlights.append(BookHighlight(
                    series: series, chapterID: chapterID, chapterTitle: chapterTitle, section: remote.section,
                    start: -1, end: -1, text: remote.text, color: remote.color,
                    note: String(remote.note.prefix(TextLimit.bookmarkNote.max)), createdAt: remote.createdAt,
                    serverID: remote.id, path: remote.path, endPath: remote.endPath))
            }
        }
    }
}
