import Foundation
import UIKit
import Observation
import MangaCore

/// The active profile's Word List (docs/WORD_LIST.md), shared by the Look
/// Up panel and Collection > Word List. iPhone and iPad only, like Look Up.
///
/// Real lists go to files (`FileWordListStore`); a guest's to memory that
/// ends with their session; UI tests to memory unless they pass
/// `-wordListPersist` (which keeps one list across launches).
@MainActor
@Observable
final class WordListModel {
    static let shared = WordListModel()

    private(set) var list = WordList()
    /// Recently Looked Up: words shown on a page's Look Up card, saved or
    /// not, each with how often (`timesSeen`), newest first, at most
    /// `WordList.recentLimit`.
    private(set) var recent = WordList() { didSet { lookupTable = Self.counts(recent) } }
    /// `recent`'s counts by entry id, built once per change for sorts and tags.
    @ObservationIgnored private var lookupTable: [String: WordLookups] = [:]

    @ObservationIgnored private var owner: Owner?
    @ObservationIgnored private var store: (any WordListStoring)?
    @ObservationIgnored private var recentStore: (any WordListStoring)?

    private struct Owner: Equatable {
        var profile: UUID
        var guestStarted: Date?
    }

    /// Loads the list of the model's active profile (again only when the
    /// profile or the guest session changed).
    func bind(_ model: AppModel) {
        let next = Owner(profile: Self.persistsAcrossTestLaunches ? Self.testProfile : model.activeProfile.id,
                         guestStarted: model.isGuest ? model.guestSession?.startedAt : nil)
        guard next != owner else { return }
        owner = next
        store = Self.store(for: model, file: Self.fileStore, test: Self.testStore)
        list = store?.load(profile: next.profile) ?? WordList()
        // Not after an unreadable file came back empty: its crops stay with it.
        if !list.isEmpty { (store as? FileWordListStore)?.pruneCrops(keeping: list, profile: next.profile) }
        recentStore = Self.store(for: model, file: Self.recentFileStore, test: Self.testRecentStore)
        recent = recentStore?.load(profile: next.profile) ?? WordList()
    }

    func entry(_ id: String) -> WordListEntry? { list.entry(id) }

    /// `crop` makes the bubble's picture, asked for only when the entry
    /// has none yet and the list is kept in files.
    func save(_ entry: WordListEntry, at appearance: WordAppearance?, crop: (() -> Data?)? = nil) {
        var entry = entry
        // One saved from Recently Looked Up carries the day of its first lookup.
        entry.createdAt = Date()
        if let crop, list.entry(entry.id).map({ cropImage($0) == nil }) ?? true, let files = store as? FileWordListStore, let owner,
           let data = crop() {
            entry.crop = files.saveCrop(data, profile: owner.profile)
        }
        list.save(entry, at: appearance)
        persist()
    }

    /// The entry's bubble picture, if it has one on this device.
    func cropImage(_ entry: WordListEntry) -> UIImage? {
        guard let name = entry.crop, let files = store as? FileWordListStore, let owner else { return nil }
        return UIImage(contentsOfFile: files.cropURL(name, profile: owner.profile).path)
    }

    func remove(_ id: String) {
        list.remove(id)
        persist()
    }

    func setNote(_ note: String, for id: String) {
        list.setNote(note, for: id)
        persist()
    }

    func markSentToAnki(_ id: String) {
        list.markSentToAnki(id)
        persist()
    }

    // MARK: Organize (gate studyOrganize)

    func setStatus(_ status: WordStatus, for id: String) {
        list.setStatus(status, for: id)
        persist()
    }

    func setTag(_ key: String, on: Bool, automatic: Bool, for id: String) {
        list.setTag(key, on: on, automatic: automatic, for: id)
        persist()
    }

    func renameTag(_ tag: WordTag, to name: String) {
        list.renameTag(tag, to: name)
        persist()
    }

    /// Playlist changes (gate studyPlaylists), saved at once.
    func change(_ edit: (inout WordList) -> Void) {
        edit(&list)
        persist()
    }

    /// Undo for a rename or a status change: the whole list as it was.
    func setList(_ old: WordList) {
        list = old
        persist()
    }

    /// How often Recently Looked Up says a word was looked up.
    func lookups(_ entry: WordListEntry) -> WordLookups { lookupTable[entry.id] ?? WordLookups() }

    private static func counts(_ recent: WordList) -> [String: WordLookups] {
        Dictionary(recent.entries.map { ($0.id, WordLookups(count: $0.timesSeen, last: $0.updatedAt)) },
                   uniquingKeysWith: { a, _ in a })
    }

    /// Undo for Remove.
    func restore(_ entries: [WordListEntry]) {
        list.restore(entries)
        persist()
    }

    // MARK: Backup

    /// Every profile's saved list, for the JSON backup.
    static func backupLists(profiles: [UUID]) -> [UUID: WordList] {
        guard let store = fileStore else { return [:] }
        return Dictionary(uniqueKeysWithValues: profiles.map { ($0, store.load(profile: $0)) }.filter { !$0.1.isEmpty })
    }

    /// Merges a restored backup's lists into each profile's (`lists` has
    /// this device's ids already, `MangaBackup.withLocalIDs`), after moving
    /// the list of a profile that took the backup's id (`moved`, old → new).
    /// Returns how many entries changed.
    func restore(_ lists: [UUID: WordList], moved: [UUID: UUID], model: AppModel) -> Int {
        guard let store = Self.store(for: model, file: Self.fileStore, test: Self.testStore) else { return 0 }
        for (old, new) in moved { store.move(from: old, to: new) }
        var changed = 0
        for profile in model.state.profiles.map(\.id) {
            guard let incoming = lists[profile] else { continue }
            var list = store.load(profile: profile)
            changed += list.merge(incoming.entries)
            changed += list.mergePlaylists(incoming.playlists ?? [])
            store.save(list, profile: profile)
        }
        owner = nil
        bind(model)
        return changed
    }

    /// A server was removed: the pages and pictures every profile's words were
    /// saved from there go, also from Recently Looked Up.
    func removeServer(_ id: UUID, model: AppModel) {
        let profiles = model.state.profiles.map(\.id)
        Self.store(for: model, file: Self.fileStore, test: Self.testStore)?.removeServer(id, profiles: profiles)
        Self.store(for: model, file: Self.recentFileStore, test: Self.testRecentStore)?.removeServer(id, profiles: profiles)
        // The lists in memory would write the pages back.
        owner = nil
        bind(model)
    }

    private func persist() {
        guard let owner else { return }
        store?.save(list, profile: owner.profile)
    }

    // MARK: Recently Looked Up

    /// A word a page's Look Up card showed: one more lookup, newest first.
    /// `inStats`: whether Stats counts it too.
    func recordLookup(_ entry: WordListEntry, at appearance: WordAppearance, inStats: Bool) {
        guard LookupRecents.isOn, let owner else { return }
        var recent = self.recent
        recent.save(entry, at: appearance)
        recent.keepNewest(WordList.recentLimit)
        if inStats { recent.countLookup(of: entry.text, jlpt: entry.jlpt) }
        self.recent = recent
        if list.entry(entry.id)?.status == .known {
            list.lookedUpAgain(entry.id)
            persist()
        }
        recentStore?.save(recent, profile: owner.profile)
    }

    /// Empties Recently Looked Up; returns what it held, for Undo.
    func clearRecent() -> WordList {
        let old = recent
        setRecent(WordList())
        return old
    }

    /// Undo for Clear.
    func setRecent(_ list: WordList) {
        recent = list
        guard let owner else { return }
        recentStore?.save(recent, profile: owner.profile)
    }

    // MARK: Stores

    private static func store(for model: AppModel, file: FileWordListStore?,
                              test: MemoryWordListStore) -> (any WordListStoring)? {
        if model.isGuest { return MemoryWordListStore() }
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTesting"), !args.contains("-wordListPersist") { return test }
        return file
    }

    private static let testStore = MemoryWordListStore()
    private static let testRecentStore = MemoryWordListStore()
    private static let recentFileStore = FileWordListStore.recentRoot().map(FileWordListStore.init(root:))

    /// UI tests build a fresh profile (new id) each launch, so with
    /// `-wordListPersist` the list is kept under one fixed id instead: a
    /// list saved in one launch is there in the next.
    private static var persistsAcrossTestLaunches: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-uiTesting") && args.contains("-wordListPersist")
    }
    private static let testProfile = UUID(uuidString: "00000000-0000-0000-0000-00000000A11E")!
    static let fileStore: FileWordListStore? = FileWordListStore.defaultRoot().map(FileWordListStore.init(root:))
}
