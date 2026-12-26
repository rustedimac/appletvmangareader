import MangaCore
import SwiftUI

// iPhone and iPad screen layout: one side margin for every screen, a
// readable column on wide windows, inset-grouped row cards and chips.
// docs/DESIGN_GUIDE.md "iPhone and iPad layout" has the rules. On tvOS every
// modifier here leaves the view as it is (the safe area already gives
// 80 pt) and the containers keep the layout the TV screens always had.

#if os(iOS)
extension Layout {
    /// The system's side margin: where a form's inset-grouped cards start,
    /// and so where every screen's content and its bar title start. 16 pt
    /// in compact windows narrower than `wideCompactWidth` (iPhone SE …
    /// iPhone Pro), 20 pt in wider ones (Plus / Pro Max phones) and in
    /// regular width (iPad, also in Split View and Stage Manager). An
    /// iPhone in landscape beside the Dynamic Island or notch
    /// (`sideSafeArea` > 0) is as far from the safe area's edge as system
    /// forms are: 8 pt on iOS 27 (70 pt from the window edge on an iPhone
    /// 17 Pro, 62 + 8), 16 pt on iOS 26 (78 pt). An iPhone SE in landscape
    /// has no side safe area and keeps 20 pt. Beside an iPhone Duo's side
    /// bar only that side is inset: `width` counts it, and `sideSafeArea`
    /// is 0, as in system forms there.
    /// The iPad sidebar is a side safe area too, but iPads keep 20 pt.
    /// Follows the window, not the device, except for that phone case.
    static func contentMargin(width: CGFloat, sizeClass: UserInterfaceSizeClass?,
                              sideSafeArea: CGFloat = 0) -> CGFloat {
        // Forms sit 8 pt (iOS 27) or 16 pt (iOS 26) from a phone's side
        // safe area.
        if sideSafeArea > 0, UIDevice.current.userInterfaceIdiom == .phone {
            if #available(iOS 27.0, *) { return 8 }
            return 16
        }
        return sizeClass == .regular || width >= wideCompactWidth ? 20 : 16
    }

    /// Beside a side bar on a wide screen (an iPhone Duo open and held
    /// wide), pages keep the bar's room clear on the leading side too, so
    /// they are centered on the screen and its fold. 0 everywhere else: both
    /// sides of an iPhone in landscape are inset, an iPad's sidebar leads,
    /// and the closed Duo is compact.
    static func mirroredInset(leading: CGFloat, trailing: CGFloat, sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        sizeClass == .regular ? max(0, trailing - leading) : 0
    }

    /// UIKit's minimum layout margin grows from 16 to 20 pt at this width.
    static let wideCompactWidth: CGFloat = 414

    /// The trailing inset that keeps a column of at most `column` points
    /// (`Size.formColumn` for forms) starting at the content margin, under
    /// the large title, with the spare width on the trailing side.
    /// `available` is the width inside the safe area (a floating iPad
    /// sidebar is a safe-area inset). A window only a little wider than the
    /// column (iPad mini in portrait, 744 pt) keeps the plain margin.
    static func readableTrailingInset(available: CGFloat, margin: CGFloat,
                                      column: CGFloat = Size.formColumn) -> CGFloat {
        let spare = (available - margin - column).rounded(.down)
        return spare >= margin + readableSlack ? spare : margin
    }

    /// The inset on each side that centers a column of at most `column`
    /// points in the window, for a page with no navigation title to line up
    /// with (the first-run welcome). Nil while the window is no wider than
    /// the column plus its margins: the page keeps its plain margins.
    static func centeredColumnInset(available: CGFloat, sizeClass: UserInterfaceSizeClass?,
                                    column: CGFloat = Size.formColumn) -> CGFloat? {
        let margin = contentMargin(width: available, sizeClass: sizeClass)
        let side = ((available - column) / 2).rounded(.down)
        return side >= margin + readableSlack / 2 ? side : nil
    }

    /// How much wider than the margin the spare width must be before the
    /// column is capped.
    static let readableSlack: CGFloat = Space.xl

    /// iPad in a regular-width window (every iPad size and orientation, not
    /// Split View or Slide Over): the iPad shell's layout (`IPadShell`)
    /// applies. So it does on an iPhone's folding screen, open and held tall.
    /// Other iPhones and compact iPad windows keep the iPhone rules.
    static func usesIPadShell(sizeClass: UserInterfaceSizeClass?) -> Bool {
        sizeClass == .regular && (Platform.isPadOrMac || FoldLine.current?.isVertical == false)
    }

    /// The width of the app's key window (0 before it has one).
    @MainActor static var windowWidth: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
        return window?.bounds.width ?? 0
    }

    /// The side inset that centers the iPad reading column
    /// (`IPadShell.columnWidth`) in `available` points.
    static func iPadColumnInset(available: CGFloat, columnMax: CGFloat = IPadShellLayout.columnMax) -> CGFloat {
        CGFloat(IPadShellLayout.columnInset(available: Double(available), columnMax: Double(columnMax)))
    }

    /// Where the content of the screen (or sheet) that `container` spans
    /// starts, in window coordinates: the container's leading edge, its
    /// leading safe-area inset, then `contentMargin`. `container` is the
    /// navigation bar a tab root's title sits in (`browseBar`): it is as
    /// wide as the page, so in a form sheet on iPad the line is the
    /// sheet's, not the window's. Nil until it is in a window with a size.
    static func contentLine(in container: UIView, onReadingColumn: Bool = false) -> CGFloat? {
        guard container.window != nil else { return nil }
        let insets = container.safeAreaInsets
        let available = container.bounds.width - insets.left - insets.right
        guard available > 0 else { return nil }
        let sizeClass: UserInterfaceSizeClass? = switch container.traitCollection.horizontalSizeClass {
        case .regular: .regular
        case .compact: .compact
        default: nil
        }
        let leadingEdge = container.convert(CGPoint.zero, to: nil).x
        // A page on the iPad reading column starts at the column's edge.
        // Not in a sheet: the column is the window's, and a sheet's bar is
        // narrower than its window.
        if onReadingColumn, usesIPadShell(sizeClass: sizeClass),
           let window = container.window, container.bounds.width >= window.bounds.width - 1 {
            return leadingEdge + insets.left + iPadColumnInset(available: available)
        }
        return leadingEdge + insets.left
            + mirroredInset(leading: insets.left, trailing: insets.right, sizeClass: sizeClass)
            + contentMargin(width: container.bounds.width, sizeClass: sizeClass,
                            sideSafeArea: min(insets.left, insets.right))
    }
}
#endif

/// What `iPadReadingScrollColumn` is on iPhone and compact iPad windows.
enum ReadingFallback {
    /// `screenMargins()`.
    case screenMargins
    /// `readableScrollColumn()`.
    case readableColumn
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// This screen's side margin (`Layout.contentMargin`), set by
    /// `screenMargins()` so rows and chips inside can line up with it.
    @Entry var contentMargin = LiveWidth.safeSide
    /// True on a page with the grouped background, where row cards use the
    /// grouped card color.
    @Entry var isGroupedPage = false
    /// iPad with the top tab bar (or sidebar): the bar already names the
    /// screen, so tab roots draw no title of their own (`browseBar`).
    @Entry var tabBarNamesScreen = false
    /// iPad in a regular-width window: the tabs are a floating menu in the
    /// bottom trailing corner (`IPadTabMenu`), so the top of the screen is
    /// the screen's own (Collection puts its sections there).
    @Entry var usesIPadTabMenu = false
    /// How much of the bottom the iPad tab menu takes, or on iPhone the On
    /// Deck bar adds to the folded tabs while it shows (0 without either).
    /// Each page's margin rule leaves it as room at the end; overlays pinned
    /// to a screen edge (the library's A–Z index) stop above it themselves.
    @Entry var ipadTabMenuClearance: CGFloat = 0
    /// The page is laid out on the iPad reading column
    /// (`iPadReadingFormColumn()` / `iPadReadingScrollColumn()`): its bar
    /// title moves onto the column's edge on iPad. Set around the page,
    /// outside its bar (`onIPadReadingColumn()`).
    @Entry var titleOnReadingColumn = false
    /// Set by `tabRootTitle()` on a tab's root page only (pushed pages
    /// don't inherit it): `SettingsPage` then draws no title.
    @Entry var hidesTabRootTitle = false
    /// Set by `tabRootTitle()` on a tab's root page: `SettingsPage` gives
    /// it the large title, and every other page a small one.
    @Entry var isTabRoot = false
    /// The page is one of two side by side on an open folding iPhone
    /// (`SettingsPanes`).
    @Entry var isFoldHalf = false
    /// Mac: 0 on a page that fills its window's room or its cover, infinite
    /// in a sheet or on a page that never takes the reading column. Nil: a
    /// page is as wide as the window.
    @Entry var pageWidth: CGFloat?
    #if targetEnvironment(macCatalyst)
    /// Search in a page's bar (`MacSearchItem`); nil on Search.
    @Entry var macSearch: MacSearch?
    #endif
}

/// A width in the environment that follows the window (`contentMargin`). An
/// object, so dragging a window's edge redraws only the few views that read
/// it: a plain value there redoes every text and button under it at each
/// pixel. Read and set on the main actor only.
@Observable
final class LiveWidth: @unchecked Sendable {
    var value: CGFloat

    init(_ value: CGFloat) { self.value = value }

    static let safeSide = LiveWidth(Layout.safeSide)
}

#if os(iOS)
/// Measures the width the screen gets inside the safe area (a floating
/// iPad sidebar is a leading safe-area inset) and applies one of the margin
/// rules. Content always starts at the content margin, under the large
/// title; on wide windows the spare width goes to the trailing side.
private struct MarginRule: ViewModifier {
    let kind: RuledMargins.Kind
    @State private var room = RuledMargins.Room()

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        switch kind {
        case .readingForm, .readingScroll:
            // The column's margins change with every width: worked out in the
            // same layout pass. Measured and handed back, the page was laid out
            // twice, first with the last width's. Only around a form or a
            // scroll view, which fill their room as a `GeometryReader` does.
            GeometryReader {
                content
                    .frame(maxWidth: .infinity, maxHeight: .infinity) // a page still loading stays in the middle
                    .modifier(RuledMargins(kind: kind, room: RuledMargins.Room($0)))
            }
        default:
            measured(content)
        }
        #else
        measured(content)
        #endif
    }

    private func measured(_ content: Content) -> some View {
        content
            .modifier(RuledMargins(kind: kind, room: room))
            .onGeometryChange(for: RuledMargins.Room.self) { RuledMargins.Room($0) } action: { room = $0 }
    }
}

/// `MarginRule`'s margins for the `room` a page has.
private struct RuledMargins: ViewModifier {
    enum Kind {
        /// The content margin on both sides.
        case screen
        /// A form's cards at most the readable column wide on wide windows.
        case form
        /// The same column, centered in the window.
        case centeredForm
        /// A scroll view's content at most this wide.
        case column(CGFloat)
        /// The iPad reading column (`IPadShell`) for a `Form`: centered,
        /// 700 pt or the window less 80 pt. Elsewhere the same as `form`.
        case readingForm
        /// The iPad reading column for a scroll view that isn't a form.
        /// Elsewhere `screen` (a browse page) or `column(Size.formColumn)`.
        /// `columnMax`: the widest it gets.
        case readingScroll(elsewhere: ReadingFallback, columnMax: CGFloat = IPadShellLayout.columnMax)
    }

    struct Room: Equatable {
        var available: CGFloat = 0
        var leadingSafeArea: CGFloat = 0
        var trailingSafeArea: CGFloat = 0
        /// The page's whole width, safe areas included.
        var width: CGFloat = 0
        /// The inset both sides have (an iPhone in landscape), not a side
        /// bar's on one side.
        var sideSafeArea: CGFloat { min(leadingSafeArea, trailingSafeArea) }

        init() {}

        nonisolated init(_ proxy: GeometryProxy) {
            // The proxy's size is already inside the safe area (beside
            // an iPad sidebar: 853 pt wide with a 280 pt leading inset
            // in a 1,133 pt window), so the insets aren't subtracted.
            available = proxy.size.width
            leadingSafeArea = proxy.safeAreaInsets.leading
            trailingSafeArea = proxy.safeAreaInsets.trailing
            width = available + leadingSafeArea + trailingSafeArea
        }
    }

    let kind: Kind
    let room: Room
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.ipadTabMenuClearance) private var menuClearance
    @Environment(\.isFoldHalf) private var isFoldHalf
    @Environment(\.pageWidth) private var pageWidth
    @State private var line = LiveWidth(Layout.safeSide)

    func body(content: Content) -> some View {
        let margin = Layout.contentMargin(width: room.width, sizeClass: sizeClass,
                                          sideSafeArea: room.sideSafeArea)
        ruled(content, margin: margin)
            // The iPad tab menu floats over the bottom trailing corner: the
            // page itself ends above it. A safe-area inset on the tab, outside
            // its NavigationStack, didn't reach the scroll views (Settings
            // ended at the window's bottom, under the menu).
            .modifier(BottomClearance(height: menuClearance))
            // Strips and rows inside line up with the column's edge.
            .environment(\.contentMargin, line)
            .onChange(of: leadingLine(margin: margin), initial: true) { line.value = $1 }
    }

    @ViewBuilder
    private func ruled(_ content: Content, margin: CGFloat) -> some View {
        switch kind {
        case .screen:
            screen(content, margin: margin)
        case .form:
            ruledForm(content, margin: margin)
        case .centeredForm:
            // Equal space on both sides; narrow windows keep the form's
            // own insets (nil).
            let side = Layout.centeredColumnInset(available: room.available, sizeClass: sizeClass)
            content
                .contentMargins(.leading, side.map { $0 + room.leadingSafeArea }, for: .scrollContent)
                .contentMargins(.trailing, side.map { $0 + room.trailingSafeArea }, for: .scrollContent)
        case .readingForm:
            if onIPadColumn {
                let side = Layout.iPadColumnInset(available: room.available)
                content
                    .contentMargins(.leading, side + room.leadingSafeArea, for: .scrollContent)
                    .contentMargins(.trailing, side + room.trailingSafeArea, for: .scrollContent)
            } else {
                ruledForm(content, margin: margin, side: settingsInset)
            }
        case .readingScroll(let elsewhere, let columnMax):
            // One view at every width: a branch would rebuild the page, back
            // at its top, when a phone unfolds or turns or a window resizes.
            let side = onIPadColumn ? scrollInset(columnMax, margin: margin) : nil
            content
                .pageScrollIndicatorHidden()
                .safeAreaPadding(.leading, side ?? margin + mirrored)
                .safeAreaPadding(.trailing, side ?? (elsewhere == .screenMargins ? margin : trailingInset(margin: margin)))
        case .column(let column):
            ruledColumn(content, margin: margin, column: column)
        }
    }

    /// The iPad shell's reading column applies: iPad in a regular-width
    /// window, on a page that spans the window (a sheet keeps its own
    /// insets).
    private var onIPadColumn: Bool {
        Layout.usesIPadShell(sizeClass: sizeClass) && room.width > 0 && room.width >= (pageWidth ?? wholeWindow) - 1
    }

    /// The reading column's side; on the Mac it's no narrower than it has to
    /// be, so the page starts under its title.
    private func scrollInset(_ columnMax: CGFloat, margin: CGFloat) -> CGFloat {
        Platform.isMac ? max(margin, ((room.available - columnMax) / 2).rounded(.down))
            : Layout.iPadColumnInset(available: room.available, columnMax: columnMax)
    }

    /// A wide settings page on the Mac (Add Server from Welcome): the cards sit
    /// in the middle, under the page's title.
    private var settingsInset: CGFloat? {
        Platform.isMac ? Layout.centeredColumnInset(available: room.available, sizeClass: sizeClass) : nil
    }

    /// On the Mac a page that spans its window says so with `pageWidth`.
    private var wholeWindow: CGFloat { Platform.isMac ? .infinity : Layout.windowWidth }

    /// Where this page's content starts, from the safe area's leading
    /// edge: the iPad reading column's edge, or the content margin.
    private func leadingLine(margin: CGFloat) -> CGFloat {
        switch kind {
        case .readingForm:
            onIPadColumn ? Layout.iPadColumnInset(available: room.available) : settingsInset ?? margin + mirrored
        case .readingScroll(_, let columnMax):
            onIPadColumn ? scrollInset(columnMax, margin: margin) : margin + mirrored
        default:
            margin + mirrored
        }
    }

    private var mirrored: CGFloat {
        Layout.mirroredInset(leading: room.leadingSafeArea, trailing: room.trailingSafeArea, sizeClass: sizeClass)
    }

    /// `readableTrailingInset`, or beside a mirrored side bar the plain
    /// margin for a form-wide column, so it stays centered on the fold.
    private func trailingInset(margin: CGFloat, column: CGFloat = Size.formColumn) -> CGFloat {
        if mirrored > 0, column >= Size.formColumn { return margin }
        return Layout.readableTrailingInset(available: room.available - mirrored, margin: margin, column: column)
    }

    private func screen(_ content: Content, margin: CGFloat) -> some View {
        content
            .pageScrollIndicatorHidden()
            .safeAreaPadding(.leading, margin + mirrored)
            .safeAreaPadding(.trailing, margin)
    }

    /// The leading side always keeps the form's own inset (it lines up
    /// with the title); on wide windows the spare width goes to the
    /// trailing side, narrow windows keep the trailing inset too (nil).
    private func ruledForm(_ content: Content, margin: CGFloat, side: CGFloat? = nil) -> some View {
        let trailing = trailingInset(margin: margin)
        // The closed Duo held sideways has its side bar on the leading side,
        // where a form's own cards start right at the bar, not under the title.
        let placesLeading = mirrored > 0 || (sizeClass == .compact && room.leadingSafeArea > room.trailingSafeArea)
        // Two halves side by side: the inner margins make the gap at the fold,
        // and the same above starts both on one line.
        let half = isFoldHalf ? FoldLine.paneGap / 2 : nil
        let side = half ?? side
        return content
            // No edge elsewhere: nil would undo a page's own top margin.
            .contentMargins(isFoldHalf ? .top : [], half, for: .scrollContent)
            .contentMargins(.leading, side.map { $0 + room.leadingSafeArea } ?? (placesLeading ? margin + mirrored + room.leadingSafeArea : nil), for: .scrollContent)
            .contentMargins(.trailing, side.map { $0 + room.trailingSafeArea }
                                ?? (trailing > margin || mirrored > 0 ? trailing + room.trailingSafeArea : nil),
                            for: .scrollContent)
    }

    private func ruledColumn(_ content: Content, margin: CGFloat, column: CGFloat) -> some View {
        let trailing = trailingInset(margin: margin, column: column)
        return content
            .pageScrollIndicatorHidden()
            .safeAreaPadding(.leading, margin + mirrored)
            .safeAreaPadding(.trailing, trailing)
    }
}
#endif

#if os(iOS)
/// A page's room at its end for the bottom chrome. The iPad menu's is an
/// empty safe-area bar with the soft scroll edge, so what scrolls under the
/// floating glass is softened as under the tab bar. The iPhone On Deck bar's
/// is plain padding: a pull past the end brings the folded tabs back, but iOS
/// keeps the folded safe area, and the bar would cover the last row
/// (docs/ON_DECK.md). The same view at every height: the room goes to 0 and
/// back when On Deck's entry comes or goes and while the keyboard shows,
/// and a different view there would rebuild the page (scroll position,
/// state and a field's focus lost).
private struct BottomClearance: ViewModifier {
    let height: CGFloat
    @Environment(\.usesIPadTabMenu) private var isMenu

    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.bottom, isMenu ? 0 : height)
            .scrollEdgeEffectStyle(isMenu && height > 0 ? .soft : .automatic, for: .bottom)
            .safeAreaBar(edge: .bottom, spacing: 0) {
                Color.clear.frame(height: isMenu ? height : 0).allowsHitTesting(false)
            }
    }
}
#endif

extension View {
    /// For a sheet's content: the iPad tab menu isn't over a sheet, so its
    /// pages leave no room at the end for it (the room comes down the
    /// environment from the tab otherwise).
    func outsideTabMenu() -> some View {
        environment(\.ipadTabMenuClearance, 0)
    }

    /// The screen's side margins (iPhone and iPad): content starts where the
    /// large title starts. Safe-area padding, so scroll views and shelves
    /// still scroll under the margin to the window edge. Something that
    /// belongs in the margin (the A–Z index) goes in an overlay on top.
    /// Hides the vertical scroll indicator (`pageScrollIndicatorHidden`).
    @ViewBuilder func screenMargins() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .screen))
        #endif
    }

    /// For a `Form` or `List` (iPhone and iPad): the cards start at the
    /// system inset, under the large title; on a window wider than the
    /// readable column they are at most `Size.formColumn` wide, the spare
    /// width on the trailing side. Content margins, not padding, so the
    /// scroll indicator stays at the window edge.
    @ViewBuilder func readableFormColumn() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .form))
        #endif
    }

    /// The readable form column centered in the window, for a page with no
    /// navigation title above it to line up with (the first-run welcome):
    /// a leading column there left a third of a 13-inch iPad empty.
    @ViewBuilder func centeredFormColumn() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .centeredForm))
        #endif
    }

    /// The same readable column for a scroll view that isn't a form (row
    /// card pages, text): content starts at the content margin and is at
    /// most `column` wide, at least the margin from the trailing side. Use it instead of
    /// `screenMargins()`, not with it.
    @ViewBuilder func readableScrollColumn(_ column: CGFloat = Size.formColumn) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .column(column)))
        #endif
    }

    /// For a `Form` on a reading-column page (Settings, Collection's row
    /// sections, Search, sheets like Downloads): on iPad in a regular-width
    /// window, the iPad shell's column (`IPadShell.columnWidth`: 700 pt, or
    /// the window less 80 pt on an iPad mini in portrait), centered. On
    /// iPhone and compact iPad windows it is `readableFormColumn()`.
    @ViewBuilder func iPadReadingFormColumn() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .readingForm))
        #endif
    }

    /// The iPad shell's centered reading column for a scroll view that
    /// isn't a form (the series page, Collection, Search). On iPhone and
    /// compact iPad windows it is `screenMargins()` (the default) or
    /// `readableScrollColumn()`. Use it instead of those, not with them.
    @ViewBuilder func iPadReadingScrollColumn(elsewhere: ReadingFallback = .screenMargins,
                                              columnMax: CGFloat = IPadShellLayout.columnMax) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .readingScroll(elsewhere: elsewhere, columnMax: columnMax)))
        #endif
    }

    /// Tells the page's bar title that the page is on the iPad reading
    /// column. Put it outside `browseBar`, so the title sees it.
    func onIPadReadingColumn() -> some View {
        environment(\.titleOnReadingColumn, true)
    }

    /// A page of cards (stat tiles) on the grouped background (iPhone and
    /// iPad). Nothing on tvOS.
    @ViewBuilder func groupedPageBackground() -> some View {
        #if os(tvOS)
        self
        #else
        background(Color(uiColor: .systemGroupedBackground))
            .environment(\.isGroupedPage, true)
        #endif
    }

    /// Padding that only the TV layout has (its old literal numbers). On
    /// iPhone and iPad the screen margin rule places the content instead.
    @ViewBuilder func tvPadding(_ edges: Edge.Set, _ length: CGFloat) -> some View {
        #if os(tvOS)
        padding(edges, length)
        #else
        self
        #endif
    }
}

/// A list of rows on iPhone and iPad: rows straight on the page, no card,
/// like Apple Music's track lists (John, 2026-12-20), with a thin separator
/// between rows that starts at the row text (`separatorLeading` from the
/// row's leading edge, e.g. past an icon column) and runs to the page
/// margin. Use it for lists of rows on pages that aren't a `Form` (Library
/// servers, bookmarks, history). The rows use `.listRowButtonStyle()`.
///
/// tvOS: a plain stack with `tvSpacing`, as before (rows are focus
/// platters there).
struct RowCard<Content: View>: View {
    var tvSpacing: CGFloat
    var separatorLeading: CGFloat = 0
    @ViewBuilder var content: Content

    var body: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: tvSpacing) { content }
        #else
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row
                    if row.id != rows.last?.id {
                        Divider().padding(.leading, separatorLeading)
                    }
                }
            }
        }
        #endif
    }
}

extension View {
    /// The card color behind content that isn't a list of rows (a stat
    /// tile, a card of bars), so it matches the row cards on its page:
    /// `RowCard`'s color on iPhone and iPad. A tint of the text color is
    /// darker than those cards in Dark and was hard to tell from the page
    /// on a dimmed screen (John, 2026-12-14, Collection > Stats). Apple TV
    /// has no card color (its rows are focus platters) and keeps that
    /// tint, the one the section tabs' track uses.
    /// Tiles in a grid pass `Radius.inner` (DESIGN_GUIDE §5).
    func cardBackground(radius: CGFloat = Radius.card) -> some View {
        modifier(CardBackground(radius: radius))
    }
}

private struct CardBackground: ViewModifier {
    let radius: CGFloat
    #if os(iOS)
    @Environment(\.isGroupedPage) private var isGroupedPage
    #endif

    func body(content: Content) -> some View {
        content.background(color, in: RoundedRectangle(cornerRadius: radius))
    }

    private var color: Color {
        #if os(tvOS)
        return Color.primary.opacity(0.08)
        #else
        return Color(uiColor: isGroupedPage ? .secondarySystemGroupedBackground : .secondarySystemBackground)
        #endif
    }
}

extension View {
    /// One row of a `RowCard` list drawn row by row, for long lazy lists
    /// (the series list, the word list) where `RowCard` would build every
    /// row at once: a separator under every row but the last. Nothing on
    /// tvOS.
    @ViewBuilder func cardRow(last: Bool, separatorLeading: CGFloat = 0) -> some View {
        #if os(tvOS)
        self
        #else
        VStack(alignment: .leading, spacing: 0) {
            self
            if !last {
                Divider().padding(.leading, separatorLeading)
            }
        }
        #endif
    }
}

#if os(iOS)
extension View {
    /// A row of a SwiftUI `List` drawn on the page like `RowCard`'s rows
    /// (John, 2026-12-20: like Apple Music): no card, the row at the
    /// system's side inset, where its section header starts (16 pt compact,
    /// 20 regular), lines only between rows, running to that margin. Put the rows' sections in `pageListSection()`.
    func pageListRow(first: Bool, last: Bool) -> some View {
        listRowInsets(.vertical, Space.s)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden, edges: first ? .top : [])
            .listRowSeparator(.hidden, edges: last ? .bottom : [])
            .alignmentGuide(.listRowSeparatorTrailing) { $0[.trailing] }
    }

    /// A `List` section with no side margins of its own (List content
    /// margins don't move it then; the safe area does).
    func pageListSection() -> some View {
        listSectionMargins(.horizontal, 0)
    }
}
#endif

enum RowCardMetrics {
    /// Row content inset from the list's edge: none on iPhone and iPad,
    /// where rows sit on the page margin with no card around them (John,
    /// 2026-12-20); the old card inset on Apple TV.
    static let inset: CGFloat = platformValue(tv: Space.l, touch: 0)

    /// iPhone and iPad: space between a row's text and the separators above
    /// and below it, in card rows with a title over a detail line (servers,
    /// series list, reading lists), so the text sits centered between the
    /// lines. Chapter rows pad by `Space.m`.
    static let verticalInset: CGFloat = Space.s

    /// iPhone and iPad: width of the touch target for a small trailing
    /// control in a row (a chapter's or reading-list entry's "…"), from the
    /// row's trailing edge inward, the row's full height. The glyph stays at the
    /// row inset; only the target grows. Wider where the row has the room.
    static func trailingTarget(_ sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        sizeClass == .regular ? 88 : 64
    }
}

/// A list header: the same look as a form's section header, lined up
/// with the row text below it.
struct RowCardHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        #if os(tvOS)
        Text(title).font(AppFont.ui(.headline)).foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
        #else
        Text(title)
            .font(AppFont.ui(.callout, weight: .semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, RowCardMetrics.inset)
            .accessibilityAddTraits(.isHeader)
        #endif
    }
}

#if os(iOS)
/// A tappable row in a `RowCard`: the label in the primary color (not the
/// accent, which is for buttons that act), full width, at least the 44 pt
/// touch target, dimmed while pressed.
struct ListRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, minHeight: Size.minTarget, alignment: .leading)
            .contentShape(Rectangle())
            .hoverFill(past: Space.s)
            .pressDim(configuration.isPressed, touch: 0.55)
    }
}
#endif

#if os(iOS)
/// A small tappable card (a bookmark on the series page): the label in the
/// primary color on the card color, dimmed while pressed.
struct CardButtonStyle: ButtonStyle {
    @Environment(\.isGroupedPage) private var isGroupedPage

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.primary)
            .padding(Space.m)
            .frame(minHeight: Size.minTarget)
            .background(Color(uiColor: isGroupedPage ? .secondarySystemGroupedBackground : .secondarySystemBackground),
                        in: RoundedRectangle(cornerRadius: Radius.card))
            .contentShape(RoundedRectangle(cornerRadius: Radius.card))
            .hoverFill(RoundedRectangle(cornerRadius: Radius.card))
            .pressDim(configuration.isPressed, touch: 0.55)
    }
}
#endif

extension View {
    /// `CardButtonStyle` on iPhone and iPad; the TV's own button style.
    @ViewBuilder func cardButtonStyle() -> some View {
        #if os(tvOS)
        self
        #else
        buttonStyle(CardButtonStyle())
        #endif
    }

    /// `ListRowButtonStyle` on iPhone and iPad; the TV's own button style.
    @ViewBuilder func listRowButtonStyle() -> some View {
        #if os(tvOS)
        self
        #else
        buttonStyle(ListRowButtonStyle())
        #endif
    }

    /// A row whose content is beside the list (an iPhone Duo held open wide):
    /// the selected-row ground, a little past the text on both sides.
    func pickedRow(_ isPicked: Bool) -> some View {
        background {
            if isPicked {
                RoundedRectangle(cornerRadius: Radius.inner, style: .continuous)
                    .fill(AppColor.selection)
                    .padding(.horizontal, -Space.s)
            }
        }
        .accessibilityAddTraits(isPicked ? .isSelected : [])
    }

    /// A row that navigates: a trailing chevron on iPhone and iPad (lists
    /// in a `Form` get one from the system).
    @ViewBuilder func rowChevron() -> some View {
        #if os(tvOS)
        self
        #else
        HStack(spacing: Space.m) {
            self
            Spacer(minLength: 0)
            Image(panelName: "chevron.right")
                .font(AppFont.ui(.caption, weight: .semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        #endif
    }
}

#if os(iOS)
private extension View {
    /// The one scroll-indicator rule for pages laid out with safe-area
    /// padding (`screenMargins()`, `readableScrollColumn()`): no vertical
    /// indicator, like Netflix's Home. UIKit insets the indicator by the
    /// horizontal safe area, so it ran down the page 16–40 pt inside the
    /// window edge, over the poster rows and edge-to-edge shelves (John
    /// 2026-11-30). Applied to the scroll view itself, inside any
    /// screen-level `scrollIndicators`, so it wins over it. Forms
    /// (`readableFormColumn()`) use content margins instead, so their
    /// indicator stays at the window edge, clear of the cards, and is kept.
    func pageScrollIndicatorHidden() -> some View {
        scrollIndicators(.never, axes: .vertical)
    }
}

/// See `edgeToEdgeStrip()`. Reads the margin where it's applied, inside the
/// screen's `screenMargins()`.
private struct EdgeToEdgeStrip: ViewModifier {
    @Environment(\.contentMargin) private var margin

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.never)
            .contentMargins(.horizontal, margin.value, for: .scrollContent)
            .padding(.horizontal, -margin.value)
    }
}
#endif

extension View {
    /// For a horizontal strip (chips, bookmark cards) on a screen with
    /// `screenMargins()`: the strip scrolls from window edge to window
    /// edge, its content starts at the margin (first item under the title)
    /// and the last items run off the edge instead of being cut at the
    /// margin. No scroll indicator. Nothing on tvOS.
    @ViewBuilder func edgeToEdgeStrip() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(EdgeToEdgeStrip())
        #endif
    }
}

#if os(iOS)
/// A chip in a horizontally scrolling strip (a server's libraries, the
/// library's Sort & View and list buttons): a capsule that reads as a
/// control. The open one is filled with the filled-button violet (AppColor.tintFill), the others with
/// the secondary fill. 36 pt tall on screen, 44 pt to touch.
struct ChipButtonStyle: ButtonStyle {
    let isSelected: Bool
    /// A dashed outline: a chip for something uncertain (Look Up's words
    /// the dictionary doesn't know).
    var isTentative = false
    /// A colour for the chip's kind (Look Up's JLPT levels): a light fill
    /// and outline in it; the text stays primary, so it reads in both modes.
    var tint: Color?

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .chipFace(selected: isSelected, tentative: isTentative, tint: tint)
            .hoverFill(Capsule())
            .padding(.vertical, (Size.minTarget - ChipMetrics.height) / 2)
            .contentShape(Rectangle())
            .pressDim(configuration.isPressed, touch: 0.6)
    }
}

enum ChipMetrics {
    static let height: CGFloat = Platform.isMac ? 28 : 36
}

extension View {
    /// The chip's look without the button: `ChipButtonStyle`'s face, and the
    /// sample chips on Settings > Word Chip Colors.
    func chipFace(selected isSelected: Bool = false, tentative isTentative: Bool = false, tint: Color? = nil) -> some View {
        self
            .font(AppFont.ui(.callout, weight: isSelected ? .semibold : .regular))
            // full-text: a chip is one short word or filter name; a Look Up chip opens its word whole in the panel
            .lineLimit(1)
            .foregroundStyle(isSelected ? AppColor.onTintFill : Color.primary)
            .padding(.horizontal, Space.l - Space.xxs)
            .frame(minHeight: ChipMetrics.height)
            .background(Capsule().fill(isSelected ? AnyShapeStyle(AppColor.tintFill)
                                                  : tint.map { AnyShapeStyle($0.opacity(0.2)) }
                                                    ?? AnyShapeStyle(Color(uiColor: .secondarySystemFill))))
            .overlay {
                if let tint, !isSelected { Capsule().strokeBorder(tint.opacity(0.75), lineWidth: 1) } // chrome-ok: ChipButtonStyle's face; its only other use is a sample chip inside a tappable row
            }
            .overlay {
                if isTentative {
                    // The open one keeps its dashes too, in white just inside
                    // the accent fill, so a lone unknown word still reads as one.
                    Capsule().strokeBorder(isSelected ? Color.white.opacity(0.9) : Color.secondary, // chrome-ok: ChipButtonStyle's face
                                           style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .padding(isSelected ? 2 : 0)
                }
            }
    }
}
#endif

extension View {
    /// `ChipButtonStyle` on iPhone and iPad; nothing on tvOS (the TV keeps
    /// its focus buttons).
    @ViewBuilder func chipStyle(selected: Bool = false, tentative: Bool = false, tint: Color? = nil) -> some View {
        #if os(tvOS)
        self
        #else
        buttonStyle(ChipButtonStyle(isSelected: selected, isTentative: tentative, tint: tint))
        #endif
    }
}

#if os(iOS)
/// A hit area at least `minWidth` × `minHeight`, centred on the view: the
/// view's layout and look don't change, only where a touch lands. For small
/// controls that can't be 44 pt tall without changing the design (a tag
/// chip, a sort option): `.contentShape(MinTargetShape())`.
struct MinTargetShape: Shape {
    var minWidth: CGFloat = 0
    var minHeight: CGFloat = Size.minTarget

    func path(in rect: CGRect) -> Path {
        let width = max(rect.width, minWidth)
        let height = max(rect.height, minHeight)
        return Path(CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height))
    }
}
#endif
