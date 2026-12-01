import SwiftUI
import MangaCore

/// A column of letters beside a title-sorted grid. Press right from the
/// grid to reach it, move up and down, and click a letter to jump there.
struct AlphabetJumpBar: View {
    /// iPhone/iPad: the height the column may use. Rows shrink from 16 pt
    /// (down to 11) so all 27 letters fit, like the system section index.
    var available: CGFloat = .infinity
    let onPick: (String) -> Void

    #if os(iOS)
    private var rowHeight: CGFloat {
        let rows = CGFloat(AlphabetIndex.letters.count)
        let fit = ((available - 2 * Space.xs) / rows).rounded(.down)
        return min(16, max(11, fit))
    }
    #endif

    #if os(tvOS)
    /// Narrow enough that a focused letter (1.3x) stays clear of the grid
    /// and the screen edge in the 80 pt margin it sits in.
    static let tvLetterWidth: CGFloat = 36
    #endif

    var body: some View {
        VStack(spacing: platformValue(tv: 2, touch: 0)) {
            ForEach(AlphabetIndex.letters, id: \.self) { letter in
                Button {
                    onPick(letter)
                } label: {
                    #if os(tvOS)
                    Text(letter)
                        .font(.system(size: 23, weight: .semibold)) // design-ok: fixed 28 pt rows so 27 letters fit; 23 pt is the HIG minimum
                        .frame(width: AlphabetJumpBar.tvLetterWidth, height: 28)
                    #else
                    // Like the iOS section index: small letters in a column
                    // as narrow as the 16 pt screen margin it sits in, so it
                    // never covers the grid.
                    Text(letter)
                        .font(TextStyle.badge.weight(.semibold))
                        .frame(width: Space.l, height: rowHeight)
                    #endif
                }
                .buttonStyle(LetterButtonStyle())
                .accessibilityLabel(letter == "#" ? "Numbers and symbols" : letter)
                .accessibilityIdentifier("library.jump.\(letter)")
            }
        }
        .padding(.vertical, platformValue(tv: 10, touch: Space.xs))
        .tvPadding(.trailing, 10)
        .tvFocusSection()
    }
}

/// A small letter that turns into a white chip when focused.
private struct LetterButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LetterLabel(configuration: configuration)
    }

    private struct LetterLabel: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isFocused) private var isFocused

        var body: some View {
            configuration.label
                .foregroundStyle(isFocused ? Color.black : Color.secondary)
                .background(RoundedRectangle(cornerRadius: Radius.small).fill(isFocused ? Color.white : Color.clear))
                .scaleEffect(isFocused ? 1.3 : (configuration.isPressed ? 0.95 : 1))
                .animation(.easeOut(duration: 0.12), value: isFocused)
        }
    }
}
