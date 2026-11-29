import SwiftUI

// iPhone and iPad screen layout: one side margin for every screen, a
// readable column on wide windows, inset-grouped row cards and chips.
// docs/DESIGN_GUIDE.md "iPhone and iPad layout" has the rules. On tvOS every
// modifier here leaves the view as it is (the safe area already gives
// 80 pt) and the containers keep the layout the TV screens always had.

#if os(iOS)
extension Layout {
    /// The system's side margin: where the large navigation title and the
    /// cards of an inset-grouped form start. 16 pt in compact windows
    /// narrower than `wideCompactWidth` (iPhone SE … iPhone Pro), 20 pt in
    /// wider ones (Plus / Pro Max phones) and in regular width (iPad, also
    /// in Split View and Stage Manager). Follows the window, not the device.
    static func contentMargin(width: CGFloat, sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        sizeClass == .regular || width >= wideCompactWidth ? 20 : 16
    }

    /// UIKit's minimum layout margin grows from 16 to 20 pt at this width.
    static let wideCompactWidth: CGFloat = 414

    /// The side inset that centers a column of at most `column` points
    /// (`Size.formColumn` for forms). A window that is only a little wider
    /// than the column (iPad mini in portrait, 744 pt) keeps the plain
    /// `contentMargin`, so its content doesn't sit a few points off the
    /// title.
    static func readableInset(width: CGFloat, sizeClass: UserInterfaceSizeClass?,
                              column: CGFloat = Size.formColumn) -> CGFloat {
        let margin = contentMargin(width: width, sizeClass: sizeClass)
        let centered = ((width - column) / 2).rounded(.down)
        return centered >= margin + readableSlack ? centered : margin
    }

    /// How much wider than the margin the centered inset must be before the
    /// column is centered.
    static let readableSlack: CGFloat = Space.xl
}
#endif

extension EnvironmentValues {
    /// This screen's side margin (`Layout.contentMargin`), set by
    /// `screenMargins()` so rows and chips inside can line up with it.
    @Entry var contentMargin: CGFloat = Layout.safeSide
    /// True on a page with the grouped background, where row cards use the
    /// grouped card color.
    @Entry var isGroupedPage = false
    /// iPhone and iPad: Bookmarks has its own tab (a wide window); otherwise
    /// Favorites offers it from a toolbar button (`IOSMainTabs`).
    @Entry var bookmarksInTabBar = true
}

#if os(iOS)
/// Measures the column the screen gets (the view's own width; safe-area
/// padding doesn't change it) and applies one of the margin rules.
private struct MarginRule: ViewModifier {
    enum Kind {
        /// The content margin on both sides.
        case screen
        /// A form's cards centered in the readable column on wide windows.
        case form
        /// A scroll view's content centered in a column of this width.
        case column(CGFloat)
    }

    let kind: Kind
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        let margin = Layout.contentMargin(width: width, sizeClass: sizeClass)
        ruled(content, margin: margin)
            .environment(\.contentMargin, margin)
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.size.width
            } action: { newWidth in
                width = newWidth
            }
    }

    @ViewBuilder
    private func ruled(_ content: Content, margin: CGFloat) -> some View {
        switch kind {
        case .screen:
            content.safeAreaPadding(.horizontal, margin)
        case .form:
            let inset = Layout.readableInset(width: width, sizeClass: sizeClass)
            // Narrow windows keep the form's own inset (nil).
            content.contentMargins(.horizontal, inset > margin ? inset : nil, for: .scrollContent)
        case .column(let column):
            let inset = Layout.readableInset(width: width, sizeClass: sizeClass, column: column)
            content.safeAreaPadding(.horizontal, inset)
        }
    }
}
#endif

extension View {
    /// The screen's side margins (iPhone and iPad): content starts where the
    /// large title starts. Safe-area padding, so scroll views and shelves
    /// still scroll under the margin to the window edge. Something that
    /// belongs in the margin (the A–Z index) goes in an overlay on top.
    @ViewBuilder func screenMargins() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .screen))
        #endif
    }

    /// For a `Form` or `List` (iPhone and iPad): on a window wider than the
    /// readable column, the cards are centered and at most `Size.formColumn`
    /// wide; narrower windows keep the system's own inset. Content margins,
    /// not padding, so the scroll indicator stays at the window edge.
    @ViewBuilder func readableFormColumn() -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .form))
        #endif
    }

    /// The same readable column for a scroll view that isn't a form (row
    /// card pages, text): content centered and at most `column` wide, and
    /// at least the content margin from the sides. Use it instead of
    /// `screenMargins()`, not with it.
    @ViewBuilder func readableScrollColumn(_ column: CGFloat = Size.formColumn) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(MarginRule(kind: .column(column)))
        #endif
    }

    /// A page of row cards on the grouped background (iPhone and iPad), like
    /// Settings. Nothing on tvOS.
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

/// Rows in one card, like an inset-grouped list (iPhone and iPad): a
/// rounded platter, the content margin inside it, and a separator between
/// rows that starts at the row text (`separatorLeading` from the row's
/// leading edge, e.g. past an icon column). Use it for lists of rows on
/// pages that aren't a `Form` (Library servers, chapters, bookmarks). The
/// rows use `.listRowButtonStyle()`.
///
/// tvOS: a plain stack with `tvSpacing`, as before (rows are focus
/// platters there).
struct RowCard<Content: View>: View {
    var tvSpacing: CGFloat
    var separatorLeading: CGFloat = 0
    @ViewBuilder var content: Content
    @Environment(\.isGroupedPage) private var isGroupedPage

    var body: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: tvSpacing) { content }
        #else
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(rows) { row in
                    row.padding(.horizontal, RowCardMetrics.inset)
                    if row.id != rows.last?.id {
                        Divider().padding(.leading, RowCardMetrics.inset + separatorLeading)
                    }
                }
            }
        }
        .background(cardColor, in: RoundedRectangle(cornerRadius: Radius.card))
        #endif
    }

    #if os(iOS)
    private var cardColor: Color {
        // A white card on the grey grouped page; a grey one on a plain page.
        Color(uiColor: isGroupedPage ? .secondarySystemGroupedBackground : .secondarySystemBackground)
    }
    #endif
}

extension View {
    /// One row of a card drawn row by row, for long lazy lists (a series'
    /// chapters) where `RowCard` would build every row at once: the card
    /// color behind the row, rounded corners on the first and last row, and
    /// a separator under every row but the last. Nothing on tvOS.
    @ViewBuilder func cardRow(first: Bool, last: Bool, separatorLeading: CGFloat = 0) -> some View {
        #if os(tvOS)
        self
        #else
        modifier(CardRowModifier(first: first, last: last, separatorLeading: separatorLeading))
        #endif
    }
}

#if os(iOS)
private struct CardRowModifier: ViewModifier {
    let first: Bool
    let last: Bool
    let separatorLeading: CGFloat
    @Environment(\.isGroupedPage) private var isGroupedPage

    func body(content: Content) -> some View {
        let top: CGFloat = first ? Radius.card : 0
        let bottom: CGFloat = last ? Radius.card : 0
        let shape = UnevenRoundedRectangle(topLeadingRadius: top, bottomLeadingRadius: bottom,
                                           bottomTrailingRadius: bottom, topTrailingRadius: top)
        let color = Color(uiColor: isGroupedPage ? .secondarySystemGroupedBackground : .secondarySystemBackground)
        VStack(alignment: .leading, spacing: 0) {
            content.padding(.horizontal, RowCardMetrics.inset)
            if !last {
                Divider().padding(.leading, RowCardMetrics.inset + separatorLeading)
            }
        }
        .background(color, in: shape)
    }
}
#endif

enum RowCardMetrics {
    /// Row content inset inside a card (the system's cell margin).
    static let inset: CGFloat = Space.l
}

/// A row-card header: the same look as a form's section header, lined up
/// with the row text inside the card.
struct RowCardHeader: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        #if os(tvOS)
        Text(title).font(.headline).foregroundStyle(.secondary)
        #else
        Text(title)
            .font(.callout.weight(.semibold))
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
            .opacity(configuration.isPressed ? 0.55 : 1)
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
            .opacity(configuration.isPressed ? 0.55 : 1)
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

    /// A row that navigates: a trailing chevron on iPhone and iPad (lists
    /// in a `Form` get one from the system).
    @ViewBuilder func rowChevron() -> some View {
        #if os(tvOS)
        self
        #else
        HStack(spacing: Space.m) {
            self
            Spacer(minLength: 0)
            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        #endif
    }
}

#if os(iOS)
/// See `edgeToEdgeStrip()`. Reads the margin where it's applied, inside the
/// screen's `screenMargins()`.
private struct EdgeToEdgeStrip: ViewModifier {
    @Environment(\.contentMargin) private var margin

    func body(content: Content) -> some View {
        content
            .scrollIndicators(.hidden)
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .padding(.horizontal, -margin)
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
/// control. The open one is filled with the accent color, the others with
/// the secondary fill. 36 pt tall on screen, 44 pt to touch.
struct ChipButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout.weight(isSelected ? .semibold : .regular))
            .lineLimit(1)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .padding(.horizontal, Space.l - Space.xxs)
            .frame(minHeight: ChipMetrics.height)
            .background(Capsule().fill(isSelected ? AnyShapeStyle(Color.accentColor)
                                                  : AnyShapeStyle(Color(uiColor: .secondarySystemFill))))
            .padding(.vertical, (Size.minTarget - ChipMetrics.height) / 2)
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

enum ChipMetrics {
    static let height: CGFloat = 36
}
#endif

extension View {
    /// `ChipButtonStyle` on iPhone and iPad; nothing on tvOS (the TV keeps
    /// its focus buttons).
    @ViewBuilder func chipStyle(selected: Bool = false) -> some View {
        #if os(tvOS)
        self
        #else
        buttonStyle(ChipButtonStyle(isSelected: selected))
        #endif
    }
}
