import SwiftUI
import MangaCore

/// The quick show/hide button for annotations (John, 2026-12-02): a small
/// see-through round button in the bottom trailing corner, shown when the
/// page on screen has ink and nothing else is up (no bars, options or
/// tool picker). A tap flips Show Annotations for the book, as the layers
/// page's switch does.
///
/// The visible circle is `ReaderAnnotationsToggle.diameter` wide inside a
/// 44 pt target. The circle's edges sit on the reader's corner line: the
/// bars' side margin (`Layout.contentMargin`) in from the safe area on the
/// trailing side and the same distance up from the bottom safe area.
struct ReaderAnnotationsToggle: View {
    let annotations: ReaderAnnotations
    /// The chapter progress bar is showing along the bottom: where the
    /// corner line would put the circle on it (no home indicator), the
    /// button sits `Space.s` above the bar instead.
    var clearsProgressStrip = false

    static let diameter: CGFloat = 36
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0
    @State private var safeBottom: CGFloat = 0

    var body: some View {
        let shown = annotations.showsAnnotations
        let margin = Layout.contentMargin(width: width, sizeClass: sizeClass)
        // The 44 pt target reaches past the circle by this much on each side.
        let slack = (Size.minTarget - Self.diameter) / 2
        // The circle's bottom sits `safeBottom + margin` above the screen's
        // edge; lift it clear of the progress bar when they'd meet.
        let lift = clearsProgressStrip
            ? max(0, ReaderProgressStrip.top(safeBottom: safeBottom) + Space.s - (safeBottom + margin)) : 0
        Button {
            annotations.setShowsAnnotations(!shown)
        } label: {
            Image(panelName: shown ? "pencil.tip.crop.circle" : "pencil.slash")
                .font(AppFont.ui(.body, weight: .semibold))
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .foregroundStyle(.white)
                .frame(width: Self.diameter, height: Self.diameter)
                // Dark glass: readable over white paper and over black pages.
                .background(.ultraThinMaterial, in: Circle())
                .background(Color.black.opacity(0.25), in: Circle())
                .overlay(Circle().strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
                .environment(\.colorScheme, .dark)
                .opacity(0.85)
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shown ? "Hide Annotations" : "Show Annotations")
        .accessibilityValue(shown ? "shown" : "hidden")
        .accessibilityIdentifier("reader.annotations.toggle")
        .padding(.trailing, max(0, margin - slack))
        .padding(.bottom, max(0, margin - slack) + lift)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        // The screen's own bottom safe area (this view sits inside it):
        // measured on a ground that reaches the edge.
        .background {
            Color.clear
                .ignoresSafeArea()
                .onGeometryChange(for: CGFloat.self) { $0.safeAreaInsets.bottom } action: { safeBottom = $0 }
        }
    }
}
