/// A row of the Mac's sidebar as a place to drop covers (docs/MAC.md, "Sidebar").
public enum CoverDrop: Hashable, Sendable {
    case favorites
    case list(isSmart: Bool)
    /// The Lists header: a new list.
    case newList
    case downloads
    case other

    /// Rows that don't take covers don't light up either. A smart list fills
    /// itself from its rules.
    public var takesCovers: Bool {
        switch self {
        case .favorites, .newList, .downloads, .list(isSmart: false): true
        case .list(isSmart: true), .other: false
        }
    }

    /// What goes in, each once and in the order dragged. It's also what Undo
    /// takes out again: what was there before the drop stays.
    public static func added(_ dragged: [SeriesRef], to held: Set<SeriesRef>) -> [SeriesRef] {
        var seen = held
        return dragged.filter { seen.insert($0).inserted }
    }
}
