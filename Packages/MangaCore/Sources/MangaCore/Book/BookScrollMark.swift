import Foundation

/// Where a server's own web reader left off inside a book section: Kavita
/// keeps the section (`pageNum`) and an XPath to the element at the top of
/// the screen (`bookScrollId`), such as `id("wrap")/p[1]`. Most saves have
/// no path; then there's no mark and the section opens at its top.
public struct BookScrollMark: Hashable, Sendable {
    public var section: Int
    public var path: String
    public var savedAt: Date?

    public init(section: Int, path: String, savedAt: Date? = nil) {
        self.section = section
        self.path = path
        self.savedAt = savedAt
    }

    /// The `id("…")` the path starts from, for readers that can only find
    /// elements by id (Apple TV's laid-out text).
    public var anchorID: String? {
        guard path.hasPrefix("id(\"") || path.hasPrefix("id('") else { return nil }
        let quote = path[path.index(path.startIndex, offsetBy: 3)]
        let rest = path.dropFirst(4)
        guard let end = rest.firstIndex(of: quote) else { return nil }
        let id = String(rest[..<end])
        return id.isEmpty ? nil : id
    }

    /// A path in the form Kavita's web reader writes and reads back:
    /// `id("wrap")/p[1]`, the nearest element with an id, then each child
    /// step down as a lower-case tag and its place among same-tag
    /// siblings (from 1). With no id on the way up it starts from the book
    /// file's own `body` (`//body/div[2]/p[1]`), which Kavita reads as the
    /// `div` it wraps each page in. Nil when the id can't be quoted.
    public static func kavitaPath(id: String?, steps: [(tag: String, index: Int)]) -> String? {
        guard id.map({ !$0.isEmpty && !$0.contains("\"") }) ?? !steps.isEmpty,
              steps.allSatisfy({ !$0.tag.isEmpty && $0.index >= 1 }) else { return nil }
        let start = id.map { "id(\"\($0)\")" } ?? "//body"
        return start + steps.map { "/\($0.tag.lowercased())[\($0.index)]" }.joined()
    }

    /// Whether to open at this mark rather than the app's own place:
    /// only in the section the book resumes in, and only when the app has
    /// no place there or this one was saved later. The paragraph this
    /// device sent itself never wins: it may start a page earlier.
    public func wins(resumeSection: Int, saved: BookPosition?) -> Bool {
        guard section == resumeSection else { return false }
        guard let saved, saved.section == section else { return true }
        guard let savedAt, path != saved.sentPath else { return false }
        return savedAt > saved.updatedAt
    }

    /// Kavita's `lastModifiedUtc`: UTC with up to seven decimals and no zone.
    static func kavitaDate(_ text: String?) -> Date? {
        guard let text, text.count >= 19 else { return nil }
        return kavitaFormatter.date(from: String(text.prefix(19)))
    }

    private static let kavitaFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return formatter
    }()
}

/// A server that keeps a book's place inside a section (Kavita), saved
/// with the section through its usual progress call.
public protocol BookScrollSaving: MangaServer {
    func saveBookPlace(chapter: Chapter, libraryID: String?, section: Int, path: String) async throws
}
