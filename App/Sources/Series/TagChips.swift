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
/// three tall rows otherwise. The touch area is still 44 pt tall
/// (`MinTargetShape`), into the row gap above and below.
struct TagChipStyle: ButtonStyle {
    static let height: CGFloat = 30

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.callout)
            .lineLimit(1) // full-text: opens results headed with the whole tag
            .foregroundStyle(Color.primary)
            .padding(.horizontal, Space.s + Space.xxs)
            .frame(minHeight: Self.height)
            .background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
            .contentShape(MinTargetShape(minWidth: Size.minTarget))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

#endif

#if os(tvOS)
/// One of the series page's genre/tag chips.
struct LookupChip: Identifiable, Hashable {
    let text: String
    var id: String { "tag.\(text)" }
}

/// tvOS: the series' genres and tags as one wrapping row of chips the
/// remote can move across (John, 2026-11-29). A tag opens every series
/// with it on the same server. Authors are text on the line above
/// (John, 2026-12-04).
struct TagChips<FocusKey: Hashable>: View {
    let chips: [LookupChip]
    var focus: FocusState<FocusKey?>.Binding
    let focusKey: (LookupChip) -> FocusKey
    let onSelect: (LookupChip) -> Void

    var body: some View {
        FlowLayout(spacing: Space.l, lineSpacing: Space.m) {
            ForEach(chips) { chip in
                Button { onSelect(chip) } label: { Text(chip.text) }
                .buttonStyle(TagChipStyle())
                .focused(focus, equals: focusKey(chip))
                .accessibilityHint("Shows every series with this tag")
                .accessibilityIdentifier("series.tag.\(chip.text)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series.tags")
        .tvFocusSection()
    }
}

/// A tvOS lookup chip: a quiet capsule that turns white and lifts when
/// focused, like the system's buttons, at the 66 pt focus height.
struct TagChipStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ChipBody(configuration: configuration)
    }

    private struct ChipBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .font(.callout)
                .lineLimit(1) // full-text: opens results headed with the whole tag
                .foregroundStyle(isFocused ? Color.black : Color.primary)
                .padding(.horizontal, Space.m)
                .frame(minHeight: Size.minTarget)
                .background(Capsule().fill(isFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(HierarchicalShapeStyle.quaternary)))
                .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: isFocused ? Space.s : 0, y: isFocused ? Space.xs : 0)
                .scaleEffect(isFocused ? 1.1 : (configuration.isPressed ? 0.97 : 1))
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}

/// Text that acts (the series title, authors, the synopsis): plain text until it
/// takes focus, then a white platter like a focused system button. The
/// platter reaches past the text, so unfocused the text lines up with
/// the rest of the column.
struct LookupTextStyle: ButtonStyle {
    /// The text's color until it takes focus (authors use the link color).
    var color: Color = .primary
    /// Text inside a line (an author name): the platter reaches only
    /// `Space.xs` past it, is `Space.xs` shorter top and bottom, and doesn't grow, so it stays clear of the text
    /// beside it.
    var inline = false

    func makeBody(configuration: Configuration) -> some View {
        TextBody(configuration: configuration, color: color, inline: inline)
    }

    private struct TextBody: View {
        let configuration: ButtonStyleConfiguration
        let color: Color
        let inline: Bool
        @Environment(\.isFocused) private var isFocused

        private var overhang: CGFloat { inline ? Space.xs : Space.s }

        var body: some View {
            configuration.label
                .multilineTextAlignment(.leading)
                .foregroundStyle(isFocused ? Color.black : color)
                .padding(.horizontal, overhang)
                .padding(.vertical, Space.xs)
                .frame(minHeight: Size.minTarget)
                .background(RoundedRectangle(cornerRadius: Radius.small)
                    .fill(isFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.clear))
                    .padding(.vertical, inline ? Space.xs : 0)
                    .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: isFocused ? Space.s : 0, y: isFocused ? Space.xs : 0))
                .scaleEffect(isFocused && !inline ? 1.03 : (configuration.isPressed ? 0.98 : 1), anchor: .leading)
                .padding(.horizontal, -overhang)
                .animation(.easeOut(duration: 0.15), value: isFocused)
        }
    }
}
#endif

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
