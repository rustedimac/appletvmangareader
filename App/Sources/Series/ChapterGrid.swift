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
    /// The width the grid has, measured; 0 until the first layout, and on the Mac.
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
        .onGeometryChange(for: CGFloat.self) { Platform.isMac ? 0 : $0.size.width } action: { available = $0 }
        .environment(\.posterWidth, Platform.isMac ? nil : fit.posterWidth)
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
    /// The series page's selection (iPhone and iPad; nil on Apple TV).
    @Environment(\.chapterSelection) private var selection
    let chapter: Chapter
    let seriesTitle: String
    let server: MangaServer?
    /// The series' content level blurs its covers (`ContentLevel.blursCover`).
    let blurred: Bool
    let open: () -> Void
    let menu: ChapterMenuItems
    #if os(tvOS)
    @FocusState private var isFocused: Bool
    #else
    @Environment(\.chapterDownload) private var download
    /// Offline, a chapter that isn't downloaded can't open.
    private var isAvailable: Bool { download?.isAvailable != false }
    #endif

    var body: some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: Space.m) {
            button { cover }
            title
                .offset(y: isFocused ? PosterMetrics.focusedTitleDrop(forWidth: width ?? PosterMetrics.width) : 0)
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
            .contentShape(.contextMenuPreview, TopRect())
        }
        .disabled(!isAvailable)
        .opacity(isAvailable ? 1 : 0.45)
        .selectionRing(selection?.isSelected(chapter.id) == true)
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
            .selectableIdentifier("chapter.\(chapter.id)", selecting: selection?.isActive == true)
            // Apple TV: Play/Pause opens the chapter too, like Select.
            .onPlayButton(perform: open)
            .contextMenu {
                FullTextSection(chapter.title, chapter.detailLine(group: nil), copy: "\(seriesTitle) \(chapter.title)")
                menu.menuInk()
            }
    }

    private var cover: some View {
        ChapterCover(chapter: chapter, server: server, blurred: blurred)
            .coverSize(width)
            .clipped()
            .overlay(alignment: .topTrailing) {
                if chapter.isRead { FinishedTag() }
            }
            // While selecting, a checkbox in the top-left corner, as on
            // series posters (John, 2026-12-14).
            .overlay(alignment: .topLeading) {
                if let selection, selection.isActive {
                    SelectionCheckbox(isSelected: selection.isSelected(chapter.id))
                        .padding(PosterTagStyle.inset)
                }
            }
            .overlay(alignment: .bottom) {
                if let fraction { ProgressBadge(fraction: fraction) }
            }
            .overlay(alignment: .bottom) {
                CoverBottomTags(format: chapter.format?.badge, percent: nil, seriesID: chapter.id)
                    .padding(.horizontal, PosterTagStyle.inset)
                    .padding(.bottom, PosterTagStyle.inset + (fraction == nil ? 0 : ProgressBadge.height))
            }
            .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
    }

    /// Two lines tall whatever the title, so every row of tiles lines up.
    private var title: some View {
        Text(chapter.title)
            .textStyle(PosterMetrics.titleRole(forWidth: width ?? PosterMetrics.width))
            .foregroundStyle(chapter.isRead ? Color.secondary : Color.primary)
            .lineLimit(2, reservesSpace: true) // full-text: long-press menu
            .fixedSize(horizontal: false, vertical: true)
            .posterCaptionWidth(width)
    }

    /// How far into a started chapter; nil when unread, read, or its
    /// length isn't known.
    private var fraction: Double? {
        guard case .inProgress(let page, let count?) = chapter.readState, count > 0 else { return nil }
        return min(1, Double(page) / Double(count))
    }
}

/// A chapter's cover, asked of the server only once the tile is on
/// screen (`MangaServer.chapterCoverURL`, which never fetches the
/// chapter); the picture is cached by the image pipeline like any cover.
/// Until it comes, and for chapters with no picture, the chapter's title
/// on the placeholder card.
struct ChapterCover: View {
    let chapter: Chapter
    let server: MangaServer?
    let blurred: Bool
    @State private var url: URL?

    var body: some View {
        PosterImage(url: url, server: server, title: chapter.title, blurred: blurred)
            .task(id: chapter.id) {
                url = await server?.chapterCoverURL(for: chapter)
            }
    }
}
