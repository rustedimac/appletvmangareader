import SwiftUI

/// Long text (a series synopsis) cut to a few lines, with "more" at the
/// end of the last one that opens the rest (a "More" line under it on
/// Apple TV). Tapping the text does the same. Text that fits shows whole.
struct ExpandableText: View {
    let text: String
    var collapsedLines = 2
    let identifier: String

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0
    /// Width of the "more" at the end of the last line (iPhone and iPad).
    @State private var moreWidth: CGFloat = 0
    #if os(tvOS)
    @FocusState private var isFocused: Bool
    #endif

    private var truncates: Bool { fullHeight > collapsedHeight + 1 }

    var body: some View {
        #if os(tvOS)
        tvBody
        #else
        touchBody
        #endif
    }

    #if os(tvOS)
    /// tvOS: the whole block is one focusable button (text can't take focus
    /// on its own), with "More" under the faded line; a click opens the rest
    /// in place and "Less" closes it. Text that fits stays plain text.
    ///
    /// Collapsed, it is the whole text laid out at full length and cut off
    /// below the last collapsed line, not text truncated to that many lines:
    /// truncation broke the last line mid-word ("monsters a…") and the word
    /// then jumped to the next line on More (John, 2026-12-08). Cut this
    /// way, More only reveals the lines underneath. It opens and closes at
    /// once, without animation: the chapter list below is lazy, and under an
    /// animation it dropped rows before they left the screen and redrew
    /// them on the way back.
    @ViewBuilder
    private var tvBody: some View {
        if truncates {
            Button(action: toggle) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(height: expanded ? nil : collapsedHeight, alignment: .top)
                        .clipped()
                        .mask { fade }
                    Text(expanded ? "Less" : "More")
                        .font(TextStyle.detail(weight: .bold))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .buttonStyle(LookupTextStyle())
            .focused($isFocused)
            .background { measurements }
            .accessibilityLabel(text)
            .accessibilityValue(expanded ? "expanded" : "collapsed")
            .accessibilityHint(expanded ? "Shows less" : "Shows the whole description")
            .accessibilityIdentifier(identifier)
        } else {
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { measurements }
                .accessibilityIdentifier(identifier)
        }
    }
    #endif

    /// iPhone and iPad: "more" in the tint at the end of the last line,
    /// the words under it fading out, like the App Store's descriptions
    /// (John, 2026-12-04: the chevron row under the text pushed the
    /// chapters down). Opened, "less" sits under the text. The whole block
    /// takes the tap.
    private var touchBody: some View {
        VStack(alignment: .trailing, spacing: Space.xs) {
            Text(expanded ? text : Self.oneParagraph(text))
                .lineLimit(expanded ? nil : collapsedLines) // full-text: ExpandableText
                .frame(maxWidth: .infinity, alignment: .leading)
                .mask { fade }
                .background { measurements }
                // Before the overlay, so "more" keeps its own identifier.
                .accessibilityIdentifier(identifier)
                .overlay(alignment: .bottomTrailing) {
                    if truncates, !expanded { moreWord("more") }
                }
            if truncates, expanded { moreWord("less") }
        }
        .contentShape(Rectangle())
        .onTapGesture { if truncates { toggle() } }
    }

    /// The text as measured collapsed: as shown on each platform.
    private var collapsedText: String {
        #if os(tvOS)
        text
        #else
        Self.oneParagraph(text)
        #endif
    }

    /// Collapsed, paragraph breaks become spaces, so the last line runs to
    /// the end with "more" and never stops short at a paragraph's end with
    /// the system's "…" far from "more".
    static func oneParagraph(_ text: String) -> String {
        text.replacingOccurrences(of: #"\s*\n\s*"#, with: " ", options: .regularExpression)
    }

    private func moreWord(_ word: String) -> some View {
        Button(action: toggle) {
            Text(word)
                .fontWeight(.semibold)
                .foregroundStyle(.tint)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.width }) { moreWidth = $0 }
                // The word is a line high; the target reaches past it.
                .contentShape(Rectangle().inset(by: -Space.m))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Show Less" : "Show More")
        .accessibilityIdentifier("\(identifier).more")
    }

    private func toggle() {
        #if os(tvOS)
        expanded.toggle()
        // Focus stays on the description: closing a tall one used to send
        // it to Start Reading while the page scrolled back up (John,
        // 2026-12-08).
        DispatchQueue.main.async { isFocused = true }
        #else
        withAnimation(.easeInOut(duration: 0.25)) { expanded.toggle() }
        #endif
    }

    /// tvOS: the last collapsed line fades out, so it reads as "there's
    /// more" rather than an ellipsis cut mid-word. iPhone and iPad: only
    /// the end of the last line clears, for "more" to sit there.
    @ViewBuilder
    private var fade: some View {
        if truncates, !expanded {
            #if os(tvOS)
            let solid = 1 - 1 / Double(max(1, collapsedLines))
            LinearGradient(stops: [.init(color: .black, location: 0),
                                   .init(color: .black, location: solid),
                                   .init(color: .black.opacity(0.15), location: 1)],
                           startPoint: .top, endPoint: .bottom)
            #else
            VStack(spacing: 0) {
                Rectangle()
                HStack(spacing: 0) {
                    Rectangle()
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: Space.xxl)
                    Color.clear.frame(width: moreWidth + Space.xs)
                }
                .frame(height: collapsedHeight / CGFloat(max(1, collapsedLines)))
            }
            #endif
        } else {
            Rectangle()
        }
    }

    /// The collapsed text's whole height and its height cut to
    /// `collapsedLines` at this width. Both measure the text as shown
    /// collapsed (one paragraph on iPhone and iPad), so "more" appears
    /// only when it opens lines that are hidden.
    private var measurements: some View {
        ZStack {
            Text(collapsedText)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { fullHeight = $0 }
            Text(collapsedText)
                .lineLimit(collapsedLines) // full-text: ExpandableText
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { collapsedHeight = $0 }
        }
        .hidden()
        .accessibilityHidden(true)
    }
}
