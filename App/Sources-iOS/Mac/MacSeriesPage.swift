#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// A cover's place on a page: Home can show one series in two rows.
struct MacSlot: Hashable, Sendable {
    let block: String
    let ref: SeriesRef
    /// Bookmarks: which of the series' rows.
    var item: String?
}

/// `MacSeriesPage.finder`.
@MainActor final class MacTitleFinder { var find: (_ word: String, _ isNew: Bool, UIView) -> Void = { _, _, _ in } }

/// One page of covers: its grids and shelves, which covers are selected, and
/// what the menus, the keys and the details do with them (docs/MAC.md,
/// "Selecting covers").
@MainActor @Observable
final class MacSeriesPage {
    struct Block {
        var series: [SeriesSummary]
        /// With the ones still to load; `hasMore`: how many isn't known.
        var total: Int
        var hasMore = false
        var isShelf = false
        /// Filled from the right, so the left arrow goes on.
        var isRightToLeft = false
        /// The list whose page this is.
        var list: UUID?
        /// The server whose library this is.
        var server: String?
        var isTable = false
        /// The page's name for its choice of covers or a table.
        var place: String?
        /// Rows that aren't covers.
        var rows: MacRows?
        /// Which row each is, where a series has several.
        var items: [String]?

        /// There are more than the ones here.
        var isPartial: Bool { !isShelf && (hasMore || series.count < total) }

        func slots(_ id: String) -> [MacSlot] {
            series.enumerated().map { MacSlot(block: id, ref: $1.ref, item: items?[$0]) }
        }
    }

    let selection = MacSelection<MacSlot>()
    /// The chapters beside the covers.
    let chapters = MacSelection<Chapter.ID>()
    @ObservationIgnored var openChapter: (Chapter.ID) -> Void = { _ in }
    @ObservationIgnored var chapterNumbered: (String) -> Chapter.ID? = { _ in nil }
    /// The arrows, Return and Escape are the chapters': one was clicked last.
    @ObservationIgnored private var keysAtChapters = false
    /// How many series the page's grid has, for the line under it.
    private(set) var total = 0
    private(set) var hasMore = false
    private(set) var server: String?
    /// While a filter or typed words are on: how many there are without, where
    /// that's known.
    var whole: Whole?
    /// All servers' results: how many servers found some.
    var servers: Int?
    struct Whole: Equatable {
        var total: Int?
        var server: String?
    }
    /// Covers or a table, on a page that can be both.
    private(set) var isTable: Bool?
    @ObservationIgnored private var place: String?
    /// The block that shows a place now: another sort or a table is a new one.
    @ObservationIgnored private var blockOfPlace: [String: String] = [:]
    /// The first series in view when covers became a table, or back; nil at the start.
    @ObservationIgnored private(set) var top: SeriesRef?
    /// A search is over it: clicks and keys are for that.
    var isCovered = false
    /// The page's grids of covers, and the size set for them (`MacCoverSize`).
    @ObservationIgnored var columns: CoverColumns?
    @ObservationIgnored var startSize = 150.0
    @ObservationIgnored var keeping: Task<Void, Never>?
    @ObservationIgnored var scrollTo: (SeriesRef, UnitPoint) -> Void = { _, _ in }
    var coverSize: Double?
    /// The size they're laid out for: the last one that changed the columns.
    var laidOutSize = MacCoverSize.saved { didSet { measureCovers() } }
    /// Too narrow for a title on one line.
    var isNarrow = false
    var canGrow = false
    var canShrink = false
    /// Covers that wrap, not only shelves or a table.
    private(set) var hasGrid = false
    /// The line under a page whose rows aren't series.
    var countText: String?
    /// What the rows are, for the line under them.
    private(set) var noun = ("series", "series")
    /// The tables' headers, over the rows, by the view: Updates has two, and
    /// after another sort the old one goes once the new one is there.
    @ObservationIgnored var headers: [UUID: CGRect] = [:]
    func isOnHeader(_ at: CGPoint) -> Bool { headers.values.contains { $0.contains(at) } }
    /// Only a message is on it (a server that's off, an empty list).
    private(set) var isBlank = false
    /// How many messages show; one can stand under covers too.
    @ObservationIgnored var messages = 0 { didSet { settle() } }

    private func settle() {
        let blank = messages > 0 && !hasCovers
        if blank != isBlank { isBlank = blank }
        let name = shown.values.compactMap(\.server).first
        if name != server { server = name }
    }
    @ObservationIgnored private var shown: [String: Block] = [:] { didSet { changes += 1 } }
    /// Under a pushed page every block goes and comes back: what's selected
    /// stays, so letting go of what's no longer there waits a moment.
    @ObservationIgnored var isOnScreen = false
    @ObservationIgnored private var letsGo: Task<Void, Never>?
    /// Where each block starts, for their order.
    @ObservationIgnored var tops: [String: CGFloat] = [:] { didSet { changes += 1 } }
    /// Of the blocks and their order.
    @ObservationIgnored private var changes = 0
    /// Every selected cover on screen asks for `selected`.
    @ObservationIgnored private var kept: (changes: Int, ofSelection: Int, series: [SeriesSummary]) = (-1, -1, [])
    /// Goes up when the covers should have the keys again.
    private(set) var keyTurns = 0
    /// Read: opens in the series' own window.
    var reading: PlayRequest?
    var question: Question?
    var failure: SelectionFailure?

    /// Asked before it runs.
    struct Question {
        let title: String
        var message: String?
        let action: String
        var role: ButtonRole?
        let run: () -> Void
    }

    @ObservationIgnored var openPage: (SeriesSummary) -> Void = { _ in }

    init() {
        selection.blocks = { [weak self] in self?.blocks ?? [] }
        selection.tookKeys = { [weak self] in
            self?.keysAtChapters = false
            self?.chapters.clear()
            self?.keyTurns += 1
        }
        chapters.tookKeys = { [weak self] in
            self?.keysAtChapters = true
            self?.keyTurns += 1
        }
    }

    /// Nil: the block is gone.
    func set(_ block: Block?, _ id: String) {
        shown[id] = block
        if block == nil { tops[id] = nil }
        if let block {
            selection.topRoom = block.isTable ? MacTableMetrics.header : 0
            if let rows = block.rows, rows.noun != noun { noun = rows.noun }
        }
        if let block, let place = block.place {
            if let old = blockOfPlace[place], old != id { selection.renameBlock(old, id) }
            blockOfPlace[place] = id
            self.place = place
            if isTable != block.isTable { isTable = block.isTable }
        }
        let now = shown.values.filter { !$0.isShelf }.reduce(0) { $0 + $1.total }
        if now != total { total = now }
        let more = shown.values.contains { $0.hasMore }
        if more != hasMore { hasMore = more }
        let grid = shown.values.contains { !$0.isShelf && !$0.isTable && $0.rows == nil && !$0.series.isEmpty }
        if grid != hasGrid { hasGrid = grid }
        settle()
        letsGo?.cancel()
        letsGo = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled, let self, isOnScreen else { return }
            selection.keepShown()
        }
    }

    func showTable(_ on: Bool) {
        guard let place, isTable != on else { return }
        let first = shown.values.first { $0.place == place }?.series.first?.ref
        // The first one fully in view, below the title row.
        let inView = selection.frames.filter { $0.value.minY >= MacWindowMetrics.barMiddle * 2 }
        top = inView.min { ($0.value.minY, $0.value.minX) < ($1.value.minY, $1.value.minX) }?.key.ref
        if top == first { top = nil }
        MacTables.shared.set(on, place)
    }

    var hasCovers: Bool { shown.values.contains { !$0.series.isEmpty } }

    private var ordered: [(id: String, block: Block)] {
        shown.map { ($0.key, $0.value) }.sorted { (tops[$0.0] ?? .infinity, $0.0) < (tops[$1.0] ?? .infinity, $1.0) }
    }

    private var blocks: [PointerSelection<MacSlot>.Block] {
        ordered.map { id, block in
            .init(ids: block.slots(id),
                  columns: block.isShelf ? block.series.count : columns(id))
        }
    }

    /// As many as its fullest drawn row has.
    private func columns(_ block: String) -> Int {
        Dictionary(grouping: selection.frames.filter { $0.key.block == block }.values) { $0.minY.rounded() }
            .values.map(\.count).max() ?? 1
    }

    /// The selected series in the page's order, each once.
    var selected: [SeriesSummary] {
        let slots = selection.selected
        guard !slots.isEmpty else { return [] }
        if kept.changes == changes, kept.ofSelection == selection.changes { return kept.series }
        var seen = Set<SeriesRef>()
        let series = ordered.flatMap { id, block in
            zip(block.slots(id), block.series).filter { slots.contains($0.0) && seen.insert($0.1.ref).inserted }.map(\.1)
        }
        kept = (changes, selection.changes, series)
        return series
    }

    /// The selected rows' `items`, in the page's order.
    var selectedItems: [String] {
        let slots = selection.selected
        return ordered.flatMap { id, block in block.slots(id).filter(slots.contains).compactMap(\.item) }
    }

    /// How many are selected: rows, where a series has several.
    var selectedCount: Int { shown.values.contains { $0.items != nil } ? selection.selected.count : selected.count }

    private var rows: MacRows? { shown.values.compactMap(\.rows).first }
    var removal: MacRows.Removal? { rows?.remove }
    /// Updates: what a series' menus do would be more than was picked.
    var selectsChapters: Bool { rows?.holdsChapters == true && selectedItems.contains { !$0.isEmpty } }
    var selectsOnlyChapters: Bool { selectsChapters && !selectedItems.contains("") }
    /// Over the details of the one row selected.
    var aside: AnyView? {
        let items = selectedItems
        return items.count == 1 ? rows?.aside?(items[0]) : nil
    }

    /// A double-click and Return.
    func open(_ series: SeriesSummary, _ item: String?) {
        if let open = rows?.open { open(series, item) } else { read(series) }
    }

    /// What a cover's right-click acts on: all selected, or it alone.
    func targets(_ slot: MacSlot?, _ series: SeriesSummary) -> [SeriesSummary] {
        guard let slot, selection.isSelected(slot) else { return [series] }
        return selected
    }

    /// Quick Look is open. Over several selected covers it goes through those.
    private(set) var isLooking = false
    private var lookIndex = 0
    var looked: SeriesSummary? {
        let several = selected
        guard several.count > 1 else { return several.first }
        return several[min(lookIndex, several.count - 1)]
    }

    func look() {
        isLooking = !isLooking && !selected.isEmpty
        lookIndex = 0
        // The arrows go to the next cover, not on through the chapters beside them.
        if isLooking, keysAtChapters { selection.tookKeys() }
    }

    /// From a cover's menu, also while it shows another one.
    func look(at slot: MacSlot) {
        if !selection.isSelected(slot) { selection.press(slot, [], isSecondary: true) }
        lookIndex = 0
        if !isLooking { look() }
    }

    func step(_ input: String, _ extending: Bool, _ view: UIView) {
        if keysAtChapters {
            switch input {
            case UIKeyCommand.inputUpArrow: return chapters.move(.up, extending: extending, in: view)
            case UIKeyCommand.inputDownArrow: return chapters.move(.down, extending: extending, in: view)
            default: selection.tookKeys()
            }
        }
        let isFlipped = selection.rules.lead.flatMap { shown[$0.block]?.isRightToLeft } ?? false
        let step: PointerSelection<MacSlot>.Step = switch input {
        case UIKeyCommand.inputUpArrow: .up
        case UIKeyCommand.inputDownArrow: .down
        case UIKeyCommand.inputLeftArrow: isFlipped ? .next : .previous
        default: isFlipped ? .previous : .next
        }
        if isLooking, selected.count > 1 {
            let back = step == .up || step == .previous
            return lookIndex = min(max(lookIndex + (back ? -1 : 1), 0), selected.count - 1)
        }
        selection.move(step, extending: extending, in: view)
    }

    @ObservationIgnored private var typed = TypedWord()
    /// A library in title order: finds the word among what isn't loaded too. The
    /// grid's own, which lets go of it: what it does holds the grid, and that
    /// this page.
    @ObservationIgnored weak var finder: MacTitleFinder?

    func type(_ letters: String, _ view: UIView) {
        // A space that's in no word.
        guard let isNew = typed.type(letters, at: CACurrentMediaTime()) else { return look() }
        if keysAtChapters {
            // A number is a chapter's; letters go to the covers.
            if Double(typed.text) != nil { return chapterNumbered(typed.text).map { chapters.pick($0, in: view) } ?? () }
            selection.tookKeys()
        }
        if let finder { return finder.find(typed.text, isNew, view) }
        selection.type(typed.text, isNew: isNew, titles: ordered.flatMap { id, block in
            zip(block.slots(id), block.series).map { (id: $0, title: $1.title) }
        }, in: view)
    }

    /// Selects a series of the page once its grid has it.
    func pick(_ ref: SeriesRef, in view: UIView) async {
        for _ in 0..<20 where !Task.isCancelled {
            if let slot = ordered.lazy.flatMap({ $0.block.slots($0.id) }).first(where: { $0.ref == ref }) { return selection.pick(slot, in: view) }
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    // MARK: Actions

    func read(_ series: SeriesSummary?) {
        isLooking = false
        if let series { reading = PlayRequest(series: series) }
    }

    func clear() {
        if isLooking { return look() }
        if keysAtChapters { selection.tookKeys() } else { selection.clear() }
    }

    /// A right-click beside the selection selects what's under it; on it, the
    /// menu acts on all of it.
    func secondary(_ at: CGPoint, isOnCovers: Bool) {
        // Quick Look lies over covers.
        guard !isCovered, !isLooking, !isOnHeader(at) else { return }
        if isOnCovers {
            if let slot = selection.frames.first(where: { $0.value.contains(at) })?.key { selection.press(slot, [], isSecondary: true) }
        } else if let chapter = chapters.frames.first(where: { $0.value.contains(at) })?.key {
            chapters.press(chapter, [], isSecondary: true)
        }
    }

    /// Delete, on a list's own page: out of the list, with Undo. On History and
    /// the like what their rows' menu removes.
    func removeSelected(_ model: AppModel) {
        guard canRemove(model) else { return }
        if let removal { return removal.run(selected, selectedItems) }
        if let list { model.removeSeries(selected, fromList: list) }
    }

    func canRemove(_ model: AppModel) -> Bool {
        !keysAtChapters && !selection.isEmpty && (removal != nil || list.map { model.readingList($0)?.isSmart == false } == true)
    }

    private var list: UUID? { shown.values.compactMap(\.list).first }

    /// All that the line under the page counts: loads the rest first. What was
    /// selected stays until then.
    func selectAll(_ model: AppModel) {
        if keysAtChapters { return chapters.selectAll() }
        stopSelectingAll()
        guard shown.values.contains(where: \.isPartial) else { return selection.selectAll() }
        let before = selection.selected
        selectingAll = Task {
            defer { if !Task.isCancelled { loading = nil } }
            // Something else was selected meanwhile: that stays.
            var goesOn: Bool { !Task.isCancelled && selection.selected == before }
            for next in rest.values {
                var step = RestStep.more
                while step == .more {
                    let count = shown.values.filter { !$0.isShelf }.reduce(0) { $0 + $1.series.count }.formatted()
                    loading = hasMore ? "Loading \(count) series to select them all…" : "Loading \(count) of \(total.formatted()) series to select them all…"
                    step = await next()
                    guard goesOn else { return }
                }
                if case .failed(let message) = step {
                    return model.undoCenter.say("Couldn\u{2019}t select all: \(message)")
                }
            }
            // The covers are there a moment after what was loaded.
            for _ in 0..<40 where shown.values.contains(where: \.isPartial) {
                try? await Task.sleep(for: .milliseconds(50))
                guard goesOn else { return }
            }
            selection.selectAll()
        }
    }

    enum RestStep: Equatable { case more, all, failed(String) }
    /// Loads the next part of a grid that has more, by its view.
    @ObservationIgnored fileprivate var rest: [UUID: () async -> RestStep] = [:]
    @ObservationIgnored private var selectingAll: Task<Void, Never>?
    /// How far Select All is, while it loads.
    private(set) var loading: String?

    /// Escape, Stop, or another page.
    func stopSelectingAll() {
        selectingAll?.cancel()
        if loading != nil { loading = nil }
    }

    /// Return: the one the arrows are at.
    func readLead() {
        if isLooking, let looked { return read(looked) }
        if keysAtChapters {
            if let lead = chapters.rules.lead, chapters.selected.contains(lead) { openChapter(lead) }
            return
        }
        // None after Select All, and a ⌘-click can drop it.
        let lead = selection.rules.lead.flatMap { selection.isSelected($0) ? $0 : nil }
        if let series = selected.first(where: { $0.ref == lead?.ref }) ?? selected.first { open(series, lead?.item ?? selectedItems.first) }
    }

    /// Beside the covers, or on the series' own page where there's no room.
    func showDetails(_ series: SeriesSummary) {
        if hasRoom { UserDefaults.standard.set(true, forKey: Self.showsDetailsKey) } else { openPage(series) }
    }

    static let showsDetailsKey = "mac.showsDetails"
    /// The narrowest page with room for the details.
    static let roomWidth: CGFloat = 760
    var hasRoom = true
    /// Only the details follow it: every step of a window's edge sets it.
    var width: CGFloat = 0
    /// The details' width as the title row counts it, in steps as `barWidth`.
    var besideStep: CGFloat = 0
    /// The details' room under the buttons, in steps. Kept from one series to the
    /// next, so a new one doesn't jump.
    var aboutHeight: CGFloat = 0

    /// One after another, also from other pages: each starts from what the one
    /// before left, and the line at the bottom is about one.
    private static var marking: Task<Void, Never>?

    func mark(_ series: [SeriesSummary], read: Bool, _ model: AppModel) {
        let profile = model.activeProfile.id
        Self.marking = Task { [marking = Self.marking] in
            await marking?.value
            guard model.activeProfile.id == profile else { return } // someone else is reading now
            let failed = await model.markWholeSeries(series, read: read)
            if let first = failed.first {
                failure = SelectionFailure(title: "Couldn't mark \(SelectionFailure.names(failed.map(\.title)))",
                                           message: SelectionFailure.text(first.error))
            }
        }
    }

    /// More than `mostUnasked` chapters say how many before they start.
    static let mostUnasked = 25

    func deleteDownloads(of series: [SeriesSummary], _ model: AppModel) {
        // On Downloads only the rows selected, a waiting chapter for one.
        if let removal, removal.title == nil { return removal.run(selected, selectedItems) }
        deleteDownloads(series.reduce(0) { $0 + (model.downloads?.entries(of: $1.ref).count ?? 0) }) {
            for item in series { model.downloads?.deleteAll(of: item.ref) }
        }
    }

    func deleteDownloads(_ count: Int, run: @escaping () -> Void) {
        question = Question(title: count == 1 ? "Delete 1 downloaded chapter?" : "Delete \(count.formatted()) downloaded chapters?",
                            message: count == 1 ? "It can be downloaded again." : "They can be downloaded again.",
                            action: "Delete Downloads", role: .destructive, run: run)
    }

    func download(_ choice: DownloadChoice, of series: [SeriesSummary], _ model: AppModel) {
        guard let downloads = model.downloads else { return }
        // Books are files on this Mac already.
        let series = series.filter { !BooksLibrary.isBooks($0.ref.serverID) }
        let profile = model.activeProfile.id
        Task {
            var details: [SeriesDetail] = [], failed: [String] = [], reason = ""
            for item in series {
                do { details.append(try await model.seriesDetail(item.ref)) } catch {
                    failed.append(item.title)
                    reason = SelectionFailure.text(error)
                }
            }
            // Someone else is reading now.
            guard model.activeProfile.id == profile else { return }
            let leftOut = failed.isEmpty ? nil
                : SelectionFailure(title: "Couldn't download \(SelectionFailure.names(failed))", message: reason)
            let count = details.reduce(0) { n, detail in
                n + choice.chapters(in: detail).filter {
                    // Text the server doesn't hand out as a file isn't downloaded.
                    !downloads.rowState(for: $0).isOnDevice
                        && ($0.format?.isText != true || model.offersBookFiles(detail.summary.ref))
                }.count
            }
            let start = { for detail in details { downloads.download(choice, of: detail) } }
            // One alert at a time.
            if count > Self.mostUnasked {
                question = Question(title: "Download \(count.formatted()) chapters?", message: leftOut.map { $0.title + "." },
                                    action: "Download", run: start)
            } else {
                start()
                failure = leftOut
            }
        }
    }
}

extension EnvironmentValues {
    /// The page of covers this is on; nil on pages without selecting.
    @Entry var macSeriesPage: MacSeriesPage?
    /// The grid or shelf a cover is in.
    @Entry var macBlock: String?
    /// A library's covers: whose they are, for the line under them.
    @Entry var macLibraryServer: String?
    /// The title row's button for the details beside the covers.
    @Entry var macDetails: MacDetailsButton?
}

struct MacDetailsButton {
    let isOn: Bool
    let isEnabled: Bool
    let width: CGFloat
    let toggle: () -> Void
}

extension View {
    /// This grid's or shelf's covers can be selected. `series` in its order.
    func macBlock(_ series: [SeriesSummary], items: [String]? = nil, total: Int? = nil, hasMore: Bool = false, isShelf: Bool = false,
                  isRightToLeft: Bool = false, isTable: Bool = false) -> some View {
        modifier(MacBlock(block: .init(series: series, total: total ?? series.count, hasMore: hasMore, isShelf: isShelf,
                                       isRightToLeft: isRightToLeft, isTable: isTable, items: items)))
    }

    /// A cover: its press, its double-click, and the plate behind it while
    /// selected. A list's row has the plate past its sides only.
    func macSelectable(_ series: SeriesSummary, isRow: Bool = false, radius: CGFloat = Radius.cover,
                       fill: Color = Color(uiColor: .secondarySystemFill)) -> some View {
        modifier(MacCover(series: series, isRow: isRow, radius: radius, fill: fill))
    }

    /// How Select All loads the rest of this grid. A grid behind the one on
    /// screen hasn't (`isOn`).
    func macLoadsRest(isOn: Bool = true, _ next: @escaping () async -> MacSeriesPage.RestStep) -> some View {
        modifier(MacLoadsRest(isOn: isOn, next: next))
    }

    func macLoadsRest(isOn: Bool = true, of pager: Binding<LibraryPager<SeriesSummary>>, loadMore: @escaping () async -> Void) -> some View {
        macLoadsRest(isOn: isOn) {
            if pager.wrappedValue.isLoading {
                try? await Task.sleep(for: .milliseconds(50))
                return .more
            }
            if pager.wrappedValue.errorMessage != nil { pager.wrappedValue.retry() }
            // In a task of its own: stopping leaves the page on its way alone.
            await Task { await loadMore() }.value
            if let error = pager.wrappedValue.errorMessage { return .failed(error) }
            return pager.wrappedValue.hasMore ? .more : .all
        }
    }

    /// The filled name of a selected cover.
    func macSelectedName(_ ref: SeriesRef) -> some View { modifier(MacCoverName(ref: ref)) }
}

private struct MacBlock: ViewModifier {
    var block: MacSeriesPage.Block
    @Environment(\.currentReadingList) private var list
    @Environment(\.macLibraryServer) private var server
    @Environment(\.macTable) private var table
    @Environment(\.macRows) private var rows
    @Environment(\.macSeriesPage) private var page
    @State private var id = UUID().uuidString

    func body(content: Content) -> some View {
        content
            .environment(\.macBlock, id)
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).minY } action: { page?.tops[id] = $0 }
            .onChange(of: block.series, initial: true) { page?.set(onList, id) }
            .onChange(of: block.items) { page?.set(onList, id) }
            .onChange(of: [block.total, block.hasMore ? 1 : 0, block.isRightToLeft ? 1 : 0]) { page?.set(onList, id) }
            .onDisappear { page?.set(nil, id) }
    }

    private var onList: MacSeriesPage.Block {
        var block = block
        block.list = list
        block.server = server
        block.place = table?.id
        block.rows = rows
        return block
    }
}

private struct MacLoadsRest: ViewModifier {
    let isOn: Bool
    let next: () async -> MacSeriesPage.RestStep
    @Environment(\.macSeriesPage) private var page
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { set(isOn) }
            .onChange(of: isOn) { set($1) }
            .onDisappear { set(false) }
    }

    private func set(_ isOn: Bool) {
        page?.rest[id] = isOn ? next : nil
        if !isOn { page?.stopSelectingAll() }
    }
}

/// One of a page's items: its press, its double-click, and the ground behind it
/// while selected.
struct MacSelectable<ID: Hashable & Sendable>: ViewModifier {
    let selection: MacSelection<ID>
    let id: ID
    let isRow: Bool
    /// The item's own corners.
    var radius: CGFloat = Radius.cover
    let fill: Color
    let open: () -> Void

    func body(content: Content) -> some View {
        let isSelected = selection.isSelected(id)
        // Its edge around the item is the same on every side.
        let side = -MacTableMetrics.plate, plate = RoundedRectangle(cornerRadius: radius + MacTableMetrics.plate)
        // A row takes the clicks on its ground's ends too.
        let reach = isRow ? MacTableMetrics.plate : 0
        let edge = EdgeInsets(top: isRow ? 0 : side, leading: side + reach, bottom: isRow ? 0 : side, trailing: side + reach)
        content
            .padding(.horizontal, reach)
            .contentShape(Rectangle().inset(by: isRow ? 0 : side))
            .background { if isSelected { plate.fill(fill).padding(edge) } }
            .hoverFill(plate, edge: edge)
            .gesture(MacPress { selection.press(id, $1) } released: { selection.release() })
            .gesture(MacDoubleClick(action: open))
            // With the lit edge around a cover: it's the cover's too.
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global).insetBy(dx: isRow ? 0 : side, dy: isRow ? 0 : side) } action: { selection.frames[id] = $0 }
            .padding(.horizontal, -reach)
            .onDisappear { selection.frames[id] = nil }
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { selection.press(id, []) }
    }
}

private struct MacCover: ViewModifier {
    let series: SeriesSummary
    let isRow: Bool
    let radius: CGFloat
    let fill: Color
    @Environment(\.macItem) private var item
    @Environment(\.macSeriesPage) private var page
    @Environment(\.macBlock) private var block
    @Environment(\.macCoversAreSaved) private var isSaved
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        if let page, let block {
            let slot = MacSlot(block: block, ref: series.ref, item: item)
            content
                .modifier(MacSelectable(selection: page.selection, id: slot, isRow: isRow, radius: radius, fill: fill) { page.open(series, item) })
                .onDrag { MacCoverDrag.begin(page.targets(slot, series)) } preview: {
                    MacDragPicture(series: page.targets(slot, series), model: model)
                }
                .accessibilityAction(named: "Read") { page.read(series) }
                .onAppear { if isSaved { MacSavedCovers.shared.show(series, model) } }
                .onDisappear { if isSaved { MacSavedCovers.shared.hide(series.ref) } }
        } else {
            content
        }
    }
}

private struct MacCoverName: ViewModifier {
    let ref: SeriesRef
    @Environment(\.macSeriesPage) private var page
    @Environment(\.macBlock) private var block

    func body(content: Content) -> some View {
        if let block, page?.selection.isSelected(MacSlot(block: block, ref: ref)) == true {
            content
                .foregroundStyle(AppColor.onTintFill)
                .background {
                    RoundedRectangle(cornerRadius: Space.xs).fill(AppColor.tintFill)
                        .padding(.horizontal, -Space.xs).padding(.vertical, -1)
                }
        } else {
            content
        }
    }
}

/// Makes a page of covers one where they are selected, with the keys, the box
/// and the menus. On a stack's root and on every page of covers it pushes.
struct MacSeriesPageHost: ViewModifier {
    /// The details are there with nothing selected too: not on Home and Search.
    let keepsDetails: Bool
    @Environment(AppModel.self) private var model
    @AppStorage(MacSeriesPage.showsDetailsKey) private var showsDetails = true
    @State private var page = MacSeriesPage()
    @State private var actions = MacSeriesActions()
    @Environment(\.macSearch) private var search
    @Environment(\.macIsCover) private var isCover
    /// The box being dragged, and what was selected before it.
    @State private var box: CGRect?
    @State private var boxBefore: Set<MacSlot>?

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                ScrollViewReader { proxy in
                    covers(content).onAppear { page.scrollTo = { proxy.scrollTo($0, anchor: $1) } }
                }
                if page.isCovered { EmptyView() } else if let text = page.countText { MacCountText(text: text) } else if page.total > 0 || page.whole.map({ $0.total != 0 }) == true { MacCountLine(page: page) }
            }
            if isBeside {
                Divider()
                DetailsColumn(page: page)
            }
        }
        .onGeometryChange(for: Bool.self) { $0.size.width >= MacSeriesPage.roomWidth } action: { page.hasRoom = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { page.width = $0 }
        .onPreferenceChange(MacPageCovered.self) {
            page.isCovered = $0
            // The keys went with what was over it.
            guard !$0 else { return }
            page.selection.tookKeys()
            // What was over it scrolls no more by then.
            Task { page.layOutCovers() }
        }
        .environment(\.macDetails, details)
        .environment(\.macLayout, layout)
        // Over a page it's this one's buttons the title row shows.
        .onChange(of: [isBeside, canShowDetails, page.isTable == true, page.isTable != nil], initial: true) {
            giveButtons()
        }
        // Results that come after Return: the keys are theirs.
        .onChange(of: page.hasGrid) { if $1, isCover { page.selection.tookKeys() } }
        // They hold this view, and that the search. The next one's may be there.
        .onAppear(perform: giveButtons)
        .onDisappear { if search?.cover?.owner == ObjectIdentifier(page) { search?.cover = nil } }
    }

    private func giveButtons() {
        if isCover { search?.cover = (ObjectIdentifier(page), details, layout) }
    }

    private var details: MacDetailsButton { MacDetailsButton(isOn: isBeside, isEnabled: canShowDetails, width: page.besideStep, toggle: toggleDetails) }
    private var layout: MacLayoutButton? { page.isTable.map { MacLayoutButton(isTable: $0, show: page.showTable) } }

    private var isBeside: Bool { !page.isCovered && page.hasRoom && showsDetails && canShowDetails }
    /// Without room they're the selected series' page.
    private var canShowDetails: Bool { (keepsDetails && page.hasRoom && !page.isBlank) || !page.selection.isEmpty }

    private func toggleDetails() {
        if page.hasRoom {
            showsDetails = !isBeside
        } else if let series = page.selected.first {
            page.openPage(series)
        }
    }

    private func covers(_ content: Content) -> some View {
        content
            .environment(\.macSeriesPage, page)
            // Beside the covers: nothing is selected any more.
            .gesture(MacPress { at, keys in
                guard !page.isCovered else { return }
                UIResponder.endTyping()
                if !isOnCover(at), keys.isDisjoint(with: [.command, .shift]) { page.selection.clear() }
            })
            .gesture(MacBoxDrag(changed: dragBox))
            .contextMenu { MacPageItems(page: page).menuInk() }
            .overlay { if let box { MacBox(rect: box) } }
            .overlay { MacLooked(page: page) }
            .background {
                MacPageKeys(step: page.step, read: page.readLead, clear: clear,
                            selectAll: { page.selectAll(model) }, delete: { page.removeSelected(model) }, type: page.type, secondary: page.secondary,
                            hasCovers: { page.hasCovers && !page.isCovered }, canDelete: { page.canRemove(model) }, turns: page.keyTurns)
                    .accessibilityHidden(true)
            }
            .onDisappear { page.isOnScreen = false }
            .onAppear {
                page.isOnScreen = true
                page.layOutCovers()
                // Only the model: this view would hold the page, which holds this.
                page.openPage = { [model] in MacSeriesRequest.shared.open($0, profile: model.activeProfile.id) }
                page.selection.tookKeys()
            }
            .readerCover(item: $page.reading) { PlayReaderView(series: $0.series).opened(from: $0.id) }
            .modifier(MacPageAlerts(page: page))
            .macPage(actions)
            .background { MacActionsOfSelected(page: page, actions: actions, details: canShowDetails ? isBeside : nil, toggleDetails: toggleDetails) }
    }

    private func clear() {
        if page.loading != nil { return page.stopSelectingAll() }
        // Not `search`: a page gives its search to what's inside it, under this.
        if page.isLooking || !(page.selection.isEmpty && MacSearch.endInFront()) { page.clear() }
    }

    private func isOnCover(_ point: CGPoint) -> Bool { page.isOnHeader(point) || page.selection.frames.values.contains { $0.contains(point) } }

    private func dragBox(from: CGPoint, to: CGPoint, keys: UIKeyModifierFlags, state: UIGestureRecognizer.State) {
        switch state {
        case .began where !page.isCovered && !isOnCover(from):
            boxBefore = keys.contains(.command) ? page.selection.selected : []
        case .changed:
            guard let boxBefore else { return }
            let rect = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
            box = rect
            page.selection.box(Set(page.selection.frames.filter { $0.value.intersects(rect) }.keys), adding: boxBefore)
        case .ended, .cancelled, .failed:
            box = nil
            boxBefore = nil
        default: break
        }
    }
}

/// What a page asks before it acts, and what went wrong.
struct MacPageAlerts: ViewModifier {
    @Bindable var page: MacSeriesPage

    func body(content: Content) -> some View {
        content
            .alert(page.question?.title ?? "",
                   isPresented: Binding(get: { page.question != nil }, set: { if !$0 { page.question = nil } }),
                   presenting: page.question) { question in
                Button(question.action, role: question.role, action: question.run)
                Button("Cancel", role: .cancel) {}
            } message: { question in
                if let message = question.message { Text(message) }
            }
            .returnCancels(page.question?.role == .destructive)
            .selectionFailureAlert($page.failure)
    }
}

// Views of their own: each step of the selection redraws them, not the page.

/// "Kavita, 248 series, 1 selected", "Kavita, 7 of 60 series" or
/// "16 series on 2 servers".
private struct MacCountLine: View {
    let page: MacSeriesPage

    var body: some View {
        let selected = page.selectedCount, whole = page.whole?.total
        MacCountText(text: ((page.server ?? page.whole?.server).map { "\($0), " } ?? "") + "\(page.total.formatted())\(page.hasMore ? "+" : "")"
            + (whole.map { " of \($0.formatted())" } ?? "") + " \((whole ?? page.total) == 1 ? page.noun.0 : page.noun.1)"
            + (page.servers.map { " on \($0) \($0 == 1 ? "server" : "servers")" } ?? "")
            + (selected == 0 ? "" : ", \(selected.formatted())\(page.selectsOnlyChapters ? selected == 1 ? " chapter" : " chapters" : "") selected"), loading: page.loading, stop: page.stopSelectingAll)
            .overlay(alignment: .trailing) { if page.hasGrid { MacCoverSlider(page: page).padding(.trailing, Space.l + Space.xs) } }
    }
}

struct MacCountText: View {
    let text: String
    var loading: String?
    var stop: () -> Void = {}
    @Environment(MacPageNotice.Lines.self) private var lines: MacPageNotice.Lines?

    var body: some View {
        MacNoticeLine(text: text, loading: loading, stop: stop)
            .onAppear { lines?.count += 1 }
            .onDisappear { lines?.count -= 1 }
    }
}

/// The notice at the bottom edge of a page without a line of its own (`undoBar`,
/// and the series page).
struct MacPageNotice: ViewModifier {
    /// The pages here that have one.
    @MainActor @Observable
    final class Lines { var count = 0 }

    @State private var lines = Lines()
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .environment(lines)
            .overlay(alignment: .bottom) {
                if model.undoCenter.notice != nil || model.undoCenter.work != nil || model.undoCenter.undoing != nil, lines.count == 0 { MacNoticeLine(text: "").background(.background) }
            }
    }
}

private struct MacNoticeLine: View {
    let text: String
    var loading: String?
    var stop: () -> Void = {}
    @Environment(AppModel.self) private var model

    var body: some View {
        // For a moment what a change did, with its Undo (`UndoCenter`).
        let center = model.undoCenter
        HStack(spacing: Space.s) {
            Text(center.notice?.text ?? loading ?? center.undoing ?? center.work ?? text)
                .monospacedDigit() // Stop stays in its place
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("mac.count")
            if center.offersNotice {
                Button("Undo") { center.undo() }
                    .accessibilityIdentifier("mac.undo")
            } else if center.notice == nil, loading != nil || center.undoing == nil && center.work != nil {
                Button("Stop") { if loading != nil { stop() } else { center.work = nil } }
                    .accessibilityIdentifier("mac.stop")
            }
        }
            .font(TextStyle.detail)
            .padding(.horizontal, Space.l + Space.xs) // the covers' margin
            .frame(maxWidth: .infinity, minHeight: MacWindowMetrics.countLine, alignment: .leading)
            .overlay(alignment: .top) { Divider() }
    }
}

/// A right-click beside the covers: what the page itself offers.
struct MacPageItems: View {
    let page: MacSeriesPage?
    @Environment(AppModel.self) private var model

    var body: some View {
        if let page, !page.isCovered {
            if let isTable = page.isTable { // rows-above-ok: a menu, the two are its choices
                Toggle("As Covers", isOn: Binding(get: { !isTable }, set: { _ in page.showTable(false) }))
                Toggle("As a Table", isOn: Binding(get: { isTable }, set: { _ in page.showTable(true) }))
                Divider()
            }
            if page.isTable != nil, page.hasCovers { Button("Select All") { page.selectAll(model) } }
            if let refresh = MacPages.shared.front(MacAction.self) { Button("Refresh") { refresh.run() } }
        }
    }
}

/// Keeps the Series menu in step with what's selected.
private struct MacActionsOfSelected: View {
    let page: MacSeriesPage
    let actions: MacSeriesActions
    /// Nil: they can't be shown now.
    let details: Bool?
    let toggleDetails: () -> Void
    @Environment(AppModel.self) private var model

    var body: some View {
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: shown, initial: true) { _, shown in
                actions.shown = shown
                actions.favorite = { model.setFavorites(page.selected, !shown.isFavorite) }
                actions.mark = { page.mark(page.selected, read: !shown.isRead, model) }
                actions.markUnread = { page.mark(page.selected, read: false, model) }
                actions.download = { page.download($0, of: page.selected, model) }
                actions.deleteDownloads = { page.deleteDownloads(of: page.selected, model) }
                actions.toggleDetails = toggleDetails
                actions.showTable = page.showTable
                actions.stepCovers = page.stepCovers
                actions.newList = { MacLists.shared.make(with: page.selected, model) }
                actions.look = page.look
            }
    }

    private var shown: MacSeriesActions.Shown {
        let selected = page.selected
        let (canGrow, canShrink) = (page.hasGrid && page.canGrow, page.hasGrid && page.canShrink)
        guard !selected.isEmpty else { return .init(details: details, isTable: page.isTable, canGrow: canGrow, canShrink: canShrink) }
        let downloads = model.downloads
        let downloaded = Set(downloads?.index.entries(for: model.activeProfile.id).map(\.key.seriesRef) ?? [])
        return .init(count: selected.count, selected: selected, isFavorite: selected.allSatisfy { model.isFavorite($0.ref) },
                     isRead: selected.allSatisfy { model.current($0).unreadChapterCount == 0 },
                     canMark: !page.selectsChapters,
                     canDownload: !page.selectsChapters && downloads?.canDownload == true && selected.contains {
                         !BooksLibrary.isBooks($0.ref.serverID) && downloads?.isShowingSavedCopy($0.ref) == false
                     },
                     hasDownloads: !page.selectsChapters && selected.contains { downloaded.contains($0.ref) },
                     details: details, isTable: page.isTable, canGrow: canGrow, canShrink: canShrink)
    }
}

/// Its own view: a step of the arrows redraws it, not the page.
private struct MacLooked: View {
    let page: MacSeriesPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { room in
            ZStack {
                if page.isLooking, let series = page.looked {
                    MacQuickLook(page: page, series: series, room: room.size).id(series.ref).transition(.opacity)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: page.isLooking)
        // Nothing selected any more.
        .onChange(of: page.selection.isEmpty) { if $1, page.isLooking { page.look() } }
    }
}

/// The box, in window coordinates.
private struct MacBox: View {
    let rect: CGRect

    var body: some View {
        GeometryReader { space in
            let origin = space.frame(in: .global).origin
            Rectangle().fill(AppColor.tintFill.opacity(0.18))
                .overlay { Rectangle().strokeBorder(AppColor.tintFill) }
                .frame(width: rect.width, height: rect.height)
                .offset(x: rect.minX - origin.x, y: rect.minY - origin.y)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

extension View {
    /// See `MacSeriesPageHost`.
    func macSeriesPage(keepsDetails: Bool = true) -> some View { modifier(MacSeriesPageHost(keepsDetails: keepsDetails)) }
}
#endif
