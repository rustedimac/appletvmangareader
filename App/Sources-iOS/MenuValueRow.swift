import SwiftUI

/// Sets an accessibility identifier only when there is one, so a caller's
/// own identifier on the row isn't replaced by an empty one.
private struct OptionalIdentifier: ViewModifier {
    let identifier: String?

    func body(content: Content) -> some View {
        if let identifier {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}

/// One choice in a `MenuValueRow`.
struct MenuChoice<ID: Hashable>: Identifiable {
    let id: ID
    let title: String
}

/// The iOS Settings row for picking one of a few values: the name on the
/// leading side, the current value and an up/down chevron on the trailing
/// side; tapping opens the system pop-up menu with a checkmark on the current
/// choice. Used for every choice on iPhone and iPad (reader options and
/// settings pages), in place of the TV's in-place choice list.
///
/// The row's accessibility identifier goes on the menu button; the menu's
/// items are buttons named by their titles.
///
/// In a `Form` pass `formRow: true`: the form gives the row its height, so
/// the row is exactly as tall as a `Toggle` or a link row beside it. The
/// menu still has a 44 pt touch target, which reaches into the row's own
/// padding instead of making the row taller (a 44 pt label inside the form's
/// padding made picker rows 22 pt taller than toggle rows). Outside a form
/// (reader options) the row is the 44 pt target itself.
struct MenuValueRow<ID: Hashable>: View {
    let title: String
    let choices: [MenuChoice<ID>]
    let selected: ID
    let pick: (ID) -> Void
    var identifier: String? = nil
    var formRow = false

    private var value: String {
        let match: MenuChoice<ID>? = choices.first { $0.id == selected }
        return match?.title ?? ""
    }

    var body: some View {
        HStack(spacing: Space.m) {
            // The name gives way first when space is short.
            Text(title)
                .lineLimit(1)
                .layoutPriority(-1)
            Spacer(minLength: Space.s)
            // The value takes its own text height in the row; the menu
            // button over it is the 44 pt target.
            valueLabel
                .hidden()
                .overlay {
                    Menu {
                        Picker(title, selection: Binding<ID>(get: { selected }, set: { pick($0) })) {
                            ForEach(choices) { choice in
                                Text(choice.title).tag(choice.id)
                            }
                        }
                    } label: {
                        valueLabel
                            .frame(minHeight: Size.minTarget)
                            .contentShape(Rectangle())
                            .transaction { $0.animation = nil }
                    }
                    .accessibilityLabel(title)
                    .accessibilityValue(value)
                    .modifier(OptionalIdentifier(identifier: identifier))
                }
        }
        .frame(minHeight: formRow ? nil : Size.minTarget)
    }

    /// The current value and the up/down chevron. The chevron's ink ends on
    /// the row's trailing edge, where a `Toggle`'s switch ends (the symbol
    /// has `MenuValueRowMetrics.chevronBearing` of empty space beside it).
    private var valueLabel: some View {
        HStack(spacing: Space.xs) {
            // Full width at once: a new, longer value used to show cut off
            // while the label animated its width.
            Text(value)
                .lineLimit(1)
                .fixedSize()
                .contentTransition(.identity)
            Image(systemName: "chevron.up.chevron.down")
                .font(.footnote.weight(.semibold))
                .accessibilityHidden(true)
                .padding(.trailing, -MenuValueRowMetrics.chevronBearing)
        }
        .foregroundStyle(.secondary)
    }
}

enum MenuValueRowMetrics {
    /// Empty space inside the up/down chevron symbol's frame, after its ink.
    static let chevronBearing: CGFloat = 3.6
}

extension View {
    /// A 44 pt touch target for a control in a `Form` row that doesn't make
    /// the row taller: the control takes its own height in the row, and its
    /// target reaches into the row's padding. Every form row then has the
    /// height the form gives it, whatever control it holds.
    func formRowTouchTarget() -> some View {
        hidden().overlay {
            frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
        }
    }
}
