import SwiftUI
import MangaCore

/// The way back after jumping around a chapter (rules: MangaCore
/// `PageReturn`). Looking ahead with the page thumbnails, the page slider
/// or the page grid remembers the page you were reading.
///
/// - Apple TV: "Click to go back to page 12" shows for a few seconds after
///   the jump, and again with the page number (a tap). A click goes back
///   while it shows; otherwise a click keeps its usual job.
/// - iPhone and iPad: a small "↩ 12" button sits above the page bar while
///   the controls are up, for the same few seconds.
///
/// Going back swaps the two pages, so the same press returns to where you
/// looked. Reading on for a few pages, or a new chapter, forgets it.
extension ReaderSession {
    /// How long the Apple TV prompt stays after a jump or a tap.
    static let returnOfferDuration: Duration = .seconds(8)

    /// The reader jumped (not a page turn) from `page` to where it is now.
    func noteJump(from page: Int) {
        guard !isTutorial else { return }
        pageReturn.jumped(from: page, to: currentPage)
        refreshReturnOffer()
    }

    /// Shows the Apple TV prompt for a while, if there is a way back.
    func refreshReturnOffer() {
        returnOfferTask?.cancel()
        returnOfferTask = nil
        guard pageReturn.origin != nil else {
            if isReturnOffered { isReturnOffered = false }
            return
        }
        isReturnOffered = true
        guard !ReaderReturnPolicy.pinned else { return }
        returnOfferTask = Task { [weak self] in
            try? await Task.sleep(for: Self.returnOfferDuration)
            guard !Task.isCancelled else { return }
            self?.isReturnOffered = false
        }
    }

    /// A page turn: after a few, the reader has stayed where it jumped to.
    func notePageTurnForReturn() {
        guard pageReturn.origin != nil else { return }
        pageReturn.turned()
        if pageReturn.origin == nil { refreshReturnOffer() }
    }

    /// A new chapter: page numbers no longer mean the same pages.
    func clearPageReturn() {
        pageReturn.clear()
        refreshReturnOffer()
    }

    /// Goes back to the remembered page. Returns whether there was one.
    @discardableResult
    func goBackToReturnPage() -> Bool {
        guard loadState == .loaded, pageCount > 0,
              let target = pageReturn.goBack(from: currentPage) else { return false }
        isMenuPresented = false
        go(toPage: min(max(0, target), pageCount - 1))
        if settings.mode == .webtoon {
            pageJump = PageJump(chapterID: chapter.id, page: currentPage)
        }
        refreshReturnOffer()
        return true
    }

    /// Apple TV: a click goes back only while the prompt is on screen.
    func clickTakesReturnOffer() -> Bool {
        guard isReturnOffered, !isMenuPresented else { return false }
        return goBackToReturnPage()
    }
}

enum ReaderReturnPolicy {
    /// `-readerReturnPinned`: the prompt stays up (UI tests, screenshots).
    static let pinned = ProcessInfo.processInfo.arguments.contains("-readerReturnPinned")
}

/// Apple TV: "Click to go back to page 12", in the row above the page
/// number. Information with the way to act on it, so a flat plate like the
/// page number, not a button.
struct ReaderReturnOffer: View {
    let session: ReaderSession

    var body: some View {
        ZStack {
            if Platform.isTV, session.isReturnOffered, !session.isMenuPresented,
               !session.isAutoTurning, !session.isAutoScrolling, session.edge == nil,
               let page = session.pageReturn.origin {
                let text = PageReturn.remotePrompt(page: page)
                // The icon sits as close to the words as the page timer's
                // ring does to its own (a Label's default gap is wider).
                HStack(spacing: PageTimerRing.spacing) {
                    Image(panelName: "arrow.uturn.backward")
                    Text(text)
                }
                    .textStyle(.caption)
                    .monospacedDigit()
                    .padding(.horizontal, 16)
                    .padding(.vertical, 6)
                    .infoPlate(in: Capsule())
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(text)
                    .accessibilityIdentifier("reader.returnOffer")
                    .padding(.bottom, ReaderPill.secondRowInset)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .transition(.opacity)
            }
        }
        .allowsHitTesting(false)
        .ignoresSafeArea()
        .animation(.easeInOut(duration: 0.2), value: session.isReturnOffered)
        .animation(.easeInOut(duration: 0.2), value: session.pageReturn)
    }
}

#if os(iOS)
/// iPhone and iPad: "↩ 12" above the page bar's leading end, 10 pt over
/// it, for about 8 seconds after a jump (`returnOfferDuration`) and again
/// when the bars come back; it hides with the bars.
struct ReaderPageReturnRow: View {
    let session: ReaderSession

    var body: some View {
        if let page = session.pageReturn.origin, session.isReturnOffered,
           session.loadState == .loaded, session.edge == nil {
            ReaderReturnCapsule(text: "\(page + 1)", label: PageReturn.label(page: page),
                                identifier: "reader.chrome.pageReturn") {
                session.goBackToReturnPage()
            }
        }
    }
}

/// The way back above the page bar's leading end: a 44 pt glass capsule
/// with ↩ and where it goes, like the bars' own shapes (the Look mockup,
/// "Return to page"). The image readers' page and the book's link return.
struct ReaderReturnCapsule: View {
    let text: String
    let label: String
    let identifier: String
    let action: () -> Void
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    var body: some View {
        HStack(spacing: 0) {
            Button(action: action) {
                HStack(spacing: Space.xs + Space.xxs) {
                    Image(panelName: "arrow.uturn.backward")
                        .font(TextStyle.detail(weight: .semibold))
                    Text(verbatim: text)
                        .font(TextStyle.detail.monospacedDigit().weight(.semibold))
                }
                .padding(.horizontal, Space.m + Space.xxs)
                .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
                .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .glassChrome(in: Capsule())
            // Its own glass group: in the bars' group, glass 10 pt from
            // the page bar melted into it.
            .glassGroup(spacing: 0)
            .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
            .accessibilityShowsLargeContentViewer()
            .accessibilityLabel(label)
            .accessibilityIdentifier(identifier)
            Spacer(minLength: 0)
        }
        // The same side margins as the bars, so the button's leading
        // edge sits on the page bar's.
        .modifier(ReaderBarSideInset())
        .padding(.bottom, ReaderBarMetrics.shapeGap)
        #if targetEnvironment(macCatalyst)
        .padding(.leading, window?.sides.leading ?? 0) // over the page, not Contents
        #endif
        .transition(.opacity)
    }
}
#endif
