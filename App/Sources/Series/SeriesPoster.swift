import SwiftUI
import MangaCore

enum PosterMetrics {
    /// The standard poster width on this device (`GridDensity.points`).
    static var width: CGFloat { GridDensity.standard.points }
    static var height: CGFloat { width * 1.5 }
    static var spacing: CGFloat { GridDensity.standard.spacingPoints }
    /// How much `.posterButtonStyle()` scales a focused poster (measured
    /// on tvOS 26: about 1.1).
    static let focusScale: CGFloat = 1.1
    /// The gap between a poster's cover and its title.
    static var cellSpacing: CGFloat { platformValue(tv: 14, touch: Space.xs) }

    /// The title under a cover: smaller under a narrow one, but not on the
    /// Mac, where that is the size of the line below it.
    static func titleRole(forWidth width: CGFloat) -> LargeCanvas.Role {
        width < PosterMetrics.width && !Platform.isMac ? .badge : .caption
    }

    /// How far the title under a poster moves down while the poster has
    /// focus: the half of the scale-up that grows below the cover, plus a
    /// gap, so the lifted cover and its shadow never sit on the title.
    static func focusedTitleDrop(forWidth width: CGFloat) -> CGFloat {
        (width * 1.5 * (focusScale - 1) / 2).rounded(.up) + Space.xs
    }
}

private struct PosterWidthKey: EnvironmentKey {
    static let defaultValue: CGFloat? = PosterMetrics.width
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// The Favorites grid, where every poster is a favorite, leaves out the
    /// favorite heart (2026-12-13).
    @Entry var hidesFavoriteMark = false

    /// Poster width for `SeriesPoster`. Grids set it from the profile's
    /// poster size (`GridDensity`), and so do shelves. Nil on the Mac: a
    /// poster is as wide as its column. There the width changes at every
    /// pixel of a window resize, and a value here redid every poster's text,
    /// menu and accessibility each time.
    var posterWidth: CGFloat? {
        get { self[PosterWidthKey.self] }
        set { self[PosterWidthKey.self] = newValue }
    }

    /// The Mac's smallest covers: the title's second line takes the author's
    /// place, so the caption keeps its height.
    @Entry var isNarrowPoster = false

    /// Opens a poster's series in place of its `NavigationLink`, for
    /// posters hosted outside the NavigationStack's own view tree, where a
    /// link can't reach the stack (Apple TV Search, `TVSearchField`).
    @Entry var openSeriesFromPoster: ((SeriesSummary) -> Void)? = nil
}

/// A focusable poster that opens series detail. Lifts on focus (card
/// button style) and shows `PosterBadges`: unread chapters or a check in
/// the corner, a progress bar, and the series' size under the title.
/// Long-press opens the shared series menu (`seriesMenu`).
struct SeriesPoster: View {
    @Environment(AppModel.self) private var model
    @Environment(\.posterWidth) private var width
    @Environment(\.isNarrowPoster) private var isNarrow
    @Environment(\.openSeriesFromPoster) private var openSeries
    @Environment(\.hidesFavoriteMark) private var hidesFavoriteMark
    /// The Library grid's selection; nil where the page offers no Select.
    @Environment(\.seriesSelection) private var selection
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSeriesPage) private var macPage
    @Environment(\.macTable) private var macTable
    #endif
    let series: SeriesSummary
    var showsServer = false
    /// Home: a line under the title says where the series lives, the
    /// server and its library ("Kavita · Manga"). Library grids leave it
    /// out so posters get the room (John, 2026-12-01).
    var showsPlace = false
    /// Library and Collection grids: the author on a smaller, lighter line
    /// under the title (Settings > Show Author, John 2026-12-02). Home
    /// keeps its place line instead (John's pick, 2026-12-02).
    var showsAuthor = false
    /// Adds "Remove from Continue Reading" (or `removesFrom`'s row) to the
    /// long-press menu.
    var onRemove: (() -> Void)? = nil
    var removesFrom: HomeRowKind = .continueReading
    /// Lets a grid move focus to this poster (A–Z jump).
    var focus: FocusState<SeriesRef?>.Binding? = nil
    /// Apple TV: the grid's follower, told when this poster gets or loses
    /// focus. An object and not a closure over the grid's list: that would
    /// redraw every poster each time more series load.
    var follower: GridFocusFollower? = nil
    /// Replaces the line under the title whatever the caption setting
    /// (Home's Downloaded row: "3 downloaded").
    var captionOverride: String? = nil
    /// The Library's server cards: the cover alone, no title under it.
    var coverOnly = false
    /// Whether this poster's button has focus (moves the title down).
    @FocusState private var isPosterFocused: Bool

    var body: some View {
        #if targetEnvironment(macCatalyst)
        let badges = PosterBadges(series: badgeSeries, caption: .off).filled(macTable?.unread[series.ref])
        #else
        let badges = PosterBadges(series: badgeSeries, caption: .off)
        #endif
        let showsPercent = model.browsePreferences.showsProgressPercent
        cell(badges, showsPercent: showsPercent)
            .dynamicTypeSize(...DynamicTypeSize.posterFit)
            // While selecting, a tap picks the series (`selectable`).
            .selectable(in: selection, item: series, label: accessibilityTitle,
                        identifier: "poster.\(series.ref.seriesID)")
            // Grids that fill right to left flip only the layout, not the text.
            .environment(\.layoutDirection, .leftToRight)
            .onAppear {
                requestCountIfNeeded()
                requestLibraryNameIfNeeded()
            }
            .onDisappear { model.seriesCounts.cancel(series.ref) }
    }

    private var cellSpacing: CGFloat { PosterMetrics.cellSpacing }

    /// The cover and the lines under it.
    ///
    /// iPhone and iPad: the whole cell is the button, so a tap on the
    /// title, the line under it or the gap between opens the series, not
    /// only a tap on the cover (John, 2026-12-02).
    ///
    /// Apple TV: only the cover is the focusable card. The card style lifts
    /// and scales its whole label, and a title scaled with the cover reads
    /// badly from the couch, so the title stays outside and moves down out
    /// of the lifted cover's way (like the TV app). The remote selects the
    /// focused card wherever it is, so there's no hit area to widen.
    @ViewBuilder
    private func cell(_ badges: PosterBadges, showsPercent: Bool) -> some View {
        #if os(tvOS)
        VStack(alignment: .leading, spacing: cellSpacing) {
            link(badges) { cover(badges, showsPercent: showsPercent) }
            if !coverOnly {
                captionBlock
                    .frame(width: width, alignment: .leading)
                    // The focused cover grows over the space under it; move the
                    // title out of its way (like the TV app does).
                    .offset(y: isPosterFocused ? PosterMetrics.focusedTitleDrop(forWidth: width ?? PosterMetrics.width) : 0)
                    .animation(.easeOut(duration: 0.2), value: isPosterFocused)
            }
        }
        #else
        link(badges) {
            VStack(alignment: .leading, spacing: cellSpacing) {
                cover(badges, showsPercent: showsPercent)
                if !coverOnly {
                    captionBlock
                        .posterCaptionWidth(width)
                }
            }
            // The gap under the cover and an unused second title line
            // count as the cell too.
            .contentShape(Rectangle())
            // Long-press lifts only the cover into the menu's preview, as
            // it did before the title joined the button.
            .contentShape(.contextMenuPreview, TopRect())
        }
        .selectionRing(selection?.isSelected(series.id) == true)
        #if targetEnvironment(macCatalyst)
        .macSelectable(series)
        #endif
        #endif
    }

    /// Under the cover: the title, always two lines tall; in Library and
    /// Collection grids the author on a smaller, lighter line where the
    /// old caption line was (John, 2026-12-02); and the server's name
    /// where a mixed row asks for it under the title. Counts,
    /// pages and a progress bar under the title are gone (John,
    /// 2026-11-30): the corner badge has the unread count, the bar on the
    /// cover the progress, and posters get the room. Every poster in a row
    /// is the same height, so titles line up; the author follows its title.
    @ViewBuilder
    private var captionBlock: some View {
        if Platform.isMac {
            // One line each, centered, so the plate of a selected cover ends as
            // far under them as beside the cover.
            captionLines(reservesTitleLines: false)
                .frame(maxWidth: .infinity)
                .help(series.title)
        } else if showsAuthorLine {
            // The author sits right under the title, also a one-line one
            // (John, 2026-12-02). A hidden copy that reserves two title lines
            // keeps every poster in the row the same height.
            ZStack(alignment: .topLeading) {
                captionLines(reservesTitleLines: true)
                    .hidden()
                    .accessibilityHidden(true)
                captionLines(reservesTitleLines: false)
            }
        } else {
            captionLines(reservesTitleLines: true)
        }
    }

    @ViewBuilder
    private func captionLines(reservesTitleLines: Bool) -> some View {
        let id = series.ref.seriesID
        VStack(alignment: Platform.isMac ? .center : .leading, spacing: 2) {
            Text(series.title)
                .textStyle(PosterMetrics.titleRole(forWidth: width ?? PosterMetrics.width))
                // Plain text color even inside the button (iPhone, iPad).
                .foregroundStyle(.primary)
                // full-text: long-press menu; Apple TV: opens the series page; Mac: tooltip
                .lineLimit(Platform.isMac && !isNarrow ? 1 : 2, reservesSpace: reservesTitleLines || isNarrow)
                .multilineTextAlignment(Platform.isMac ? .center : .leading)
                // Take the height two lines need; without it a shelf can
                // squeeze a long title onto one truncated line.
                .fixedSize(horizontal: false, vertical: true)
                #if targetEnvironment(macCatalyst)
                .macSelectedName(series.ref)
                #endif
                .accessibilityIdentifier("poster.title.\(id)")
            if let captionOverride {
                // Home's Downloaded row: its own line in the place line's spot.
                secondaryLine(captionOverride, identifier: "poster.caption.\(id)")
            } else if showsPlace {
                secondaryLine(placeText, identifier: "poster.place.\(id)")
            } else {
                if showsAuthorLine, !isNarrow {
                    // Always takes its line (blank without an author), so
                    // the row keeps its height.
                    secondaryLine(authorText ?? "", identifier: "poster.author.\(id)")
                }
                if showsServer && serverLabel == .underTitle {
                    secondaryLine(serverName ?? "", identifier: "poster.server.\(id)")
                }
            }
        }
    }

    /// The author line shows in grids that ask for it, unless the poster
    /// has another line in its place (Home's Downloaded row, the place line).
    private var showsAuthorLine: Bool { showsAuthor && captionOverride == nil && !showsPlace }

    /// The authors, once the listing or the per-poster count says.
    private var authorText: String? { badgeSeries.authorLine }

    /// One `.caption2` secondary line. Empty text still takes its line
    /// (hidden from VoiceOver), so the row keeps its height.
    @ViewBuilder
    private func secondaryLine(_ text: String, identifier: String?) -> some View {
        let line = Text(text.isEmpty ? " " : text)
            .textStyle(.badge)
            .foregroundStyle(.secondary)
            .lineLimit(1) // full-text: long-press menu; Apple TV: opens the series page
        if text.isEmpty {
            line.accessibilityHidden(true)
        } else if let identifier {
            line.accessibilityIdentifier(identifier)
        } else {
            line
        }
    }

    /// Kavita listings have no chapter count; fetch it for posters on
    /// screen (see `SeriesCountStore`).
    /// Also fetched for the unread badge of page-counted series.
    /// Kavita listings name no authors either: the same call brings them.
    private func requestCountIfNeeded() {
        let shown = badgeSeries
        let needsAuthors = showsAuthorLine && shown.authors == nil
        guard PosterCaption.off.needsChapterCount(shown) || needsAuthors, model.seriesCounts.count(for: series.ref) == nil,
              let client = model.client(for: series.ref) else { return }
        model.seriesCounts.request(series.ref, client: client)
    }

    /// Home's line under the title: the server (unless Customize Home turns
    /// it off) and the series' library or
    /// catalog, once its name has loaded.
    private var placeText: String {
        let server = serverLabel == .underTitle ? model.state.server(series.ref.serverID)?.name : nil
        let library = model.libraryNames.name(server: series.ref.serverID, library: series.libraryID)
        return [server, library == server ? nil : library].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }

    private func requestLibraryNameIfNeeded() {
        guard showsPlace, series.libraryID != nil,
              model.libraryNames.name(server: series.ref.serverID, library: series.libraryID) == nil,
              let server = model.state.server(series.ref.serverID) else { return }
        model.libraryNames.request(server: server.id, client: model.client(for: server))
    }

    /// The server's name, when this poster should say which server it's from.
    private var serverName: String? {
        guard showsServer, serverLabel != .off else { return nil }
        return model.state.server(series.ref.serverID)?.name
    }

    private var serverLabel: PosterServerLabel { model.posterServerLabel }

    /// The series with any progress changed since the row loaded (reading,
    /// "Mark as Unread"), so the badge, bar and percentage are current.
    private var badgeSeries: SeriesSummary {
        let counted = series.withCount(model.seriesCounts.count(for: series.ref))
        // A guest's posters don't show the owner's reading.
        return model.withCurrentProgress(model.hidesServerProgress(counted.ref.serverID)
                                       ? GuestSession.withoutServerProgress(counted) : counted)
    }

    /// The cover with its badges.
    private func cover(_ badges: PosterBadges, showsPercent: Bool) -> some View {
        PosterImage(url: series.coverURL, server: model.client(for: series.ref), title: series.title,
                    blurred: model.isBlurred(series))
            .coverSize(width)
            #if os(tvOS)
            .clipped()
            #endif
            .overlay(alignment: .topTrailing) { corner(badges.corner) }
            .overlay(alignment: .topLeading) {
                // Favorites carry a heart in the top-left corner, opposite
                // the unread count (John, 2026-12-13). Drawn over the cover,
                // blurred or not, so it shows nothing of a blurred one.
                // While selecting, the checkbox takes the corner instead
                // (John, 2026-12-14).
                if let selection, selection.isActive {
                    SelectionCheckbox(isSelected: selection.isSelected(series.id))
                        .padding(PosterTagStyle.inset)
                } else if showsFavoriteMark {
                    CornerIcon(name: "heart.fill")
                        .accessibilityIdentifier("poster.favorite.\(series.ref.seriesID)")
                }
            }
            .overlay(alignment: .bottom) {
                if let progress = badges.progress { ProgressBadge(fraction: progress) }
            }
            .overlay(alignment: .bottom) {
                // The format tag and the percentage share one row above the
                // bar, so they can never cover each other (John,
                // 2026-12-05: "EPUB" was cut off under "26%").
                CoverBottomTags(format: series.format?.badge,
                                percent: showsPercent ? badges.progress.map(PosterBadges.percentText) : nil,
                                seriesID: series.ref.seriesID)
                    .padding(.horizontal, PosterTagStyle.inset)
                    .padding(.bottom, PosterTagStyle.inset + (badges.progress == nil ? 0 : ProgressBadge.height))
            }
            #if os(iOS)
            // One radius for every cover, its bar and tags inside it.
            .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
            #else
            .focusRing(isPosterFocused, in: RoundedRectangle(cornerRadius: Radius.poster))
            #endif
    }

    /// Settings > Posters > Show Favorite Mark, the series is one of this
    /// profile's favorites (a guest has none), and this isn't the
    /// Favorites grid.
    private var showsFavoriteMark: Bool {
        !hidesFavoriteMark && model.browsePreferences.showsFavoriteMark && model.isFavorite(series.ref)
    }

    /// What VoiceOver reads for the poster: the title, then the line under
    /// it where the poster shows one (on iPhone and iPad that line is
    /// inside the button, so it can't be read on its own), else the server
    /// wherever the poster shows it.
    private var accessibilityTitle: String {
        #if os(tvOS)
        let extra = serverName
        #else
        let extra = secondaryText ?? serverName
        #endif
        guard let extra, !extra.isEmpty else { return series.title }
        return "\(series.title), \(extra)"
    }

    /// The long-press menu's title (`FullTextSection`): the whole title,
    /// the lines under it and the server, which the poster can cut.
    private var fullTextLines: [String?] {
        let lines = secondaryText
        let server = showsServer ? serverName : nil
        return [series.title, lines, lines?.contains(server ?? "\u{0}") == true ? nil : server]
    }

    /// The text of the lines under the title, if this poster has any.
    private var secondaryText: String? {
        if let captionOverride { return captionOverride }
        if showsPlace { return placeText }
        let lines = [showsAuthorLine ? authorText : nil, showsServer && serverLabel == .underTitle ? serverName : nil]
            .compactMap { $0 }.filter { !$0.isEmpty }
        return lines.isEmpty ? nil : lines.joined(separator: ", ")
    }

    /// The Mac: a click selects (`macSelectable`).
    private var selectsOnly: Bool {
        #if targetEnvironment(macCatalyst)
        macPage != nil
        #else
        false
        #endif
    }

    /// A link to the series, or a button that opens it where a link
    /// can't reach the stack (`openSeriesFromPoster`).
    @ViewBuilder
    private func opener<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        if selectsOnly {
            label().accessibilityElement(children: .ignore)
        } else if let openSeries {
            Button(action: { openSeries(series) }, label: label)
        } else {
            NavigationLink(value: series, label: label)
        }
    }

    @ViewBuilder
    private func link<Content: View>(_ badges: PosterBadges, @ViewBuilder label: () -> Content) -> some View {
        let blurNote = model.blurNote(series)
        let base = opener(label: label)
            .posterButtonStyle()
            .focused($isPosterFocused)
            .accessibilityLabel(accessibilityTitle)
            .accessibilityValue([showsFavoriteMark ? "Favorite" : "", blurNote, badges.accessibilityValue]
                .filter { !$0.isEmpty }.joined(separator: ", "))
            .selectableIdentifier("\(coverOnly ? "cover" : "poster").\(series.ref.seriesID)", selecting: selection?.isActive == true)
            // Apple TV: Play/Pause opens the reader, Select the series page.
            .playOpensReader(series)
            .seriesMenu(series, title: fullTextLines, select: selection?.menuSelect(series)) {
                if let onRemove {
                    Button(role: .destructive, action: onRemove) {
                        Label("Remove from \(removesFrom.title)", panelImage: "minus.circle")
                    }
                    .accessibilityIdentifier("poster.menu.removeFrom\(removesFrom.title.filter { $0 != " " })")
                }
            }
        #if os(tvOS)
            .onChange(of: isPosterFocused) { follower?.focusChanged($1, on: series.ref) }
        #endif
        if let focus {
            base.focused(focus, equals: series.ref)
        } else {
            base
        }
    }

    @ViewBuilder
    private func corner(_ corner: PosterBadges.Corner) -> some View {
        switch corner {
        case .unread(let n):
            UnreadBadge(count: n)
        case .finished:
            FinishedTag()
        case .none:
            EmptyView()
        }
    }
}

/// A white symbol on the flat dark corner tag (the finished check, the
/// favorite heart): the unread count's height, square, `PosterTagStyle.inset`
/// from the cover's edges.
private struct CornerIcon: View {
    let name: String

    var body: some View {
        Image(panelName: name)
            .font(PosterTagStyle.font)
            .frame(width: PosterTagStyle.height, height: PosterTagStyle.height)
            .infoPlate(in: RoundedRectangle(cornerRadius: Radius.small), opacity: PosterTagStyle.opacity)
            .padding(PosterTagStyle.inset)
    }
}

/// The top `height` points of a view, or the 2:3 cover inside a poster
/// cell, for the long-press preview.
struct TopRect: Shape {
    var height: CGFloat?

    func path(in rect: CGRect) -> Path {
        let cover = CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: min(height ?? rect.width * 1.5, rect.height))
        // The cover's own corners, so the lifted preview isn't square.
        return Path(roundedRect: cover, cornerRadius: Radius.cover)
    }
}

private struct CoverBox: SwiftUI.Layout {
    let width: CGFloat?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = width ?? proposal.width ?? PosterMetrics.width
        return CGSize(width: width, height: width * 1.5)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for view in subviews { view.place(at: bounds.origin, proposal: ProposedViewSize(bounds.size)) }
    }
}

extension View {
    /// A 2:3 cover `width` wide, or as wide as the room it's offered.
    func coverSize(_ width: CGFloat? = nil) -> some View {
        CoverBox(width: width).callAsFunction { self }
    }

    /// The lines under a cover, as wide as it (`EnvironmentValues.posterWidth`).
    func posterCaptionWidth(_ width: CGFloat?) -> some View {
        frame(width: width, alignment: .leading)
            .frame(maxWidth: width == nil ? .infinity : nil, alignment: .leading)
    }
}

/// The unread-chapter count in a cover's top-right corner: a flat tag,
/// midnight bold digits on a brand-orange rounded plate (`AppColor.badge`,
/// `AppColor.onBadge`, about 10:1), the same shape as
/// `FormatBadge`. Orange because unread chapters are about where you are
/// in a book (John, 2026-12-04). No rim and no shadow: a rimmed, lifted
/// capsule reads as a button, and this isn't one (John, 2026-11-28). The
/// width follows the digits (one digit is a square-ish tag), with
/// phone-sized type and padding on iPhone/iPad.
private struct UnreadBadge: View {
    let count: Int

    var body: some View {
        Text("\(count)")
            .font(PosterTagStyle.font)
            .monospacedDigit()
            .lineLimit(1) // full-text: fixed label
            .fixedSize()
            .padding(.horizontal, PosterTagStyle.side)
            .frame(minWidth: PosterTagStyle.height, minHeight: PosterTagStyle.height)
            .foregroundStyle(AppColor.onBadge)
            .background(AppColor.badge, in: RoundedRectangle(cornerRadius: Radius.small))
            .padding(PosterTagStyle.inset)
    }
}

/// Shared sizes for the flat tags on a cover's corners.
enum PosterTagStyle {
    static let height: CGFloat = platformValue(tv: 40, touch: 22)
    static let side: CGFloat = platformValue(tv: 12, touch: 6)
    static let inset: CGFloat = platformValue(tv: 10, touch: 6)
    /// The least room between two tags on one edge.
    static let gap: CGFloat = platformValue(tv: 8, touch: 4)
    static var opacity: Double {
        #if os(tvOS)
        0.7
        #else
        0.6
        #endif
    }
    static var font: Font {
        #if os(tvOS)
        .caption.bold()
        #else
        .caption2.bold()
        #endif
    }
}

/// The fill of every read-progress bar: brand orange, which means "where
/// you are in a book" and nothing else (John, 2026-12-04). A fixed colour,
/// not `.tint`: on Apple TV the tint inside a focusable card is grey, and
/// the cover bar was hard to see from the couch (John, 2026-12-01).
enum ProgressBarStyle {
    static let fill = AppColor.progress
    /// A bar on a plain page (a list row): deeper orange in Light so it
    /// still reads on white, with the tokens' track behind it.
    static let fillOnPage = AppColor.progressOnPage
    static let trackOnPage = AppColor.progressTrack
    /// Every bar on a page: square ends, no rounding (visual elements
    /// sheet, John 2026-12-20). Covers keep `ProgressBadge`.
    static let height: CGFloat = platformValue(tv: 6, touch: 4)
}

/// The check in the top right corner of a finished series' or chapter's
/// cover: the same flat dark tag as the unread count, with a white check,
/// about 6:1 even on a white cover (white on green was ~2.3:1, and green
/// on the plate only ~2.7:1 there).
struct FinishedTag: View {
    var body: some View { CornerIcon(name: "checkmark") }
}

/// A thin read-progress bar along the bottom of a cover.
struct ProgressBadge: View {
    static let height: CGFloat = 8
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(Color.black.opacity(0.55))
                Rectangle().fill(ProgressBarStyle.fill).frame(width: geo.size.width * fraction)
            }
        }
        .frame(height: Self.height)
    }
}

/// The tags along a cover's bottom edge: the format ("PDF", "EPUB") on
/// the leading side, the percentage read on the trailing side, side by
/// side with at least `PosterTagStyle.gap` between them. On a cover too
/// narrow for both on one line the percentage moves under the format,
/// still on its own side. Neither tag is ever cut short.
struct CoverBottomTags: View {
    let format: String?
    let percent: String?
    let seriesID: String

    var body: some View {
        if format != nil || percent != nil {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .bottom, spacing: 0) {
                    formatTag
                    Spacer(minLength: format != nil && percent != nil ? PosterTagStyle.gap : 0)
                    percentTag
                }
                VStack(spacing: PosterTagStyle.gap) {
                    HStack(spacing: 0) { formatTag; Spacer(minLength: 0) }
                    HStack(spacing: 0) { Spacer(minLength: 0); percentTag }
                }
            }
        }
    }

    @ViewBuilder private var formatTag: some View {
        if let format {
            FormatBadge(text: format, identifier: "poster.format.\(seriesID)")
        }
    }

    @ViewBuilder private var percentTag: some View {
        if let percent {
            CoverTag(text: percent)
                .accessibilityIdentifier("poster.coverPercent.\(seriesID)")
        }
    }
}

/// A small flat tag of text on a cover or row: the same inset on all four
/// sides (John, 2026-12-05: the sides were much wider than the top and
/// bottom), one line, never truncated.
struct CoverTag: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.badge, weight: .bold)
            .monospacedDigit()
            .lineLimit(1) // full-text: fixed label
            .fixedSize()
            .padding(CoverTag.padding)
            .infoPlate(in: RoundedRectangle(cornerRadius: Radius.small), opacity: 0.75)
    }

    /// Text to plate edge, the same on every side.
    static let padding: CGFloat = Space.xxs
}

/// The progress bar on a page (List rows, reading lists, Continue
/// Reading cards, Stats goals and achievements): square, orange, empty
/// for unread series.
struct TitleProgressBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Rectangle().fill(ProgressBarStyle.trackOnPage)
                Rectangle().fill(ProgressBarStyle.fillOnPage).frame(width: geo.size.width * min(1, max(0, fraction)))
            }
        }
        .frame(height: ProgressBarStyle.height)
    }
}

/// A page's rows of covers, drawn as they come on screen. On the Mac all at
/// once: a row scrolled away keeps its covers selected.
struct ShelfStack<Content: View>: View {
    let spacing: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        #if targetEnvironment(macCatalyst)
        VStack(alignment: .leading, spacing: spacing) { content }
        #else
        LazyVStack(alignment: .leading, spacing: spacing) { content }
        #endif
    }
}

/// A titled horizontal row of posters (Home rows, search results).
struct SeriesShelf: View {
    @Environment(AppModel.self) private var model
    let title: String
    let series: [SeriesSummary]
    var identifier: String? = nil
    var showsServer = false
    /// Home rows: the server and library under each title.
    var showsPlace = false
    /// When set, posters offer "Remove from Continue Reading" (or
    /// `removesFrom`'s row).
    var onRemove: ((SeriesSummary) -> Void)? = nil
    var removesFrom: HomeRowKind = .continueReading
    /// When set, the line under each title (`SeriesPoster.captionOverride`).
    var caption: ((SeriesSummary) -> String?)? = nil
    /// A poster came on screen.
    var onShow: ((SeriesSummary) -> Void)? = nil
    /// Lets the page move focus to a poster (the first search result).
    var focus: FocusState<SeriesRef?>.Binding? = nil
    /// When set, the row has See All, which opens the row as a grid: on
    /// the header (iPhone, iPad) or as a poster-shaped tile after the last
    /// poster (Apple TV).
    var onSeeAll: (() -> Void)? = nil
    /// Drawn before the posters: Apple TV Home's first Continue Reading
    /// entry as a card.
    var lead: AnyView? = nil

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.isLargeCanvas) private var isLargeCanvas
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.contentMargin) private var contentMargin
    #endif
    /// The shelf's own width (inside the screen margins), measured on iPhone
    /// and iPad only.
    @State private var shelfWidth: CGFloat = 0

    var body: some View {
        // Shelves follow the profile's poster size too, and change as soon
        // as it's picked (Customize Home or a library's Sort & View).
        let density = model.gridDensity.fitting(textSize)
        let width = posterWidth(density, shelf: shelfWidth)
        // The Mac: 12 pt from the title to the covers, with the padding below.
        VStack(alignment: .leading, spacing: Platform.isMac ? Space.xs : 8) {
            ShelfHeader(title: title, identifier: identifier ?? title, onSeeAll: onSeeAll)
            ScrollView(.horizontal) {
                // The lead (Apple TV's wide Continue Reading card) sits
                // outside the lazy stack: a lazy stack takes its height from
                // its first cell, and the shorter card left the posters'
                // titles hanging under the row, over the row below.
                HStack(alignment: .top, spacing: density.spacingPoints) {
                    lead
                    LazyHStack(alignment: .top, spacing: density.spacingPoints) {
                        ForEach(series) { item in
                            SeriesPoster(series: item, showsServer: showsServer, showsPlace: showsPlace,
                                         onRemove: onRemove == nil ? nil : { onRemove?(item) },
                                         removesFrom: removesFrom,
                                         focus: focus, captionOverride: caption?(item))
                                .modifier(MacShelfPoster { posterWidth(density, shelf: $0) })
                                .task(id: item) { onShow?(item) }
                        }
                        #if os(tvOS)
                        if let onSeeAll {
                            let width = density.points(largeCanvas: isLargeCanvas)
                            SeeAllPosterTile(title: title, identifier: identifier ?? title,
                                             width: width, height: width * 1.5, action: onSeeAll)
                        }
                        #endif
                    }
                }
                // Lazy stacks can keep cells at their old size; rebuild.
                .id("\(density)|\(width)")
                .environment(\.posterWidth, Platform.isMac ? nil : width)
                #if targetEnvironment(macCatalyst)
                .macBlock(series, isShelf: true)
                #endif
                .padding(.vertical, platformValue(tv: 30, touch: Space.s))
            }
            .scrollIndicators(.never)
            .scrollClipDisabled()
            #if targetEnvironment(macCatalyst)
            .modifier(MacShelfArrows(spacing: density.spacingPoints) { posterWidth(density, shelf: $0) })
            #endif
            #if os(iOS)
            // Not on the Mac (`MacShelfPoster`).
            .onGeometryChange(for: CGFloat.self) { Platform.isMac ? 0 : $0.size.width } action: { shelfWidth = $0 }
            #endif
        }
        .tvFocusSection()
        // Lets UI tests find a poster within one shelf: the same series id
        // can be on two servers' shelves.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelfRow.\(identifier ?? title)")
    }

    /// The posters' width. iPad (the iPad shell): sized so the row ends in
    /// half a poster at the window's trailing edge, never a sliver that
    /// reads as a clipped poster (`IPadShell.shelfFit`); 148 pt or close to
    /// it for the default Grid, the picked size's width for the others.
    private func posterWidth(_ density: GridDensity, shelf shelfWidth: CGFloat) -> CGFloat {
        let width = density.points(largeCanvas: isLargeCanvas)
        #if os(iOS)
        if Layout.usesIPadShell(sizeClass: sizeClass), shelfWidth > 0 {
            let preferred = density == .large || isLargeCanvas ? width : IPadShell.shelfPoster
            // The shelf starts at the margin and runs to the window's edge.
            let available = shelfWidth + 2 * contentMargin.value
            let minimum = isLargeCanvas && density != .large ? IPadShell.largeCanvasMinPoster : 0
            return CGFloat(IPadShell.shelfFit(available: available, spacing: density.spacingPoints,
                                              preferred: preferred, minimum: minimum).posterWidth)
        }
        // Held open wide: the grid's columns, so no row starts with a cover on the fold.
        if FoldLine.current?.isVertical == true, shelfWidth > 0 {
            return PosterGridMetrics.fit(available: shelfWidth, minimum: width, spacing: density.spacingPoints).posterWidth
        }
        #endif
        return width
    }
}

/// The Mac: a shelf's poster takes its width from the shelf as it's laid out.
/// Measured first, each new width of a window rebuilt every row.
private struct MacShelfPoster: ViewModifier {
    /// The poster's width on a shelf this wide.
    let width: (CGFloat) -> CGFloat

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content.containerRelativeFrame(.horizontal) { shelf, _ in width(shelf) }
        #else
        content
        #endif
    }
}

#if targetEnvironment(macCatalyst)
/// `macRowArrows` for posters, whose width comes from the shelf's.
private struct MacShelfArrows: ViewModifier {
    let spacing: CGFloat
    let width: (CGFloat) -> CGFloat
    @State private var shelf: CGFloat = 0

    func body(content: Content) -> some View {
        let poster = width(shelf)
        content
            .macRowArrows(step: poster + spacing, middle: Space.s + poster * 0.75)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { shelf = $0 }
    }
}
#endif

/// A row's title over its posters or cards. iPhone and iPad: when the row
/// can open full screen, See All sits at the trailing edge, on the same
/// line as the title and ending on the screen margin like the posters below
/// (Home rows, John 2026-12-06: "a button that expands that into a full
/// screen grid view"). Apple TV has no header button: the row ends with a
/// See All tile instead (`SeeAllPosterTile`, John 2026-12-08: the header
/// button was out of reach above a short row).
struct ShelfHeader: View {
    let title: String
    let identifier: String
    var onSeeAll: (() -> Void)? = nil
    @Environment(\.dynamicTypeSize) private var textSize
    #if targetEnvironment(macCatalyst)
    @State private var isPointedAt = false
    #endif

    private var text: some View {
        Text(title)
            .font(AppFont.ui(.headline))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("shelf.\(identifier)")
    }

    var body: some View {
        let row = textSize.stacksRows
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Space.xs))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: Space.m))
        row {
            #if targetEnvironment(macCatalyst)
            // The heading opens everything in the row.
            Group {
                if let onSeeAll {
                    Button(action: onSeeAll) {
                        HStack(spacing: Space.xs) {
                            text
                            Image(panelName: "chevron.right").imageScale(.small) // row-ok: a link on a row header, not a list row
                        }
                        .foregroundStyle(isPointedAt ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { isPointedAt = $0 }
                    .accessibilityLabel("See All \(title)")
                    .accessibilityIdentifier("shelf.seeAll.\(identifier)")
                } else {
                    text.foregroundStyle(.secondary).contentShape(Rectangle())
                }
            }
            .modifier(MacHomeRowMenu(seeAll: onSeeAll))
            #else
            text.foregroundStyle(.secondary)
            #endif
            #if !os(tvOS) && !targetEnvironment(macCatalyst)
            if let onSeeAll {
                Spacer(minLength: 0)
                seeAll(onSeeAll)
            }
            #endif
        }
    }

    #if !os(tvOS) && !targetEnvironment(macCatalyst)
    @ViewBuilder private func seeAll(_ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: Space.xs) {
                Text("See All")
                Image(panelName: "chevron.right") // row-ok: a See All link on a row header, not a list row
                    .imageScale(.small)
                    .fontWeight(.semibold)
            }
            .font(TextStyle.detail)
            .lineLimit(1) // full-text: fixed label
            .fixedSize()
            .foregroundStyle(.tint)
            // A 44 pt tap target without making the header taller.
            .padding(.vertical, Self.touchSlop)
            .padding(.leading, textSize.stacksRows ? 0 : Space.m)
            .contentShape(Rectangle())
            .padding(.vertical, -Self.touchSlop)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("See All \(title)")
        .accessibilityIdentifier("shelf.seeAll.\(identifier)")
    }

    /// The tap area added above and below See All's text on touch screens.
    private static let touchSlop: CGFloat = 12
    #endif
}

#if os(tvOS)
/// The last item of a Home row on Apple TV when the row has more than it
/// shows (John, 2026-12-08: "each row should only show 15 titles, and the
/// 16th title is a See all button but the shape of a poster with the text
/// see all in the poster. No text below the see all."). A cover-sized card
/// that lifts like a poster and opens the row as a grid; nothing under it.
/// Right from the last poster reaches it, so it's never out of reach the
/// way a header button above a short row was.
struct SeeAllPosterTile: View {
    /// The row's title, for VoiceOver ("See All Newly Added").
    let title: String
    let identifier: String
    let width: CGFloat
    let height: CGFloat
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text("See All")
                .font(AppFont.ui(.headline))
                .foregroundStyle(PosterPlaceholder.text)
                .multilineTextAlignment(.center)
                .frame(width: width, height: height)
                .background(PosterPlaceholder.fill)
                .focusRing(in: RoundedRectangle(cornerRadius: Radius.poster))
        }
        .buttonStyle(.card)
        .accessibilityLabel("See All \(title)")
        .accessibilityIdentifier("shelf.seeAll.\(identifier)")
    }
}
#endif

enum PosterGridMetrics {
    /// How a poster grid fills `available` points. iPhone and iPad: as many
    /// columns as fit at the poster size (`minimum`), then the posters grow
    /// to share the leftover, so the gap stays `spacing` and the first and
    /// last columns sit on the margins. Fixed posters with the leftover put
    /// in the gaps gave a 70 pt gap between two Large posters on a 402 pt
    /// iPhone, over four times the 16 pt side margins (John, 2026-11-30).
    /// TV: the HIG poster width, the leftover shared out as spacing.
    /// Across the fold of an iPhone held open wide: the nearest even number
    /// of columns, so the fold falls in a gap and never on a cover.
    /// Before the first measure (`available` 0): adaptive columns. The Mac's
    /// series and chapter grids stay on these, which come to the same widths:
    /// measured first, each new width of a window laid them out twice.
    static func fit(available: CGFloat, minimum: CGFloat, spacing: CGFloat) -> PosterGridFit {
        guard available > 0 else {
            return PosterGridFit(columns: [GridItem(.adaptive(minimum: minimum, maximum: Platform.isMac ? .infinity : minimum + 20),
                                                    spacing: spacing, alignment: .top)],
                                 posterWidth: minimum)
        }
        let fits = (available + spacing) / (minimum + spacing)
        let crossesFold = FoldLine.current.map { $0.isVertical && available > $0.leadingWidth } ?? false
        let count = crossesFold ? max(2, 2 * Int((fits / 2).rounded())) : max(1, Int(fits))
        let width: CGFloat
        if Platform.isTV {
            width = minimum
        } else {
            // Whole points, so poster edges land on pixels; the few
            // points left over go to the gaps.
            width = max(crossesFold ? 0 : minimum.rounded(.down),
                        ((available - CGFloat(count - 1) * spacing) / CGFloat(count)).rounded(.down))
        }
        let gap = count > 1 ? max(spacing, (available - CGFloat(count) * width) / CGFloat(count - 1)) : 0
        return PosterGridFit(columns: Array(repeating: GridItem(.fixed(width), spacing: gap, alignment: .top),
                                            count: count),
                             posterWidth: width)
    }
}

/// The columns of a poster grid and the width each poster is drawn at
/// (`PosterGridMetrics.fit`).
struct PosterGridFit {
    let columns: [GridItem]
    let posterWidth: CGFloat
}

/// A vertical poster grid sized by the profile's poster size, or the
/// List layout's rows (`SeriesList`). `onShow`
/// fires as each item appears, for infinite paging. Each poster has its
/// `SeriesRef` as scroll id, so a `ScrollViewReader` can jump to it.
struct SeriesGrid: View {
    @Environment(AppModel.self) private var model
    let series: [SeriesSummary]
    var showsServer = false
    /// Fill rows right to left (manga order).
    var rightToLeft = false
    var focus: FocusState<SeriesRef?>.Binding? = nil
    /// The server and library under each title, as on Home's rows (a Home
    /// row opened with See All).
    var showsPlace = false
    /// The library's own layout; nil uses the profile's.
    var display: GridDensity? = nil
    /// Blank posters after the loaded ones, so the grid is as long as the
    /// whole library before every page has come (`PosterSlot`). `onShow`
    /// gets their places too, counted on from the last series.
    var reservedSlots = 0
    /// The Mac's line under the covers: how many there are with the ones still
    /// to load, or only that there are more.
    var total: Int?
    var hasMore = false
    var onShow: (Int) -> Void = { _ in }
    /// The width the grid has, measured; 0 until the first layout, and on the Mac.
    @State private var available: CGFloat = 0
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.isLargeCanvas) private var isLargeCanvas
    #if targetEnvironment(macCatalyst)
    @Environment(\.macTable) private var macTable
    @Environment(\.macSeriesPage) private var macPage
    #endif
    #if os(tvOS)
    /// Settings > Diagnostics > Grid Focus is recording (`GridFocusRecorder`).
    @AppStorage(GridFocusRecording.defaultsKey) private var recordsFocus = false
    /// The posters the lazy grid has built, for that log.
    @State private var built = GridBuiltItems()
    @State private var follower = GridFocusFollower()
    #endif

    var body: some View {
        let density = display ?? model.gridDensity
        #if targetEnvironment(macCatalyst)
        if let macTable {
            let isTable = MacTables.shared.isTable(macTable.id, otherwise: density.isList)
            ScrollViewReader { proxy in
                Group {
                    if isTable {
                        MacSeriesTable(place: macTable, series: series, showsServer: showsServer, total: total, hasMore: hasMore, onShow: onShow)
                    } else {
                        grid(density.isList ? .standard : density)
                    }
                }
                // What was at the top is there again.
                .onChange(of: isTable) {
                    guard let top = macPage?.top else { return }
                    // Clear of the header.
                    Task { proxy.scrollTo(top, anchor: UnitPoint(x: 0, y: isTable ? 0.06 : 0)) }
                }
            }
        } else {
            coversOrRows(density)
        }
        #else
        coversOrRows(density)
        #endif
    }

    @ViewBuilder private func coversOrRows(_ density: GridDensity) -> some View {
        if density.isList, !Platform.isMac {
            SeriesList(series: series, showsServer: showsServer, rightToLeft: rightToLeft, focus: focus,
                       total: total, hasMore: hasMore, onShow: onShow)
        } else {
            grid(Platform.isMac && density.isList ? .standard : density.fitting(textSize))
        }
    }

    @ViewBuilder private func grid(_ density: GridDensity) -> some View {
        #if os(tvOS)
        // An Up or Down press scrolls on so the rows beyond the focused one
        // are built (`GridFocusFollower`).
        ScrollViewReader { proxy in grid(density, focus: focus, follower: follower, proxy: proxy) }
        #else
        grid(density, focus: focus, follower: nil, proxy: nil)
        #endif
    }

    @ViewBuilder private func grid(_ density: GridDensity, focus: FocusState<SeriesRef?>.Binding?,
                                   follower: GridFocusFollower?, proxy: ScrollViewProxy?) -> some View {
        #if targetEnvironment(macCatalyst)
        let minimum = macPage?.laidOutSize.map { CGFloat($0) } ?? density.points(largeCanvas: isLargeCanvas)
        #else
        let minimum = density.points(largeCanvas: isLargeCanvas)
        #endif
        let fit = PosterGridMetrics.fit(available: available, minimum: minimum, spacing: density.spacingPoints)
        let _ = follower?.watch(series, columns: fit.columns.count, proxy: proxy)
        LazyVGrid(columns: fit.columns, alignment: .leading, spacing: Platform.isMac ? 22 : density.spacingPoints + 8) {
            ForEach(Array(series.enumerated()), id: \.element.id) { index, item in
                SeriesPoster(series: item, showsServer: showsServer, showsPlace: showsPlace,
                             showsAuthor: model.browsePreferences.showsAuthor, focus: focus, follower: follower)
                    .id(item.ref)
                    .onAppear {
                        onShow(index)
                        #if os(tvOS)
                        built.appeared(index)
                        #endif
                    }
                    #if os(tvOS)
                    .onDisappear { built.disappeared(index) }
                    #endif
            }
            // Ids are the places in the list, so a slot keeps its id until
            // a page fills it.
            ForEach(series.count..<(series.count + max(0, reservedSlots)), id: \.self) { place in
                PosterSlot(showsAuthor: model.browsePreferences.showsAuthor)
                    .onAppear { onShow(place) }
            }
        }
        // minWidth 0: the frame takes the width it's offered, never the
        // grid's own. Otherwise a grid laid out for a wider first pass (the
        // screen margin settles a frame later) kept that width forever.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { Platform.isMac ? 0 : $0.size.width } action: { available = $0 }
        #if targetEnvironment(macCatalyst)
        .environment(\.isNarrowPoster, macPage?.isNarrow == true && model.browsePreferences.showsAuthor)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { macPage?.gridIs($0, start: density.points(largeCanvas: isLargeCanvas), gap: density.spacingPoints) }
        #endif
        // Lazy grids can keep cells at their old size; rebuild on a new one.
        .id(density)
        .environment(\.posterWidth, Platform.isMac ? nil : fit.posterWidth)
        .environment(\.layoutDirection, rightToLeft ? .rightToLeft : .leftToRight)
        #if targetEnvironment(macCatalyst)
        .macBlock(series, total: total, hasMore: hasMore, isRightToLeft: rightToLeft)
        #endif
        .padding(.vertical, platformValue(tv: 30, touch: Space.s))
        .tvFocusSection()
        #if os(tvOS)
        .background {
            if let focus, recordsFocus || GridFocusRecording.isOn {
                GridFocusRecorder(focus: focus, series: series, columns: fit.columns.count, built: built)
            }
            // `-frameTimingLog`: when focus reaches which poster, for
            // ScrollFeelUITests (docs/MEASURING.md).
            if let focus, FrameTimingLog.shared != nil {
                GridFocusLogger(focus: focus, series: series, columns: fit.columns.count)
            }
        }
        #endif
    }
}

/// Writes each focus move in a grid to `-frameTimingLog` (index, columns).
private struct GridFocusLogger: View {
    var focus: FocusState<SeriesRef?>.Binding
    let series: [SeriesSummary]
    let columns: Int

    var body: some View {
        FocusReader(focus) {
            Color.clear.onChange(of: $0) { _, ref in
                guard let ref, let index = series.firstIndex(where: { $0.ref == ref }) else { return }
                FrameTimingLog.note("focus=\(index) cols=\(columns)")
            }
        }
    }
}

/// A blank poster for a series whose page hasn't loaded yet: the cover's
/// empty card and the room its title takes, the same size as a
/// `SeriesPoster` in the same grid, so the grid is its full length from
/// the start (`LibraryPager.reservedSlots`). Not focusable; the page loads
/// before focus gets there, or when the slot comes on screen.
struct PosterSlot: View {
    @Environment(\.posterWidth) private var width
    @Environment(\.isNarrowPoster) private var isNarrow
    /// The grid shows an author line under each title.
    var showsAuthor = false

    var body: some View {
        VStack(alignment: .leading, spacing: PosterMetrics.cellSpacing) {
            PosterPlaceholder.fill
                .coverSize(width)
                .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
            // The caption's room, as `SeriesPoster` reserves it: two title
            // lines, and the author line where the grid shows one.
            VStack(alignment: .leading, spacing: 2) {
                Text(" ")
                    .textStyle(PosterMetrics.titleRole(forWidth: width ?? PosterMetrics.width))
                    .lineLimit(Platform.isMac && !isNarrow ? 1 : 2, reservesSpace: true) // full-text: hidden spacer, no text
                    .fixedSize(horizontal: false, vertical: true)
                if showsAuthor, !isNarrow {
                    Text(" ").textStyle(.badge).lineLimit(1) // full-text: hidden spacer, no text
                }
            }
            .posterCaptionWidth(width)
            .hidden()
        }
        .accessibilityHidden(true)
    }
}

/// Apple TV: when focus moves up or down one row, scrolls the focused row
/// to the middle of the screen (the last rows: the row below to the bottom
/// edge; the second row: the first to the top edge), so the lazy grid
/// builds the next rows before the next press (`GridFocusFollow`). Without
/// it each Down, even held, waited about 0.6 s for the slide, and quick
/// Ups fell out of the grid and flew the page to the top. Ups less than
/// 0.4 s apart (quick presses, Up held) scroll at once: the 0.3 s slide
/// fell behind them and focus fell out anyway.
///
/// The posters report focus themselves. Reading the grid's focus redraws
/// the whole grid at each move, and `FocusReader` is a moment late: with Up
/// held, the next repeat then found no poster above.
@MainActor
final class GridFocusFollower {
    private var series: [SeriesSummary] = []
    private var proxy: ScrollViewProxy?
    private var columns = 1
    private var focused: SeriesRef?
    /// The poster focus just left. The one it went to can report first or
    /// second.
    private var left: (ref: SeriesRef, at: Date)?
    /// When the last Up move came.
    private var lastUp = Date.distantPast

    /// The grid as it is drawn now.
    func watch(_ series: [SeriesSummary], columns: Int, proxy: ScrollViewProxy?) {
        self.series = series
        self.columns = columns
        self.proxy = proxy
    }

    func focusChanged(_ isFocused: Bool, on ref: SeriesRef) {
        guard isFocused else {
            if focused == ref {
                focused = nil
                left = (ref, Date())
            }
            return
        }
        let old = focused ?? left.flatMap { Date().timeIntervalSince($0.at) < 0.3 ? $0.ref : nil }
        focused = ref
        guard let old, let proxy,
              let from = series.firstIndex(where: { $0.ref == old }),
              let to = series.firstIndex(where: { $0.ref == ref }),
              let target = GridFocusFollow.target(from: from, to: to, columns: columns, count: series.count)
        else { return }
        let (goal, anchor): (SeriesRef, UnitPoint) = switch target {
        case .center(let index): (series[index].ref, .center)
        case .bottom(let index): (series[index].ref, .bottom)
        case .top(let index): (series[index].ref, .top)
        }
        var quickUp = false
        if to < from {
            quickUp = Date().timeIntervalSince(lastUp) < 0.4
            lastUp = Date()
        }
        if UIAccessibility.isReduceMotionEnabled || quickUp {
            proxy.scrollTo(goal, anchor: anchor)
        } else {
            withAnimation(.easeOut(duration: 0.3)) { proxy.scrollTo(goal, anchor: anchor) }
        }
    }
}

/// Message shown in place of content (empty, error, nothing set up).
struct BrowseMessage: View {
    let title: String
    var message: String = ""
    var systemImage: String = "books.vertical"
    var retry: (() -> Void)? = nil
    /// Shows an Add Server button under the message (behind the parental
    /// PIN, as in Settings), so "No servers yet" is never a dead end.
    var offersAddServer = false
    /// The way on when trying again isn't one: a link to the page that helps.
    var link: AnyView? = nil
    #if targetEnvironment(macCatalyst)
    @Environment(\.macSeriesPage) private var macPage
    #endif

    var body: some View {
        content
            #if targetEnvironment(macCatalyst)
            // No details beside a page with nothing to select.
            .onAppear { macPage?.messages += 1 }
            .onDisappear { macPage?.messages -= 1 }
            #endif
    }

    private var content: some View {
        VStack(spacing: Space.m) {
            Image(panelName: systemImage)
                .font(.system(size: 64))
                .foregroundStyle(.secondary)
            Text(title).font(AppFont.ui(.title3))
            if !message.isEmpty {
                Text(message)
                    .font(AppFont.ui(.body))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: Size.messageText)
            }
            if let retry {
                Button("Try Again", action: retry)
            }
            #if targetEnvironment(macCatalyst)
            if offersAddServer { MacAddServerButtons() }
            #else
            if offersAddServer {
                NavigationLink {
                    PINGate(reason: "Enter the parental PIN to add a server.") {
                        ServerEditorView(editing: nil)
                    }
                } label: {
                    Label("Add Server", panelImage: "plus")
                }
                .accessibilityIdentifier("browse.addServer")
            }
            #endif
            link
        }
        .padding(Space.xl)
        .readableButtons()
        // Try Again is reachable from anywhere in the rows above or below.
        .centeredFocusRow()
    }
}

/// A small "PDF" / "EPUB" tag, so non-comic content stands out in a grid
/// of manga. Image content has no badge.
struct FormatBadge: View {
    let text: String
    var identifier = "format.badge"

    var body: some View {
        CoverTag(text: text)
            .accessibilityIdentifier(identifier)
            .accessibilityLabel(text)
    }
}

