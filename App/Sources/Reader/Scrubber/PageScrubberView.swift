import SwiftUI
import MangaCore

/// The page scrubber: a strip of page thumbnails along the bottom of the
/// screen with a progress bar, over the page. Opened with Pages in the
/// reader menu, in both the paged and the vertical reader.
///
/// Siri Remote: left/right moves one page (in reading direction, so for
/// right-to-left manga page 1 is on the right and pressing left moves
/// forward), up jumps 10 pages back and down 10 pages forward, click opens
/// the page, Menu or a Play/Pause press closes the scrubber (Menu goes back
/// to the reader options when it was opened from them). Held (John,
/// 2026-12-08; MangaCore `ScrubberHold`): up or down keeps jumping 10
/// pages, faster after 3 seconds; left or right moves page by page and
/// after 3 seconds skips 10 pages at a time. Moves play the system's own
/// focus sound; the app adds no sounds of its own (John, 2026-12-13).
///
/// Thumbnails come from the same image pipeline as the pages, decoded
/// small, and only for the part of the strip that's on screen.
struct PageScrubberView: View {
    let session: ReaderSession

    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @FocusState private var focusedPage: Int?
    /// The page the progress bar and label follow (the focused one).
    @State private var shownPage: Int = 0
    /// Where a 10-page hop is going, until its focus has settled there.
    @State private var hopTarget: Int?

    static let thumbnailHeight: CGFloat = 240

    private var direction: ReadingDirection { session.settings.direction }
    private var pageCount: Int { session.pageCount }

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)
            panel
                .frame(maxWidth: .infinity)
                .glassChromePanel()
        }
        .ignoresSafeArea()
        .tvFocusSection()
        .onRemoteExit { session.back() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.scrubber")
    }

    #if os(tvOS)
    /// Holding an arrow (`ScrubberHold`): up and down repeat their 10-page
    /// jumps from half a second; left and right skip 10 pages once held for
    /// 3 seconds (until then the focus engine moves page by page).
    private func holdCatcher(proxy: ScrollViewProxy) -> some View {
        RemoteHoldCatcher(arrows: [.up, .down, .left, .right],
                          holdDelay: { $0 == .up || $0 == .down ? ScrubberHold.holdDelay : ScrubberHold.skipAfter },
                          isEnabled: { focusedPage != nil || hopTarget != nil },
                          onStep: { arrow, held in
                              let vertical = arrow == .up || arrow == .down
                              let step = ScrubberHold.step(vertical: vertical, held: held)
                              return hop(arrow, pages: step.pages, proxy: proxy) ? step.interval : nil
                          })
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
    }
    #endif

    private var panel: some View {
        ScrollViewReader { proxy in
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .firstTextBaseline, spacing: Space.l) {
                    Text(PageScrubber.label(page: shownPage, pageCount: pageCount))
                        .font(AppFont.ui(.headline))
                        .monospacedDigit()
                        .accessibilityIdentifier("reader.scrubber.label")
                    Text(session.chapter.title)
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: the reader menu header shows the chapter whole
                    Spacer(minLength: Space.l)
                    // A remote hint; touch screens drag the strip instead.
                    if Platform.isTV {
                        Text("Up or down: 10 pages")
                            .font(TextStyle.detail)
                            .foregroundStyle(.secondary)
                    }
                }
                ScrubberProgressBar(progress: PageScrubber.progress(page: shownPage, pageCount: pageCount),
                                    rightToLeft: direction == .rightToLeft)
                    .accessibilityElement()
                    .accessibilityLabel("Chapter progress")
                    .accessibilityValue(PageScrubber.label(page: shownPage, pageCount: pageCount))
                    .accessibilityIdentifier("reader.scrubber.progress")
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: Space.l) {
                        ForEach(PageScrubber.screenOrder(pageCount: pageCount, direction: direction), id: \.self) { page in
                            thumbnail(page, proxy: proxy)
                                .id(page)
                        }
                    }
                    // Room for the focused thumbnail to lift.
                    .padding(.vertical, Space.m)
                    .padding(.horizontal, Layout.safeSide)
                }
                .scrollClipDisabled()
                #if os(tvOS)
                // A horizontal ScrollView takes all the height it's offered,
                // which stretched the TV panel to full screen; keep it to
                // its thumbnails so the panel sits at the bottom over the
                // page. (iPhone/iPad keep the full-height grid: the reader's
                // bottom bar stays on screen and would cover the thumbnails.)
                .fixedSize(horizontal: false, vertical: true)
                #endif
                .padding(.horizontal, -Layout.safeSide)
            }
            .padding(.top, Space.l)
            .padding(.bottom, Layout.safeBottom)
            .padding(.horizontal, Layout.safeSide)
            .onAppear {
                let current = min(max(0, session.currentPage), max(0, pageCount - 1))
                shownPage = current
                proxy.scrollTo(current, anchor: .center)
                focus(current, proxy: proxy)
            }
            .onChange(of: focusedPage) { _, page in
                // The hop scrolls the focused thumbnail away, and the focus
                // engine may pick another one on the way, even the target's
                // neighbour: until the hop settles only the target counts.
                guard let page, hopTarget == nil || page == hopTarget else { return }
                shownPage = page
            }
            #if os(tvOS)
            .background(holdCatcher(proxy: proxy))
            #endif
        }
    }

    private func thumbnail(_ page: Int, proxy: ScrollViewProxy) -> some View {
        let isCurrent = session.visiblePages.contains(page)
        let isReturn = !isCurrent && session.pageReturn.origin == page
        let width = PageScrubber.thumbnailWidth(height: Double(Self.thumbnailHeight), size: session.size(ofPage: page))
        return VStack(spacing: Space.xs) {
            Button {
                // Mid-hop, the page the label names, not the one still focused.
                session.jump(toPage: hopTarget ?? page)
            } label: {
                ScrubberThumbnail(session: session, page: page, pipeline: pipeline,
                                  targetSize: CGSize(width: width * displayScale,
                                                     height: Self.thumbnailHeight * displayScale))
                    .frame(width: width, height: Self.thumbnailHeight)
            }
            .posterButtonStyle()
            .focused($focusedPage, equals: page)
            .onRemoteMove { move($0, proxy: proxy) }
            .accessibilityLabel("Page \(page + 1)")
            .accessibilityAddTraits(isCurrent ? .isSelected : [])
            .accessibilityIdentifier("reader.scrubber.page.\(page)")
            // "Before": the page a jump left, where one click goes back to.
            Text(isCurrent ? "\(page + 1) · Now" : (isReturn ? "\(page + 1) · Before" : "\(page + 1)"))
                .textStyle(.caption)
                .monospacedDigit()
                .foregroundStyle(isCurrent || isReturn ? .primary : .secondary)
                .accessibilityIdentifier(isReturn ? "reader.scrubber.before" : "reader.scrubber.caption.\(page)")
        }
    }

    /// Up and down jump 10 pages. Left and right are the focus engine's,
    /// and end a hop that is still settling: the page follows focus again.
    private func move(_ direction: RemoteMoveDirection, proxy: ScrollViewProxy) {
        guard direction == .up || direction == .down else {
            hopTarget = nil
            if let focusedPage { shownPage = focusedPage }
            return
        }
        _ = hop(direction, pages: ScrubberHold.skipPages, proxy: proxy)
    }

    /// Moves focus `pages` that way: down is forward, up back, left and
    /// right as the strip runs on screen (right to left, left is forward).
    /// False when it can't go further.
    private func hop(_ direction: RemoteMoveDirection, pages: Int, proxy: ScrollViewProxy) -> Bool {
        // `shownPage` is ahead of focus while a hop's focus is on its way
        // (a far thumbnail is scrolled in first), so steps never stall.
        guard focusedPage != nil || hopTarget != nil else { return false }
        let from = shownPage
        let forward: Bool
        switch direction {
        case .down: forward = true
        case .up: forward = false
        case .left: forward = self.direction == .rightToLeft
        case .right: forward = self.direction != .rightToLeft
        @unknown default: return false
        }
        let target = ScrubberHold.target(from: from, by: pages, forward: forward, pageCount: pageCount)
        guard target != from else { return false }
        shownPage = target
        hopTarget = target
        withAnimation { proxy.scrollTo(target, anchor: .center) }
        focus(target, proxy: proxy)
        return true
    }

    /// The strip is lazy, so a thumbnail far away may not exist yet: scroll
    /// it in, then focus it on the next turns of the run loop (focus set in
    /// the same pass a view appears is dropped on tvOS). While an earlier
    /// hop still scrolls, a try can miss, so it keeps trying for 2 seconds;
    /// after that the page goes back to where focus is.
    private func focus(_ page: Int, proxy: ScrollViewProxy) {
        for delay in [0.05, 0.25, 0.6, 1, 1.5, 2] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                guard shownPage == page else { return }
                if focusedPage == page {
                    if delay >= 1, hopTarget == page { hopTarget = nil }
                    return
                }
                proxy.scrollTo(page, anchor: .center)
                focusedPage = page
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) {
            guard hopTarget == page else { return }
            hopTarget = nil
            if let focusedPage { shownPage = focusedPage }
        }
    }
}

/// A thin bar showing how far through the chapter the focused page is. For
/// right-to-left books it fills from the right, matching the thumbnails.
private struct ScrubberProgressBar: View {
    let progress: Double
    let rightToLeft: Bool

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: rightToLeft ? .trailing : .leading) {
                Capsule().fill(.secondary.opacity(0.35))
                Capsule().fill(.primary)
                    .frame(width: max(8, geo.size.width * progress))
            }
        }
        .frame(height: 8)
    }
}

/// One page thumbnail, loaded small from the shared pipeline.
struct ScrubberThumbnail: View {
    let session: ReaderSession
    let page: Int
    let pipeline: any ImageLoading
    let targetSize: CGSize

    @State private var image: LoadedImage?

    var body: some View {
        ZStack {
            Color.secondary.opacity(0.2)
            if let image {
                Image(uiImage: image.image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
            } else {
                Text("\(page + 1)")
                    .font(AppFont.ui(.title3))
                    .foregroundStyle(.secondary)
            }
        }
        .pictureAdjustments(session.shownPicture)
        .dimmedInDarkMode(session)
        .task(id: session.page(page)?.url) { await load() }
    }

    private func load() async {
        guard let url = session.page(page)?.url else { return }
        if let hit = pipeline.cachedImage(for: url, targetSize: targetSize, scaling: .fit) {
            image = hit
            return
        }
        guard let loaded = try? await pipeline.load(url, server: session.server, targetSize: targetSize,
                                                    scaling: .fit) else { return }
        image = loaded
        session.reportSize(loaded.pixelSize, forPage: page)
    }
}
