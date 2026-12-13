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
        #else
        buttonStyle(.borderedProminent) // color-ok: the one place the style is set
            .tint(AppColor.tintFill)
            .foregroundStyle(AppColor.onTintFill)
        #endif
    }
}
