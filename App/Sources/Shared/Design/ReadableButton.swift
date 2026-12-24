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

/// A `Menu` draws the system's button whatever the page's button style is,
/// until its own style asks for a button.
private struct ReadableMenuStyle: MenuStyle {
    func makeBody(configuration: Configuration) -> some View {
        Chooser(configuration: configuration)
    }

    private struct Chooser: View {
        let configuration: MenuStyleConfiguration
        @Environment(\.colorSchemeContrast) private var contrast

        var body: some View {
            if contrast == .increased {
                Menu(configuration).menuStyle(.button).buttonStyle(ContrastButtonStyle())
            } else {
                Menu(configuration).menuStyle(.automatic)
            }
        }
    }
}

struct ContrastMenuLabel<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        if contrast == .increased {
            content.foregroundStyle(isFocused || scheme == .dark ? Color.black : Color.white)
        } else {
            content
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
        @Environment(\.colorScheme) private var colorScheme
        @Environment(\.isControlSelected) private var isSelected

        private var plate: Color {
            isFocused ? .white : isSelected ? AppColor.tintFill : ContrastButtonStyle.plate
        }

        var body: some View {
            configuration.label
                .foregroundStyle(isSelected && !isFocused ? AppColor.onTintFill : Color.primary)
                // Like the system's focused platter: the label's own primary
                // and secondary colours turn dark on the white.
                .environment(\.colorScheme, isFocused ? .light : colorScheme)
                .padding(.horizontal, Space.l)
                .padding(.vertical, Space.s)
                .frame(minHeight: Size.minTarget)
                .background(Capsule().fill(plate))
                // Light: the white focus on a near-white page needs an edge.
                .overlay(Capsule().strokeBorder(Color.primary, lineWidth: isFocused ? 4 : 0))
                .opacity(isEnabled ? (configuration.isPressed ? 0.7 : 1) : 0.5)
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

    /// The same for every button in a page's content that sets no style.
    /// iPhone and iPad: nothing.
    @ViewBuilder
    func readableButtons() -> some View {
        #if os(tvOS)
        buttonStyle(ReadableButtonStyle(normal: .automatic))
            .menuStyle(ReadableMenuStyle())
        #else
        self
        #endif
    }
}
