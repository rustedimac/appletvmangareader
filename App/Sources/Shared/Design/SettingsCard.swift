#if os(tvOS)
import SwiftUI

/// Apple TV: one section of settings outside a `Form`, drawn as one card
/// (John, 2026-12-21). An optional header band carries the section's icon
/// and title; the rows sit inside, split by hairlines, with their titles on
/// the header title's text line. Only the focused row gets a platter. What
/// belongs together shows by the card, never by text size. See
/// docs/DESIGN_GUIDE.md, "Section cards on Apple TV".
struct SettingsCard<Header: View, Rows: View>: View {
    /// Where the rows' titles and hairlines start.
    var leading: CGFloat = SettingsCardMetrics.titleLeading
    @ViewBuilder let rows: Rows
    @ViewBuilder let header: Header

    var body: some View {
        Group(subviews: rows) { subviews in
            VStack(spacing: 0) {
                header
                    .buttonStyle(SettingsCardRowStyle(leading: RowMetrics.textLeading))
                    .background(SettingsCardColor.header, in: UnevenRoundedRectangle(
                        topLeadingRadius: SettingsCardMetrics.radius,
                        bottomLeadingRadius: subviews.isEmpty ? SettingsCardMetrics.radius : 0,
                        bottomTrailingRadius: subviews.isEmpty ? SettingsCardMetrics.radius : 0,
                        topTrailingRadius: SettingsCardMetrics.radius))
                ForEach(subviews) { row in
                    if row.id != subviews.first?.id {
                        Rectangle()
                            .fill(SettingsCardColor.line)
                            .frame(height: SettingsCardMetrics.line)
                            .padding(.leading, leading)
                            .padding(.trailing, RowMetrics.textLeading)
                            .accessibilityHidden(true)
                    }
                    row
                }
            }
        }
        .buttonStyle(SettingsCardRowStyle(leading: leading))
        .background(SettingsCardColor.card, in: RoundedRectangle(cornerRadius: SettingsCardMetrics.radius))
    }
}

extension SettingsCard where Header == EmptyView {
    init(leading: CGFloat = RowMetrics.textLeading, @ViewBuilder rows: () -> Rows) {
        self.init(leading: leading, rows: rows) { EmptyView() }
    }
}

enum SettingsCardMetrics {
    static let radius: CGFloat = 28
    static let rowHeight: CGFloat = 72
    static let line: CGFloat = 2
    static let iconWidth: CGFloat = 34
    /// Where a header's title and the titles of the rows under it start.
    static let titleLeading: CGFloat = RowMetrics.textLeading + iconWidth + Space.s
}

/// A card sits on a solid ground (`ground` in the reader, the page's own in
/// Settings): over a page, see-through chrome is light in one place and dark
/// in another, and rows on it can't be told apart. Its fills are thin layers
/// of white or black, so they take the ground's tint; `header` and `line`
/// are drawn over `card`.
enum SettingsCardColor {
    static let ground = Color(light: UIColor(white: 0.96, alpha: 1), dark: UIColor(white: 0.09, alpha: 1))
    static let card = Color(light: UIColor(white: 0, alpha: 0.06), dark: UIColor(white: 1, alpha: 0.09))
    static let header = Color(light: UIColor(white: 0, alpha: 0.06), dark: UIColor(white: 1, alpha: 0.07))
    static let line = Color(light: UIColor(white: 0, alpha: 0.13), dark: UIColor(white: 1, alpha: 0.13))
    /// Values and help text. On the header band, the hardest ground of the
    /// four: 4.9:1 in Light and 5.8:1 in Dark.
    static let detail = Color(light: UIColor(white: 0.35, alpha: 1), dark: UIColor(white: 0.72, alpha: 1))
    /// A row's value and chevron: on the card, or on the focused row's platter.
    static func value(focused: Bool) -> Color { focused ? .black.opacity(0.7) : detail }
}

/// A row in a `SettingsCard`: plain on the card, a white platter a little
/// wider than the card while it has focus.
struct SettingsCardRowStyle: ButtonStyle {
    let leading: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        SettingsCardRow(configuration: configuration, leading: leading)
    }
}

private struct SettingsCardRow: View {
    let configuration: ButtonStyleConfiguration
    let leading: CGFloat
    @Environment(\.isFocused) private var isFocused
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.settingsHelp) private var help
    @Environment(\.settingsNavigator) private var navigator

    var body: some View {
        configuration.label
            .font(AppFont.ui(.body))
            // The second style is what `.secondary` draws inside the label.
            .foregroundStyle(isFocused ? Color.black : Color.primary,
                             SettingsCardColor.value(focused: isFocused))
            .padding(.leading, leading)
            .padding(.trailing, RowMetrics.textLeading)
            .frame(maxWidth: .infinity, minHeight: SettingsCardMetrics.rowHeight, alignment: .leading)
            .background {
                if isFocused {
                    RoundedRectangle(cornerRadius: SettingsCardMetrics.radius)
                        .fill(.white)
                        .shadow(color: .black.opacity(0.4), radius: Space.s, y: Space.xs)
                        .padding(.horizontal, -Space.xs)
                }
            }
            .opacity(!isEnabled ? 0.4 : configuration.isPressed ? 0.8 : 1)
            .contentShape(Rectangle())
            // The page shows the focused row's help under its title.
            .onChange(of: isFocused ? help : nil, initial: true) { old, new in
                if let new {
                    navigator?.help = new
                } else if let old, navigator?.help == old {
                    navigator?.help = nil
                }
            }
    }
}

/// A `Toggle` in a `SettingsForm`: a row with "On" or "Off" where the other
/// rows have their chevron, flipped by a click.
struct SettingsCardToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: Space.m) {
                configuration.label
                    .lineLimit(1) // full-text: fixed label
                Spacer(minLength: 0)
                SettingsCardToggleValue(isOn: configuration.isOn)
            }
        }
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

/// Sets its color itself: in a toggle style `.secondary` came out as the
/// system's fainter grey, so On and Off looked disabled beside other values.
private struct SettingsCardToggleValue: View {
    let isOn: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        Text(isOn ? "On" : "Off")
            .foregroundStyle(SettingsCardColor.value(focused: isFocused))
    }
}

/// Rows and section titles in a `SettingsForm`: the icon hangs in the column
/// before the text line, so titles with and without one line up.
struct SettingsCardLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: Space.s) {
            configuration.icon
                .frame(width: SettingsCardMetrics.iconWidth)
                .accessibilityHidden(true)
            configuration.title
        }
        .padding(.leading, -(SettingsCardMetrics.iconWidth + Space.s))
    }
}
#endif
