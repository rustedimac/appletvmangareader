import SwiftUI

extension EnvironmentValues {
    /// `controlSelected`, for a button style that draws its own plate.
    @Entry var isControlSelected = false
}

extension View {
    /// Marks a button as the open item of its group (the category on
    /// screen): the system button tints it with the accent color.
    func controlSelected(_ isSelected: Bool) -> some View {
        tint(isSelected ? Color.accentColor : nil)
            .environment(\.isControlSelected, isSelected)
    }

    /// The title of a form row that picks an option (a check mark shows the
    /// picked one): the label color on iPhone and iPad, like iOS Settings.
    /// The row is a button, and a form tints a button's label like a link;
    /// a choice isn't an action, so only its check mark takes the accent.
    /// tvOS keeps the system's focus colors.
    @ViewBuilder
    func choiceTitleStyle() -> some View {
        #if os(tvOS)
        self
        #else
        foregroundStyle(Color.primary)
        #endif
    }

    /// A check mark or similar "this one is on" glyph: the accent color when
    /// on, secondary when off.
    func checkMarkStyle(_ isOn: Bool) -> some View {
        modifier(CheckMarkStyle(isOn: isOn))
    }
}

private struct CheckMarkStyle: ViewModifier {
    let isOn: Bool
    #if os(tvOS)
    @NeedsReadablePlates private var readable
    @Environment(\.isFocused) private var isFocused
    /// Apple TV's accent is white in Dark, and so is the focused row.
    private var takesLabelColor: Bool { readable && isFocused }
    #else
    private let takesLabelColor = false
    #endif

    func body(content: Content) -> some View {
        content.foregroundStyle(!isOn ? AnyShapeStyle(.secondary)
                                : AnyShapeStyle(takesLabelColor ? Color.primary : Color.accentColor))
    }
}
