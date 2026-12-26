import SwiftUI

extension View {
    /// The one filled button on a screen (Continue, Download Dictionary).
    /// Filled in `AppColor.tintFill`, a deeper violet than the tint, with an
    /// `AppColor.onTintFill` label: a white label on the tint itself fails
    /// 4.5:1 in Dark (#BB97E8). John, 2026-12-04: "deeper violet filled
    /// buttons". Use this instead of `.buttonStyle(.borderedProminent)`;
    /// tools/check_design_tokens.py (rule 9, colour) rejects the bare style.
    ///
    /// Apple TV keeps the system button: unfocused it is a quiet plate, and
    /// focus lifts it onto the system's focused platter.
    @ViewBuilder
    func filledButtonStyle() -> some View {
        #if os(tvOS)
        self
        #elseif targetEnvironment(macCatalyst)
        // The system's turns grey in a window behind another, and its white
        // label with it couldn't be read.
        buttonStyle(MacFilledButtonStyle())
        #else
        buttonStyle(.borderedProminent) // color-ok: the one place the style is set
            .tint(AppColor.tintFill)
            .foregroundStyle(AppColor.onTintFill)
        #endif
    }
}

#if targetEnvironment(macCatalyst)
private struct MacFilledButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, Space.l)
            .padding(.vertical, Space.s)
            .foregroundStyle(AppColor.onTintFill)
            .background(AppColor.tintFill, in: Capsule())
            .pressDim(configuration.isPressed)
            .opacity(isEnabled ? 1 : 0.4)
    }
}
#endif
