import SwiftUI

#if os(tvOS)
/// The system's button, except with Increase Contrast on: there the system
/// draws a light grey plate under white text (Dark) or a near-black one
/// under black text (Light), so the button gets a quiet plate and the
/// white focus of the app's own chips (`TagChipStyle`) instead.
/// Not for a row of a Form, which stays readable.
private struct ReadableButtonStyle<Normal: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let normal: Normal

    func makeBody(configuration: Configuration) -> some View {
        Chooser(configuration: configuration, normal: normal)
    }

    private struct Chooser: View {
        let configuration: PrimitiveButtonStyleConfiguration
        let normal: Normal
        @Environment(\.colorSchemeContrast) private var contrast

        var body: some View {
            if contrast == .increased {
                Button(configuration).buttonStyle(ContrastButtonStyle())
            } else {
                Button(configuration).buttonStyle(normal)
            }
        }
    }
}

struct ContrastButtonStyle: ButtonStyle {
    static let plate = Color.primary.opacity(0.18)

    func makeBody(configuration: Configuration) -> some View {
        ButtonBody(configuration: configuration)
    }

    private struct ButtonBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Color.black : Color.primary)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .frame(minHeight: Size.minTarget)
                .background(Capsule().fill(isFocused ? Color.white : ContrastButtonStyle.plate))
                .opacity(isEnabled ? 1 : 0.5)
                .animation(.easeOut(duration: 0.15)) { $0.scaleEffect(configuration.isPressed ? 0.97 : (isFocused ? 1.03 : 1)) }
        }
    }
}
#endif

extension View {
    /// `.bordered`, readable with Increase Contrast on Apple TV.
    @ViewBuilder
    func borderedButtonStyle() -> some View {
        #if os(tvOS)
        buttonStyle(ReadableButtonStyle(normal: .bordered))
        #else
        buttonStyle(.bordered)
        #endif
    }

    #if os(tvOS)
    /// The same for buttons that set no style, on a page or a row of them.
    func readableButtons() -> some View {
        buttonStyle(ReadableButtonStyle(normal: .automatic))
    }
    #endif
}
