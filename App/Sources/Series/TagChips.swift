import SwiftUI

#if os(iOS)
/// A series' genres and tags as small capsules; each one opens every
/// series with it on the same server (John, 2026-11-29).
///
/// With `collapsedLimit` they start on one line: as many as fit, at most
/// the limit, then "+N" for the rest, which then wrap like words with
/// "Less" after them (John, 2026-12-04). Without it they all wrap.
struct TagChips: View {
    let tags: [String]
    var collapsedLimit: Int?
    let onTap: (String) -> Void

    @State private var expanded = false

    var body: some View {
        Group {
            if let collapsedLimit, !expanded {
                // The first line-up that fits: three tags, else two, else
                // one (which cuts off rather than push the page wider).
                ViewThatFits(in: .horizontal) {
                    ForEach(Array(stride(from: min(collapsedLimit, tags.count), through: 1, by: -1)), id: \.self) { count in
                        line(showing: count)
                    }
                }
            } else {
                FlowLayout(spacing: Space.s, lineSpacing: Space.s) {
                    ForEach(tags, id: \.self) { chip($0) }
                    if expanded {
                        Button("Less") { toggle() }
                            .buttonStyle(TagMoreStyle())
                            .accessibilityLabel("Show fewer tags")
                            .accessibilityIdentifier("series.tags.less")
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("series.tags")
    }

    private func line(showing count: Int) -> some View {
        HStack(spacing: Space.s) {
            ForEach(tags.prefix(count), id: \.self) { chip($0) }
            if tags.count > count {
                Button("+\(tags.count - count)") { toggle() }
                    .buttonStyle(TagMoreStyle())
                    .accessibilityLabel("\(tags.count - count) more tags")
                    .accessibilityIdentifier("series.tags.more")
            }
        }
    }

    private func chip(_ tag: String) -> some View {
        Button { onTap(tag) } label: { Text(tag) }
            .buttonStyle(TagChipStyle())
            .accessibilityHint("Shows every series with this tag")
            .accessibilityIdentifier("series.tag.\(tag)")
    }

    private func toggle() {
        withAnimation(.easeInOut(duration: 0.2)) { expanded.toggle() }
    }
}

/// "+5" and "Less" beside the tags: text in the tint (they act on the
/// page, they aren't tags), as tall as a chip so they sit on its line.
struct TagMoreStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote.weight(.semibold)) // design-ok: touch-only branch, not the tvOS table
            .lineLimit(1)
            .fixedSize()
            .foregroundStyle(.tint)
            .padding(.horizontal, Space.xs)
            .frame(minWidth: TagChipStyle.height, minHeight: TagChipStyle.height)
            .contentShape(Rectangle().inset(by: -Space.s))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Smaller than `ChipButtonStyle` (a filter strip), footnote text, so
/// three fit beside the cover on a phone (John, 2026-12-04). The touch
/// area reaches past the capsule.
struct TagChipStyle: ButtonStyle {
    static let height: CGFloat = 28

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.footnote) // design-ok: touch-only branch, not the tvOS table
            .lineLimit(1)
            .foregroundStyle(Color.primary)
            .padding(.horizontal, Space.s + Space.xxs)
            .frame(minHeight: Self.height)
            .background(Capsule().fill(Color(uiColor: .secondarySystemFill)))
            .contentShape(Capsule().inset(by: -Space.xxs))
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

#endif

#if os(tvOS)
/// One item in the series page's lookup chips: an author (with a person
/// symbol) or a genre/tag.
struct LookupChip: Identifiable, Hashable {
    enum Kind: Hashable { case author, tag }
    let kind: Kind
    let text: String
    var id: String { "\(kind == .author ? "author" : "tag").\(text)" }
}

/// tvOS: the series' authors, then its genres and tags, as one wrapping row
/// of chips the remote can move across (John, 2026-11-29). An author
/// offers Search in App or a web search on the phone; a tag opens every
/// series with it on the same server.
struct TagChips<FocusKey: Hashable>: View {
    let chips: [LookupChip]
    /// Tags shown before a "+N" chip that brings in the rest (John,
    /// 2026-12-04). Authors always show. Nil: every chip.
    var collapsedTagLimit: Int?
    var focus: FocusState<FocusKey?>.Binding
    let focusKey: (LookupChip) -> FocusKey
    let onSelect: (LookupChip) -> Void

    @State private var expanded = false

    /// The tags past the limit.
    private var extra: [LookupChip] {
        guard let collapsedTagLimit else { return [] }
        return Array(chips.filter { $0.kind == .tag }.dropFirst(collapsedTagLimit))
    }

    var body: some View {
        let extra = extra
        let shown = expanded ? chips : chips.filter { !extra.contains($0) }
        FlowLayout(spacing: Space.l, lineSpacing: Space.m) {
            ForEach(shown) { chip in
                Button { onSelect(chip) } label: {
                    if chip.kind == .author {
                        Label(chip.text, systemImage: "person.fill")
                    } else {
                        Text(chip.text)
                    }
                }
                .buttonStyle(TagChipStyle())
                .focused(focus, equals: focusKey(chip))
                .accessibilityHint(chip.kind == .author ? "Searches for this author"
                                                        : "Shows every series with this tag")
                .accessibilityIdentifier(chip.kind == .author ? "series.author.\(chip.text)" : "series.tag.\(chip.text)")
            }
            if !extra.isEmpty {
                Button(expanded ? "Less" : "+\(extra.count)") {
                    expanded.toggle()
                    // Focus goes to the first tag that came in. (Closing,
                    // the chip keeps focus: it stays, as "+N".)
                    if expanded, let first = extra.first {
                        DispatchQueue.main.async { focus.wrappedValue = focusKey(first) }
                    }
                }
                .buttonStyle(TagChipStyle())
                .accessibilityLabel(expanded ? "Show fewer tags" : "\(extra.count) more tags")
                .accessibilityIdentifier(expanded ? "series.tags.less" : "series.tags.more")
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
                .lineLimit(1)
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

/// Text that acts (the series title, the synopsis): plain text until it
/// takes focus, then a white platter like a focused system button. The
/// platter reaches past the text, so unfocused the text lines up with
/// the rest of the column.
struct LookupTextStyle: ButtonStyle {
    /// The text color until it takes focus (grey for the location line).
    var resting: Color = .primary

    func makeBody(configuration: Configuration) -> some View {
        TextBody(configuration: configuration, resting: resting)
    }

    private struct TextBody: View {
        let configuration: ButtonStyleConfiguration
        let resting: Color
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .multilineTextAlignment(.leading)
                .foregroundStyle(isFocused ? Color.black : resting)
                .padding(.horizontal, Space.s)
                .padding(.vertical, Space.xs)
                .frame(minHeight: Size.minTarget)
                .background(RoundedRectangle(cornerRadius: Radius.small)
                    .fill(isFocused ? AnyShapeStyle(Color.white) : AnyShapeStyle(Color.clear)))
                .shadow(color: .black.opacity(isFocused ? 0.35 : 0), radius: isFocused ? Space.s : 0, y: isFocused ? Space.xs : 0)
                .scaleEffect(isFocused ? 1.03 : (configuration.isPressed ? 0.98 : 1), anchor: .leading)
                .padding(.horizontal, -Space.s)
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
