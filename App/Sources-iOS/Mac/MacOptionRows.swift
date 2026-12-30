#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

// How the reader's options look on the Mac (docs/MAC.md, "The panels"): one
// kind of row, the setting's name at the start and its value at the end.

enum MacOptionMetrics {
    static let row: CGFloat = 28
    static let popUp: CGFloat = 22
    static let edge: CGFloat = Space.l
    static let slider: CGFloat = 96
    static let number: CGFloat = 40
}

extension EnvironmentValues {
    /// These rows are the reader's options: `PanelValueRow` and `MenuValueRow`
    /// draw themselves as `MacOptionRow`.
    @Entry var isReaderOptions = false
}

struct MacOptionRow<Value: View>: View {
    let title: String
    @ViewBuilder let value: () -> Value

    var body: some View {
        // In a narrow panel a long name keeps its line and the value goes under it.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) {
                Text(title).foregroundStyle(Color.primary)
                Spacer(minLength: 0)
                value()
            }
            VStack(alignment: .leading, spacing: 0) {
                Text(title).foregroundStyle(Color.primary).rowLines()
                HStack(spacing: Space.s) {
                    Spacer(minLength: 0)
                    value()
                }
            }
            .padding(.vertical, Space.xs)
        }
        .font(AppFont.ui(.body))
        .frame(minHeight: MacOptionMetrics.row)
    }
}

/// On or Off, the words John chose. The one place to make them switches.
struct MacOptionToggle: View {
    let title: String
    let isOn: Bool
    let toggle: () -> Void

    var body: some View {
        Button(action: toggle) {
            MacOptionRow(title: title) {
                Text(isOn ? "On" : "Off").foregroundStyle(isOn ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
            }
            .contentShape(Rectangle())
            .hoverFill(past: Space.s)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(isOn ? "On" : "Off")
    }
}

/// Opens a page inside the panel.
struct MacOptionLink: View {
    let title: String
    let value: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            MacOptionRow(title: title) {
                Text(value).foregroundStyle(.secondary).lineLimit(1) // full-text: the page it opens
                Image(panelName: "chevron.right").imageScale(.small).foregroundStyle(.secondary) // row-ok: a panel's row, not a list's
            }
            .contentShape(Rectangle())
            .hoverFill(past: Space.s)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityValue(value)
    }
}

/// A pop-up button: the value it's on, and the arrows that say it's one of several.
struct MacOptionMenu<ID: Hashable>: View {
    let title: String
    let choices: [MenuChoice<ID>]
    let selected: ID
    let pick: (ID) -> Void
    /// Under the choices, about the one it's on.
    var act: (title: String, run: () -> Void)?

    var body: some View {
        MacOptionRow(title: title) {
            Menu {
                Picker(title, selection: Binding(get: { selected }, set: { pick($0) })) {
                    ForEach(choices) { choice in
                        Text(choice.title).tag(choice.id).selectionDisabled(!choice.isEnabled)
                    }
                }
                .pickerStyle(.inline)
                if let act {
                    Divider()
                    Button(act.title, action: act.run)
                }
            } label: {
                MacPopUpValue(value: choices.first { $0.id == selected }?.title ?? "")
                    .contentShape(Rectangle())
                    .hoverFill(RoundedRectangle(cornerRadius: Radius.small))
                    .transaction { $0.animation = nil }
            }
            .buttonStyle(.plain) // Any system style draws only the label's first text.
            .accessibilityLabel(title)
            .accessibilityValue(choices.first { $0.id == selected }?.title ?? "")
        }
    }
}

/// The value of a pop-up button, here and in Settings (`MenuValueRow`).
struct MacPopUpValue: View {
    let value: String

    var body: some View {
        HStack(spacing: Space.xs) {
            Text(value).lineLimit(1) // full-text: the menu lists every choice
            Image(panelName: "chevron.up.chevron.down").imageScale(.small).foregroundStyle(.secondary)
        }
        .foregroundStyle(Color.primary)
        .padding(.leading, Space.s)
        .padding(.trailing, Space.xs)
        .frame(height: MacOptionMetrics.popUp)
        .background(Color(uiColor: .tertiarySystemFill), in: RoundedRectangle(cornerRadius: Radius.small))
    }
}

/// Help under its own row, for the value it's on.
struct MacOptionHelp: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(TextStyle.detail)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, Space.s)
    }
}

/// Words that act, in a line of small text.
struct MacLinkStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.foregroundStyle(.tint).opacity(configuration.isPressed ? 0.5 : 1).contentShape(Rectangle())
    }
}

/// A slider over named steps, with the one it's on.
struct MacOptionSlider: View {
    let title: String
    let steps: Int
    let index: Int
    let label: String
    let identifier: String
    let set: (Int) -> Void

    var body: some View {
        MacOptionRow(title: title) {
            Slider(value: Binding(get: { Double(index) }, set: { if Int($0.rounded()) != index { set(Int($0.rounded())) } }),
                   in: 0...Double(steps - 1), step: 1)
                .controlSize(.mini)
                .frame(width: MacOptionMetrics.slider)
                .accessibilityLabel(title)
                .accessibilityValue(label)
                .accessibilityIdentifier(identifier)
            Text(label)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .lineLimit(1) // full-text: fixed label
                .frame(minWidth: MacOptionMetrics.number, alignment: .trailing)
                .accessibilityHidden(true)
        }
    }
}

/// A group's name with a small arrow; its rows open under it, on the same line.
struct MacOptionHeading: View {
    let title: String
    var isOpen: Bool?
    var isChanged = false
    var toggle: () -> Void = {}

    var body: some View {
        // Always open: a name, not a greyed-out button.
        if isOpen == nil { label } else {
            Button(action: toggle) { label.contentShape(Rectangle()).hoverFill(past: Space.s) }.buttonStyle(.plain)
        }
    }

    private var label: some View {
        HStack(spacing: Space.xs) {
            Text(title).font(AppFont.ui(.body, weight: .semibold)).foregroundStyle(Color.primary)
            if let isOpen {
                Image(panelName: "chevron.down")
                    .imageScale(.small)
                    .foregroundStyle(.secondary)
                    .rotationEffect(.degrees(isOpen ? 0 : -90))
                    .accessibilityHidden(true)
            }
            Spacer(minLength: Space.s)
            if isChanged {
                Text("This Series").font(TextStyle.detail).foregroundStyle(.secondary).lineLimit(1) // full-text: fixed label
            }
        }
        .frame(minHeight: MacOptionMetrics.row)
    }
}
#endif
