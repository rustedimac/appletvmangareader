import SwiftUI
import MangaCore

extension View {
    /// Shows the Look Up panel for a reader (docs/LOOKUP.md): a side panel
    /// when the window is wide (a sideways iPhone or iPad), over one half of an
    /// open folding iPhone held wide; otherwise a
    /// bottom sheet on iPhone and a bottom panel across an upright iPad.
    /// `backdrop` is the reader's page background: it fills the screen
    /// behind a page raised clear of the panel.
    func readerLookup(session: ReaderSession?, backdrop: Color? = nil) -> some View {
        modifier(ReaderLookupPresentation(lookup: session?.lookup, session: session, backdrop: backdrop))
    }

    /// The same panel for Look Up outside the reader (Camera Look Up): no
    /// pages to follow, no series setting.
    func lookupPanel(_ lookup: LookupSession?) -> some View {
        modifier(ReaderLookupPresentation(lookup: lookup, session: nil, backdrop: nil))
    }
}

extension EnvironmentValues {
    /// How far the reader is raised to keep the held bubble clear of the panel.
    @Entry var lookupRaise: CGFloat = 0
}

extension View {
    /// The reader's bars and notices: only the page goes up for Look Up.
    /// Raised with it, the top bar ran under the clock.
    func staysWhileLookupRaisesPage() -> some View { modifier(StaysWhileLookupRaisesPage()) }
}

private struct StaysWhileLookupRaisesPage: ViewModifier {
    @Environment(\.lookupRaise) private var raise

    func body(content: Content) -> some View { content.offset(y: raise) }
}

enum LookupPanelMetrics {
    /// The side panel's width on iPad.
    static let sideWidth: CGFloat = 380
    /// The bottom sheet's resting height, as a fraction of the screen.
    static let sheetFraction: CGFloat = 0.45
    /// Clear space kept between the tapped bubble and the sheet.
    static let bubbleGap: CGFloat = 16
    /// How far the backdrop behind a raised page reaches past the
    /// reader's edges, so it covers the whole screen whatever the
    /// reader's own frame (safe areas, the bars coming and going).
    static let backdropOverhang: CGFloat = 1000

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
    let lookup: LookupSession?
    /// The reader, when Look Up is a reader's: the panel follows its pages,
    /// chapter and language setting.
    let session: ReaderSession?
    /// The reader's page background, filled in behind a raised page.
    let backdrop: Color?
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.readerScheme) private var readerScheme
    @State private var size: CGSize = .zero
    /// Where the reader is laid out on screen (for the UI tests' probe).
    @State private var contentFrame: CGRect = .zero
    @State private var detent: PresentationDetent = .fraction(LookupPanelMetrics.sheetFraction)
    /// The shift applied when the bubble was tapped; later taps on the moved page keep it.
    @State private var shift: CGFloat = 0
    /// A bubble picked while the finger still holds the page: the page
    /// moves when it lifts (true when it was already shifted then).
    @State private var pendingShift: Bool?

    private var presented: Bool { lookup?.isPanelPresented ?? false }
    private var side: Bool { LookupPanelMetrics.usesSidePanel(size: size) }
    /// An open folding iPhone held wide: the panel covers the half the word
    /// isn't on, and the pages stay where they are.
    private var half: HorizontalEdge? {
        guard side, FoldLine.current?.isVertical == true else { return nil }
        return (lookup?.selectionFrame?.midX ?? 0) < Layout.windowWidth / 2 ? .trailing : .leading
    }
    /// An upright regular-width window (iPad): the system would show the
    /// sheet as a small form sheet over the middle of the page, so the
    /// reader draws its own panel along the bottom instead.
    private var bottom: Bool { !side && sizeClass == .regular }
    /// The panel opened under a finger that's still down (hold then drag).
    private var floating: Bool { lookup?.openedUnderFinger ?? false }

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        following(content.macWordCard(isPresented: Binding(get: { presented }, set: { if !$0 { lookup?.dismiss() } }),
                                      at: lookup?.selectionFrame, isInWindow: true) {
            if let lookup { MacFittedCard { LookupPanel(lookup: lookup) } }
        })
        #else
        following(placed(content))
        #endif
    }

    /// The panel beside, under or over the page.
    private func placed(_ content: Content) -> some View {
        HStack(spacing: 0) {
            content
                .onGeometryChange(for: CGRect.self, of: { $0.frame(in: .global) }) { frame in
                    if UITestingSeed.isUITesting { contentFrame = frame }
                }
                .environment(\.lookupRaise, side ? 0 : shift)
                .offset(y: side ? 0 : -shift)
            // The side panel's room beside the page. The panel itself is
            // drawn over this space (below), so it stays put when the room
            // comes and goes. Opened by a hold that is still down (hold then
            // drag), the room waits for the finger to lift: the panel floats
            // over the page's trailing edge meanwhile, so the page doesn't
            // slide out from under the finger.
            if side, presented, !floating, half == nil {
                Color.clear
                    .frame(width: LookupPanelMetrics.sideWidth)
                    .transition(.move(edge: .trailing))
            }
        }
        // A page raised clear of the panel takes its backdrop up with it
        // (the reader draws it under the close drag), and the reader's
        // cover is see-through for that drag's fade: without this the app
        // behind showed below the raised page (John, 2026-12-14). So while
        // the panel is up, the page background fills the whole screen
        // behind the page and stays put; it fades with the panel, so the
        // close drag still fades to the app behind.
        .background {
            if let backdrop, !side {
                backdrop
                    .ignoresSafeArea()
                    .padding(-LookupPanelMetrics.backdropOverhang)
                    .opacity(raised ? 1 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .overlay(alignment: .topLeading) {
            if UITestingSeed.isUITesting, presented { probe }
        }
        .overlay(alignment: .trailing) {
            if side, presented, let lookup {
                LookupPanel(lookup: lookup, onClose: { lookup.dismiss() })
                    .frame(maxWidth: half == nil ? LookupPanelMetrics.sideWidth : .infinity)
                    .background(Color(.systemGroupedBackground).ignoresSafeArea())
                    .shadow(color: .black.opacity(floating ? 0.18 : 0), radius: 12, x: -2)
                    .onFoldHalf(half)
                    .transition(.move(edge: half == .leading ? .leading : .trailing))
            }
        }
        .overlay(alignment: .bottom) {
            if bottom, presented, let lookup {
                bottomPanel(lookup)
                    .transition(.move(edge: .bottom))
            }
        }
        .onGeometryChange(for: CGSize.self, of: { $0.size }) { size = $0 }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: presented)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: floating)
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
                    // In the reader's scheme, the page's (`readerChrome`):
                    // a sheet doesn't take the cover's scheme, so set it on
                    // the presentation, as Reader Options does.
                    .preferredColorScheme(readerScheme)
            }
        }
        .onChange(of: lookup?.selection?.bubble) { old, new in
            guard new != nil else { shift = 0; return }
            // A finger still holds the page (hold then drag): the page moves
            // clear of the sheet once it lifts, not under the finger.
            if lookup?.holdsTouch == true { pendingShift = old != nil; return }
            moveClear(pageWasShifted: old != nil)
        }
        .onChange(of: lookup?.holdsTouch) { _, holds in
            guard holds == false, let shifted = pendingShift else { return }
            pendingShift = nil
            if lookup?.selection != nil { moveClear(pageWasShifted: shifted) }
        }
        .onChange(of: presented) { _, shown in
            if !shown { shift = 0; detent = .fraction(LookupPanelMetrics.sheetFraction) }
        }
    }

    /// The reader's pages and settings, for the panel anywhere.
    private func following(_ content: some View) -> some View {
        content
        .onChange(of: session?.visiblePages) { _, _ in pagesChanged() }
        .onChange(of: session?.settings.lookUpLanguage, initial: true) { _, language in
            guard let language else { return }
            lookup?.languageSetting = language
        }
        .onChange(of: session?.settings.lookUpPageLanguage, initial: true) { _, language in
            guard let language else { return }
            lookup?.pageLanguage = language
        }
        .onChange(of: session?.chapter.id) { _, _ in lookup?.dismiss() }
    }

    /// The page is raised, or the panel that raises it is up: the page
    /// background fills the screen behind the page.
    private var raised: Bool { !side && (presented || shift > 0) }

    /// For UI tests: how far the page moved and where the reader sits.
    private var probe: some View {
        Text("shift \(Int(shift.rounded())) height \(Int(size.height.rounded())) top \(Int(contentFrame.minY.rounded())) bottom \(Int(contentFrame.maxY.rounded()))")
            .font(AppFont.ui(.caption2))
            .opacity(0.02)
            .allowsHitTesting(false)
            .accessibilityIdentifier("lookup.presentation.probe")
    }

    /// The iPad's bottom panel: as tall as the iPhone sheet's resting
    /// height, the page above it still live. On a wide window the words
    /// keep to a readable column centred in the panel, with the close
    /// button on the column's trailing edge, lined up with the cards
    /// (`Layout.centeredColumnInset`; John, 2026-12-02).
    private func bottomPanel(_ lookup: LookupSession) -> some View {
        let margin = Layout.contentMargin(width: size.width, sizeClass: sizeClass)
        let side = Layout.centeredColumnInset(available: size.width, sizeClass: sizeClass) ?? margin
        return LookupPanel(lookup: lookup, onClose: { lookup.dismiss() }, margin: margin)
            .padding(.horizontal, side - margin)
            .frame(maxWidth: .infinity)
            .frame(height: (size.height * LookupPanelMetrics.sheetFraction).rounded())
            .background {
                UnevenRoundedRectangle(topLeadingRadius: Radius.sheet, topTrailingRadius: Radius.sheet, style: .continuous)
                    .fill(Color(.systemGroupedBackground))
                    .shadow(color: .black.opacity(0.18), radius: 12, y: -2)
                    .ignoresSafeArea(edges: .bottom)
            }
    }

    /// Moves the page up so the selected bubble clears the sheet. The frame
    /// was measured on the page as shifted at the time of the hold.
    private func moveClear(pageWasShifted: Bool) {
        let frame = lookup?.selectionFrame.map { $0.offsetBy(dx: 0, dy: pageWasShifted ? shift : 0) }
        shift = side ? 0 : LookupPanelMetrics.shift(bubble: frame, screenHeight: size.height)
    }

    /// The reader moved on: the panel for a page no longer on screen closes.
    private func pagesChanged() {
        guard let session, let lookup else { return }
        let visible = session.visiblePages.compactMap { session.page($0)?.url.absoluteString }
        if session.settings.mode == .paged, let page = lookup.selection?.page, !visible.contains(page) { lookup.dismiss() }
    }
}
