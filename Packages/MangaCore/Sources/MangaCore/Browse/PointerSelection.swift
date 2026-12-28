/// What's selected on a Mac page, by the rules of Finder: a click selects one,
/// ⌘ adds or removes one, ⇧ takes the run from the last clicked one, the arrows
/// move by item and by row (docs/MAC.md, "Selecting covers").
public struct PointerSelection<ID: Hashable & Sendable>: Sendable {
    /// A grid (`columns` in a row), a list (one column) or a shelf (one row), in
    /// reading order. A page can have several, one under the other.
    public struct Block: Equatable, Sendable {
        public var ids: [ID]
        public var columns: Int

        public init(ids: [ID], columns: Int) {
            self.ids = ids
            self.columns = max(1, columns)
        }
    }

    public enum Step: Sendable { case previous, next, up, down }

    public private(set) var selected: Set<ID> = []
    /// Where a ⇧ run starts: the last one clicked without ⇧.
    public private(set) var anchor: ID?
    /// The run's other end, which the arrows move.
    public private(set) var lead: ID?

    public init() {}

    public mutating func click(_ id: ID) {
        selected = [id]
        anchor = id
        lead = id
    }

    public mutating func toggle(_ id: ID) {
        if selected.remove(id) == nil { selected.insert(id) }
        anchor = id
        lead = id
    }

    /// The run from the anchor to `id`, instead of what the last run took.
    public mutating func extend(to id: ID, in blocks: [Block]) {
        let order = blocks.flatMap(\.ids)
        guard let anchor, let from = order.firstIndex(of: anchor), let to = order.firstIndex(of: id) else { return click(id) }
        selected = Set(order[min(from, to)...max(from, to)])
        lead = id
    }

    /// What a box touches; with ⌘ on top of `before`, what was selected when it began.
    public mutating func box(_ ids: Set<ID>, adding before: Set<ID>) {
        selected = before.union(ids)
        // The arrows go on from the box, not from what was clicked before it.
        if let lead, !selected.contains(lead) { (self.lead, anchor) = (nil, nil) }
    }

    public mutating func selectAll(in blocks: [Block]) {
        selected = Set(blocks.flatMap(\.ids))
    }

    public mutating func clear() { self = Self() }

    /// Lets go of what the page no longer shows.
    public mutating func keep(_ blocks: [Block]) {
        let shown = Set(blocks.flatMap(\.ids))
        selected.formIntersection(shown)
        if let anchor, !shown.contains(anchor) { self.anchor = nil }
        if let lead, !shown.contains(lead) { self.lead = nil }
    }

    /// An arrow key. With nothing selected it takes the first item; after a
    /// box or Select All it goes on from the first one selected.
    public mutating func move(_ step: Step, extending: Bool, in blocks: [Block]) {
        if lead == nil, let first = blocks.lazy.flatMap(\.ids).first(where: selected.contains) {
            anchor = first
            lead = first
        }
        guard let target = target(of: step, in: blocks) else { return }
        if extending, anchor != nil { extend(to: target, in: blocks) } else { click(target) }
    }

    private func target(of step: Step, in blocks: [Block]) -> ID? {
        let blocks = blocks.filter { !$0.ids.isEmpty }
        guard let lead, let at = blocks.firstIndex(where: { $0.ids.contains(lead) }),
              let index = blocks[at].ids.firstIndex(of: lead) else { return blocks.first?.ids.first }
        let block = blocks[at], last = block.ids.count - 1, column = index % block.columns
        switch step {
        case .previous:
            return index > 0 ? block.ids[index - 1] : at > 0 ? blocks[at - 1].ids.last : lead
        case .next:
            return index < last ? block.ids[index + 1] : at + 1 < blocks.count ? blocks[at + 1].ids.first : lead
        case .up:
            if index >= block.columns { return block.ids[index - block.columns] }
            guard at > 0 else { return lead }
            // The same place in the last row of the block above.
            let above = blocks[at - 1], row = (above.ids.count - 1) / above.columns * above.columns
            return above.ids[min(row + column, above.ids.count - 1)]
        case .down:
            if index + block.columns <= last { return block.ids[index + block.columns] }
            // A last row that ends before this column: its last item.
            if index / block.columns < last / block.columns { return block.ids[last] }
            guard at + 1 < blocks.count else { return lead }
            let below = blocks[at + 1]
            return below.ids[min(column, below.columns - 1, below.ids.count - 1)]
        }
    }
}
