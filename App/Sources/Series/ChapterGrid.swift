import SwiftUI
import MangaCore

/// A series' chapters as a grid of their covers (Chapter Layout: Grid; John,
/// 2026-12-13: "similar to how Kavita shows chapters in thumbnails",
/// handy for PDF magazines). Sized like the profile's posters, filled
/// left to right from the top left, whatever the reading direction.
struct ChapterGrid<Tile: View>: View {
    @Environment(AppModel.self) private var model
    let chapters: [Chapter]
    @ViewBuilder let tile: (Chapter) -> Tile
    /// The width the grid has, measured; 0 until the first layout.
    @State private var available: CGFloat = 0
    @Environment(\.isLargeCanvas) private var isLargeCanvas

    var body: some View {
        let density = model.gridDensity.isList ? GridDensity.standard : model.gridDensity
        let fit = PosterGridMetrics.fit(available: available, minimum: density.points(largeCanvas: isLargeCanvas),
                                        spacing: density.spacingPoints)
        LazyVGrid(columns: fit.columns, alignment: .leading, spacing: density.spacingPoints + 8) {
            ForEach(chapters) { chapter in
                tile(chapter)
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
        .environment(\.posterWidth, fit.posterWidth)
        .environment(\.layoutDirection, .leftToRight)
        .padding(.vertical, platformValue(tv: 30, touch: Space.s))
        .tvFocusSection()
        .accessibilityIdentifier("series.chapterGrid")
    }
}

/// One chapter in `ChapterGrid`: its cover with the read check or the
/// progress bar and the format tag, as on series posters, and its title
/// under it. Select or a tap opens it; the long-press menu has the same
/// items as a chapter row. Apple TV: only the cover lifts, and the title
/// moves down out of its way, as under posters.
struct ChapterTile: View {
    @Environment(\.posterWidth) private var width
    let chapter: Chapter
    let server: MangaServer?
    /// The series' content level blurs its covers (`ContentLevel.blursCover`).
    let blurred: Bool
    /// Offline, a chapter that isn't downloaded can't open.
    var isAvailable = true
    let open: () -> Void
    let menu: ChapterMenuItems
    #if os(tvOS)
    @FocusState private var isFocused: Bool
    #endif

    var body: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: Space.m) {
            button { cover }
            title
                .offset(y: isFocused ? PosterMetrics.focusedTitleDrop(forWidth: width) : 0)
                .animation(.easeOut(duration: 0.2), value: isFocused)
        }
        #else
        button {
            VStack(alignment: .leading, spacing: Space.s) {
                cover
                title
            }
            .contentShape(Rectangle())
            // Long-press lifts only the cover into the menu's preview.
            .contentShape(.contextMenuPreview, TopRect(height: width * 1.5))
        }
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.45)
        #endif
    }

    private func button<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        Button(action: open, label: label)
            .posterButtonStyle()
            #if os(tvOS)
            .focused($isFocused)
            #endif
            .accessibilityLabel(chapter.title)
            .accessibilityValue(chapter.readState == .read ? "read" : chapter.readState == .unread ? "unread" : "in progress")
            .accessibilityIdentifier("chapter.\(chapter.id)")
            // Apple TV: Play/Pause opens the chapter too, like Select.
            .onPlayButton(perform: open)
            .contextMenu {
                FullTextSection(chapter.title, chapter.detailLine(group: nil))
                menu
            }
    }

    private var cover: some View {
        ChapterCover(chapter: chapter, server: server, blurred: blurred)
            .frame(width: width, height: width * 1.5)
            .clipped()
            .overlay(alignment: .topTrailing) {
                if chapter.isRead { FinishedTag() }
            }
            .overlay(alignment: .bottom) {
                if let fraction { ProgressBadge(fraction: fraction) }
            }
            .overlay(alignment: .bottom) {
                CoverBottomTags(format: chapter.format?.badge, percent: nil, seriesID: chapter.id)
                    .padding(.horizontal, PosterTagStyle.inset)
                    .padding(.bottom, PosterTagStyle.inset + (fraction == nil ? 0 : ProgressBadge.height))
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.poster))
    }

    /// Two lines tall whatever the title, so every row of tiles lines up.
    private var title: some View {
        Text(chapter.title)
            .textStyle(width < PosterMetrics.width ? .badge : .caption)
            .foregroundStyle(chapter.isRead ? Color.secondary : Color.primary)
            .lineLimit(2, reservesSpace: true) // full-text: long-press menu
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
    }

    /// How far into a started chapter; nil when unread, read, or its
    /// length isn't known.
    private var fraction: Double? {
        guard case .inProgress(let page, let count?) = chapter.readState, count > 0 else { return nil }
        return min(1, Double(page) / Double(count))
    }
}

/// A chapter's cover, asked of the server only once the tile is on
/// screen (`MangaServer.chapterCoverURL`), then kept for the session; the
/// picture itself is cached by the image pipeline like any cover. Until
/// it comes, and for chapters with no picture, the chapter's title on the
/// placeholder card.
struct ChapterCover: View {
    let chapter: Chapter
    let server: MangaServer?
    let blurred: Bool
    @State private var url: URL?

    var body: some View {
        PosterImage(url: url, server: server, title: chapter.title, blurred: blurred)
            .task(id: chapter.id) {
                guard let server else { return }
                url = await ChapterCoverURLs.shared.url(for: chapter, server: server)
            }
    }
}

/// The chapter cover addresses found so far, so scrolling back or
/// reopening the page doesn't ask the server again.
@MainActor
final class ChapterCoverURLs {
    static let shared = ChapterCoverURLs()
    private var known: [String: URL?] = [:]

    func url(for chapter: Chapter, server: MangaServer) async -> URL? {
        let key = "\(server.config.id.uuidString)/\(chapter.id)"
        if let url = known[key] { return url }
        let url = await server.chapterCoverURL(for: chapter)
        // A tile scrolled away before the answer came: not an answer.
        guard !Task.isCancelled else { return nil }
        known[key] = .some(url)
        return url
    }
}
