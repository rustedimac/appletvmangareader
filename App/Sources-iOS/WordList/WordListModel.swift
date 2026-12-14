import Foundation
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

    @ObservationIgnored private var owner: Owner?
    @ObservationIgnored private var store: (any WordListStoring)?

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
        store = Self.store(for: model)
        list = store?.load(profile: next.profile) ?? WordList()
    }

    func entry(_ id: String) -> WordListEntry? { list.entry(id) }

    func save(_ entry: WordListEntry, at appearance: WordAppearance?) {
        list.save(entry, at: appearance)
        persist()
    }

    func remove(_ id: String) {
        list.remove(id)
        persist()
    }

    /// Undo for Remove.
    func restore(_ entry: WordListEntry) {
        list.restore(entry)
        persist()
    }

    private func persist() {
        guard let owner else { return }
        store?.save(list, profile: owner.profile)
    }

    // MARK: Stores

    private static func store(for model: AppModel) -> (any WordListStoring)? {
        if model.isGuest { return MemoryWordListStore() }
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uiTesting"), !args.contains("-wordListPersist") { return testStore }
        return fileStore
    }

    private static let testStore = MemoryWordListStore()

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
