import SwiftUI
import MangaCore

/// A column of letters beside a title-sorted grid, in the order `#`, A–Z,
/// ㄱ–ㅎ, あ–わ: only the letters the category's titles start with where the
/// server can tell, else every letter of its scripts (`AlphabetIndex`). tvOS:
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
    /// iPhone/iPad: the letter under the finger while it's on the index,
    /// nil when it lifts (the page shows it large in the middle).
    var onTouch: (String?) -> Void = { _ in }
    let onPick: (String) -> Void

    #if os(iOS)
    /// The letter under the finger while it's on the index.
    @State private var touched: String?
    /// How much the letters (caption 2) grow with the text size; the
    /// column and rows grow with them so the letters never run past the
    /// screen edge or overlap (the Library caps the index at the default
    /// size, where this is 1, so it stays in the margin).
    @ScaledMetric(relativeTo: .caption2) private var textScale: CGFloat = 1
    /// True while a drag is on the index; resets on lift and when the
    /// system cancels the touch (which skips `onEnded`).

    private var layout: AlphabetJumpLayout {
        AlphabetJumpLayout(letters: letters, height: available - 2 * Space.xs, scale: textScale)
    }
    #endif

    /// Hangul jamo draw smaller than Latin capitals and kana at the same
    /// point size (measured on the index, 2026-12-02), so they're drawn
    /// a little larger to match.
    static func glyphScale(_ letter: String) -> CGFloat {
        AlphabetIndex.group(of: letter) == .hangul ? 1.2 : 1
    }

    #if os(tvOS)
    /// Narrow enough that a focused letter (1.3x) stays clear of the grid
    /// and the screen edge in the 80 pt margin it sits in.
    static let tvLetterWidth: CGFloat = 36
    /// Rows that fit beside the grid at 30 pt (# and A–Z).
    static let tvMaxRows = 27

    /// The script shown letter by letter when they don't all fit; the
    /// others show only their first letter (A, ㄱ, あ) until it's pressed.
    @State private var expanded: AlphabetIndex.Group?

    /// A script's first letter standing in for the rest of it.
    private func isFolded(_ letter: String, in shown: [String]) -> Bool {
        guard let group = AlphabetIndex.group(of: letter) else { return false }
        let own = letters.filter { AlphabetIndex.group(of: $0) == group }
        return own.count > 1 && !shown.contains(own[1])
    }

    /// All letters when they fit; otherwise `#`, the expanded script's
    /// letters, and the first letter of each other script.
    private var tvLetters: [String] {
        guard letters.count > Self.tvMaxRows else { return letters }
        // Only the letters the category has (`letters`), by script.
        let groups = AlphabetIndex.Group.allCases.map { g in letters.filter { AlphabetIndex.group(of: $0) == g } }
            .filter { !$0.isEmpty }
        let open = groups.firstIndex { AlphabetIndex.group(of: $0[0]) == expanded } ?? 0
        return letters.filter { AlphabetIndex.group(of: $0) == nil }
            + groups.enumerated().flatMap { $0.offset == open ? $0.element : [$0.element[0]] }
    }
    #endif

    var body: some View {
        #if os(tvOS)
        // Latin, Korean and Japanese together are taller than the screen:
        // one script shows every letter and the others fold to their
        // first letter, which opens them when pressed.
        tvColumn
        .tvPadding(.trailing, 10)
        .tvFocusSection()
        #else
        // Small letters in a column narrower than the screen margin, so a
        // gap stays between them and the grid; the touch area is the
        // margin strip (`AlphabetJumpMetrics.touchWidth`), so it never
        // reaches over the last poster column.
        let layout = layout
        VStack(spacing: 0) {
            ForEach(Array(layout.rows.enumerated()), id: \.offset) { _, row in
                if let letter = row {
                    // Hangul jamo draw thinner than Latin and kana at the
                    // same weight, so they're a step heavier.
                    Text(letter)
                        .font(TextStyle.badge.weight(AlphabetIndex.group(of: letter) == .hangul ? .heavy : .semibold))
                        .scaleEffect(AlphabetJumpBar.glyphScale(letter))
                        .foregroundStyle(.secondary)
                        .frame(width: AlphabetJumpMetrics.letterWidth * textScale, height: layout.rowHeight)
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
                        .frame(width: AlphabetJumpMetrics.letterWidth * textScale, height: layout.rowHeight)
                        .accessibilityHidden(true)
                }
            }
        }
        .padding(.vertical, Space.xs)
        // Clear of the screen edge like the system section index: flush,
        // the letters looked cut off on the iPad mini's flat edge.
        .padding(.trailing, AlphabetJumpMetrics.edgeInset)
        .frame(width: max(AlphabetJumpMetrics.touchWidth,
                          AlphabetJumpMetrics.letterWidth * textScale + AlphabetJumpMetrics.edgeInset),
               alignment: .trailing)
        // The touches go to a UIKit view over the whole strip, not to a
        // SwiftUI gesture. On the iPad Pro 13" (iOS 27.2) a touch at
        // exactly x = 1024 in portrait, the centre of the letters' column,
        // went to the poster grid's scroll view under the index: SwiftUI's
        // touch-time hit test picked the scroll view's UIKit content there,
        // though a plain hit test at the same point picked the index
        // (logged 2026-12-07). A real UIView in the overlay sits above
        // the scroll view in UIKit's own hit test, at every point. The
        // view's frame is the strip's, so `y` is the same as the column's.
        .overlay {
            AlphabetTouchSurface { y in
                if let y { touch(at: y) } else { touched = nil; onTouch(nil) }
            }
            .accessibilityHidden(true)
        }
        .onDisappear { onTouch(nil) }
        .sensoryFeedback(trigger: touched) { _, letter in letter == nil ? nil : .selection }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("library.jump")
        #endif
    }

    #if os(tvOS)
    private var tvColumn: some View {
        let shown = tvLetters
        // Folded: up to 29 rows, so no gap between them (29 × 28 is the
        // height of 27 rows 2 pt apart).
        return VStack(spacing: shown.count > Self.tvMaxRows ? 0 : 2) {
            ForEach(shown, id: \.self) { letter in
                Button {
                    if let group = AlphabetIndex.group(of: letter), letters.count > Self.tvMaxRows { expanded = group }
                    onPick(letter)
                } label: {
                    Text(letter)
                        .font(.system(size: 23, weight: AlphabetIndex.group(of: letter) == .hangul ? .bold : .semibold)) // design-ok: fixed 28 pt rows so 27 letters fit; 23 pt is the HIG minimum
                        .scaleEffect(AlphabetJumpBar.glyphScale(letter))
                        .frame(width: AlphabetJumpBar.tvLetterWidth, height: 28)
                        // A folded script: outlined, so it reads as more
                        // than one letter.
                        .overlay {
                            if isFolded(letter, in: shown) {
                                RoundedRectangle(cornerRadius: Radius.small)
                                    .stroke(.secondary, lineWidth: 1.5)
                            }
                        }
                }
                .buttonStyle(LetterButtonStyle())
                // Room around an outlined row, so its outline and focus chip
                // keep clear of the next letter (29 rows still fit).
                .padding(.vertical, isFolded(letter, in: shown) ? 4 : 0)
                .accessibilityLabel(AlphabetIndex.spokenName(letter))
                .accessibilityHint(isFolded(letter, in: shown) ? "Shows the rest of these letters" : "")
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
        onTouch(letter)
        onPick(letter)
    }
    #endif
}

#if os(iOS)
/// The rows of the iPhone/iPad index for a height (`letters` are the ones
/// the category has): every letter at 11 to
/// 16 pt, or, when 11 pt rows don't fit, letters spread evenly with a dot
/// between each pair (nil rows). The first and last letters and the first
/// letter of each script (A, ㄱ, あ) always show, so the column says where
/// Korean and Japanese begin.
struct AlphabetJumpLayout: Equatable {
    static let maxRow: CGFloat = 16
    static let minRow: CGFloat = 11

    let letters: [String]
    /// Letters, and nil for a dot.
    let rows: [String?]
    let rowHeight: CGFloat

    /// `scale`: the text size's growth over the default (rows grow with it).
    init(letters: [String], height: CGFloat, scale: CGFloat = 1) {
        self.letters = letters
        let n = letters.count
        let minRow = Self.minRow * scale, maxRow = Self.maxRow * scale
        let fits = max(3, Int((height / minRow).rounded(.down)))
        if n <= fits {
            rows = letters
        } else {
            // Letter, dot, letter, …: k letters take 2k - 1 rows.
            let shown = max(2, (fits + 1) / 2)
            var picks = (0..<shown).map { Int((Double($0) * Double(n - 1) / Double(shown - 1)).rounded()) }
            // Each script's first letter replaces the pick nearest it
            // (never the first or last).
            let starts = AlphabetIndex.Group.allCases.compactMap { g in letters.firstIndex { AlphabetIndex.group(of: $0) == g } }
            for start in starts where !picks.contains(start) && picks.count > 2 {
                let inner = (1..<(picks.count - 1)).filter { !starts.contains(picks[$0]) }
                if let nearest = inner.min(by: { abs(picks[$0] - start) < abs(picks[$1] - start) }) {
                    picks[nearest] = start
                }
            }
            picks = Array(Set(picks)).sorted()
            var out: [String?] = []
            for (i, at) in picks.enumerated() {
                if i > 0 { out.append(nil) }
                out.append(letters[at])
            }
            rows = out
        }
        let fit = rows.isEmpty ? maxRow : (height / CGFloat(rows.count)).rounded(.down)
        rowHeight = min(maxRow, max(minRow, fit))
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
    /// Between the letters' column and the screen edge.
    static let edgeInset: CGFloat = Space.xxs
    /// The touch area: the screen's edge strip, the narrowest content
    /// margin (16 pt), so it covers the letters and the gap beside them
    /// but never the last poster column. The letters alone (12 pt) were
    /// too narrow to hit (John 2026-11-30); a 44 pt area reached 28 pt
    /// over the posters and caught their taps and scrolls (John
    /// 2026-12-04).
    static let touchWidth: CGFloat = Layout.safeSide
    /// The large letter shown in the middle of the page while the finger
    /// is on the index.
    static let bubble: CGFloat = 88
    /// A collapsed run of letters.
    static let dot: CGFloat = 4
}
#endif

#if os(iOS)
/// The letter under the finger, large in the middle of the page on a
/// see-through plate, so the reader knows where they are at a glance
/// (John 2026-12-04). It never takes touches.
struct AlphabetJumpBubble: View {
    let letter: String

    var body: some View {
        Text(letter)
            .font(.largeTitle.weight(AlphabetIndex.group(of: letter) == .hangul ? .heavy : .bold))
            .scaleEffect(AlphabetJumpBar.glyphScale(letter))
            .foregroundStyle(.primary)
            .frame(minWidth: AlphabetJumpMetrics.bubble, minHeight: AlphabetJumpMetrics.bubble)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: Radius.panel))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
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
                // The white plate needs an edge on a light page.
                .shadow(color: .black.opacity(isFocused ? 0.25 : 0), radius: isFocused ? Space.xs : 0, y: isFocused ? Space.xxs : 0)
                .scaleEffect(isFocused ? 1.3 : (configuration.isPressed ? 0.95 : 1))
                .animation(.easeOut(duration: 0.12), value: isFocused)
        }
    }
}
#endif

#if os(iOS)
/// A clear UIKit view that reports where a finger is on it, from touch-down
/// (no minimum distance) until it lifts: `nil` on lift or cancel.
/// See the comment where `AlphabetJumpBar` uses it.
private struct AlphabetTouchSurface: UIViewRepresentable {
    let onTouch: (CGFloat?) -> Void

    func makeUIView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.backgroundColor = .clear
        view.isAccessibilityElement = false
        view.onTouch = onTouch
        return view
    }

    func updateUIView(_ view: SurfaceView, context: Context) {
        view.onTouch = onTouch
    }

    final class SurfaceView: UIView {
        var onTouch: (CGFloat?) -> Void = { _ in }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let touch = touches.first { onTouch(touch.location(in: self).y) }
        }

        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
            if let touch = touches.first { onTouch(touch.location(in: self).y) }
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) { onTouch(nil) }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) { onTouch(nil) }
    }
}
#endif
