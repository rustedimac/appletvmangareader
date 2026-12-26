import Foundation

/// A book highlight as a server keeps it (Kavita's annotations, Kavita
/// 0.8.8 and later). The server knows the section, the XPaths to the
/// blocks it starts and ends in, and the words, not the app's text count.
public struct ServerBookHighlight: Hashable, Sendable {
    public var id: Int
    public var section: Int
    public var path: String
    public var endPath: String
    public var text: String
    public var note: String
    public var color: BookHighlightColor
    public var createdAt: Date

    public init(id: Int, section: Int, path: String, endPath: String, text: String, note: String,
                color: BookHighlightColor, createdAt: Date) {
        self.id = id
        self.section = section
        self.path = path
        self.endPath = endPath
        self.text = text
        self.note = note
        self.color = color
        self.createdAt = createdAt
    }
}

/// A server that keeps book highlights for its user. A highlight made in
/// the app goes to the server once its section is open (it needs the
/// page's XPaths); colour, note and removal follow.
public protocol BookHighlightSyncing: Sendable {
    func bookHighlights(for chapter: Chapter) async throws -> [ServerBookHighlight]
    /// Sends a new highlight; answers the server's id for it.
    func addBookHighlight(_ highlight: BookHighlight, chapter: Chapter) async throws -> Int
    func updateBookHighlight(_ highlight: BookHighlight) async throws
    func removeBookHighlight(serverID: Int) async throws
}
