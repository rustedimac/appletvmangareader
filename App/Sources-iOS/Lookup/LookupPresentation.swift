import SwiftUI
import MangaCore

extension View {
    /// Shows the Look Up panel for a reader (docs/LOOKUP.md): a side panel
    /// when the window is wide (a sideways iPhone or iPad); otherwise a
    /// bottom sheet on iPhone and a bottom panel across an upright iPad.
    ///
    /// Also the cue that Look Up is on: a Look Up button at the top of the
    /// page (below the bars while they show) that turns it off.
    func readerLookup(session: ReaderSession?, chromeVisible: Bool = false) -> some View {
        modifier(ReaderLookupPresentation(session: session, chromeVisible: chromeVisible))
    }
}

enum LookupPanelMetrics {
    /// The side panel's width on iPad.
    static let sideWidth: CGFloat = 380
    /// The bottom sheet's resting height, as a fraction of the screen.
    static let sheetFraction: CGFloat = 0.45
    /// Clear space kept between the tapped bubble and the sheet.
    static let bubbleGap: CGFloat = 16

    /// A sideways window at least this wide gets the side panel.
    static let sideMinWindowWidth: CGFloat = 700

    /// A wide window gets the side panel; an upright or narrow one the sheet.
    /// A sideways iPhone too: with a compact height the system shows every
    /// sheet at full height, which hid the whole page (2026-11-30).
    static func usesSidePanel(size: CGSize) -> Bool {
        size.width > size.height && size.width >= sideMinWindowWidth
    }

    /// How far the page moves up so the tapped bubble clears the sheet.
    static func shift(bubble: CGRect?, screenHeight: CGFloat) -> CGFloat {
        guard let bubble, screenHeight > 0 else { return 0 }
        let sheetTop = screenHeight * (1 - sheetFraction)
        let overlap = bubble.maxY + bubbleGap - sheetTop
        // Never push the bubble's top off the screen.
        return max(0, min(overlap, max(0, bubble.minY - bubbleGap)))
    }
}

private struct ReaderLookupPresentation: ViewModifier {
    let session: ReaderSession?
    let chromeVisible: Bool
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var size: CGSize = .zero
    @State private var detent: PresentationDetent = .fraction(LookupPanelMetrics.sheetFraction)
    /// The shift applied when the bubble was tapped; later taps on the moved page keep it.
    @State private var shift: CGFloat = 0

    private var lookup: LookupSession? { session?.lookup }
    private var presented: Bool { lookup?.isPanelPresented ?? false }
    private var side: Bool { LookupPanelMetrics.usesSidePanel(size: size) }
    /// An upright regular-width window (iPad): the system would show the
    /// sheet as a small form sheet over the middle of the page, so the
    /// reader draws its own panel along the bottom instead.
    private var bottom: Bool { !side && sizeClass == .regular }

    func body(content: Content) -> some View {
        HStack(spacing: 0) {
            content
                .offset(y: side ? 0 : -shift)
            if side, presented, let lookup {
                LookupPanel(lookup: lookup, onClose: { lookup.dismiss() })
                    .frame(width: LookupPanelMetrics.sideWidth)
                    .background(Color(.systemGroupedBackground).ignoresSafeArea())
                    .transition(.move(edge: .trailing))
            }
        }
        .overlay(alignment: .bottom) {
            if bottom, presented, let lookup {
                bottomPanel(lookup)
                    .transition(.move(edge: .bottom))
            }
        }
        .overlay(alignment: .top) {
            if let session, session.settings.lookUp, !session.isTutorial {
                LookupModeBadge(session: session)
                    // Under the top bar while the bars show (44 pt row and
                    // its margins), else just inside the safe area.
                    .padding(.top, chromeVisible ? Size.minTarget + Space.l : Space.xs)
                    .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: chromeVisible)
            }
        }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: presented)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: shift)
        .sheet(isPresented: Binding(get: { presented && !side && !bottom }, set: { if !$0 { lookup?.dismiss() } })) {
            if let lookup {
                LookupPanel(lookup: lookup)
                    .presentationDetents([.fraction(LookupPanelMetrics.sheetFraction), .large], selection: $detent) // sheet-ok: Look Up, see below
                    // The page stays live above the sheet: tap another bubble, or
                    // swipe the page. Any other tap on the page closes the sheet
                    // and goes no further (ReaderView.handleTap, SlideUpSheet.swift).
                    .presentationBackgroundInteraction(.enabled(upThrough: .fraction(LookupPanelMetrics.sheetFraction))) // sheet-ok: bubbles stay tappable
                    .presentationDragIndicator(.visible)
                    .presentationBackground(Color(.systemGroupedBackground))
            }
        }
        .onChange(of: lookup?.selection?.bubble) { old, new in
            guard new != nil else { shift = 0; return }
            // The frame was measured on the page as shifted at the time of the tap.
            let frame = lookup?.selectionFrame.map { $0.offsetBy(dx: 0, dy: old == nil ? 0 : shift) }
            shift = side ? 0 : LookupPanelMetrics.shift(bubble: frame, screenHeight: size.height)
        }
        .onChange(of: presented) { _, shown in
            if !shown { shift = 0; detent = .fraction(LookupPanelMetrics.sheetFraction) }
        }
        .onChange(of: session?.visiblePages) { _, _ in pagesChanged() }
        .onChange(of: session?.settings.lookUpLanguage, initial: true) { _, language in
            lookup?.languageSetting = language ?? LookupLanguage.device
        }
        .onAppear { connectLanguage() }
        .onChange(of: session?.chapter.id) { _, _ in lookup?.dismiss() }
    }

    /// The iPad's bottom panel: as tall as the iPhone sheet's resting
    /// height, the page above it still live. On a wide window the words
    /// keep to a readable column at the screen margin (`Layout`).
    private func bottomPanel(_ lookup: LookupSession) -> some View {
        let margin = Layout.contentMargin(width: size.width, sizeClass: sizeClass)
        let trailing = Layout.readableTrailingInset(available: size.width, sizeClass: sizeClass)
        return LookupPanel(lookup: lookup, onClose: { lookup.dismiss() }, margin: margin)
            .padding(.trailing, trailing - margin)
            .frame(maxWidth: .infinity)
            .frame(height: (size.height * LookupPanelMetrics.sheetFraction).rounded())
            .background {
                UnevenRoundedRectangle(topLeadingRadius: Radius.panel, topTrailingRadius: Radius.panel)
                    .fill(Color(.systemGroupedBackground))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: -2)
                    .ignoresSafeArea(edges: .bottom)
            }
    }

    /// A language picked in the panel is saved like any reader setting: for
    /// this series, and for "for All Series" as the profile default too.
    private func connectLanguage() {
        guard let session else { return }
        session.lookup.onChooseLanguage = { [weak session] language, forAllSeries in
            guard let session else { return }
            session.updateSettings(session.settings.with(\.lookUpLanguage, language))
            if forAllSeries {
                session.model.setDefaultReaderSettings(session.model.defaultReaderSettings.with(\.lookUpLanguage, language))
            }
        }
    }

    /// The reader moved on: the panel for a page no longer on screen closes.
    private func pagesChanged() {
        guard let session, let lookup else { return }
        let visible = session.visiblePages.compactMap { session.page($0)?.url.absoluteString }
        if session.settings.mode == .paged, let page = lookup.selection?.page, !visible.contains(page) { lookup.dismiss() }
    }
}

/// The cue that Look Up is on (John, 2026-11-30): a small tinted button at
/// the top of the page. A tap asks to turn it off for this series and says
/// how Look Up works. The bubbles it has read carry a dashed outline
/// (`LookupPageOverlay`).
private struct LookupModeBadge: View {
    let session: ReaderSession
    @State private var showsOptions = false

    var body: some View {
        // A button and a confirmation dialog (a popover on iPad), like the
        // page menu was: a SwiftUI Menu over the reader didn't open on a tap.
        Button {
            showsOptions = true
        } label: {
            Label("Look Up", systemImage: "character.book.closed")
                .font(.caption.weight(.semibold))
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.small)
        .environment(\.colorScheme, .dark)
        .accessibilityHint("Look Up is on. Shows how to turn it off.")
        .accessibilityIdentifier("reader.lookupBadge")
        .confirmationDialog("Look Up Is On", isPresented: $showsOptions, titleVisibility: .visible) {
            Button("Turn Off Look Up", role: .destructive) {
                session.lookup.dismiss()
                session.updateSettings(session.settings.with(\.lookUp, false))
            }
            .accessibilityIdentifier("reader.lookupBadge.turnOff")
        } message: {
            Text("Hold on Japanese text to look it up.")
        }
    }
}
