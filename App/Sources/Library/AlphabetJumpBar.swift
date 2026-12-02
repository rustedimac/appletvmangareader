import SwiftUI
import MangaCore

/// A column of letters beside a title-sorted grid: `#`, then A–Z, ㄱ–ㅎ
/// and あ–わ for the scripts the category has (`AlphabetIndex`). tvOS:
/// press right from the grid to reach it, move up and down, and click a
/// letter to jump there. iPhone and iPad: like the system section index,
/// touch it and slide up and down; the grid jumps to each letter as the
/// finger reaches it, with a selection tick.
struct AlphabetJumpBar: View {
    /// `AlphabetIndex.letters(for:)`.
    var letters: [String] = AlphabetIndex.letters
    /// iPhone/iPad: the height the column may use. Rows shrink from 16 pt
    /// (down to 11) so every letter fits; when even 11 pt rows don't
    /// (Latin, Korean and Japanese together on a phone in landscape),
    /// every other row is a dot standing for the letters between, like the
    /// system section index.
    var available: CGFloat = .infinity
    let onPick: (String) -> Void

    #if os(iOS)
    /// The letter under the finger while it's on the index.
    @State private var touched: String?

    private var layout: AlphabetJumpLayout {
        AlphabetJumpLayout(letters: letters, height: available - 2 * Space.xs)
    }
    #endif

    #if os(tvOS)
    /// Narrow enough that a focused letter (1.3x) stays clear of the grid
    /// and the screen edge in the 80 pt margin it sits in.
    static let tvLetterWidth: CGFloat = 36
    #endif

    var body: some View {
        #if os(tvOS)
        // Latin, Korean and Japanese together are taller than the screen:
        // then the column scrolls, following focus.
        ViewThatFits(in: .vertical) {
            tvColumn
            ScrollView(.vertical, showsIndicators: false) { tvColumn }
        }
        .tvPadding(.trailing, 10)
        .tvFocusSection()
        #else
        // Small letters in a column narrower than the screen margin, so a
        // gap stays between them and the grid; the touch area is
        // `AlphabetJumpMetrics.touchWidth` wide, reaching into the
        // content's edge like the system index's.
        let layout = layout
        VStack(spacing: 0) {
            ForEach(Array(layout.rows.enumerated()), id: \.offset) { _, row in
                if let letter = row {
                    Text(letter)
                        .font(TextStyle.badge.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: AlphabetJumpMetrics.letterWidth, height: layout.rowHeight)
                        .accessibilityElement()
                        .accessibilityLabel(AlphabetIndex.spokenName(letter))
                        .accessibilityAddTraits(.isButton)
                        .accessibilityAction { onPick(letter) }
                        .accessibilityIdentifier("library.jump.\(letter)")
                } else {
                    // Stands for the letters between its neighbours.
                    Circle()
                        .fill(.secondary)
                        .frame(width: AlphabetJumpMetrics.dot, height: AlphabetJumpMetrics.dot)
                        .frame(width: AlphabetJumpMetrics.letterWidth, height: layout.rowHeight)
                        .accessibilityHidden(true)
                }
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

    #if os(tvOS)
    private var tvColumn: some View {
        VStack(spacing: 2) {
            ForEach(letters, id: \.self) { letter in
                Button {
                    onPick(letter)
                } label: {
                    Text(letter)
                        .font(.system(size: 23, weight: .semibold)) // design-ok: fixed 28 pt rows so 27 letters fit; 23 pt is the HIG minimum
                        .frame(width: AlphabetJumpBar.tvLetterWidth, height: 28)
                }
                .buttonStyle(LetterButtonStyle())
                .accessibilityLabel(AlphabetIndex.spokenName(letter))
                .accessibilityIdentifier("library.jump.\(letter)")
            }
        }
        .padding(.vertical, 10)
    }
    #endif

    #if os(iOS)
    /// Picks the letter at `y` (in the column) when it isn't the one
    /// already picked by this touch. Over dots, the letters between their
    /// neighbours come in turn as the finger slides.
    private func touch(at y: CGFloat) {
        guard let letter = layout.letter(at: y - Space.xs), letter != touched else { return }
        touched = letter
        onPick(letter)
    }
    #endif
}

#if os(iOS)
/// The rows of the iPhone/iPad index for a height: every letter at 11 to
/// 16 pt, or, when 11 pt rows don't fit, letters spread evenly with a dot
/// between each pair (nil rows), first and last letters always shown.
struct AlphabetJumpLayout: Equatable {
    static let maxRow: CGFloat = 16
    static let minRow: CGFloat = 11

    let letters: [String]
    /// Letters, and nil for a dot.
    let rows: [String?]
    let rowHeight: CGFloat

    init(letters: [String], height: CGFloat) {
        self.letters = letters
        let n = letters.count
        let fits = max(3, Int((height / Self.minRow).rounded(.down)))
        if n <= fits {
            rows = letters
        } else {
            // Letter, dot, letter, …: k letters take 2k - 1 rows.
            let shown = max(2, (fits + 1) / 2)
            var out: [String?] = []
            for i in 0..<shown {
                if i > 0 { out.append(nil) }
                let at = Int((Double(i) * Double(n - 1) / Double(shown - 1)).rounded())
                out.append(letters[at])
            }
            rows = out
        }
        let fit = rows.isEmpty ? Self.maxRow : (height / CGFloat(rows.count)).rounded(.down)
        rowHeight = min(Self.maxRow, max(Self.minRow, fit))
    }

    /// The letter at `y` from the top of the first row: the row's letter,
    /// or over a dot, the letter that far along the whole alphabet.
    func letter(at y: CGFloat) -> String? {
        guard !letters.isEmpty else { return nil }
        let total = rowHeight * CGFloat(rows.count)
        let row = min(rows.count - 1, max(0, Int((y / rowHeight).rounded(.down))))
        if let letter = rows[row] { return letter }
        let fraction = min(0.9999, max(0, y / total))
        return letters[Int(fraction * CGFloat(letters.count))]
    }
}
#endif

#if os(iOS)
enum AlphabetJumpMetrics {
    /// The letters' column: narrower than the 16 pt screen margin, so a
    /// gap stays between them and the grid's trailing edge.
    static let letterWidth: CGFloat = Space.m
    /// The touch area: the minimum target, from the screen edge into the
    /// content's edge (the letters alone were too narrow to hit, John
    /// 2026-11-30).
    static let touchWidth: CGFloat = Size.minTarget
    /// A collapsed run of letters.
    static let dot: CGFloat = 4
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
