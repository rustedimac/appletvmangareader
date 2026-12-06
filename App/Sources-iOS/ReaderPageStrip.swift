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

    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The chapter's ink (nil outside the page reader).
    @Environment(ReaderAnnotations.self) private var annotations: ReaderAnnotations?
    @State private var bookmarkedOnly = false
    /// The thumbnail centered in the strip. Set to the current page when
    /// the panel opens, so the strip lays out already centered on it.
    @State private var position: Int?
    /// Dragging the header (the panel's grab area): the distance so far,
    /// then the end with its predicted distance.
    var onHeaderDrag: (CGFloat) -> Void = { _ in }
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void = { _, _ in }

    init(session: ReaderSession,
         onHeaderDrag: @escaping (CGFloat) -> Void = { _ in },
         onHeaderDragEnd: @escaping (CGFloat, CGFloat) -> Void = { _, _ in }) {
        self.session = session
        self.onHeaderDrag = onHeaderDrag
        self.onHeaderDragEnd = onHeaderDragEnd
        // Centered on the current page from the first layout: the panel's
        // glass fades in from how the strip first drew, so a scroll on
        // appear showed the wrong pages until the slide-in ended (2026-12-05).
        _position = State(initialValue: min(max(0, session.currentPage), max(0, session.pageCount - 1)))
    }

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
                        ForEach(pages, id: \.self) { page in
                            cell(page, bookmarked: bookmarked.contains(page), annotated: annotated.contains(page)).id(page)
                        }
                    }
                    .scrollTargetLayout()
                    // Thumbnails line up with the header's text at rest and
                    // scroll out to the panel's edge. Padding, not content
                    // margins: centering the first or last page with
                    // `scrollPosition` ignored the margins and left it on
                    // the glass edge.
                    .padding(.horizontal, Space.l)
                }
                .scrollPosition(id: $position, anchor: .center)
                .frame(height: thumbnailHeight + ReaderPageStripMetrics.captionHeight + Space.xs)
                .overlay {
                    if pages.isEmpty {
                        Text("No bookmarked pages in this chapter.")
                            .font(.callout)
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

    /// The strip is lazy, and the panel is still sliding in when it
    /// appears: a page far down the chapter may not exist on the first
    /// pass (and on a CI iPhone a right-to-left strip stayed at its start),
    /// so set the position and scroll again once it has been laid out.
    /// With no animation: the panel's slide-in is animated, and a jump
    /// inside that transaction slid the strip from the wrong pages.
    private func center(on page: Int, proxy: ScrollViewProxy) {
        let jump = {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) { proxy.scrollTo(page, anchor: .center) }
        }
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { position = page }
        jump()
        for delay in [0.05, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { jump() }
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
                            Image(systemName: "list.bullet").imageScale(.small)
                            Text(session.currentOutlineStop?.title ?? "Contents").lineLimit(1)
                        }
                        .font(.headline)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Contents")
                    .accessibilityValue(session.currentOutlineStop?.title ?? "")
                    .accessibilityIdentifier("reader.scrubber.contents")
                } else {
                    Text("Pages").font(.headline)
                }
                Text(PageScrubber.label(page: current, pageCount: session.pageCount))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("reader.scrubber.label")
            }
            Spacer(minLength: Space.s)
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
                          systemImage: bookmarkedOnly ? "bookmark.fill" : "bookmark")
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
        .gesture(DragGesture(minimumDistance: 6)
            .onChanged { onHeaderDrag($0.translation.height) }
            .onEnded { onHeaderDragEnd($0.translation.height, $0.predictedEndTranslation.height) })
    }

    /// Previous / Next Chapter of a PDF's outline.
    private func outlineButton(forward: Bool) -> some View {
        let target = session.outlineStop(forward: forward)
        return Button {
            session.goToOutline(forward: forward)
        } label: {
            Image(systemName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(.body.weight(.semibold))
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .disabled(target == nil)
        .accessibilityLabel(forward ? "Next Chapter" : "Previous Chapter")
        .accessibilityValue(target?.title ?? "")
        .accessibilityIdentifier(forward ? "reader.scrubber.nextChapter" : "reader.scrubber.previousChapter")
    }

    private func cell(_ page: Int, bookmarked: Bool, annotated: Bool) -> some View {
        let isCurrent = session.visiblePages.contains(page)
        let width = CGFloat(PageScrubber.thumbnailWidth(height: Double(thumbnailHeight), size: session.size(ofPage: page)))
        let decode = CGSize(width: width * displayScale, height: thumbnailHeight * displayScale)
        return Button {
            session.jump(toPage: page)
        } label: {
            VStack(spacing: Space.xs) {
                ScrubberThumbnail(session: session, page: page, pipeline: pipeline, targetSize: decode)
                    .frame(width: width, height: thumbnailHeight)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: Radius.small)
                                .strokeBorder(Color.accentColor, lineWidth: 3)
                        }
                    }
                    .overlay(alignment: .topTrailing) {
                        if bookmarked {
                            Image(systemName: "bookmark.fill")
                                .font(.caption)
                                .foregroundStyle(Color.accentColor)
                                .padding(Space.xs)
                                .accessibilityHidden(true)
                        }
                    }
                    // Ink on a shown layer: the bookmark's size and inset,
                    // in the opposite corner.
                    .overlay(alignment: .topLeading) {
                        if annotated {
                            Image(systemName: "pencil")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(Color.accentColor)
                                .padding(Space.xs)
                                .accessibilityHidden(true)
                        }
                    }
                Text(isCurrent ? "\(page + 1) · Now" : "\(page + 1)")
                    .font(.caption)
                    .monospacedDigit()
                    .lineLimit(1)
                    .fixedSize()
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .frame(height: ReaderPageStripMetrics.captionHeight)
                    // "12 · Now" is wider than a narrow page: let it run
                    // past the thumbnail's edges without widening the cell.
                    .frame(width: width)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bookmarked ? "Page \(page + 1), bookmarked" : "Page \(page + 1)")
        .accessibilityValue(annotated ? "Annotated" : "")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("reader.scrubber.page.\(page)")
    }
}

enum ReaderPageStripMetrics {
    /// One line of caption under a thumbnail.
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
            ReaderPageStrip(session: session,
                           onHeaderDrag: { drag = max(0, $0) },
                           onHeaderDragEnd: { end($0, predicted: $1) })
        }
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .modifier(ReaderBarSideInset())
        .offset(y: drag)
        .accessibilityAction(.escape) { close() }
        // Contain, so the strip keeps its own "reader.scrubber" id and the
        // panel id lands on one element only.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.pagesPanel")
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 6)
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
