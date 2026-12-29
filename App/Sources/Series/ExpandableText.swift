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
    /// The font and color the caller sets with `.font`/`.foregroundStyle`,
    /// for the UIKit text view that draws the selectable text (iPhone and
    /// iPad).
    var uiFont = AppFont.uiFont(.callout)
    var uiColor = UIColor.label

    #if targetEnvironment(macCatalyst)
    /// What More does instead: the whole text is somewhere else.
    var onMore: (() -> Void)?
    #endif

    @State private var expanded = false
    @State private var fullHeight: CGFloat = 0
    @State private var collapsedHeight: CGFloat = 0
    #if os(tvOS)
    @FocusState private var isFocused: Bool
    #else
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    #endif

    private var truncates: Bool { fullHeight > collapsedHeight + 1 }

    /// One line's height at this font, from the collapsed measurement.
    private var lineHeight: CGFloat { collapsedHeight / CGFloat(max(1, collapsedLines)) }

    var body: some View {
        #if os(tvOS)
        tvBody
        #elseif targetEnvironment(macCatalyst)
        macBody
        #else
        touchBody
        #endif
    }

    #if targetEnvironment(macCatalyst)
    /// Ends on a whole line, with More under it: a click on the text selects.
    private var macBody: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            // An ellipsis only where the rest doesn't open in place.
            SelectableText(text: text, font: uiFont, color: uiColor, lines: onMore == nil ? 0 : collapsedLines, onTap: nil)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: truncates && !expanded ? collapsedHeight : nil, alignment: .top)
                .clipped()
                .background { measurements }
                .accessibilityIdentifier(identifier)
            if truncates {
                Button(action: onMore ?? toggle) { Text(expanded ? "Less" : "More").hoverFill(past: Space.xs) }
                    .buttonStyle(.plain)
                    .foregroundStyle(.tint)
                    .accessibilityIdentifier("\(identifier).more")
            }
        }
    }
    #endif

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
            // Selectable text (John, 2026-12-20): hold to pick a word or a
            // range, Select All copies the whole text even while it's cut.
            // A tap opens or closes it unless it clears a selection.
            // VoiceOver's element is a clear block the size of what shows:
            // one on the text view took its whole laid-out height, past the
            // cut and over the Chapters line.
            SelectableText(text: text, font: uiFont, color: uiColor, onTap: toggle)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: expanded ? nil : max(0, collapsedHeight - lineHeight / 2), alignment: .top)
                .clipped()
                .mask { fade }
                .background {
                    // The element is this block, the size of what shows.
                    Rectangle().fill(.clear)
                        .accessibilityElement()
                        .accessibilityLabel(text)
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityValue(expanded ? "expanded" : "collapsed")
                        .accessibilityIdentifier(identifier)
                }
                .background { measurements }
                .padding(.bottom, lineHeight / 2)
                .overlay(alignment: .bottom) { arrow }
        } else {
            SelectableText(text: text, font: uiFont, color: uiColor, onTap: nil)
                .accessibilityHidden(true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background {
                    Rectangle().fill(.clear)
                        .accessibilityElement()
                        .accessibilityLabel(text)
                        .accessibilityAddTraits(.isStaticText)
                        .accessibilityIdentifier(identifier)
                }
                .background { measurements }
        }
    }

    /// The down arrow (up once open), centered in the half line under the
    /// text; the whole band takes the tap.
    private var arrow: some View {
        Button(action: toggle) {
            Image(panelName: "chevron.down")
                .font(AppFont.ui(.caption, weight: .bold))
                .foregroundStyle(.tint)
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .frame(maxWidth: .infinity)
                .frame(height: lineHeight / 2)
                .contentShape(Rectangle().inset(by: -Space.xs))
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
        // Slides open downward and closed upward (John, 2026-12-20); the
        // top stays put and nothing scrolls. At once under Reduce Motion.
        // (Animated inside a List the page shook; the series page is a
        // ScrollView now.)
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.3)) { expanded.toggle() }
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

#if !os(tvOS)
/// Read-only text that can be selected and copied (hold for a word, drag
/// the handles, Select All), drawn with no insets so it lines up with the
/// SwiftUI `Text` it is measured as. `onTap` runs on a plain tap that isn't
/// clearing a selection.
struct SelectableText: UIViewRepresentable {
    let text: String
    let font: UIFont
    let color: UIColor
    /// Cut with an ellipsis after so many; 0: all of them.
    var lines = 0
    let onTap: (() -> Void)?

    func makeUIView(context: Context) -> UITextView {
        let view = UITextView()
        view.isEditable = false
        view.isSelectable = true
        view.isScrollEnabled = false
        view.showsVerticalScrollIndicator = false
        view.backgroundColor = .clear
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        view.adjustsFontForContentSizeCategory = true
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.tapped))
        tap.delegate = context.coordinator
        // A double tap selects a word; it mustn't open and close the text.
        for other in view.gestureRecognizers ?? [] {
            if let double = other as? UITapGestureRecognizer, double.numberOfTapsRequired == 2 { tap.require(toFail: double) }
        }
        view.addGestureRecognizer(tap)
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.onTap = onTap
        if view.text != text { view.text = text }
        view.font = font
        view.textColor = color
        view.textContainer.maximumNumberOfLines = lines
        if lines > 0 { view.textContainer.lineBreakMode = .byTruncatingTail }
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: UITextView, context: Context) -> CGSize? {
        let width = proposal.width ?? UIView.layoutFittingExpandedSize.width
        return CGSize(width: width, height: uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        weak var view: UITextView?
        var onTap: (() -> Void)?

        @objc func tapped() { onTap?() }

        /// Not while text is selected: that tap only clears the selection.
        func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
            onTap != nil && view?.selectedRange.length == 0
        }

        func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
#endif
