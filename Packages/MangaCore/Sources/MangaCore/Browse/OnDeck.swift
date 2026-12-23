import Foundation

/// On Deck (iPhone and iPad, John 2026-12-05): when the reader closes before
/// the last page of the last chapter, it shrinks to a small bar above the
/// tab bar, like a music app's mini player. The bar shows the cover, title,
/// author and where the reader stopped; a tap opens the reader there again
/// and a sideways swipe puts it away. One entry per profile, kept on this
/// device (`OnDeckStore`); a guest's lives only as long as the session.
/// See docs/ON_DECK.md.
public struct OnDeckEntry: Codable, Hashable, Sendable {
    public var series: SeriesRef
    public var title: String
    /// "Author" or "Author, Artist"; nil when the server didn't say.
    public var author: String?
    public var coverURL: URL?
    /// Kavita needs the library id when progress is saved again.
    public var libraryID: String?
    /// The chapter the reader was on: the bar reopens it at its saved page.
    public var chapterID: String
    /// Where the reader stopped, ready to show (`OnDeckLabel`).
    public var label: String
    /// The chapter's format: EPUB gets the Read Aloud controls once Read
    /// Aloud exists. Nil means page images.
    public var format: ContentFormat?
    public var closedAt: Date

    public init(series: SeriesRef, title: String, author: String?, coverURL: URL?, libraryID: String? = nil,
                chapterID: String, label: String, format: ContentFormat?, closedAt: Date) {
        self.series = series
        self.title = title
        self.author = author
        self.coverURL = coverURL
        self.libraryID = libraryID
        self.chapterID = chapterID
        self.label = label
        self.format = format
        self.closedAt = closedAt
    }

    /// An EPUB: the bar can carry Read Aloud's play controls.
    public var isEPUB: Bool { format == .epub }

    /// A summary to ask content levels and draw the cover with.
    public var summary: SeriesSummary {
        SeriesSummary(ref: series, title: title, coverURL: coverURL, libraryID: libraryID, format: format)
    }

    /// The author line: up to two distinct names.
    public static func authorLine(_ authors: [String]?) -> String? {
        var seen: [String] = []
        for name in authors ?? [] {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !seen.contains(where: { $0.caseInsensitiveCompare(trimmed) == .orderedSame }) {
                seen.append(trimmed)
            }
        }
        return seen.isEmpty ? nil : seen.prefix(2).joined(separator: ", ")
    }
}

/// When the reader leaves an On Deck entry behind.
public enum OnDeckRule {
    /// Closing anywhere but the end of the last chapter keeps the series on
    /// deck; finishing the last chapter clears it.
    public static func keeps(chapterFinished: Bool, isLastChapter: Bool) -> Bool {
        !(chapterFinished && isLastChapter)
    }

    /// After the chapter on deck is marked read (the bar's hold menu): the
    /// next chapter, from its start, or nil after the last one (the bar
    /// comes off, as finishing the last chapter in the reader does).
    /// `chapters` is in reading order.
    public static func next(after entry: OnDeckEntry, chapters: [Chapter]) -> OnDeckEntry? {
        guard let index = chapters.firstIndex(where: { $0.id == entry.chapterID }),
              index + 1 < chapters.count else { return nil }
        let chapter = chapters[index + 1]
        var next = entry
        next.chapterID = chapter.id
        next.label = OnDeckLabel.make(chapter: chapter, chapterCount: chapters.count, page: 0, pageCount: 0)
        next.format = chapter.format ?? entry.format
        return next
    }
}

/// The bar's second line: where the reader stopped.
///
/// - A numbered chapter: "Chapter 12", or "Vol. 3 · Ch. 12" when the title
///   names a volume too.
/// - A volume with no chapter number: "Volume 3".
/// - A book on its own with no number (a one-shot, a PDF, an EPUB novel):
///   the place inside it. An EPUB shows its section title when the book has
///   one, otherwise "42% read" (its pages change with the text size);
///   images and PDFs show "Page 42 of 180".
/// - Anything else: the chapter's own title ("Special", "Extra").
public enum OnDeckLabel {
    public static func make(chapter: Chapter, chapterCount: Int, page: Int, pageCount: Int,
                            percent: Int? = nil, sectionTitle: String? = nil) -> String {
        let name = FolderChapterName(chapter.title, trailingNumber: false)
        let volume = name.volume.map(format)
        if let number = chapter.chapterNumber ?? name.releaseNumber {
            let n = format(number)
            if let volume { return "Vol. \(volume) · Ch. \(n)" }
            return "Chapter \(n)"
        }
        if let volume { return "Volume \(volume)" }
        if chapterCount <= 1 {
            if chapter.format?.isText == true {
                if let title = sectionTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty {
                    return title
                }
                if let percent { return "\(max(0, min(100, percent)))% read" }
            }
            if pageCount > 0 {
                return "Page \(min(max(page, 0), pageCount - 1) + 1) of \(pageCount)"
            }
        }
        let title = chapter.title.trimmingCharacters(in: .whitespacesAndNewlines)
        return title.isEmpty ? "Continue reading" : title
    }

    /// 12 → "12", 10.5 → "10.5"; a number too big for an `Int` as it is.
    public static func format(_ number: Double) -> String {
        number.rounded() == number && abs(number) < 1e15 ? String(Int(number)) : String(number)
    }
}

/// This device's On Deck entries, one per profile, and each profile's
/// On Deck switch (Customize Home > On Deck; on unless turned off). Kept out
/// of `AppState`: it's a convenience of this device, not reading data, so it
/// isn't synced or backed up.
public final class OnDeckStore: @unchecked Sendable {
    public static let key = "mangareader.ondeck.v1"

    /// Read with one unreadable entry costing only that entry.
    private struct Saved: Decodable {
        var entries: [String: Lossy<OnDeckEntry>] = [:]
        var off: Set<String> = []

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: Keys.self)
            entries = (try? c.decodeIfPresent([String: Lossy<OnDeckEntry>].self, forKey: .entries)) ?? [:]
            off = (try? c.decodeIfPresent(Set<String>.self, forKey: .off)) ?? []
        }
    }

    private struct Written: Encodable {
        var entries: [String: OnDeckEntry]
        var off: Set<String>
    }

    private enum Keys: String, CodingKey { case entries, off }

    private let backing: KeyValueStore
    private let lock = NSLock()
    private var cache: (entries: [String: OnDeckEntry], off: Set<String>)?

    public init(backing: KeyValueStore) {
        self.backing = backing
    }

    public func entry(profile: UUID) -> OnDeckEntry? {
        lock.lock(); defer { lock.unlock() }
        return load().entries[profile.uuidString]
    }

    public func setEntry(_ entry: OnDeckEntry?, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        var all = load()
        all.entries[profile.uuidString] = entry
        save(all)
    }

    public func isEnabled(profile: UUID) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return !load().off.contains(profile.uuidString)
    }

    /// Turning it off also puts the current entry away.
    public func setEnabled(_ enabled: Bool, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        var all = load()
        if enabled {
            all.off.remove(profile.uuidString)
        } else {
            all.off.insert(profile.uuidString)
            all.entries[profile.uuidString] = nil
        }
        save(all)
    }

    /// Entries and switches follow the ids that a sync or a restore changed.
    public func apply(_ remap: SyncRemap) {
        guard !remap.isEmpty else { return }
        lock.lock(); defer { lock.unlock() }
        func moved(_ id: String) -> String { UUID(uuidString: id).map { remap.profile($0).uuidString } ?? id }
        var all = load()
        all.off = Set(all.off.map(moved))
        all.entries = Dictionary(all.entries.map { id, entry in
            var entry = entry
            entry.series.serverID = remap.server(entry.series.serverID)
            return (moved(id), entry)
        }, uniquingKeysWith: { $0.closedAt >= $1.closedAt ? $0 : $1 })
        save(all)
    }

    /// A server was removed: entries for its series go.
    public func removeServer(_ id: UUID) {
        lock.lock(); defer { lock.unlock() }
        var all = load()
        let before = all.entries.count
        all.entries = all.entries.filter { $0.value.series.serverID != id }
        if all.entries.count < before { save(all) }
    }

    private func load() -> (entries: [String: OnDeckEntry], off: Set<String>) {
        if let cache { return cache }
        let saved = backing.dataWithoutCoverKeys(forKey: Self.key).flatMap { try? JSONDecoder().decode(Saved.self, from: $0) }
        let loaded = (entries: saved?.entries.compactMapValues(\.value) ?? [:], off: saved?.off ?? [])
        cache = loaded
        return loaded
    }

    private func save(_ all: (entries: [String: OnDeckEntry], off: Set<String>)) {
        cache = all
        backing.set(try? JSONEncoder().encode(Written(entries: all.entries, off: all.off)), forKey: Self.key)
    }
}

/// Read Aloud's Back button (John, 2026-12-06, after music players). Back
/// re-reads the sentence being read; pressed again within `window` of the
/// last Back press, it goes to the sentence before and reads on from there
/// (each further quick press steps back once more). The window counts only
/// from a press of Back, never from a sentence starting on its own (John's
/// pick). Forward always reads the next sentence.
public enum ReadAloudBackRule {
    public enum Action: Equatable, Sendable {
        /// Read the current sentence again from its start.
        case restartSentence
        /// Read the sentence before, and on from there.
        case previousSentence
    }

    /// How soon after a Back press another one goes to the sentence before.
    public static let window: TimeInterval = 2

    /// - Parameters:
    ///   - lastPress: when Back was last pressed for this book, if ever.
    ///   - now: this press.
    public static func action(lastPress: Date?, now: Date) -> Action {
        guard let lastPress else { return .restartSentence }
        let since = now.timeIntervalSince(lastPress)
        return since >= 0 && since < window ? .previousSentence : .restartSentence
    }
}
