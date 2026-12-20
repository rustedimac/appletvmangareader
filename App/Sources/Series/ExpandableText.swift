import SwiftUI

/// Long text (a series synopsis) cut to a few lines, with a way to open
/// the rest: on iPhone and iPad a down arrow centered in the half-shown
/// last line, on Apple TV a "More" line under it. Tapping the text does the
/// same. Text that fits shows whole.
///
/// Collapsed, it is the whole text laid out at full length and cut off,
/// never text truncated to a line limit: truncation re-wraps the last line,
/// so its last word jumped to the next line on opening (John, 2026-12-08 on
/// Apple TV, 2026-12-14 on iPhone). Cut this way, opening only reveals the
/// lines underneath.
struct ExpandableText: View {
    let text: String
    var collapsedLines = 2
    let identifier: String

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0
    #if os(tvOS)
    @FocusState private var isFocused: Bool
    #endif

    private var truncates: Bool { fullHeight > collapsedHeight + 1 }

    /// One line's height at this font, from the collapsed measurement.
    private var lineHeight: CGFloat { collapsedHeight / CGFloat(max(1, collapsedLines)) }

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
    /// Collapsed, the text is cut off below the last collapsed line
    /// (truncation broke it mid-word, "monsters a…"). It opens and closes at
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

    #if !os(tvOS)
    /// iPhone and iPad (John, 2026-12-14): collapsed, the last line shows
    /// only its top half, fading to nothing (no hard edge, John 2026-12-20),
    /// and a down arrow in the tint sits
    /// centered where its lower half would be, so the block keeps the
    /// collapsed lines' height. Opened, the rest shows in place and the
    /// arrow turns up, in the same half-line band under the last line. The
    /// whole block takes the tap.
    @ViewBuilder
    private var touchBody: some View {
        if truncates {
            // VoiceOver's element is a clear block the size of what shows,
            // with the text drawn over it: an element built on the text
            // itself took the whole laid-out text's frame, past the cut and
            // over the Chapters line. The arrow below has its own element.
            Rectangle()
                .fill(.clear)
                .frame(maxWidth: .infinity)
                .frame(height: expanded ? fullHeight : max(0, collapsedHeight - lineHeight / 2))
                .accessibilityElement()
                .accessibilityLabel(text)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityValue(expanded ? "expanded" : "collapsed")
                .accessibilityIdentifier(identifier)
                .overlay(alignment: .top) {
                    Text(text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityHidden(true)
                }
                .clipped()
                .mask { fade }
                .background { measurements }
                .padding(.bottom, lineHeight / 2)
                .overlay(alignment: .bottom) { arrow }
                .contentShape(Rectangle())
                .onTapGesture(perform: toggle)
        } else {
            Text(text)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { measurements }
                .accessibilityIdentifier(identifier)
        }
    }

    /// The down arrow (up once open), centered in the half line under the
    /// text, its target reaching past it.
    private var arrow: some View {
        Button(action: toggle) {
            Image(panelName: "chevron.down")
                .font(AppFont.ui(.caption, weight: .bold))
                .foregroundStyle(.tint)
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .frame(width: Size.minTarget, height: lineHeight / 2)
                .contentShape(Rectangle().inset(by: -Space.m))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(expanded ? "Show Less" : "Show More")
        .accessibilityIdentifier("\(identifier).more")
    }
    #endif

    private func toggle() {
        #if os(tvOS)
        expanded.toggle()
        // Focus stays on the description: closing a tall one used to send
        // it to Start Reading while the page scrolled back up (John,
        // 2026-12-08).
        DispatchQueue.main.async { isFocused = true }
        #else
        // At once, like Apple TV: animated, the List under it re-anchored
        // every frame and the page shook (John, 2026-12-20). Nothing
        // scrolls; the rest just appears below.
        expanded.toggle()
        #endif
    }

    /// The last collapsed line fades out, so it reads as "there's more"
    /// rather than an ellipsis cut mid-word: on Apple TV the whole line, on
    /// iPhone and iPad the half of it that shows.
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
            // In points, from the measured lines.
            VStack(spacing: 0) {
                Rectangle()
                    .frame(height: max(0, collapsedHeight - lineHeight))
                LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                    .frame(height: lineHeight / 2)
                Color.clear
            }
            #endif
        } else {
            Rectangle()
        }
    }

    /// The text's whole height and its height cut to `collapsedLines` at
    /// this width, so the arrow (or More) appears only when it opens lines
    /// that are hidden.
    private var measurements: some View {
        ZStack {
            Text(text)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { fullHeight = $0 }
            Text(text)
                .lineLimit(collapsedLines) // full-text: ExpandableText
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { collapsedHeight = $0 }
        }
        .hidden()
        .accessibilityHidden(true)
    }
}
