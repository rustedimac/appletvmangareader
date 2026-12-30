import SwiftUI
import MangaCore

/// The book reader's bottom bar on iPhone and iPad: the same bar as the
/// image readers' (`ReaderPageBar`), with Chapters where they have Pages
/// and Read Aloud next to it, then the position slider, how far through the
/// book you are, and Reader Options at the right end.
///
/// - **Chapters** slides a panel up above the bar: the book's Contents
///   with the current chapter in the middle, and Previous / Next Chapter.
/// - **Images** (in the Chapters panel's header) slides up a strip of the
///   book's illustrations, like the Pages strip; a tap opens the page a
///   picture is on (John, 2026-12-15).
/// - **Read Aloud** (Play) reads the book from the page in view and
///   becomes Pause while it reads (`BookReadAloud`).
/// - The **slider** runs over the whole book (`BookScrubber`). While a
///   finger is on it a label shows the chapter and percent it would open;
///   the book jumps on release.
/// - A book with print page numbers shows its page ("p. 123") in place of
///   the percent; a tap on it is Go to Page.
///
/// The bar is clear while the book loads and on the start and end cards,
/// as the image readers' page bar is (not on the Mac's cards).
struct BookPageBar: View {
    let session: BookReaderSession
    /// Reader Options, at the bar's right end (from `ReaderTouchChrome`).
    var options: AnyView? = nil
    @Environment(\.readerBarIsSmall) private var isSmall
    @Environment(\.readerBarsAreRows) private var isDocked
    @Environment(\.readerIsInWindow) private var isInWindow
    #if targetEnvironment(macCatalyst)
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif
    /// The slider's value while a finger is on it; the book jumps on release.
    @State private var dragging: Double?
    @State private var typedPage = ""

    /// Slider steps: a tenth of a percent of the book.
    static let steps: Double = 1000

    static func shows(_ session: BookReaderSession) -> Bool {
        session.loadState == .loaded && (session.edge == nil || Platform.isMac) && session.sectionCount > 0
    }

    var body: some View {
        let position = dragging.map { $0 / Self.steps } ?? session.bookPosition
        // Options at the outer edge on the left half of an open iPhone too.
        let mirrored = FoldLine.controlsHalf == .leading
        let end = options == nil ? ReaderBarMetrics.textTrailing : ReaderBarMetrics.groupedEndInset
        MirroredRow(isMirrored: mirrored) {
            // Chapters and Read Aloud touch, grouped narrow (`groupedWidth`),
            // where the image readers have Play and Pages.
            if isSmall {
                ReaderSpaceButton()
            } else {
                MirroredRow(isMirrored: mirrored) {
                    if !isInWindow { panelButton(.chapters, symbol: "list.bullet", label: "Chapters", id: "book.bar.chapters") }
                    readAloudButton
                    wordByWordButton
                }
                .font(AppFont.ui(.body, weight: .semibold))
                .dynamicTypeSize(...ReaderBarMetrics.largestGlyphSize)
                .accessibilityShowsLargeContentViewer()
            }
            if isDocked, isSmall { Spacer(minLength: 0) } else {
            ReaderPageSlider(value: Binding(get: { dragging ?? (session.bookPosition * Self.steps).rounded() },
                                            set: { dragging = $0 }),
                             maximum: Self.steps) { editing in
                if !editing, let value = dragging {
                    Task {
                        await session.jump(toPosition: value / Self.steps)
                        dragging = nil
                    }
                }
            }
            // Fills from the right in a right-to-left book.
            .environment(\.layoutDirection, session.readingDirection == .rightToLeft ? .rightToLeft : .leftToRight)
            .accessibilityIdentifier("book.bar.slider")
            .accessibilityValue("\(BookScrubber.percent(position)) percent")
            }
            turnButton(.left)
            counter(percent: BookScrubber.percent(position))
                .padding(mirrored ? .trailing : .leading, isDocked ? 0 : Space.xs)
            turnButton(.right)
            if let options {
                options
            }
        }
        .readerBarSurface(leading: mirrored ? end : ReaderBarMetrics.groupedEndInset,
                          trailing: mirrored ? ReaderBarMetrics.groupedEndInset : end)
        .modifier(SmallBarProgress(fraction: position, isMirrored: session.readingDirection == .rightToLeft))
        // While the slider moves, the place it would open.
        .overlay(alignment: .top) {
            if let dragging {
                BookSliderLabel(title: session.chapterTitle(atPosition: dragging / Self.steps),
                                percent: BookScrubber.percent(dragging / Self.steps))
                    // A fixed height and offset, as the image readers' page
                    // thumbnail: an alignment guide here left the label
                    // behind the bar's glass.
                    .offset(y: -(BookSliderLabel.height + Space.m))
                    .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: dragging == nil)
        .opacity(Self.shows(session) ? 1 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.bar")
    }

    private func turnButton(_ side: ScreenDirection) -> some View {
        let isNext = (side == .right) == (session.readingDirection != .rightToLeft)
        return DockedTurnButton(symbol: side == .left ? "chevron.left" : "chevron.right", // row-ok: turns the page, not a list row
                                label: isNext ? "Next Page" : "Previous Page") { Task { await session.turn(toward: side) } }
    }

    /// The percent, or the print page with Go to Page behind it.
    @ViewBuilder
    private func counter(percent: Int) -> some View {
        let pages = session.manifest?.details.pageList ?? []
        if let first = pages.first, let last = pages.last {
            Button {
                session.asksPrintPage = true
            } label: {
                BookBarCounter(text: session.printPage.map { "p. \($0)" } ?? "\(percent)%",
                               widest: "p. " + (pages.map(\.label).max { $0.count < $1.count } ?? ""))
                    .frame(minWidth: Size.minTarget, minHeight: Size.minTarget)
                    .contentShape(Rectangle())
            }
            .accessibilityHint("Go to Page")
            .accessibilityIdentifier("book.bar.page")
            .alert("Go to Page", isPresented: Binding(get: { session.asksPrintPage }, set: { session.asksPrintPage = $0 })) {
                TextField("Page", text: $typedPage)
                    .font(SettingsFieldFont.text)
                    // Front matter has pages like "xiv".
                    .keyboardType(.numbersAndPunctuation)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                Button("Cancel", role: .cancel) {}
                Button("Go") { if !typedPage.isEmpty { Task { await session.goToPrintPage(typedPage) } } }
                    .keyboardShortcut(.defaultAction)
            } message: {
                Text("The printed book's pages, \(first.label) to \(last.label).")
            }
            .onChange(of: session.asksPrintPage) { _, asks in if asks { typedPage = "" } }
        } else {
            BookBarCounter(text: "\(percent)%", widest: "")
                .accessibilityIdentifier("book.bar.percent")
        }
    }

    private var readAloud: BookReadAloud { .shared }

    /// Read Aloud from the page in view; Pause while it reads this book
    /// (docs/READ_ALOUD.md).
    private var readAloudButton: some View {
        let playing = readAloud.isPlaying(chapter: session.chapter, series: session.series.ref)
        return Button {
            if playing { readAloud.pause() } else { readAloud.play(from: session) }
        } label: {
            Image(panelName: playing ? "pause.fill" : "play.fill")
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .accessibilityLabel(playing ? "Pause Read Aloud" : "Read Aloud")
        .accessibilityValue(playing && readAloud.isLoading ? "Loading" : "")
        .accessibilityIdentifier("book.bar.readAloud")
    }

    /// Word by Word from the page in view (docs/WORD_BY_WORD.md).
    private var wordByWordButton: some View {
        Button {
            session.panel = nil
            #if targetEnvironment(macCatalyst)
            window?.pick(.oneWord)
            #else
            BookWordByWord.open(over: session)
            #endif
        } label: {
            Image(panelName: "text.word.spacing")
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .accessibilityLabel(Platform.isMac ? "One Word" : "Word by Word")
        .accessibilityIdentifier("book.bar.wordByWord")
    }

    /// Tapping a panel's button again slides it back down, as Pages does.
    private func panelButton(_ panel: BookReaderSession.Panel, symbol: String, label: String, id: String) -> some View {
        let open = session.panel == panel
        return Button {
            session.panel = open ? nil : panel
        } label: {
            Image(panelName: symbol)
                .frame(width: ReaderBarMetrics.groupedWidth, height: Size.minTarget)
                .contentShape(Rectangle())
                .hoverFill(Circle())
        }
        .accessibilityLabel(label)
        .accessibilityAddTraits(open ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// "35%" or "p. 123" at the end of the book bar, as wide as "100%" and
/// the book's longest page number, so the slider doesn't move.
private struct BookBarCounter: View {
    let text: String
    let widest: String

    var body: some View {
        // Between the Mac's arrows in the middle.
        ZStack(alignment: Platform.isMac ? .center : .trailing) {
            Text(verbatim: "100%").hidden()
            Text(verbatim: widest).hidden()
            // VoiceOver says "35%" as "35 percent" by itself; a longer
            // label of our own made the audit call the text clipped.
            Text(verbatim: text)
        }
        .font(AppFont.numbers(.footnote))
        .lineLimit(1) // full-text: fixed label
        .fixedSize()
        // Large text sizes would squeeze the slider to nothing.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }
}

/// Above the slider while it moves: the chapter and percent under the thumb.
private struct BookSliderLabel: View {
    /// Two lines: the chapter and the percent.
    static let height: CGFloat = 56
    let title: String?
    let percent: Int

    var body: some View {
        VStack(spacing: Space.xxs) {
            if let title, !title.isEmpty {
                Text(title).font(AppFont.ui(.subheadline, weight: .semibold)).lineLimit(1) // full-text: shown while dragging; the Contents list has the whole title (long-press menu)
            }
            Text(verbatim: "\(percent)%").font(AppFont.numbers(.caption))
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(maxWidth: 320)
        .frame(height: Self.height)
        // The height is fixed; the largest text sizes would clip.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .infoPlate(in: RoundedRectangle(cornerRadius: Radius.group, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("book.bar.sliderLabel")
    }
}

// MARK: Panels

/// The glass panel that slides up above the book bar, like the image
/// readers' Pages panel (`ReaderPagePanel`): its button on the bar closes
/// it again, so does dragging its top edge down, and so does a tap
/// anywhere outside it.
struct BookBarPanel: View {
    let session: BookReaderSession
    let panel: BookReaderSession.Panel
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
            switch panel {
            case .chapters:
                BookChaptersList(session: session, onHeaderDrag: { drag = max(0, $0) },
                                 onHeaderDragEnd: { end($0, predicted: $1) })
            case .images:
                BookImageStrip(session: session, onHeaderDrag: { drag = max(0, $0) },
                               onHeaderDragEnd: { end($0, predicted: $1) })
            case .search:
                BookSearchPanel(session: session, onHeaderDrag: { drag = max(0, $0) },
                                onHeaderDragEnd: { end($0, predicted: $1) })
            case .marks:
                BookMarksList(session: session, onHeaderDrag: { drag = max(0, $0) },
                              onHeaderDragEnd: { end($0, predicted: $1) })
            }
        }
        .glassChrome(in: RoundedRectangle(cornerRadius: Radius.panel, style: .continuous))
        .modifier(ReaderBarSideInset())
        .offset(y: drag)
        .accessibilityAction(.escape) { session.panel = nil }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.\(panel)Panel")
    }

    private var dismissDrag: some Gesture {
        DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { drag = max(0, $0.translation.height) }
            .onEnded { end($0.translation.height, predicted: $0.predictedEndTranslation.height) }
    }

    private func end(_ distance: CGFloat, predicted: CGFloat) {
        if distance > 80 || predicted > 220 {
            session.panel = nil
        } else {
            withAnimation(.spring(duration: 0.25, bounce: 0)) { drag = 0 }
        }
    }
}

/// A panel's header: title over a detail line on the left, controls on the
/// right; dragging it moves the panel (its grab area). The image readers'
/// search panel (`ReaderTextSearchPanel`) uses it too.
struct BookPanelHeader<Trailing: View>: View {
    let title: String
    let detail: String
    let detailIdentifier: String
    var onDrag: (CGFloat) -> Void
    var onDragEnd: (CGFloat, CGFloat) -> Void
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        ValueRowStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                // Shrinks before it breaks, on a narrow iPhone or in large text.
                Text(title).font(AppFont.ui(.headline))
                    .lineLimit(1) // full-text: fixed label
                    .minimumScaleFactor(0.8)
                Text(detail)
                    .font(AppFont.ui(.caption))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: long-press menu
                    .accessibilityIdentifier(detailIdentifier)
            }
            Spacer(minLength: 0)
            // The buttons touch: gaps between Chapters' five left its title
            // too little room on iPhone.
            // Their icons stop growing where they fill the 44 pt target.
            HStack(spacing: 0) { trailing() }
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.xs)
        .padding(.bottom, Space.s)
        .contentShape(Rectangle())
        .fullTextMenu(title, detail)
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .onChanged { onDrag($0.translation.height) }
            .onEnded { onDragEnd($0.translation.height, $0.predictedEndTranslation.height) })
    }
}

/// Chapters: the book's Contents (its sections when it has none), opened
/// with the current chapter in the middle. A tap opens a chapter and
/// closes the panel; Previous / Next Chapter keep it open, so several
/// chapters can be stepped through.
private struct BookChaptersList: View {
    let session: BookReaderSession
    var onHeaderDrag: (CGFloat) -> Void
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    /// Rows in view: fewer on a sideways iPhone, where the panel sits
    /// between the two bars.
    private var maxHeight: CGFloat { verticalSizeClass == .compact ? 132 : 308 }

    var body: some View {
        let stops = session.chapterStops
        let current = session.currentChapterStop?.index ?? stops.first?.index
        VStack(spacing: 0) {
            BookPanelHeader(title: "Chapters", detail: detail(stops), detailIdentifier: "book.chapters.label",
                            onDrag: onHeaderDrag, onDragEnd: onHeaderDragEnd) {
                Button { session.panel = .search } label: {
                    Image(panelName: "magnifyingglass")
                        .font(AppFont.ui(.body, weight: .semibold))
                        .frame(width: Size.minTarget, height: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Search in Book")
                .accessibilityIdentifier("book.chapters.search")
                Button { session.panel = .images } label: {
                    Image(panelName: "photo.on.rectangle")
                        .font(AppFont.ui(.body, weight: .semibold))
                        .frame(width: Size.minTarget, height: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Images")
                .accessibilityIdentifier("book.chapters.images")
                Button { session.panel = .marks } label: {
                    Image(panelName: "bookmark")
                        .font(AppFont.ui(.body, weight: .semibold))
                        .frame(width: Size.minTarget, height: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Bookmarks and Highlights")
                .accessibilityIdentifier("book.chapters.marks")
                if session.hasChapterNav {
                    arrow(forward: false)
                    arrow(forward: true)
                }
            }
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(session.manifest?.landmarkEntries ?? []) { entry in
                            row(entry, id: entry.title)
                        }
                        ForEach(stops, id: \.index) { stop in
                            row(stop.entry, level: stop.level, isCurrent: stop.index == current, id: "\(stop.index)")
                                .id(stop.index)
                        }
                    }
                    .padding(.horizontal, Space.l)
                }
                .frame(maxHeight: maxHeight)
                .fixedSize(horizontal: false, vertical: true)
                .onAppear { if let current { proxy.scrollTo(current, anchor: .center) } }
                .onChange(of: current) { _, now in
                    if let now { withMotion(.easeOut(duration: 0.2)) { proxy.scrollTo(now, anchor: .center) } }
                }
            }
            .padding(.bottom, Space.s)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.chapters")
    }

    private func detail(_ stops: [BookChapterStop]) -> String {
        if let place = BookChapterNav.position(in: stops, at: session.cursor), place.number > 0 {
            return "\(place.number) of \(place.count)"
        }
        return stops.count == 1 ? "1 chapter" : "\(stops.count.formatted()) chapters"
    }

    private func row(_ entry: BookTOCEntry, level: Int = 0, isCurrent: Bool = false, id: String) -> some View {
        Button {
            Task {
                await session.jump(to: entry)
                session.panel = nil
            }
        } label: {
            HStack(spacing: Space.s) {
                Text(entry.title)
                    .font(AppFont.ui(.body, weight: isCurrent ? .semibold : .regular))
                    .rowLines()
                    .multilineTextAlignment(.leading)
                Spacer(minLength: Space.s)
                if isCurrent {
                    Text("Now")
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                }
            }
            .padding(.leading, CGFloat(level) * Space.m)
            .frame(minHeight: Size.minTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(isCurrent ? AnyShapeStyle(.tint) : AnyShapeStyle(.primary))
        .accessibilityLabel(entry.title)
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("book.toc.\(id)")
        .fullTextMenu(entry.title)
    }

    private func arrow(forward: Bool) -> some View {
        let target = session.chapterStop(forward: forward)
        return Button {
            Task { await session.goToChapter(forward: forward) }
        } label: {
            Image(panelName: forward ? "forward.end.fill" : "backward.end.fill")
                .font(AppFont.ui(.body, weight: .semibold))
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .disabled(target == nil)
        .accessibilityLabel(forward ? "Next Chapter" : "Previous Chapter")
        .accessibilityValue(target?.entry.title ?? "")
        .accessibilityIdentifier(forward ? "book.chapter.next" : "book.chapter.previous")
    }
}

/// Search in the book (`BookSearchPane`) above the bar; picking a place
/// opens its page and closes the panel.
private struct BookSearchPanel: View {
    let session: BookReaderSession
    var onHeaderDrag: (CGFloat) -> Void
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    var body: some View {
        VStack(spacing: 0) {
            BookPanelHeader(title: "Search", detail: session.chapter.title, detailIdentifier: "book.search.label",
                            onDrag: onHeaderDrag, onDragEnd: onHeaderDragEnd) { EmptyView() }
            BookSearchPane(session: session) { session.panel = nil }
                .frame(maxHeight: verticalSizeClass == .compact ? 160 : 340)
                .padding(.horizontal, Space.l)
                .padding(.bottom, Space.s)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.search")
    }
}

/// Images: the book's illustrations in reading order, one scrolling row
/// like the Pages strip, with the same thumbnail heights. Ornaments (scene
/// breaks, drop caps) are left out. The strip fills in as the book's
/// sections are read; a tap opens the page the picture is on.
private struct BookImageStrip: View {
    let session: BookReaderSession
    var onHeaderDrag: (CGFloat) -> Void
    var onHeaderDragEnd: (CGFloat, CGFloat) -> Void
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    /// The caption's line grows with the text size, so numbers stay whole.
    @ScaledMetric(relativeTo: .caption) private var captionHeight = ReaderPageStripMetrics.captionHeight

    private var thumbnailHeight: CGFloat {
        ReaderPageStripMetrics.thumbnailHeight(compactWidth: sizeClass == .compact,
                                               compactHeight: verticalSizeClass == .compact)
    }

    var body: some View {
        let images = session.galleryImages
        VStack(spacing: 0) {
            BookPanelHeader(title: "Images", detail: detail(images.count), detailIdentifier: "book.images.label",
                            onDrag: onHeaderDrag, onDragEnd: onHeaderDragEnd) {
                if session.galleryState == .loading {
                    ProgressView().accessibilityIdentifier("book.images.loading")
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: Space.s) {
                    ForEach(Array(images.enumerated()), id: \.element.id) { number, image in
                        BookImageCell(session: session, image: image, number: number + 1, height: thumbnailHeight)
                    }
                }
                .padding(.horizontal, Space.l)
            }
            .frame(height: thumbnailHeight + captionHeight + Space.xs)
            .overlay {
                if images.isEmpty, session.galleryState == .loaded {
                    Text("This book has no pictures.")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("book.images.empty")
                }
            }
            .padding(.bottom, Space.l)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("book.images")
    }

    private func detail(_ count: Int) -> String {
        if count == 0 { return session.galleryState == .loaded ? "None" : "Looking through the book…" }
        return count == 1 ? "1 picture" : "\(count) pictures"
    }
}

/// One picture of the strip, and of the Mac's Contents, where all have one `size`.
struct BookImageCell: View {
    let session: BookReaderSession
    let image: BookImageRef
    let number: Int
    var size: CGSize?
    var height: CGFloat = 0
    @Environment(\.displayScale) private var displayScale
    @Environment(\.dynamicTypeSize) private var textSize
    /// The caption's line grows with the text size, so numbers stay whole.
    @ScaledMetric(relativeTo: .caption) private var captionHeight = ReaderPageStripMetrics.captionHeight

    var body: some View {
        let isCurrent = session.isOnCurrentPage(image)
        return Button {
            Task {
                await session.jump(to: image)
                session.panel = nil
            }
        } label: {
            VStack(spacing: Space.xs) {
                BookImageThumbnail(session: session, image: image, height: size?.height ?? height,
                                   scale: displayScale, fixedWidth: size?.width)
                    .clipShape(RoundedRectangle(cornerRadius: Radius.small))
                    .overlay {
                        if isCurrent {
                            RoundedRectangle(cornerRadius: Radius.small)
                                .strokeBorder(Color.accentColor, lineWidth: 3)
                        }
                    }
                Text(isCurrent && !textSize.stacksRows ? "\(number) · Now" : "\(number)")
                    .font(AppFont.ui(.caption))
                    .monospacedDigit()
                    .lineLimit(1) // full-text: fixed label
                    .fixedSize()
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .frame(height: captionHeight)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(image.alt.map { "Picture \(number), \($0)" } ?? "Picture \(number)")
        .accessibilityHint("Opens its page")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("book.images.picture.\(number)")
    }
}

/// One gallery thumbnail: `height` tall and as wide as the picture's shape
/// asks (between half and twice the height), a page-shaped placeholder
/// until it loads.
private struct BookImageThumbnail: View {
    let session: BookReaderSession
    let image: BookImageRef
    let height: CGFloat
    let scale: CGFloat
    var fixedWidth: CGFloat?
    @State private var loaded: UIImage?

    private var width: CGFloat {
        if let fixedWidth { return fixedWidth }
        guard let size = loaded?.size, size.height > 0 else { return (height * 0.7).rounded() }
        return min(height * 2, max(height * 0.5, (height * size.width / size.height).rounded()))
    }

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            if let loaded {
                Image(uiImage: loaded)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                ProgressView()
            }
        }
        .frame(width: width, height: height)
        .task(id: image.id) {
            loaded = await session.galleryThumbnail(image, targetSize: CGSize(width: height * 2 * scale,
                                                                              height: height * scale))
        }
    }
}
