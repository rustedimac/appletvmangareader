import SwiftUI

#if os(iOS)
/// A series' genres and tags as small capsules that wrap like words; each
/// one opens every series with it on the same server (John, 2026-11-29).
struct TagChips: View {
    let tags: [String]
    let onTap: (String) -> Void

    var body: some View {
        FlowLayout(spacing: Space.s, lineSpacing: Space.s) {
            ForEach(tags, id: \.self) { tag in
                Button { onTap(tag) } label: { Text(tag) }
                    .buttonStyle(TagChipStyle())
                    .accessibilityHint("Shows every series with this tag")
                    .accessibilityIdentifier("series.tag.\(tag)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series.tags")
    }
}

/// Smaller than `ChipButtonStyle` (a filter strip): eight tags would take
/// three tall rows otherwise. The touch area still reaches 36 pt with the
/// row gap.
struct TagChipStyle: ButtonStyle {
    static let height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .lineLimit(1)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, Space.s + Space.xxs)
            .frame(minHeight: Self.height)
            .background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
            .contentShape(Capsule().inset(by: -Space.xxs))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Lays children out left to right, wrapping to a new line when the next
/// one doesn't fit. A child wider than the line gets the line to itself.
struct FlowLayout: SwiftUI.Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: min(width, proposal.width ?? width), height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for (index, size) in row.items {
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                                      proposal: ProposedViewSize(width: min(size.width, bounds.width), height: size.height))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var items: [(Int, CGSize)] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            var size = subviews[index].sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            let needed = row.items.isEmpty ? size.width : row.width + spacing + size.width
            if needed > width, !row.items.isEmpty {
                rows.append(row)
                row = Row()
            }
            row.width = row.items.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.items.append((index, size))
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}
#endif
