import Foundation

/// The "which libraries to import" checklist: a server's Kavita libraries or
/// Suwayomi categories and which of them are ticked. Pure value type so the
/// rules are unit tested; the server editor and the library picker own one
/// in `@State`.
public struct CategorySelection: Equatable, Sendable {
    /// Every library/category on the server, in display order.
    public private(set) var available: [MangaCategory]
    public private(set) var selected: Set<String>
    /// The stored setting, and the ticks it gave.
    private var saved: Set<String>?
    private var loaded: Set<String>

    /// `saved` is the stored setting: nil ticks everything. Saved ids that
    /// aren't on the server are dropped with the first change.
    public init(available: [MangaCategory], saved: Set<String>?) {
        self.available = available.sorted { ($0.order, $0.name) < ($1.order, $1.name) }
        let ids = Set(self.available.map(\.id))
        self.selected = saved.map { $0.intersection(ids) } ?? ids
        self.saved = saved
        self.loaded = selected
    }

    public func isSelected(_ id: String) -> Bool { selected.contains(id) }

    public mutating func toggle(_ id: String) {
        guard available.contains(where: { $0.id == id }) else { return }
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
    }

    public mutating func set(_ id: String, _ on: Bool) {
        if on != isSelected(id) { toggle(id) }
    }

    public mutating func selectAll() { self = CategorySelection(available: available, saved: nil) }
    public mutating func selectNone() { selected = [] }

    public var allSelected: Bool { selected.count == available.count }

    /// At least one has to be ticked, or the server would show nothing.
    public var canSave: Bool { !selected.isEmpty || available.isEmpty }

    /// What to store in `ProfileServerSettings.selectedCategoryIDs`: nil when
    /// everything is ticked, so libraries added to the server later show up
    /// too; otherwise exactly the ticked ids. Without a change it's what was
    /// saved: a library that isn't listed right now keeps its setting.
    public var storedValue: Set<String>? {
        if selected == loaded, saved != [] { return saved }
        return allSelected ? nil : selected
    }

    /// Libraries the server adds later are imported too.
    public var includesNew: Bool { storedValue == nil }

    /// "All 4 libraries", "2 of 4 categories".
    public func summary(kind: ServerKind) -> String {
        let noun: String
        noun = available.count == 1 ? kind.singularCategoryNoun : kind.categoryNoun.lowercased()
        if available.isEmpty { return "No \(kind.categoryNoun.lowercased())" }
        if allSelected { return available.count == 1 ? "1 \(noun)" : "All \(available.count) \(noun)" }
        return "\(selected.count) of \(available.count) \(noun)"
    }
}

public extension ServerKind {
    /// "Libraries" for Kavita, Komga, Stump and Calibre, "Sections" for OPDS catalogs,
    /// "Categories" for Suwayomi, "Collections" for the Free Library.
    var categoryNoun: String {
        switch self {
        case .kavita, .komga, .stump, .calibre: return "Libraries"
        case .opds: return "Sections"
        case .folder: return "Folders"
        case .suwayomi: return "Categories"
        case .freeLibrary: return "Collections"
        }
    }
}
