import SwiftUI
import MangaCore

// Selecting several series or chapters at once on iPhone and iPad (John,
// 2026-12-14): the long-press menu's Select picks the item and starts
// selecting; then taps pick more, a slide across items picks every item it
// passes (`SlideSelectRecognizer`), the cover's top-left mark gives way to
// a checkbox, the top bar has Select All and Done, and the tab bar gives
// way to the selection's actions (docs/IOS.md, "Selecting several").
// Library grids and lists select series; a series page selects chapters.
// Apple TV has no Select.

/// One page's selection: whether it's on, what's picked, and where each
/// item on screen is, for slide to select. The page that offers Select
/// owns one and hands it down (`seriesSelection`, `chapterSelection`);
/// posters, tiles and rows read it there.
@MainActor
@Observable
final class SelectionSession<Item: Identifiable> where Item.ID: Sendable {
    /// Selecting: a tap picks instead of opening, the checkbox shows, and
    /// the page's bars change.
    private(set) var isActive = false
    private(set) var selected: Set<Item.ID> = []
    /// The items in the order the page shows them; the page keeps it
    /// current. Select All picks these, and a slide picks the run of them
    /// between where it started and where the finger is.
    @ObservationIgnored var items: [Item] = []
    /// Where each item on screen is, in window coordinates (slide to
    /// select). Items report their own frame (`selectable`).
    @ObservationIgnored var frames: [Item.ID: CGRect] = [:]

    /// The slide under way: the item it started on, whether it picks or
    /// unpicks, and what was picked before it (items it passes and then
    /// leaves go back to that).
    @ObservationIgnored private var slideAnchor: Int?
    @ObservationIgnored private var slidePicks = true
    @ObservationIgnored private var slideBefore: Set<Item.ID> = []
    @ObservationIgnored private var slideLast: Int?
    /// When the last slide ended: the lift that ends a slide isn't also a
    /// tap on the item it started on.
    @ObservationIgnored private var slideEndedAt: Date?

    var count: Int { selected.count }

    func isSelected(_ id: Item.ID) -> Bool { selected.contains(id) }

    /// The picked items, in the page's order.
    var selectedItems: [Item] { items.filter { selected.contains($0.id) } }

    /// Every item on the page is picked.
    var allSelected: Bool { !items.isEmpty && items.allSatisfy { selected.contains($0.id) } }

    /// The bar's title: "3 Selected", or "Select Items" with none.
    var title: String { selected.isEmpty ? "Select Items" : "\(selected.count) Selected" }

    /// The long-press menu's Select: this item, and selecting from now on.
    /// With nil (a library's "…" menu) nothing is picked yet.
    func begin(with id: Item.ID? = nil) {
        selected = id.map { [$0] } ?? []
        #if targetEnvironment(macCatalyst)
        if let id { rules.click(id) } // a run starts there
        #endif
        isActive = true
        Haptics.selectionChanged()
    }

    /// The menu's Select for `item`, or nil while already selecting.
    func menuSelect(_ item: Item) -> (() -> Void)? {
        isActive ? nil : { [weak self] in self?.begin(with: item.id) }
    }

    func toggle(_ id: Item.ID) {
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        Haptics.selectionChanged()
    }

    /// A tap on an item while selecting: toggles it, unless the finger was
    /// sliding (the slide has already picked).
    func tap(_ id: Item.ID) {
        if slideAnchor != nil { return }
        if let slideEndedAt, Date().timeIntervalSince(slideEndedAt) < 0.3 { return }
        #if targetEnvironment(macCatalyst)
        if !keys.contains(.shift) { keys = .command } // selecting, a plain click does the same
        _ = takes(id)
        #else
        toggle(id)
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// What was held down at the last press on an item.
    @ObservationIgnored var keys: UIKeyModifierFlags = []
    @ObservationIgnored private var rules = PointerSelection<Item.ID>()

    /// A click with ⌘ or ⇧ picks, by the covers' rules. False: a plain one.
    func takes(_ id: Item.ID) -> Bool {
        defer { keys = [] } // the keyboard comes here too, without a press
        guard !keys.isDisjoint(with: [.command, .shift]) else { return false }
        if rules.selected != selected { rules.box(selected, adding: []) } // Select All goes past the rules
        if keys.contains(.command) { rules.toggle(id) } else { rules.extend(to: id, in: [.init(ids: items.map(\.id), columns: 1)]) }
        if !isActive { begin() }
        selected = rules.selected
        if selected.isEmpty { end() }
        return true
    }
    #endif

    func selectAll() { selected = Set(items.map(\.id)) }

    func deselectAll() { selected = [] }

    /// Done, an action that ran, or the page going away.
    func end() {
        isActive = false
        selected = []
        #if targetEnvironment(macCatalyst)
        rules.clear()
        #endif
        slideAnchor = nil
        slideLast = nil
    }

    /// Drops picks of items the page no longer shows (a filter changed).
    func keepOnly(_ shown: [Item]) {
        let ids = Set(shown.map(\.id))
        let kept = selected.intersection(ids)
        if kept != selected { selected = kept }
    }

    // MARK: Slide to select

    /// The index in `items` of the item under `point`, if any: the one it's
    /// on, or else the nearest one beside it on the same line, up to half
    /// a touch target away. A row's checkbox sits in the list's inset, just
    /// before the row's own frame (iPhone, 2026-12-15).
    private func index(at point: CGPoint) -> Int? {
        guard let id = frames.first(where: { $0.value.contains(point) })?.key ?? nearest(beside: point) else {
            return nil
        }
        return items.firstIndex { $0.id == id }
    }

    private func nearest(beside point: CGPoint) -> Item.ID? {
        var best: (id: Item.ID, gap: CGFloat)?
        for (id, frame) in frames where frame.minY <= point.y && point.y < frame.maxY {
            let gap = max(frame.minX - point.x, point.x - frame.maxX)
            if gap <= Size.minTarget / 2, gap < (best?.gap ?? .infinity) { best = (id, gap) }
        }
        return best?.id
    }

    /// Whether a slide from `start` picks: it starts on an item and goes
    /// sideways, or (rows) starts on a row's checkbox, `column` points from
    /// its leading edge, and goes any way.
    func slideCanBegin(at start: CGPoint, sideways: Bool, column: CGFloat) -> Bool {
        guard isActive, let index = index(at: start), let frame = frames[items[index].id] else { return false }
        return sideways || start.x - frame.minX <= column
    }

    /// The slide's first item: it picks when that item wasn't picked, and
    /// unpicks when it was, like Photos.
    func slideBegan(at start: CGPoint) {
        guard isActive, let index = index(at: start) else { return }
        slideAnchor = index
        slidePicks = !selected.contains(items[index].id)
        slideBefore = selected
        slideLast = nil
    }

    /// Picks (or unpicks) every item from the first one to the one under
    /// the finger, in the page's order; items the slide has left go back
    /// to how they were.
    func slideMoved(to point: CGPoint) {
        guard let anchor = slideAnchor, let current = index(at: point), current != slideLast,
              anchor < items.count, current < items.count else { return }
        slideLast = current
        var next = slideBefore
        for item in items[min(anchor, current)...max(anchor, current)] {
            if slidePicks { next.insert(item.id) } else { next.remove(item.id) }
        }
        if next != selected {
            selected = next
            Haptics.selectionChanged()
        }
    }

    func slideEnded() {
        if slideAnchor != nil { slideEndedAt = Date() }
        slideAnchor = nil
        slideLast = nil
    }
}

/// Whether a page in this tab is selecting, so the tab's own bottom chrome
/// (the iPad tab menu, the On Deck bar) steps aside for the selection's
/// actions, as the tab bar does. Set by `IOSMainTabs`.
@MainActor
@Observable
final class SelectionChrome {
    var isSelecting = false
}

extension EnvironmentValues {
    /// The Library grid's selection of series; nil where a page offers no
    /// Select (Home, Collection, Search, Apple TV).
    @Entry var seriesSelection: SelectionSession<SeriesSummary>? = nil
    /// The series page's selection of chapters; nil elsewhere.
    @Entry var chapterSelection: SelectionSession<Chapter>? = nil
    /// The tabs' bottom chrome, told while a page selects.
    @Entry var selectionChrome: SelectionChrome? = nil
}

/// The checkbox that takes the place of a cover's top-left mark (the
/// favorite heart) or a chapter row's read mark while selecting: a
/// rounded square the size of the cover's corner tags, filled with the
/// tint and checked when picked.
struct SelectionCheckbox: View {
    let isSelected: Bool
    /// Over a cover: on the corner tags' dark plate, outlined in white.
    /// In a row: outlined in the secondary color.
    var onCover = true

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.small)
        Group {
            if isSelected {
                Image(panelName: "checkmark")
                    .font(PosterTagStyle.font)
                    .foregroundStyle(AppColor.onTintFill)
                    .frame(width: PosterTagStyle.height, height: PosterTagStyle.height)
                    .background(AppColor.tintFill, in: shape)
            } else if onCover {
                shape.strokeBorder(.white, lineWidth: SelectionMetrics.outline)
                    .frame(width: PosterTagStyle.height, height: PosterTagStyle.height)
                    .infoPlate(in: shape, opacity: PosterTagStyle.opacity)
            } else {
                shape.strokeBorder(.secondary, lineWidth: SelectionMetrics.outline)
                    .frame(width: PosterTagStyle.height, height: PosterTagStyle.height)
            }
        }
        // The item says Selected or Not Selected itself (`selectable`).
        .accessibilityHidden(true)
    }
}

enum SelectionMetrics {
    /// The unpicked checkbox's outline.
    static let outline: CGFloat = 1.5
    /// The ring around a picked cover.
    static let ring: CGFloat = 3
}

extension View {
    /// A picked cover's ring, in the tint, inside its rounded corners: the
    /// 2:3 top (`coverSize`) of the cell it's on. Put it on the cell,
    /// outside the long-press menu's view: inside, the menu's preview
    /// still held the cover as Select closed the menu, and its mask cut
    /// the ring (John, 2026-12-20).
    func selectionRing(_ isSelected: Bool) -> some View {
        overlay(alignment: .top) {
            if isSelected {
                RoundedRectangle(cornerRadius: Radius.cover)
                    .strokeBorder(AppColor.tintFill, lineWidth: SelectionMetrics.ring)
                    .coverSize()
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
    }

    /// While `session` is selecting, a tap on this item picks or unpicks it
    /// instead of opening it, and VoiceOver reads it as a selectable item
    /// (its `label`, Selected or Not Selected) under the same identifier
    /// it has when it opens, so UI tests find it either way. Always notes
    /// where the item is for slide to select. Does nothing without a
    /// session.
    func selectable<Item: Identifiable>(in session: SelectionSession<Item>?, item: Item, label: String,
                                        identifier: String) -> some View where Item.ID: Sendable {
        modifier(SelectableItem(session: session, item: item, label: label, identifier: identifier))
    }

    /// The identifier of an item's own button (the one that opens it),
    /// which steps aside while selecting: hidden from VoiceOver and
    /// renamed `<identifier>.item`, so only the layer that picks the item
    /// (`selectable`) answers to `identifier`. Put it on the button itself,
    /// before its long-press menu: hidden from outside the menu, UI tests
    /// still found the button (2026-12-15).
    func selectableIdentifier(_ identifier: String, selecting: Bool) -> some View {
        accessibilityIdentifier(selecting ? "\(identifier).item" : identifier)
            .accessibilityHidden(selecting)
    }
}

private struct SelectableItem<Item: Identifiable>: ViewModifier where Item.ID: Sendable {
    let session: SelectionSession<Item>?
    let item: Item
    let label: String
    let identifier: String
    #if targetEnvironment(macCatalyst)
    @Environment(\.pickedChaptersMenu) private var pickedMenu
    #endif

    func body(content: Content) -> some View {
        if let session {
            let selecting = session.isActive
            let picked = session.isSelected(item.id)
            let id = item.id
            content
                // The item's own button (open, its menu) is out of reach
                // while selecting; the layer over it takes the taps.
                .accessibilityHidden(selecting)
                .allowsHitTesting(!selecting)
                .overlay {
                    if selecting {
                        // A tap, not a Button: a Button keeps the touch
                        // until the finger is well past the item (about
                        // 70 points), and slide to select waited for it
                        // (iPhone: a slide to the next poster picked
                        // nothing). A tap gives up as soon as the finger
                        // moves. It still reads as a button.
                        Color.clear
                            .contentShape(Rectangle())
                            .onTapGesture { session.tap(id) }
                            #if targetEnvironment(macCatalyst)
                            .contextMenu { if picked, let pickedMenu { pickedMenu() } }
                            #endif
                            .accessibilityRepresentation {
                                Button(label) { session.toggle(id) }
                                    // The value alone: with the Selected
                                    // trait too, it read "Selected, Selected".
                                    .accessibilityValue(picked ? "Selected" : "Not Selected")
                                    .accessibilityIdentifier(identifier)
                            }
                    }
                }
                #if targetEnvironment(macCatalyst)
                .gesture(MacPress(isShared: true) { _, keys in session.keys = keys })
                #endif
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { session.frames[id] = $0 }
                .onDisappear { session.frames[id] = nil }
        } else {
            content
        }
    }
}

/// The long-press menu's Select, set apart from the items after it. A
/// divider, not a `Section`: a menu item inside a section loses its
/// accessibility identifier.
struct SelectMenuItem: View {
    let identifier: String
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            Label("Select", panelImage: "checkmark.square")
        }
        .accessibilityIdentifier(identifier)
        Divider()
    }
}

#if os(iOS)
/// Whether a page under this view is selecting: a close button of the
/// page's host (a linked series page's ✕) steps aside for Select All too.
struct SelectingKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

extension View {
    /// While `session` selects, the top bar is Select All (Deselect All
    /// once everything is picked), the count and Done, each on its own,
    /// as in Files and Mail; the back button steps aside for Select All.
    /// The three in one trailing group were cramped (John, 2026-12-20).
    func selectionTopBar<Item: Identifiable>(_ session: SelectionSession<Item>) -> some View where Item.ID: Sendable {
        navigationBarBackButtonHidden(session.isActive)
            .preference(key: SelectingKey.self, value: session.isActive)
            .toolbar {
                if session.isActive {
                    ToolbarItem(placement: .topBarLeading) {
                        Button {
                            if session.allSelected { session.deselectAll() } else { session.selectAll() }
                        } label: {
                            Text(session.allSelected ? "Deselect All" : "Select All").fixedSize()
                        }
                        .accessibilityIdentifier("select.all")
                    }
                    ToolbarItem(placement: .principal) {
                        Text(session.title)
                            .font(AppFont.ui(.headline))
                            .accessibilityIdentifier("select.title")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Done") { session.end() } // save-button-ok: ends selecting, as in Photos and Files; nothing to save
                            .fontWeight(.semibold)
                            #if targetEnvironment(macCatalyst)
                            .keyboardShortcut(.cancelAction)
                            #endif
                            .accessibilityIdentifier("select.done")
                    }
                }
            }
    }
}
#endif
