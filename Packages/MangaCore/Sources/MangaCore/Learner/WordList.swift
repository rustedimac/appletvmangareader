import Foundation

/// The Word List (단어장, docs/WORD_LIST.md): words and phrases saved from
/// Look Up, each remembering the pages it was seen on so the page can be
/// opened again. Kept per profile on the device (`WordListStoring`).
public struct WordList: Codable, Hashable, Sendable {
    /// Newest first (by `updatedAt`).
    public internal(set) var entries: [WordListEntry]
    /// Tag renames, old name → new (`WordListOrganize.swift`): an automatic
    /// tag renamed shows its new name on every entry.
    public var renamedTags: [String: String]?
    /// Hand-made playlists (`WordPlaylists.swift`), in the order made.
    public var playlists: [WordPlaylist]?
    /// Recently Looked Up only: how many lookups each local day
    /// (`ReadingActivity.dayKey`) had, for Stats (`SavedWords.swift`). Kept
    /// apart from the entries, which drop off past `recentLimit`.
    public var lookupDays: [String: Int]?
    /// The same days' lookups of words with a JLPT level, by level.
    public var lookupLevels: [String: [Int: Int]]?
    /// The same days' lookups by word, as it is written.
    public var lookupWords: [String: [String: Int]]?

    public init(entries: [WordListEntry] = []) {
        self.entries = entries.sorted(by: WordListEntry.newestFirst)
    }

    public var isEmpty: Bool { entries.isEmpty }

    public func entry(_ id: String) -> WordListEntry? { entries.first { $0.id == id } }

    public func contains(_ id: String) -> Bool { entry(id) != nil }

    /// Whether this exact page is already one of the entry's appearances.
    public func contains(_ id: String, at appearance: WordAppearance) -> Bool {
        entry(id)?.appearances.contains { $0.samePage(as: appearance) } ?? false
    }

    /// Saves a word or phrase seen at `appearance`. Saving one that's
    /// already in the list adds the page to it (once per page) instead of
    /// a second row, and refreshes what the dictionary says about it.
    @discardableResult
    public mutating func save(_ new: WordListEntry, at appearance: WordAppearance?) -> WordListEntry {
        var entry: WordListEntry
        if let index = entries.firstIndex(where: { $0.id == new.id }) {
            entry = entries.remove(at: index)
            entry.refresh(from: new)
        } else {
            entry = new
            entry.appearances = []
            entry.timesSeen = 0
        }
        if let appearance { entry.add(appearance) }
        entry.updatedAt = max(entry.updatedAt, appearance?.date ?? new.updatedAt)
        entries.insert(entry, at: 0)
        return entry
    }

    public mutating func remove(_ id: String) {
        entries.removeAll { $0.id == id }
    }

    /// Undo for Remove: the entries come back exactly as they were.
    public mutating func restore(_ removed: [WordListEntry]) {
        let ids = Set(removed.map(\.id))
        entries.removeAll { ids.contains($0.id) }
        entries += removed
        entries.sort(by: WordListEntry.newestFirst)
    }

    /// The pages words were saved from on a removed server go. The words
    /// stay, without their picture, which may be of one of those pages.
    public mutating func removeServer(_ server: UUID) {
        for index in entries.indices {
            let pages = entries[index].appearances.count
            entries[index].appearances.removeAll { $0.series.ref.serverID == server }
            if entries[index].appearances.count < pages { entries[index].crop = nil }
        }
    }

    /// Recently Looked Up keeps this many words (docs/WORD_LIST.md).
    public static let recentLimit = 500

    /// Drops the oldest entries past `limit`.
    public mutating func keepNewest(_ limit: Int) {
        if entries.count > limit { entries.removeLast(entries.count - limit) }
    }

    /// Sets an entry's note. Whitespace alone clears it; otherwise it's kept
    /// as typed, up to `TextLimit.bookmarkNote`. The entry keeps its place.
    public mutating func setNote(_ note: String, for id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        let blank = note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        entries[index].note = blank ? nil : String(note.prefix(TextLimit.bookmarkNote.max))
    }

    /// Send to Anki opened AnkiMobile with the entry. It keeps its place.
    public mutating func markSentToAnki(_ id: String, at date: Date = Date()) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].sentToAnkiAt = date
    }

    /// A backup's entries merged in: ones not here are added, and one saved
    /// in both keeps the copy changed last. Nothing is removed. Returns how
    /// many entries changed.
    @discardableResult
    public mutating func merge(_ incoming: [WordListEntry]) -> Int {
        var changed = 0
        for new in incoming {
            if let index = entries.firstIndex(where: { $0.id == new.id }) {
                // The day first saved is the earlier of the two, whichever
                // copy wins; not counted as a change.
                let firstSaved = min(entries[index].createdAt, new.createdAt)
                entries[index].createdAt = firstSaved
                if new.updatedAt == entries[index].updatedAt {
                    // Notes, status and tags don't change the date: same save,
                    // filled in on the other side.
                    var e = entries[index]
                    e.note = e.note ?? new.note
                    e.status = e.status ?? new.status
                    e.tags = e.tags ?? new.tags
                    e.removedTags = e.removedTags ?? new.removedTags
                    e.sentToAnkiAt = e.sentToAnkiAt ?? new.sentToAnkiAt
                    if e != entries[index] { entries[index] = e; changed += 1 }
                    continue
                }
                guard new.updatedAt > entries[index].updatedAt else { continue }
                entries[index] = new
                entries[index].createdAt = firstSaved
            } else {
                entries.append(new)
            }
            changed += 1
        }
        if changed > 0 { entries.sort(by: WordListEntry.newestFirst) }
        return changed
    }

    /// The list narrowed to a kind and a search (word, reading in either
    /// kana, meanings, phrase text, translation, note, series and chapter).
    public func filtered(_ kind: WordListEntry.Kind?, query: String) -> [WordListEntry] {
        let q = WordListEntry.searchKey(query)
        return entries.filter { e in
            (kind == nil || e.kind == kind) && (q.isEmpty || e.matches(q))
        }
    }
}

/// One saved word or phrase.
public struct WordListEntry: Codable, Hashable, Identifiable, Sendable {
    public enum Kind: String, Codable, Hashable, Sendable, CaseIterable {
        /// One dictionary word (from the word card).
        case word
        /// The text of a bubble (John, 2026-12-03: "call it phrases").
        case phrase
    }

    /// Stable across saves: a word's dictionary entry, or a phrase's text.
    public var id: String
    public var kind: Kind
    /// The text's language ("ja").
    public var language: String
    /// A word's dictionary form, or the phrase.
    public var text: String
    /// Hiragana reading; nil for a word in kana only and for phrases.
    public var reading: String?
    /// The JMdict entry, for words.
    public var entryID: Int?
    /// The meanings as shown when saved, one string per sense, so the list
    /// reads the same offline and after a dictionary update.
    public var meanings: [String]
    /// The language `meanings` are in (a JMdict code: "eng", "ger", ...).
    public var meaningLanguage: String
    public var partsOfSpeech: [String]
    public var jlpt: Int?
    /// A Korean word's KRDict level (`KoreanLevel`: 0 beginner, 1
    /// intermediate, 2 advanced); nil for Japanese words.
    public var koreanLevel: Int?
    public var isCommon: Bool
    /// A word's pitch accent, as the Look Up card showed it.
    public var pitch: LookupCard.Pitch?
    /// The person's own note (searchable).
    public var note: String?
    /// New, Learning or Known; nil is New.
    public var status: WordStatus?
    /// The person's own tags.
    public var tags: [String]?
    /// Automatic tags taken off this entry (by their automatic name).
    public var removedTags: [String]?
    /// The file name of a small picture of the bubble it was first saved
    /// from (`FileWordListStore.cropURL`); kept on the device only.
    public var crop: String?
    /// When Send to Anki last opened AnkiMobile with it, for Stats.
    public var sentToAnkiAt: Date?
    /// A phrase's translation, when Translate Sentence was used before saving.
    public var translation: String?
    /// The pages it was seen on, newest first, at most `maxAppearances`.
    public var appearances: [WordAppearance]
    /// How many pages it was saved from, including ones no longer kept.
    public var timesSeen: Int
    public var createdAt: Date
    public var updatedAt: Date

    /// Pages kept per entry: the newest ones (a saved の stays small).
    public static let maxAppearances = 20

    public init(id: String, kind: Kind, language: String, text: String, reading: String? = nil, entryID: Int? = nil,
                meanings: [String] = [], meaningLanguage: String = "eng", partsOfSpeech: [String] = [],
                jlpt: Int? = nil, koreanLevel: Int? = nil, isCommon: Bool = false, pitch: LookupCard.Pitch? = nil,
                note: String? = nil, translation: String? = nil, appearances: [WordAppearance] = [], timesSeen: Int = 0,
                createdAt: Date = Date(), updatedAt: Date? = nil) {
        self.id = id
        self.kind = kind
        self.language = language
        self.text = text
        self.reading = reading
        self.entryID = entryID
        self.meanings = meanings
        self.meaningLanguage = meaningLanguage
        self.partsOfSpeech = partsOfSpeech
        self.jlpt = jlpt
        self.koreanLevel = koreanLevel
        self.isCommon = isCommon
        self.pitch = pitch
        self.note = note
        self.translation = translation
        self.appearances = appearances
        self.timesSeen = timesSeen
        self.createdAt = createdAt
        self.updatedAt = updatedAt ?? createdAt
    }

    /// A word's id: its dictionary entry and the form saved (分かる and
    /// わかる from one entry are one word; 生 read なま and せい are two).
    public static func wordID(language: String, entryID: Int?, text: String, reading: String?) -> String {
        let entry = entryID.map(String.init) ?? "-"
        return "w|\(language)|\(entry)|\(text)|\(reading ?? "")"
    }

    /// One dictionary entry across languages ("ja|1234", "ko|5678"): the
    /// Japanese and Korean dictionaries number their entries apart.
    public static func dictionaryKey(language: String, entryID: Int) -> String {
        "\(language)|\(entryID)"
    }

    /// A phrase's id: its text with spacing and the usual punctuation
    /// differences folded, so the same line saved twice is one entry.
    public static func phraseID(language: String, text: String) -> String {
        "p|\(language)|\(searchKey(text))"
    }

    public static func word(language: String = "ja", entryID: Int?, text: String, reading: String?,
                            meanings: [String], meaningLanguage: String, partsOfSpeech: [String] = [],
                            jlpt: Int? = nil, koreanLevel: Int? = nil, isCommon: Bool = false,
                            pitch: LookupCard.Pitch? = nil, now: Date = Date()) -> WordListEntry {
        WordListEntry(id: wordID(language: language, entryID: entryID, text: text, reading: reading), kind: .word,
                      language: language, text: text, reading: reading, entryID: entryID, meanings: meanings,
                      meaningLanguage: meaningLanguage, partsOfSpeech: partsOfSpeech, jlpt: jlpt,
                      koreanLevel: koreanLevel, isCommon: isCommon, pitch: pitch, createdAt: now)
    }

    public static func phrase(language: String = "ja", text: String, translation: String? = nil,
                              now: Date = Date()) -> WordListEntry {
        WordListEntry(id: phraseID(language: language, text: text), kind: .phrase, language: language,
                      text: text, meaningLanguage: "", translation: translation, createdAt: now)
    }

    /// The page it was saved from most recently.
    public var latest: WordAppearance? { appearances.first }

    /// The first meaning, for a list row.
    public var summary: String? {
        kind == .phrase ? translation : meanings.first
    }

    mutating func add(_ appearance: WordAppearance) {
        timesSeen += 1
        appearances.removeAll { $0.samePage(as: appearance) }
        appearances.insert(appearance, at: 0)
        if appearances.count > Self.maxAppearances { appearances.removeLast(appearances.count - Self.maxAppearances) }
    }

    /// Takes the newer save's dictionary details; keeps the history.
    mutating func refresh(from newer: WordListEntry) {
        if !newer.meanings.isEmpty {
            meanings = newer.meanings
            meaningLanguage = newer.meaningLanguage
        }
        if !newer.partsOfSpeech.isEmpty { partsOfSpeech = newer.partsOfSpeech }
        jlpt = newer.jlpt ?? jlpt
        koreanLevel = newer.koreanLevel ?? koreanLevel
        isCommon = newer.isCommon || isCommon
        pitch = newer.pitch ?? pitch
        // A new crop only comes when this device had no picture for it.
        crop = newer.crop ?? crop
        if let t = newer.translation, !t.isEmpty { translation = t }
    }

    static func newestFirst(_ a: WordListEntry, _ b: WordListEntry) -> Bool {
        a.updatedAt != b.updatedAt ? a.updatedAt > b.updatedAt : a.id < b.id
    }

    // MARK: Search

    /// Folded for matching: lowercased, katakana as hiragana, full-width
    /// letters and digits as ASCII, and spaces and common punctuation out.
    static func searchKey(_ s: String) -> String {
        // Hiragana first: the width transform would turn katakana half-width.
        let hiragana = JapaneseText.toHiragana(s)
        let folded = (hiragana.applyingTransform(.fullwidthToHalfwidth, reverse: false) ?? hiragana).lowercased()
        return String(folded.unicodeScalars.filter { !dropped.contains($0) })
    }

    private static let dropped = CharacterSet.whitespacesAndNewlines.union(.punctuationCharacters)
        .union(CharacterSet(charactersIn: "・〜~!?！？…‥"))

    func matches(_ key: String) -> Bool {
        var fields = [text, reading ?? "", translation ?? "", note ?? ""] + meanings
        for a in appearances { fields += [a.series.title, a.chapterTitle] }
        return fields.contains { Self.searchKey($0).contains(key) }
    }
}

/// A page a word or phrase was saved from: what a bookmark keeps (so the
/// page opens the same way), plus the bubble's text and where it was.
public struct WordAppearance: Codable, Hashable, Sendable {
    public var series: SeriesSummary
    public var chapterID: String
    /// Kavita volume id. Nil for Suwayomi.
    public var volumeID: String?
    public var chapterTitle: String
    public var chapterNumber: Double?
    /// Zero-based page within the chapter.
    public var page: Int
    /// The bubble's text: a word's example sentence.
    public var sentence: String
    /// The bubble on the page, in page fractions.
    public var box: TextBox?
    public var date: Date

    public init(series: SeriesSummary, chapterID: String, volumeID: String? = nil, chapterTitle: String,
                chapterNumber: Double? = nil, page: Int, sentence: String, box: TextBox? = nil, date: Date = Date()) {
        self.series = series
        self.chapterID = chapterID
        self.volumeID = volumeID
        self.chapterTitle = chapterTitle
        self.chapterNumber = chapterNumber
        self.page = page
        self.sentence = sentence
        self.box = box
        self.date = date
    }

    public init(series: SeriesSummary, chapter: Chapter, page: Int, sentence: String, box: TextBox? = nil,
                date: Date = Date()) {
        self.init(series: series, chapterID: chapter.id, volumeID: chapter.volumeID, chapterTitle: chapter.title,
                  chapterNumber: chapter.number, page: page, sentence: sentence, box: box, date: date)
    }

    func samePage(as other: WordAppearance) -> Bool {
        series.ref == other.series.ref && chapterID == other.chapterID && page == other.page
    }

    /// "p. 8": pages count from one for people.
    public var pageLabel: String { "p. \(page + 1)" }
}

/// Where Word Lists are kept.
public protocol WordListStoring: AnyObject, Sendable {
    func load(profile: UUID) -> WordList
    func save(_ list: WordList, profile: UUID)
    /// Removes a profile's list (the profile was deleted).
    func removeProfile(_ profile: UUID)
}

public extension WordListStoring {
    /// Moves a profile's list to its new id, into the one already there.
    func move(from old: UUID, to new: UUID) {
        let moving = load(profile: old)
        guard !moving.isEmpty else { return }
        var list = load(profile: new)
        list.merge(moving.entries)
        list.mergePlaylists(moving.playlists ?? [])
        save(list, profile: new)
        (self as? FileWordListStore)?.moveCrops(from: old, to: new)
        removeProfile(old)
    }

    /// A server was removed: the pages and pictures its words were saved
    /// from go; the words stay.
    func removeServer(_ id: UUID, profiles: [UUID]) {
        for profile in profiles {
            let list = load(profile: profile)
            var kept = list
            kept.removeServer(id)
            // Nothing changes in a file that can't be read: it loads empty.
            guard kept != list else { continue }
            save(kept, profile: profile)
            (self as? FileWordListStore)?.pruneCrops(keeping: kept, profile: profile)
        }
    }
}

/// Word Lists as one JSON file per profile:
///
///     <root>/<profile>.json
///
/// Not part of the app's saved state, which is one blob rewritten on every
/// change; a list can grow to thousands of entries. Writes are atomic.
public final class FileWordListStore: WordListStoring, @unchecked Sendable {
    public let root: URL
    private let files = FileManager()
    private let lock = NSLock()

    public init(root: URL) {
        self.root = root
    }

    /// `Application Support/WordList`, where the app keeps them.
    public static func defaultRoot() -> URL? {
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        else { return nil }
        return base.appendingPathComponent("WordList", isDirectory: true)
    }

    /// `Application Support/WordList/Recent`: Recently Looked Up, one list
    /// per profile like the Word List, never in backups.
    public static func recentRoot() -> URL? {
        defaultRoot()?.appendingPathComponent("Recent", isDirectory: true)
    }

    private func url(_ profile: UUID) -> URL {
        root.appendingPathComponent("\(profile.uuidString).json")
    }

    /// A file that can't be read is kept beside it (`.unreadable`) before
    /// anything is saved over it, never thrown away.
    public func load(profile: UUID) -> WordList {
        lock.lock(); defer { lock.unlock() }
        guard let data = try? Data(contentsOf: url(profile)) else { return WordList() }
        if let list = try? JSONDecoder().decode(WordList.self, from: data) { return list }
        let keep = url(profile).appendingPathExtension("unreadable")
        if !files.fileExists(atPath: keep.path) { try? data.write(to: keep, options: .atomic) }
        return WordList()
    }

    public func save(_ list: WordList, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        let target = url(profile)
        if list.isEmpty {
            try? files.removeItem(at: target)
            return
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(list) else { return }
        try? files.createDirectory(at: root, withIntermediateDirectories: true)
        try? data.write(to: target, options: .atomic)
    }

    public func removeProfile(_ profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        try? files.removeItem(at: url(profile))
        try? files.removeItem(at: url(profile).appendingPathExtension("unreadable"))
        try? files.removeItem(at: crops(profile))
    }

    // MARK: Bubble crops

    /// `<root>/Crops/<profile>/`: one small picture per entry, never in backups.
    private func crops(_ profile: UUID) -> URL {
        root.appendingPathComponent("Crops", isDirectory: true).appendingPathComponent(profile.uuidString, isDirectory: true)
    }

    public func cropURL(_ name: String, profile: UUID) -> URL {
        crops(profile).appendingPathComponent(name)
    }

    /// Names are UUIDs, so none is in both folders.
    func moveCrops(from old: UUID, to new: UUID) {
        lock.lock(); defer { lock.unlock() }
        guard let names = try? files.contentsOfDirectory(atPath: crops(old).path) else { return }
        try? files.createDirectory(at: crops(new), withIntermediateDirectories: true)
        for name in names { try? files.moveItem(at: cropURL(name, profile: old), to: cropURL(name, profile: new)) }
    }

    /// Writes a crop; returns its file name for `WordListEntry.crop`.
    public func saveCrop(_ data: Data, profile: UUID) -> String? {
        let name = UUID().uuidString + ".jpg"
        let folder = crops(profile)
        try? files.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? data.write(to: folder.appendingPathComponent(name), options: .atomic)) == nil ? nil : name
    }

    /// Deletes crops no entry of `list` names (removed entries, once their
    /// Undo is long gone: the app calls this when it loads the list).
    public func pruneCrops(keeping list: WordList, profile: UUID) {
        let kept = Set(list.entries.compactMap(\.crop))
        let names = (try? files.contentsOfDirectory(atPath: crops(profile).path)) ?? []
        for name in names where !kept.contains(name) {
            try? files.removeItem(at: cropURL(name, profile: profile))
        }
    }
}

/// Word Lists kept only in memory: a guest's, and UI tests'.
public final class MemoryWordListStore: WordListStoring, @unchecked Sendable {
    private var lists: [UUID: WordList] = [:]
    private let lock = NSLock()

    public init() {}

    public func load(profile: UUID) -> WordList {
        lock.lock(); defer { lock.unlock() }
        return lists[profile] ?? WordList()
    }

    public func save(_ list: WordList, profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        lists[profile] = list.isEmpty ? nil : list
    }

    public func removeProfile(_ profile: UUID) {
        lock.lock(); defer { lock.unlock() }
        lists[profile] = nil
    }
}
