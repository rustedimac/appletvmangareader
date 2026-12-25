import SwiftUI

#if os(tvOS)
/// True with Increase Contrast or Reduce Transparency on, when the system's
/// button plates are hard to read.
@propertyWrapper
struct NeedsReadablePlates: DynamicProperty {
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var wrappedValue: Bool { contrast == .increased || reduceTransparency }
}

/// The system's button, except with `NeedsReadablePlates`: there the system
/// draws a light grey plate under white text (Dark) or a near-black one
/// under black text (Light), so the button gets a quiet plate and the
/// white focus of the app's own chips (`TagChipStyle`) instead.
/// Not for a row of a Form: see `ReadableRowStyle`.
private struct ReadableButtonStyle<Normal: PrimitiveButtonStyle>: PrimitiveButtonStyle {
    let normal: Normal

    func makeBody(configuration: Configuration) -> some View {
        Chooser(configuration: configuration, normal: normal)
    }

    private struct Chooser: View {
        let configuration: PrimitiveButtonStyleConfiguration
        let normal: Normal
        @NeedsReadablePlates private var readable

        var body: some View {
            if readable {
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
        @NeedsReadablePlates private var readable

        var body: some View {
            if readable {
                Menu(configuration).menuStyle(.button).buttonStyle(ContrastButtonStyle())
            } else {
                Menu(configuration).menuStyle(.automatic)
            }
        }
    }
}

/// A `Form` or `List` row, where the system keeps the text white on its
/// white focus in Dark: the label turns dark there.
private struct ReadableRowStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button(role: configuration.role, action: configuration.trigger) {
            FocusedRowLabel(label: configuration.label)
        }
        .buttonStyle(.automatic)
    }
}

/// The system's switch row takes no button style, so it is drawn as one.
private struct ReadableRowToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: Space.m) {
                configuration.label
                Spacer(minLength: 0)
                Text(configuration.isOn ? "On" : "Off").foregroundStyle(.secondary)
            }
        }
        .accessibilityValue(configuration.isOn ? "On" : "Off")
        .accessibilityAddTraits(.isToggle)
    }
}

private struct FocusedRowLabel<Label: View>: View {
    let label: Label
    @Environment(\.isFocused) private var isFocused
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        label
            .foregroundStyle(isFocused ? AnyShapeStyle(Color.primary) : AnyShapeStyle(.foreground))
            .environment(\.colorScheme, isFocused ? .light : colorScheme)
    }
}

private struct ReadableRows: ViewModifier {
    @NeedsReadablePlates private var readable

    func body(content: Content) -> some View {
        if readable {
            content
                .buttonStyle(ReadableRowStyle())
                .toggleStyle(ReadableRowToggleStyle())
                // A link with a style of its own has no chevron otherwise.
                .navigationLinkIndicatorVisibility(.visible)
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
    /// `.bordered`, readable with `NeedsReadablePlates` on Apple TV.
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

    /// The same for the rows of a `Form`, which keep the system's plate.
    @ViewBuilder
    func readableRows() -> some View {
        #if os(tvOS)
        modifier(ReadableRows())
        #else
        self
        #endif
    }
}
