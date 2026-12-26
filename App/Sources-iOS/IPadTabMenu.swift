import SwiftUI

/// One entry of the iPad tab menu.
struct IPadTabItem: Identifiable {
    let value: String
    let title: String
    let systemImage: String
    var badged = false
    var id: String { value }
}

/// iPad in a regular-width window: the tabs as a floating menu in the
/// bottom trailing corner instead of the top tab bar or a sidebar (John,
/// 2026-12-01, after the iPhone Photos tab bar). The tabs are glass
/// buttons with the symbol over the name; Search is its own circle, as on
/// iPhone. The selected tab gets a tinted platter.
///
/// Tapping the tab that's already selected does what the iPhone's tab bar
/// does: back to the tab's first screen, then to the top (`onReselect`,
/// John 2026-12-04).
///
/// It floats over the content: every tab gets a bottom safe-area inset of
/// `IPadTabMenuMetrics.clearance`, so the end of every page scrolls
/// clear of it.
struct IPadTabMenu: View {
    let items: [IPadTabItem]
    let search: IPadTabItem
    @Binding var selection: String
    /// The selected tab's button tapped again.
    var onReselect: (String) -> Void = { _ in }

    var body: some View {
        HStack(spacing: IPadTabMenuMetrics.groupGap) {
            group
            searchButton
        }
        .glassGroup(spacing: IPadTabMenuMetrics.groupGap)
    }

    private var group: some View {
        HStack(spacing: 0) { ForEach(items) { item in button(item) } }
        .padding(IPadTabMenuMetrics.inset)
        .glassChrome(in: Capsule())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipadMenu.tabs")
    }

    private func open(_ value: String) {
        if value == selection { onReselect(value) } else { selection = value }
    }

    private func button(_ item: IPadTabItem) -> some View {
        let selected = item.value == selection
        return Button {
            open(item.value)
        } label: {
            VStack(spacing: IPadTabMenuMetrics.iconGap) {
                Image(panelName: item.systemImage)
                    .font(.system(size: IPadTabMenuMetrics.iconSize))
                    .frame(height: IPadTabMenuMetrics.iconSize + 4)
                    .overlay(alignment: .topTrailing) {
                        if item.badged { badge }
                    }
                Text(item.title)
                    .font(.caption.weight(.semibold)) // font-ok: tab labels stay SF, like the iPhone tab bar
                    .lineLimit(1) // full-text: fixed label
                    // "Collection" fills the tab at this size; holding the
                    // tab shows it larger, as in the iPhone tab bar.
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(width: IPadTabMenuMetrics.itemWidth, height: IPadTabMenuMetrics.itemHeight)
            .background {
                if selected {
                    Capsule().fill(Color.primary.opacity(0.1))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityShowsLargeContentViewer { Label(item.title, panelImage: item.systemImage) }
        .accessibilityLabel(item.title)
        .accessibilityValue(item.badged ? "Needs attention" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("ipadMenu.tab.\(item.value)")
    }

    private var searchButton: some View {
        let selected = search.value == selection
        return Button {
            open(search.value)
        } label: {
            Image(panelName: search.systemImage)
                .font(.system(size: IPadTabMenuMetrics.iconSize, weight: .medium))
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: IPadTabMenuMetrics.searchSize, height: IPadTabMenuMetrics.searchSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassChrome(in: Circle())
        .accessibilityShowsLargeContentViewer { Label(search.title, panelImage: search.systemImage) }
        .accessibilityLabel(search.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("ipadMenu.tab.\(search.value)")
    }

    private var badge: some View {
        Text("!")
            .font(AppFont.ui(.caption2, weight: .bold))
            .foregroundStyle(.white)
            .frame(width: 16, height: 16)
            .background(Color.red, in: Circle())
            .offset(x: 8, y: -4)
            .accessibilityHidden(true)
    }
}

enum IPadTabMenuMetrics {
    /// A tab: symbol over its name.
    static let itemWidth: CGFloat = 84
    static let itemHeight: CGFloat = 56
    static let iconSize: CGFloat = 20
    static let iconGap: CGFloat = 3
    /// Between the tabs and the group's edge; the selected tab's capsule
    /// is concentric with the group's (DESIGN_GUIDE §5).
    static let inset: CGFloat = 4
    /// The Search circle: as tall as the tab group.
    static let searchSize: CGFloat = itemHeight + 2 * inset
    /// Between the tab group and the Search circle.
    static let groupGap: CGFloat = 12
    /// From the screen's trailing and bottom edges (inside the safe area).
    static let edge: CGFloat = 20

    /// Between the menu's top and the end of a page scrolled all the way
    /// down (John 2026-12-03: the last row must sit clearly above it).
    static let air: CGFloat = 24

    /// The bottom inset every tab gets, so a page's end scrolls clear of the
    /// menu: its height, its gap to the edge and some air.
    static let clearance: CGFloat = searchSize + edge + air
}
