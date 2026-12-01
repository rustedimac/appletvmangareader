import SwiftUI
import MangaCore

/// A column of letters beside a title-sorted grid. tvOS: press right from
/// the grid to reach it, move up and down, and click a letter to jump
/// there. iPhone and iPad: like the system section index, touch it and
/// slide up and down; the grid jumps to each letter as the finger reaches
/// it, with a selection tick.
struct AlphabetJumpBar: View {
    /// iPhone/iPad: the height the column may use. Rows shrink from 16 pt
    /// (down to 11) so all 27 letters fit, like the system section index.
    var available: CGFloat = .infinity
    let onPick: (String) -> Void

    #if os(iOS)
    /// The letter under the finger while it's on the index.
    @State private var touched: String?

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
        #if os(tvOS)
        VStack(spacing: 2) {
            ForEach(AlphabetIndex.letters, id: \.self) { letter in
                Button {
                    onPick(letter)
                } label: {
                    Text(letter)
                        .font(.system(size: 23, weight: .semibold)) // design-ok: fixed 28 pt rows so 27 letters fit; 23 pt is the HIG minimum
                        .frame(width: AlphabetJumpBar.tvLetterWidth, height: 28)
                }
                .buttonStyle(LetterButtonStyle())
                .accessibilityLabel(letter == "#" ? "Numbers and symbols" : letter)
                .accessibilityIdentifier("library.jump.\(letter)")
            }
        }
        .padding(.vertical, 10)
        .tvPadding(.trailing, 10)
        .tvFocusSection()
        #else
        // Small letters in a column narrower than the screen margin, so a
        // gap stays between them and the grid; the touch area is
        // `AlphabetJumpMetrics.touchWidth` wide, reaching into the
        // content's edge like the system index's.
        VStack(spacing: 0) {
            ForEach(AlphabetIndex.letters, id: \.self) { letter in
                Text(letter)
                    .font(TextStyle.badge.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: AlphabetJumpMetrics.letterWidth, height: rowHeight)
                    .accessibilityElement()
                    .accessibilityLabel(letter == "#" ? "Numbers and symbols" : letter)
                    .accessibilityAddTraits(.isButton)
                    .accessibilityAction { onPick(letter) }
                    .accessibilityIdentifier("library.jump.\(letter)")
            }
        }
        .padding(.vertical, Space.xs)
        .frame(width: AlphabetJumpMetrics.touchWidth, alignment: .trailing)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { touch(at: $0.location.y) }
            .onEnded { _ in touched = nil })
        .sensoryFeedback(trigger: touched) { _, letter in letter == nil ? nil : .selection }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library.jump")
        #endif
    }

    #if os(iOS)
    /// Picks the letter at `y` (in the column) when it isn't the one
    /// already picked by this touch.
    private func touch(at y: CGFloat) {
        let letters = AlphabetIndex.letters
        let row = Int(((y - Space.xs) / rowHeight).rounded(.down))
        let letter = letters[min(letters.count - 1, max(0, row))]
        guard letter != touched else { return }
        touched = letter
        onPick(letter)
    }
    #endif
}

#if os(iOS)
enum AlphabetJumpMetrics {
    /// The letters' column: narrower than the 16 pt screen margin, so a
    /// gap stays between them and the grid's trailing edge.
    static let letterWidth: CGFloat = Space.m
    /// The touch area: the minimum target, from the screen edge into the
    /// content's edge (the letters alone were too narrow to hit, John
    /// 2026-11-30).
    static let touchWidth: CGFloat = Size.minTarget
}
#endif

#if os(tvOS)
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
#endif
