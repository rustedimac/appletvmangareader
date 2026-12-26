import SwiftUI
import MangaCore

/// A filter's choices in a form, as chips as wide as their words, so a whole
/// filter shows at once (John, 2026-12-24). Only filters look like this; a
/// setting is a value row (docs/DESIGN_GUIDE.md, "Filter chips").
struct FilterChips: View {
    let choices: [FilterChoice]

    var body: some View {
        FlowLayout(spacing: Space.s, lineSpacing: Space.s) {
            ForEach(choices) { choice in
                Button(choice.title, action: choice.pick)
                    .buttonStyle(FilterChipStyle(isOn: choice.isOn))
                    .accessibilityIdentifier(choice.identifier)
                    .accessibilityValue(choice.isOn ? "selected" : "")
                    .accessibilityAddTraits(choice.isOn ? .isSelected : [])
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // On the page's ground, from the cards' edge. The room above and
        // below keeps the row's rounded corners off the first and last chip.
        .listRowInsets(EdgeInsets(top: Space.s, leading: 0, bottom: Space.s, trailing: 0))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }
}

/// The picked chip has the Sort panel's picked look (`SortControl`), with a
/// ring in place of the tick and the bolder text: those make it wider, and
/// the chips after it would jump to another line.
private struct FilterChipStyle: ButtonStyle {
    let isOn: Bool

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(AppFont.ui(.subheadline, weight: .medium))
            .lineLimit(1) // full-text: All Genres shows a long name whole
            .foregroundStyle(isOn ? AppColor.onTintSoft : .primary)
            .padding(.horizontal, Space.m + Space.xxs)
            .frame(minHeight: 38)
            .background(isOn ? AppColor.tintSoft : Color(uiColor: .secondarySystemGroupedBackground), in: Capsule())
            .overlay { if isOn { Capsule().strokeBorder(Color.accentColor, lineWidth: 1.5) } }
            .contentShape(MinTargetShape(minWidth: Size.minTarget))
            .hoverFill(Capsule())
            .pressDim(configuration.isPressed, touch: 0.6)
    }
}
