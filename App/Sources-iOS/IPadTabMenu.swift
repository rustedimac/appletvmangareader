import SwiftUI

/// How the iPad's floating tab menu is laid out (Settings > Advanced >
/// iPad Menu). John tries both (2026-12-01); Horizontal by default.
enum IPadMenuLayout: String, CaseIterable, Identifiable {
    /// One glass capsule along the bottom, Search as a circle beside it,
    /// like the iPhone tab bar on iOS 26.
    case horizontal
    /// The tabs stacked in a column, Search under them.
    case stacked

    var id: String { rawValue }

    var title: String {
        switch self {
        case .horizontal: "Horizontal"
        case .stacked: "Stacked"
        }
    }

    /// The device-local setting (a layout trial, not synced).
    static let storageKey = "mangareader.ipadMenuLayout"

    /// UI tests start on Horizontal: the setting is kept on the simulator,
    /// so a test that picked Stacked would leak into the next launch. Runs
    /// once, before the first read.
    static let resetForUITesting: Void = {
        if UITestingSeed.isUITesting { UserDefaults.standard.removeObject(forKey: storageKey) }
    }()
}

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
/// It floats over the content: every tab gets a bottom safe-area inset of
/// `IPadTabMenuMetrics.clearance(_:)`, so the end of every page scrolls
/// clear of it.
struct IPadTabMenu: View {
    let items: [IPadTabItem]
    let search: IPadTabItem
    let layout: IPadMenuLayout
    @Binding var selection: String

    var body: some View {
        switch layout {
        case .horizontal:
            HStack(spacing: IPadTabMenuMetrics.groupGap) {
                group(axis: .horizontal)
                searchButton
            }
            .glassGroup(spacing: IPadTabMenuMetrics.groupGap)
        case .stacked:
            VStack(alignment: .trailing, spacing: IPadTabMenuMetrics.groupGap) {
                group(axis: .vertical)
                searchButton
            }
            .glassGroup(spacing: IPadTabMenuMetrics.groupGap)
        }
    }

    @ViewBuilder
    private func group(axis: Axis) -> some View {
        let buttons = ForEach(items) { item in button(item) }
        Group {
            if axis == .horizontal {
                HStack(spacing: 0) { buttons }
            } else {
                VStack(spacing: 0) { buttons }
            }
        }
        .padding(IPadTabMenuMetrics.inset)
        .glassChrome(in: RoundedRectangle(cornerRadius: IPadTabMenuMetrics.groupRadius, style: .continuous))
        .shadow(color: .black.opacity(Glass.isAvailable ? 0 : 0.15), radius: 8, y: 2)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ipadMenu.tabs")
    }

    private func button(_ item: IPadTabItem) -> some View {
        let selected = item.value == selection
        return Button {
            selection = item.value
        } label: {
            VStack(spacing: IPadTabMenuMetrics.iconGap) {
                Image(systemName: item.systemImage)
                    .font(.system(size: IPadTabMenuMetrics.iconSize))
                    .frame(height: IPadTabMenuMetrics.iconSize + 4)
                    .overlay(alignment: .topTrailing) {
                        if item.badged { badge }
                    }
                Text(item.title)
                    .font(.caption.weight(.semibold))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
            .frame(width: IPadTabMenuMetrics.itemWidth, height: IPadTabMenuMetrics.itemHeight)
            .background {
                if selected {
                    RoundedRectangle(cornerRadius: IPadTabMenuMetrics.itemRadius, style: .continuous)
                        .fill(Color.primary.opacity(0.1))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(item.title)
        .accessibilityValue(item.badged ? "Needs attention" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("ipadMenu.tab.\(item.value)")
    }

    private var searchButton: some View {
        let selected = search.value == selection
        return Button {
            selection = search.value
        } label: {
            Image(systemName: search.systemImage)
                .font(.system(size: IPadTabMenuMetrics.iconSize, weight: .medium))
                .foregroundStyle(selected ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
                .frame(width: IPadTabMenuMetrics.searchSize, height: IPadTabMenuMetrics.searchSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .glassChrome(in: Circle())
        .shadow(color: .black.opacity(Glass.isAvailable ? 0 : 0.15), radius: 8, y: 2)
        .accessibilityLabel(search.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("ipadMenu.tab.\(search.value)")
    }

    private var badge: some View {
        Text("!")
            .font(.caption2.bold())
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
    static let itemRadius: CGFloat = 18
    static let iconSize: CGFloat = 20
    static let iconGap: CGFloat = 3
    /// Between the tabs and the group's edge.
    static let inset: CGFloat = 4
    static let groupRadius: CGFloat = itemRadius + inset
    /// The Search circle: as tall as the tab group.
    static let searchSize: CGFloat = itemHeight + 2 * inset
    /// Between the tab group and the Search circle.
    static let groupGap: CGFloat = 12
    /// From the screen's trailing and bottom edges (inside the safe area).
    static let edge: CGFloat = 20

    /// The menu's height for `count` tabs.
    static func height(_ layout: IPadMenuLayout, count: Int) -> CGFloat {
        switch layout {
        case .horizontal: searchSize
        case .stacked: CGFloat(count) * itemHeight + 2 * inset + groupGap + searchSize
        }
    }

    /// The menu's width for `count` tabs, Search included.
    static func width(_ layout: IPadMenuLayout, count: Int) -> CGFloat {
        switch layout {
        case .horizontal: CGFloat(count) * itemWidth + 2 * inset + groupGap + searchSize
        case .stacked: itemWidth + 2 * inset
        }
    }

    /// The bottom inset every tab gets, so a page's end scrolls clear of the
    /// menu: its height, its gap to the edge and a little air.
    static func clearance(_ layout: IPadMenuLayout, count: Int) -> CGFloat {
        height(layout, count: count) + edge + 8
    }
}
