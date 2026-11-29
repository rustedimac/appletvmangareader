import SwiftUI
import MangaCore

/// The reader's Pages view on iPhone and iPad: a sheet over the reader
/// (half height, drag up for the whole chapter) with every page as a
/// thumbnail, opened at the current page (John, 2026-11-29: the TV's
/// bottom strip was cropped under the top bar with empty space below).
/// Rows follow the reading direction, so right-to-left manga starts at the
/// top right. Tap a page to open it; drag the sheet down or the X closes it.
///
/// The header's bookmark button filters the grid to bookmarked pages
/// (John asked what the chrome's bookmark was for here: it only bookmarked
/// the page behind the sheet, so in this view it's a filter instead).
struct ReaderPageGrid: View {
    let session: ReaderSession

    @Environment(\.imagePipeline) private var pipeline
    @Environment(\.displayScale) private var displayScale
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var bookmarkedOnly = false

    /// Width over height of a cell's picture: a typical manga page.
    static let aspect: CGFloat = 0.7

    private var minWidth: CGFloat { sizeClass == .compact ? 96 : 130 }

    private var current: Int { min(max(0, session.currentPage), max(0, session.pageCount - 1)) }

    var body: some View {
        let bookmarked = session.bookmarkedPagesInChapter
        let pages = (0..<session.pageCount).filter { !bookmarkedOnly || bookmarked.contains($0) }
        VStack(spacing: 0) {
            header(bookmarked: bookmarked)
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    if pages.isEmpty {
                        Text("No bookmarked pages in this chapter.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, Space.xl)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: minWidth), spacing: Space.s, alignment: .top)],
                              spacing: Space.m) {
                        ForEach(pages, id: \.self) { page in
                            cell(page, bookmarked: bookmarked.contains(page)).id(page)
                        }
                    }
                    .padding(.horizontal, Space.l)
                    .padding(.bottom, Space.l)
                    .environment(\.layoutDirection,
                                 session.settings.direction == .rightToLeft ? .rightToLeft : .leftToRight)
                }
                .onAppear { proxy.scrollTo(current, anchor: .center) }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("reader.scrubber")
    }

    private func header(bookmarked: Set<Int>) -> some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text("Pages").font(.headline)
                Text(PageScrubber.label(page: current, pageCount: session.pageCount))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("reader.scrubber.label")
            }
            Spacer(minLength: Space.s)
            Toggle(isOn: $bookmarkedOnly) {
                Label("Bookmarked Pages Only", systemImage: bookmarkedOnly ? "bookmark.fill" : "bookmark")
                    .labelStyle(.iconOnly)
                    .frame(width: Size.minTarget, height: Size.minTarget)
            }
            .toggleStyle(.button)
            .buttonStyle(.plain)
            .foregroundStyle(bookmarkedOnly ? Color.accentColor : Color.primary)
            .disabled(bookmarked.isEmpty && !bookmarkedOnly)
            .accessibilityIdentifier("reader.scrubber.bookmarkedOnly")
        }
        .padding(.horizontal, Space.l)
        .padding(.top, Space.l)
        .padding(.bottom, Space.s)
    }

    private func cell(_ page: Int, bookmarked: Bool) -> some View {
        let isCurrent = session.visiblePages.contains(page)
        let decode = CGSize(width: minWidth * 1.6 * displayScale,
                            height: minWidth * 1.6 / Self.aspect * displayScale)
        return Button {
            session.jump(toPage: page)
        } label: {
            VStack(spacing: Space.xs) {
                Color.clear
                    .aspectRatio(Self.aspect, contentMode: .fit)
                    .overlay {
                        ScrubberThumbnail(session: session, page: page, pipeline: pipeline, targetSize: decode)
                    }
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
                Text(isCurrent ? "\(page + 1) · Now" : "\(page + 1)")
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(isCurrent ? .primary : .secondary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(bookmarked ? "Page \(page + 1), bookmarked" : "Page \(page + 1)")
        .accessibilityAddTraits(isCurrent ? .isSelected : [])
        .accessibilityIdentifier("reader.scrubber.page.\(page)")
    }
}
