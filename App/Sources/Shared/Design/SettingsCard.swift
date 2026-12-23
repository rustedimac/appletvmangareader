#if os(tvOS)
import SwiftUI

/// Apple TV: one section of settings outside a `Form`, drawn as one card
/// (John, 2026-12-21). An optional header band carries the section's icon
/// and title; the rows sit inside, split by hairlines, with their titles on
/// the header title's text line. Only the focused row gets a platter. What
/// belongs together shows by the card, never by text size. See
/// docs/DESIGN_GUIDE.md, "Section cards on Apple TV".
struct SettingsCard<Header: View, Rows: View>: View {
    @ViewBuilder let rows: Rows
    @ViewBuilder let header: Header

    private var hasHeader: Bool { Header.self != EmptyView.self }

    private var textLeading: CGFloat {
        hasHeader ? SettingsCardMetrics.titleLeading : RowMetrics.textLeading
    }

    var body: some View {
        VStack(spacing: 0) {
            header
                .buttonStyle(SettingsCardRowStyle(leading: RowMetrics.textLeading))
            VStack(spacing: 0) {
                Group(subviews: rows) { subviews in
                    ForEach(subviews) { row in
                        if row.id != subviews.first?.id {
                            Rectangle()
                                .fill(SettingsCardColor.line)
                                .frame(height: SettingsCardMetrics.line)
                                .padding(.leading, textLeading)
                                .padding(.trailing, RowMetrics.textLeading)
                                .accessibilityHidden(true)
                        }
                        row
                    }
                }
            }
            .buttonStyle(SettingsCardRowStyle(leading: textLeading))
            .background(SettingsCardColor.card, in: UnevenRoundedRectangle(
                topLeadingRadius: hasHeader ? 0 : SettingsCardMetrics.radius,
                bottomLeadingRadius: SettingsCardMetrics.radius,
                bottomTrailingRadius: SettingsCardMetrics.radius,
                topTrailingRadius: hasHeader ? 0 : SettingsCardMetrics.radius))
        }
        // Shows as the header's band; the rows' ground covers the rest.
        .background(SettingsCardColor.header, in: RoundedRectangle(cornerRadius: SettingsCardMetrics.radius))
    }
}

extension SettingsCard where Header == EmptyView {
    init(@ViewBuilder rows: () -> Rows) {
        self.init(rows: rows) { EmptyView() }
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

/// Solid grounds: over a page, see-through chrome is light in one place and
/// dark in another, and rows on it can't be told apart.
enum SettingsCardColor {
    static let ground = Color(light: UIColor(white: 0.96, alpha: 1), dark: UIColor(white: 0.09, alpha: 1))
    static let card = Color(light: UIColor(white: 0.9, alpha: 1), dark: UIColor(white: 0.17, alpha: 1))
    static let header = Color(light: UIColor(white: 0.845, alpha: 1), dark: UIColor(white: 0.225, alpha: 1))
    static let line = Color(light: UIColor(white: 0.785, alpha: 1), dark: UIColor(white: 0.28, alpha: 1))
    /// Values and help text. On the header band, the hardest ground of the
    /// four: 4.9:1 in Light and 5.8:1 in Dark.
    static let detail = Color(light: UIColor(white: 0.35, alpha: 1), dark: UIColor(white: 0.72, alpha: 1))
}

/// A row in a `SettingsCard`: plain on the card, a white platter a little
/// wider than the card while it has focus.
private struct SettingsCardRowStyle: ButtonStyle {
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

    var body: some View {
        configuration.label
            .font(AppFont.ui(.body))
            // The second style is what `.secondary` draws inside the label.
            .foregroundStyle(isFocused ? Color.black : Color.primary,
                             isFocused ? Color.black.opacity(0.7) : SettingsCardColor.detail)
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
    }
}
#endif
