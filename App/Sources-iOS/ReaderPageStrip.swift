import SwiftUI
import MangaCore

/// The reader's Pages view on iPhone and iPad: one horizontally scrolling
/// row of page thumbnails, opened centered on the current page, inside
/// `ReaderPagePanel` (John, 2026-11-30: a strip, not a grid). The strip
/// runs in screen order, so right-to-left manga has page 1 on the right and
/// a swipe the way you turn pages moves forward. Each thumbnail keeps its
/// page's shape (wide pages at most two pages wide, as on Apple TV) and
/// shows its number until its picture loads. Tap a page to open it.
///
/// When the chapter has bookmarks, a "Bookmarked (n)" chip in the header
/// filters the strip to them; bookmarked thumbnails carry a bookmark mark
/// in the top trailing corner. Pages with ink on a shown annotation layer
/// carry a pencil mark in the top leading corner, the same size and inset
/// (docs/ANNOTATIONS.md), updated as ink is saved.
struct ReaderPageStrip: View {
    let session: ReaderSession

    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The chapter's ink (nil outside the page reader).
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    /// The caption's line grows with the text size, so numbers stay whole.
    @ScaledMetric(relativeTo: .caption) private var captionHeight = ReaderPageStripMetrics.captionHeight
    @State private var bookmarkedOnly = false
    /// The reader has dragged the strip since it was centered: from then on
    /// a change in its width leaves the scroll where they put it.
    @State private var moved = false
    /// Dragging the header (the panel's grab area): the distance so far,
    /// then the end with its predicted distance.
    var onHeaderDrag: (CGFloat) -> Void = { _ in }
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void = { _, _ in }

    /// Height of a thumbnail's picture: smaller on a sideways iPhone, where
    /// the panel has to fit between the two bars.
    private var thumbnailHeight: CGFloat {
        ReaderPageStripMetrics.thumbnailHeight(compactWidth: sizeClass == .compact,
                                               compactHeight: verticalSizeClass == .compact)
    }

    private var current: Int { min(max(0, session.currentPage), max(0, session.pageCount - 1)) }

    var body: some View {
        let bookmarked = session.bookmarkedPagesInChapter
        // Read so the marks follow layer changes and saved ink.
        let _ = annotations?.revision
        let annotated = annotations?.pagesWithVisibleInk ?? []
        let pages = PageScrubber.screenOrder(pageCount: session.pageCount, direction: session.settings.direction)
            .filter { !bookmarkedOnly || bookmarked.contains($0) }
        VStack(spacing: 0) {
            header(bookmarked: bookmarked)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Space.s) {
                        // Thumbnails line up with the header's text at rest
                        // and scroll out to the panel's edge. The margins are
                        // part of the row, so scrolling to the first or last
                        // page stops with the margin showing.
                        edgeMargin
                        ForEach(pages, id: \.self) { page in
                            cell(page, bookmarked: bookmarked.contains(page), annotated: annotated.contains(page))
                                .id(page)
                                .background {
                                    if page == current { currentCellWatcher(proxy: proxy) }
                                }
                        }
                        edgeMargin
                    }
                }
                // Thumbnails get their real widths as pages load, and a
                // lazy strip guesses the ones it hasn't built: both move
                // the pages after the strip was centered. Until the reader
                // drags it, center again whenever the strip's width changes
                // (and whenever the current page moves, below).
                .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentSize.width }) { _, _ in
                    recenter(proxy: proxy)
                }
                .onScrollPhaseChange { _, phase in
                    if phase == .interacting { moved = true }
                }
                .frame(height: thumbnailHeight + captionHeight + Space.xs)
                .overlay {
                    if pages.isEmpty {
                        Text("No bookmarked pages in this chapter.")
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                    }
                }
                .onAppear { center(on: current, proxy: proxy) }
                .onChange(of: bookmarkedOnly) { _, _ in center(on: current, proxy: proxy) }
            }
            .padding(.bottom, Space.l)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.scrubber")
    }

    /// The strip's end margin: `Space.l` from the panel's edge to the first
    /// or last thumbnail, with the row's own spacing.
    private var edgeMargin: some View {
        Color.clear
            .frame(width: Space.l - Space.s, height: 1)
            .accessibilityHidden(true)
    }

    /// Sits behind the current page's thumbnail and centers the strip again
    /// when that thumbnail moves or changes width without the reader
    /// touching the strip. There is deliberately no `scrollPosition(id:)`
    /// here: an end page can't reach the center, so the binding took the
    /// page that was centered instead and held on to that one as widths
    /// settled, pushing the current page past the panel's edge (iPad mini
    /// and 13-inch iPad, right-to-left chapter, PR 288's GitHub runs).
    private func currentCellWatcher(proxy: ScrollViewProxy) -> some View {
        Color.clear
            .onGeometryChange(for: [Int].self, of: { geometry in
                let frame = geometry.frame(in: .scrollView)
                return [Int(frame.minX.rounded()), Int(frame.width.rounded())]
            }, action: { _ in
                recenter(proxy: proxy)
            })
    }

    private func recenter(proxy: ScrollViewProxy) {
        guard !moved else { return }
        let page = current
        // After this layout pass, not inside it.
        DispatchQueue.main.async {
            if !moved { proxy.scrollTo(page, anchor: .center) }
        }
    }

    /// The strip is lazy, and the panel is still sliding in when it
    /// appears: a page far down the chapter may not exist on the first
    /// pass (and on a CI iPhone a right-to-left strip stayed at its start),
    /// so set the position and scroll again once it has been laid out.
    private func center(on page: Int, proxy: ScrollViewProxy) {
        moved = false
        proxy.scrollTo(page, anchor: .center)
        for delay in [0.05, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { proxy.scrollTo(page, anchor: .center) }
        }
    }

    private func header(bookmarked: Set<Int>) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                if session.hasOutline {
                    // A PDF with chapters of its own: the chapter you're
                    // in, which opens Contents (the outline).
                    Button {
                        session.openContents()
                    } label: {
                        HStack(spacing: Space.xxs) {
                            Image(panelName: "list.bullet").imageScale(.small)
                            Text(session.currentOutlineStop?.title ?? "Contents").lineLimit(1) // full-text: long-press menu
                        }
                        .font(AppFont.ui(.headline))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Contents")
                    .accessibilityValue(session.currentOutlineStop?.title ?? "")
                    .accessibilityIdentifier("reader.scrubber.contents")
                    .fullTextMenu(session.currentOutlineStop?.title ?? "Contents")
                } else {
                    Text("Pages").font(AppFont.ui(.headline))
                }
                Text(PageScrubber.label(page: current, pageCount: session.pageCount))
                    .font(AppFont.ui(.caption))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("reader.scrubber.label")
            }
            Spacer(minLength: Space.s)
            // Search in a PDF's words, where the book reader's Chapters
            // panel has its magnifier.
            if session.canSearchText {
                Button { session.showsTextSearch = true } label: {
                    Image(panelName: "magnifyingglass")
                        .font(AppFont.ui(.body, weight: .semibold))
                        .frame(width: Size.minTarget, height: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Search in PDF")
                .accessibilityIdentifier("reader.scrubber.search")
            }
            if session.hasOutline {
                outlineButton(forward: false)
                outlineButton(forward: true)
            }
            // A labeled filter, only when this chapter has bookmarks (John,
            // 2026-11-30: a bare bookmark icon read as "bookmark this page",
            // and with no bookmarks it was disabled, so a tap did nothing).
            // Bookmarking is the top bar's bookmark button.
            if !bookmarked.isEmpty || bookmarkedOnly {
                Button {
                    bookmarkedOnly.toggle()
                } label: {
                    Label("Bookmarked (\(bookmarked.count))",
                          panelImage: bookmarkedOnly ? "bookmark.fill" : "bookmark")
                }
                .chipStyle(selected: bookmarkedOnly)
                .accessibilityLabel("Show bookmarked pages only")
                .accessibilityValue(bookmarkedOnly ? "on" : "off")
                .accessibilityAddTraits(bookmarkedOnly ? .isSelected : [])
                .accessibilityIdentifier("reader.scrubber.bookmarkedOnly")
            }
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.s)
        .contentShape(Rectangle())
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { onHeaderDrag($0.translation.height) }
            .onEnded { onHeaderDragEnd($0.translation.height, $0.predictedEndTranslation.height) })
    }

    /// Previous / Next Chapter of a PDF's outline.
    private func outlineButton(forward: Bool) -> some View {
        let target = session.outlineStop(forward: forward)
        return Button {
            session.goToOutline(forward: forward)
        } label: {
            Image(panelName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(AppFont.ui(.body, weight: .semibold))
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .disabled(target == nil)
        .accessibilityLabel(forward ? "Next Chapter" : "Previous Chapter")
        .accessibilityValue(target?.title ?? "")
        .accessibilityIdentifier(forward ? "reader.scrubber.nextChapter" : "reader.scrubber.previousChapter")
    }

    private func cell(_ page: Int, bookmarked: Bool, annotated: Bool) -> some View {
        let width = CGFloat(PageScrubber.thumbnailWidth(height: Double(thumbnailHeight), size: session.size(ofPage: page)))
        return ReaderPageCell(session: session, page: page, size: CGSize(width: width, height: thumbnailHeight),
                              isCurrent: session.visiblePages.contains(page), bookmarked: bookmarked, annotated: annotated)
    }
}

/// One page of the strip, and of the Mac's Contents.
struct ReaderPageCell: View, Equatable {
    let session: ReaderSession
    let page: Int
    let size: CGSize
    let isCurrent: Bool
    let bookmarked: Bool
    let annotated: Bool
    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var textSize
    /// The caption's line grows with the text size, so numbers stay whole.
    @ScaledMetric(relativeTo: .caption) private var captionHeight = ReaderPageStripMetrics.captionHeight

    var body: some View {
        let decode = CGSize(width: size.width * displayScale, height: size.height * displayScale)
        return Button {
            session.jump(toPage: page)
        } label: {
            VStack(spacing: Space.xs) {
                ScrubberThumbnail(session: session, page: page, pipeline: pipeline, targetSize: decode)
                    .frame(width: size.width, height: size.height)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: Radius.small)
                                .strokeBorder(AppColor.progress, lineWidth: 3) // where you are in the book: orange
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if bookmarked {
                            Image(panelName: "bookmark.fill")
                                .font(AppFont.ui(.caption))
                                .foregroundStyle(Color.accentColor)
                                .padding(Space.xs)
                                .accessibilityHidden(true)
                        }
                    }
                    // Ink on a shown layer: the bookmark's size and inset,
                    // in the opposite corner.
                    .overlay(alignment: .topLeading) {
                        if annotated {
                            Image(panelName: "pencil")
                                .font(AppFont.ui(.caption, weight: .bold))
                                .foregroundStyle(Color.accentColor)
                                .padding(Space.xs)
                                .accessibilityHidden(true)
                        }
                    }
                // "· Now" has no room at the accessibility text sizes; the
                // frame around the page marks it.
                Text(isCurrent && !textSize.stacksRows ? "\(page + 1) · Now" : "\(page + 1)")
                    .font(AppFont.ui(.caption))
                    .monospacedDigit()
                    .lineLimit(1) // full-text: fixed label
                    .fixedSize()
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .frame(height: captionHeight)
                    // "12 · Now" is wider than a narrow page: let it run
                    // past the thumbnail's edges without widening the cell.
                    .frame(width: size.width)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bookmarked ? "Page \(page + 1), bookmarked" : "Page \(page + 1)")
        .accessibilityValue(annotated ? "Annotated" : "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("reader.scrubber.page.\(page)")
    }

    nonisolated static func == (a: Self, b: Self) -> Bool {
        a.session === b.session && a.page == b.page && a.size == b.size && a.isCurrent == b.isCurrent
            && a.bookmarked == b.bookmarked && a.annotated == b.annotated
    }
}

enum ReaderPageStripMetrics {
    /// One line of caption under a thumbnail, at the default text size.
    static let captionHeight: CGFloat = 16

    /// Picture height: iPhone upright 150, iPad 190, sideways iPhone 96.
    static func thumbnailHeight(compactWidth: Bool, compactHeight: Bool) -> CGFloat {
        if compactHeight { return 96 }
        return compactWidth ? 150 : 190
    }
}

/// Pages on iPhone and iPad: a glass panel that slides up above the page
/// bar, as tall as its strip of thumbnails, so the page stays in view above
/// it. The Pages button on the bar closes it again, so does dragging its
/// top edge down, and so does a tap anywhere outside it (`TapOutsideToClose`
/// in ReaderTouchChrome; John, 2026-11-30).
struct ReaderPagePanel: View {
    let session: ReaderSession
    @State private var drag: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            Capsule()
                .fill(.secondary)
                .frame(width: 36, height: 5)
                .padding(.top, Space.s)
                .padding(.bottom, Space.xs)
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
                .gesture(dismissDrag)
                .accessibilityHidden(true)
            if session.showsTextSearch {
                ReaderTextSearchPanel(session: session,
                                      onHeaderDrag: { drag = max(0, $0) },
                                      onHeaderDragEnd: { end($0, predicted: $1) })
            } else {
                ReaderPageStrip(session: session,
                               onHeaderDrag: { drag = max(0, $0) },
                               onHeaderDragEnd: { end($0, predicted: $1) })
            }
        }
        // A dark plate under the thumbnails and their numbers, inside the
        // glass, so they read over a white page as well as a black one
        // (critique batch 2: the strip floated on clear glass).
        .readerPlate(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
        .modifier(ReaderBarSideInset())
        .offset(y: drag)
        .accessibilityAction(.escape) { close() }
        // Contain, so the strip keeps its own "reader.scrubber" id and the
        // panel id lands on one element only.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.pagesPanel")
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { drag = max(0, $0.translation.height) }
            .onEnded { end($0.translation.height, predicted: $0.predictedEndTranslation.height) }
    }

    private func end(_ distance: CGFloat, predicted: CGFloat) {
        if distance > 80 || predicted > 220 {
            close()
        } else {
            withAnimation(.spring(duration: 0.25, bounce: 0)) { drag = 0 }
        }
    }

    private func close() {
        session.isMenuPresented = false
    }
}

/// Search in the PDF (`ReaderTextSearchPane`) in the Pages panel, opened
/// from the strip's magnifier: the same panel as the book reader's search
/// (`BookPanelHeader`, the same heights). Picking a place opens its page
/// and closes the panel; the Pages button brings the strip back.
private struct ReaderTextSearchPanel: View {
    let session: ReaderSession
    var onHeaderDrag: (CGFloat) -> Void
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        VStack(spacing: 0) {
            BookPanelHeader(title: "Search", detail: session.chapter.title, detailIdentifier: "reader.search.label",
                            onDrag: onHeaderDrag, onDragEnd: onHeaderDragEnd) { EmptyView() }
            ReaderTextSearchPane(session: session)
                .frame(maxHeight: verticalSizeClass == .compact ? 160 : 340)
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.s)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.search")
    }
}
