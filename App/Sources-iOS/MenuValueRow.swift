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
    /// False: shown greyed out in the menu and can't be picked (a choice
    /// that would change nothing, e.g. Invert Tap Zones' Vertical with
    /// Right and Left).
    var isEnabled = true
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
/// the row is exactly as tall as a `Toggle` or a link row beside it, and a
/// tap anywhere on the row, its name included, opens the menu. The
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
    @Environment(\.menuValueStyle) private var valueStyle

    private var value: String {
        let match: MenuChoice<ID>? = choices.first { $0.id == selected }
        return match?.title ?? ""
    }

    var body: some View {
        if formRow {
            // The whole row opens the menu, like a pop-up row in iOS
            // Settings (only the value used to). The row takes its own
            // height in the form; the menu over it is the 44 pt target.
            row.hidden().overlay {
                menu {
                    row.frame(maxWidth: .infinity)
                }
            }
        } else {
            HStack(spacing: Space.m) {
                titleText
                Spacer(minLength: Space.s)
                // The value takes its own text height in the row; the menu
                // button over it is the 44 pt target.
                valueLabel
                    .hidden()
                    .overlay {
                        menu { valueLabel }
                    }
            }
            .frame(minHeight: Size.minTarget)
        }
    }

    /// The name gives way first when space is short.
    private var titleText: some View {
        Text(title)
            .lineLimit(1) // full-text: fixed label
            .layoutPriority(-1)
    }

    /// Name, value and chevron of a form row. The name keeps the label
    /// color inside the menu's label (a menu tints its label).
    private var row: some View {
        HStack(spacing: Space.m) {
            titleText
                .foregroundStyle(Color.primary)
            Spacer(minLength: Space.s)
            valueLabel
        }
    }

    private func menu<MenuLabel: View>(@ViewBuilder label: () -> MenuLabel) -> some View {
        Menu {
            Picker(title, selection: Binding<ID>(get: { selected }, set: { pick($0) })) {
                ForEach(choices) { choice in
                    Text(choice.title).tag(choice.id)
                        .selectionDisabled(!choice.isEnabled)
                }
            }
        } label: {
            label()
                .frame(minHeight: Size.minTarget)
                .contentShape(Rectangle())
                .transaction { $0.animation = nil }
        }
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .modifier(OptionalIdentifier(identifier: identifier))
    }

    /// The current value and the up/down chevron. The chevron's ink ends on
    /// the row's trailing edge, where a `Toggle`'s switch ends (the symbol
    /// has `MenuValueRowMetrics.chevronBearing` of empty space beside it).
    private var valueLabel: some View {
        HStack(spacing: Space.xs) {
            // Full width at once: a new, longer value used to show cut off
            // while the label animated its width.
            Text(value)
                .lineLimit(1) // full-text: menu lists it
                .fixedSize()
                .contentTransition(.identity)
            Image(panelName: "chevron.up.chevron.down")
                .font(.footnote.weight(.semibold))
                .accessibilityHidden(true)
                .padding(.trailing, -MenuValueRowMetrics.chevronBearing)
        }
        // Full-strength accent (John, 2026-12-01): `.secondary` inside the
        // menu's tint drew the value pale blue, like a disabled option.
        // In the reader's options, white (`menuValueStyle`).
        .foregroundStyle(valueStyle == .plain ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.tint))
    }
}

/// How a `MenuValueRow` draws its value: in the tint (settings pages) or
/// plain (the reader's options, on glass over the page).
enum MenuValueStyle {
    case tint
    case plain
}

extension EnvironmentValues {
    @Entry var menuValueStyle: MenuValueStyle = .tint
}

enum MenuValueRowMetrics {
    /// How far the up/down chevron is pulled toward the row's trailing edge
    /// so its ink ends on the form's trailing line: the empty space inside
    /// the symbol's frame after its ink (3.6 pt) minus
    /// `FormRowMetrics.switchInset`.
    static var chevronBearing: CGFloat { 3.6 - FormRowMetrics.switchInset }
}

/// The trailing line of an iPhone/iPad settings form: where the system puts
/// a link row's chevron and a checkmark (about 22 pt from the row's edge).
/// Switches and value-row chevrons are moved in to end on it too, so every
/// trailing control of a form ends on one vertical line
/// (docs/DESIGN_GUIDE.md "Form rows on iPhone and iPad").
enum FormRowMetrics {
    /// How far a form `Toggle`'s switch is moved in from where the system
    /// puts it (18 pt from the row's edge) to the link chevron line. The
    /// system's link chevron sits about 22.5 pt in on iOS 26 and later and
    /// 20.67 pt in on iOS 18 (measured in CI's iOS 18 run of
    /// `SettingsRowLayoutUITests`).
    static var switchInset: CGFloat {
        if #available(iOS 26, *) { return 4.5 }
        return 8.0 / 3.0
    }
    /// Trimmed from the top and bottom of a segmented picker row so it is
    /// as tall as the other rows.
    static let segmentedTrim: CGFloat = 4.5
}

/// A form `Toggle` with its switch on the form's trailing line
/// (`FormRowMetrics.switchInset`). Applied to every settings page with
/// `.formRowTrailingLine()`; the label, the switch, its accessibility and
/// the row height stay the system's.
///
/// The switch takes no height in the row: the form gives the row its
/// height from the label, as it does for a value row or a link row. On
/// iOS 27 a bare switch in a row's content made toggle rows 58 pt beside
/// 52 pt value rows (the system's own toggle row lets its switch reach into
/// the row's padding; a switch inside custom row content doesn't). The
/// switch still draws, and takes touches, at its full size, centred on the
/// label.
struct FormRowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.m) {
            configuration.label
            Spacer(minLength: 0)
            // `.switch`: the inner toggle must not take this style again.
            Toggle(isOn: configuration.$isOn) { configuration.label }
                .toggleStyle(.switch)
                .labelsHidden()
                .fixedSize()
                .frame(height: 0)
                .padding(.trailing, FormRowMetrics.switchInset)
        }
    }
}


extension View {
    /// Every `Toggle` in this form ends on the form's trailing line, with
    /// the link chevrons and checkmarks (`FormRowToggleStyle`).
    func formRowTrailingLine() -> some View {
        toggleStyle(FormRowToggleStyle())
    }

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
