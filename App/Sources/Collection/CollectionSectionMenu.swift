#if os(iOS)
import SwiftUI

/// Where Collection's pager stands, in pages (1.5 is halfway from the second
/// section to the third). A class of its own, so a swipe redraws the section
/// button and the dots and not the pages.
@Observable final class CollectionPagerPosition {
    var value: CGFloat = 0
}

/// iPhone: Collection's section button in the bar (John, 2026-12-21): the
/// open section's icon and name with an arrow down, opening the system menu
/// of every section, then Stats. A swipe between the pages slides the next
/// name in with the finger.
struct CollectionSectionMenu: View {
    let sections: [CollectionSection]
    @Binding var section: CollectionSection
    let position: CollectionPagerPosition
    /// One of them is off beside Favorites' Sort where the bar has no room.
    let showsIcon: Bool
    let showsName: Bool
    /// Under Updates in the menu, while there are some.
    let newChapters: Int
    /// Opens the Stats page; nil with Show Stats off.
    let openStats: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        // Reduce Motion: the name changes in place as the page passes halfway.
        // Pulling past the first or last page leaves the name in place.
        let page = min(max(position.value, 0), CGFloat(sections.count - 1))
        let shown = reduceMotion ? page.rounded() : page
        Menu {
            Picker("Section", selection: $section) {
                ForEach(sections) { s in
                    Label {
                        Text(s.title)
                        if s == .updates, newChapters > 0 {
                            Text(newChapters == 1 ? "1 new chapter" : "\(newChapters) new chapters")
                        }
                    } icon: {
                        Image(panelName: s.symbolName)
                    }
                    .tag(s)
                    .accessibilityIdentifier("collection.section.\(s.rawValue)")
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
            if let openStats {
                Button(action: openStats) { Label("Stats", panelImage: "chart.line.uptrend.xyaxis") }
                    .accessibilityIdentifier("collection.stats")
            }
        } label: {
            HStack(spacing: Space.s) {
                SlidingNames(position: shown, staysNarrow: !showsIcon || !showsName) {
                    ForEach(Array(sections.enumerated()), id: \.element) { index, s in
                        HStack(spacing: Space.s) {
                            if showsIcon { Image(panelName: s.symbolName) }
                            if showsName { Text(s.title).fixedSize() }
                        }
                        .opacity(max(0, 1 - 1.6 * abs(CGFloat(index) - shown)))
                    }
                }
                .clipped()
                Image(panelName: "chevron.down").imageScale(.small)
            }
            .font(AppFont.ui(.callout, weight: .semibold))
            .foregroundStyle(.primary)
            .padding(.horizontal, Space.s)
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
            // One name for the button, not every section's.
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Section")
        }
        // Drawn by SwiftUI, so the label can slide: the bar's own menu
        // button shows only an image or a title.
        .menuStyle(.button)
        .buttonStyle(.plain)
        // Bar text keeps its size, like the system's own bar buttons: larger
        // text would fold Sort and this into a "…" menu.
        .dynamicTypeSize(...DynamicTypeSize.large)
        .accessibilityLabel("Section")
        .accessibilityValue(section.title)
        .accessibilityIdentifier("collection.sections")
    }
}

/// The names on one line, `position` choosing which shows: as wide as that
/// name (between two while a swipe is between them), the others beside it.
private struct SlidingNames: SwiftUI.Layout {
    /// From 0 to the last name.
    var position: CGFloat
    /// Never wider than the first name (Favorites): Sort is in the bar as
    /// soon as Favorites is picked, while a longer name still slides out, and
    /// a bar that overflows once keeps its "…" menu.
    var staysNarrow: Bool
    /// How far apart the names slide.
    private static let step: CGFloat = 48

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        guard let last = sizes.indices.last else { return .zero }
        let low = Int(position), high = min(low + 1, last)
        let width = sizes[low].width + (sizes[high].width - sizes[low].width) * (position - CGFloat(low))
        return CGSize(width: staysNarrow ? min(width, sizes[0].width) : width,
                      height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (index, name) in subviews.enumerated() {
            name.place(at: CGPoint(x: bounds.minX + (CGFloat(index) - position) * Self.step, y: bounds.midY),
                       anchor: .leading, proposal: .unspecified)
        }
    }
}

/// iPhone: one dot per section under the bar, the open one long and violet,
/// moving with a swipe: the sign that the pages turn sideways.
struct CollectionPageDots: View {
    let count: Int
    let position: CollectionPagerPosition

    var body: some View {
        HStack(spacing: Space.s) {
            ForEach(0..<count, id: \.self) { index in
                let near = max(0, 1 - abs(CGFloat(index) - position.value))
                Capsule()
                    .fill(Color(uiColor: .tertiaryLabel))
                    .overlay(Capsule().fill(.tint).opacity(near))
                    .frame(width: 6 + 14 * near, height: 6)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.s)
        .accessibilityHidden(true)
    }
}
#endif
