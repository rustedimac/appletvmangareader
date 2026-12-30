import SwiftUI
import MangaCore

/// Sizes of a Continue Reading card. Its cover has the one cover radius
/// (`Radius.cover`), as every cover does.
enum ContinueCardMetrics {
    /// Card edge to the cover and the text. Apple TV: a thin frame round
    /// the cover (the mockup's Home card, look job 12).
    static let padding: CGFloat = platformValue(tv: Space.xs, touch: Space.m)
    /// The card's corners (iPhone, iPad). Apple TV's card button draws its
    /// own.
    static let radius: CGFloat = Radius.group
    static var coverRadius: CGFloat { Radius.cover }
    /// Apple TV: a full poster, as wide as the posters beside it.
    static let coverWidth: CGFloat = platformValue(tv: Grid.posterWidth, touch: 76)
    static var coverHeight: CGFloat { coverWidth * 1.5 }
    /// Cover to the text column.
    static let gap: CGFloat = Space.m
    /// Apple TV: the mockup's 640 pt card (look job 12); with Card picked,
    /// two cards and part of a third fit across.
    static let tvWidth: CGFloat = 640
    /// iPhone and iPad: a card is never narrower than this (the text column
    /// needs it) nor wider than `maxWidth`.
    static let minWidth: CGFloat = 320
    static let maxWidth: CGFloat = 480
    /// How much of the next card shows at the row's end, so the row reads
    /// as scrollable without cutting a card through its Resume button.
    static let peek: CGFloat = Space.xl
    /// Cards side by side.
    static let spacing: CGFloat = platformValue(tv: Space.l, touch: Space.m)
    /// The Resume capsule's height (iPhone, iPad); its touch area is
    /// `Size.minTarget`.
    static let actionHeight: CGFloat = platformValue(tv: 60, touch: 32)

    /// A card's width in a row `available` points wide. iPhone and iPad:
    /// as many whole cards as fit at `minWidth` or wider, sized so that
    /// after them and their gaps exactly `peek` points of the next card
    /// show; a card is never cut through the middle (iPad mini cut the
    /// second card through its Resume button). Every card in the row is the
    /// same width, also when there are only one or two.
    static func width(available: CGFloat) -> CGFloat {
        guard !Platform.isTV else { return tvWidth }
        guard available > 0 else { return minWidth }
        let room = available - peek
        let count = max(1, Int((room) / (minWidth + spacing)))
        let width = (room - CGFloat(count) * spacing) / CGFloat(count)
        return min(maxWidth, max(coverWidth * 3, width)).rounded(.down)
    }
}

/// Home's Continue Reading row as cards (`ContinueReadingStyle.card`,
/// Customize Home > Continue Reading): a titled row of wide cards, each with
/// a small cover, the chapter and page the profile is on, a progress bar
/// and Resume. Scrolls sideways like a poster shelf.
struct ContinueReadingCards: View {
    let title: String
    let series: [SeriesSummary]
    var identifier: String? = nil
    /// The row mixes servers: each card names its series' server.
    var showsServer = false
    var onRemove: (SeriesSummary) -> Void
    /// Opens the series page (the card itself).
    var onOpenSeries: (SeriesSummary) -> Void
    /// Opens the reader at the card's chapter (Resume).
    var onResume: (ReaderRoute) -> Void
    /// When set, the row has See All, which opens the row as a grid: on
    /// the header (iPhone, iPad) or as a tile after the last card (Apple TV).
    var onSeeAll: (() -> Void)? = nil
    /// The row's width, measured; 0 until the first layout.
    @State private var available: CGFloat = 0

    var body: some View {
        let width = ContinueCardMetrics.width(available: available)
        VStack(alignment: .leading, spacing: Platform.isMac ? Space.xs : 8) {
            ShelfHeader(title: title, identifier: identifier ?? title, onSeeAll: onSeeAll)
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: ContinueCardMetrics.spacing) {
                    ForEach(series) { item in
                        ContinueReadingCard(series: item, width: width, showsServer: showsServer && (!Platform.isMac || series.hasTwin(of: item)),
                                            onRemove: { onRemove(item) },
                                            onOpenSeries: { onOpenSeries(item) }, onResume: onResume)
                    }
                    #if os(tvOS)
                    // As tall as a card, shaped like a poster.
                    if let onSeeAll {
                        let height = ContinueCardMetrics.coverHeight + 2 * ContinueCardMetrics.padding
                        SeeAllPosterTile(title: title, identifier: identifier ?? title,
                                         width: (height / 1.5).rounded(), height: height, action: onSeeAll)
                    }
                    #endif
                }
                #if targetEnvironment(macCatalyst)
                .macBlock(series, isShelf: true)
                #endif
                // Lazy stacks can keep cells at their old size; rebuild (not on
                // the Mac, as in `SeriesShelf`).
                .id(Platform.isMac ? 0 : width)
                .padding(.vertical, platformValue(tv: 30, touch: Space.s))
            }
            .scrollIndicators(.never)
            .scrollClipDisabled()
            #if targetEnvironment(macCatalyst)
            .macRowArrows(step: width + ContinueCardMetrics.spacing, middle: Space.s + ContinueCardMetrics.padding + ContinueCardMetrics.coverHeight / 2)
            #endif
        }
        // minWidth 0: takes the width it's offered, never the cards' own.
        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
        .tvFocusSection()
        // Same identifiers as the poster row, so a test finds the row
        // whichever style is picked.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("shelfRow.\(identifier ?? title)")
    }
}

/// One Continue Reading card.
///
/// iPhone and iPad: the card opens the series page, and its Resume button
/// opens the reader where the profile left off. Apple TV: the card is one
/// focusable button that resumes reading; its long-press menu has Open
/// Series. Until the chapter is known (still loading, the server can't be
/// reached, or the series is blurred and needs the parental PIN) the card
/// shows where the series lives instead and opens the series page.
struct ContinueReadingCard: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary
    let width: CGFloat
    /// Names the server under the chapter line, so the same series on two
    /// servers can be told apart (a poster says it under its title).
    var showsServer = false
    var onRemove: () -> Void
    var onOpenSeries: () -> Void
    var onResume: (ReaderRoute) -> Void
    /// Apple TV's Play/Pause (`PlaySeriesHost`).
    @Environment(\.playSeries) private var playSeries
    /// The text column's height at the default text size (iPhone, iPad):
    /// title, place, bar and the capsule row. Grows with Dynamic Type, and
    /// the card with it once it passes the cover's height.
    @ScaledMetric(relativeTo: .headline) private var textHeight: CGFloat = 100

    private var key: ContinueCardStore.Key {
        ContinueCardStore.Key(profile: model.activeProfile.id, series: series.ref)
    }

    /// The series' chapters as the series page lists them, once loaded.
    private var detail: SeriesDetail? {
        // A blurred series tells nothing but its title until the PIN.
        guard !isLocked else { return nil }
        return model.continueCards.detail(for: key)?.filtered(by: model.releaseChoice(for: series.ref))
    }

    private var card: ContinueCard? { detail.flatMap(ContinueCard.init(detail:)) }

    private var isLocked: Bool { model.asksPIN(toOpen: series) }

    /// What Resume opens, or nil while the card can't open the reader.
    private var route: ReaderRoute? {
        guard let detail, let card else { return nil }
        #if os(iOS)
        // Offline, only a chapter on the device opens.
        if let downloads = model.downloads, downloads.isShowingSavedCopy(series.ref),
           !downloads.isReadableOffline(card.chapter) {
            return nil
        }
        #endif
        return ReaderRoute(series: series, chapters: detail.chapters, start: card.chapter, tags: detail.genres + (detail.tags ?? []),
                           continues: !card.chapter.isRead) // Read Again starts over
    }

    var body: some View {
        content
            .frame(width: width)
            .onAppear(perform: requestLibraryNameIfNeeded)
            // Again after every Home reload: reading moves the page.
            .task(id: CardLoad(key: key, generation: model.home.generation, isLocked: isLocked)) {
                guard !isLocked else { return }
                let ref = series.ref
                await model.continueCards.refresh(key) { [model] in try await model.seriesDetail(ref) }
            }
    }

    @ViewBuilder
    private var content: some View {
        let card = self.card
        let route = self.route
        #if os(tvOS)
        Button {
            if let route { onResume(route) } else { onOpenSeries() }
        } label: {
            face(card, action: route == nil ? nil : card?.action)
                // In the card button's own corners.
                .focusRing(in: RoundedRectangle(cornerRadius: Radius.poster))
        }
        .buttonStyle(.card)
        .accessibilityLabel(accessibilityTitle(card))
        .accessibilityValue(accessibilityValue(card))
        .accessibilityHint(route == nil ? "Opens the series" : "Opens the reader")
        .accessibilityIdentifier("continueCard.\(series.ref.seriesID)")
        // Play/Pause resumes too; while the chapter is still loading it
        // opens the reader once the series loads, never the series page.
        .onPlayButton {
            if let route { onResume(route) } else { playSeries?(series) }
        }
        .seriesMenu(series, title: [series.title]) {
            Button(action: onOpenSeries) {
                Label("Open Series", panelImage: "book")
            }
            .accessibilityIdentifier("continueCard.menu.openSeries")
            removeItem
        }
        #else
        ZStack(alignment: .bottomTrailing) {
            opener { face(card, action: route == nil ? nil : card?.action) }
            .accessibilityLabel(accessibilityTitle(card))
            .accessibilityValue(accessibilityValue(card))
            .accessibilityIdentifier("continueCard.\(series.ref.seriesID)")
            .seriesMenu(series, title: [series.title, placeLine(card), serverName]) { removeItem }
            #if targetEnvironment(macCatalyst)
            .macSelectable(series, radius: ContinueCardMetrics.radius)
            .help(series.title)
            #endif
            if let route, let card {
                // Over the label's hidden copy of the capsule, so the two
                // buttons aren't nested. The touch area is 44 pt tall.
                let reach = (Size.minTarget - ContinueCardMetrics.actionHeight) / 2
                Button {
                    onResume(route)
                } label: {
                    ActionCapsule(title: card.action)
                        .hoverFill(Capsule())
                        .padding(.vertical, reach)
                        .padding(.leading, reach)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDimButtonStyle(fills: false))
                .padding(.trailing, ContinueCardMetrics.padding)
                .padding(.bottom, ContinueCardMetrics.padding - reach)
                .accessibilityLabel("\(card.action) \(series.title)")
                .accessibilityIdentifier("continueCard.resume.\(series.ref.seriesID)")
            }
        }
        #endif
    }

    #if os(iOS)
    /// On the Mac a click selects (`macSelectable`).
    @ViewBuilder
    private func opener<Content: View>(@ViewBuilder label: () -> Content) -> some View {
        #if targetEnvironment(macCatalyst)
        label().accessibilityElement(children: .ignore)
        #else
        Button(action: onOpenSeries, label: label)
            .buttonStyle(PressDimButtonStyle())
        #endif
    }
    #endif

    /// The card's look: cover, title, where the profile is, the bar, and
    /// what's left (beside the action capsule on iPhone and iPad, above the
    /// bar on Apple TV; `action` nil: no capsule).
    private func face(_ card: ContinueCard?, action: String?) -> some View {
        HStack(alignment: .top, spacing: ContinueCardMetrics.gap) {
            PosterImage(url: series.coverURL, server: model.client(for: series.ref), title: "",
                        blurred: model.isBlurred(series))
                .frame(width: ContinueCardMetrics.coverWidth, height: ContinueCardMetrics.coverHeight)
                .clipShape(RoundedRectangle(cornerRadius: ContinueCardMetrics.coverRadius))
            VStack(alignment: .leading, spacing: 0) {
                Text(series.title)
                    .font(Self.titleFont)
                    .foregroundStyle(.primary)
                    .lineLimit(1) // full-text: long-press menu; Apple TV: opens the series page or the reader, which show it whole
                    #if targetEnvironment(macCatalyst)
                    .macSelectedName(series.ref)
                    #endif
                    .accessibilityIdentifier("continueCard.title.\(series.ref.seriesID)")
                Text(placeLine(card))
                    .font(Self.placeFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1) // full-text: long-press menu; Apple TV: opens the series page or the reader, which show it whole
                    .padding(.top, Space.xxs)
                    .accessibilityIdentifier("continueCard.place.\(series.ref.seriesID)")
                // Before the chapter is known the place line names it.
                if card != nil, let server = serverName {
                    Text(server)
                        .font(Self.serverFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1) // full-text: long-press menu; Apple TV: opens the series page or the reader, which show it whole
                        .padding(.top, Space.xxs)
                        .accessibilityIdentifier("continueCard.server.\(series.ref.seriesID)")
                }
                Spacer(minLength: Space.s)
                #if os(tvOS)
                // Pages left above the bar: beside Resume it didn't fit.
                remainingText(card)
                    .padding(.bottom, Space.xs)
                #endif
                TitleProgressBar(fraction: card?.fraction ?? 0)
                    .padding(.bottom, Space.s)
                HStack(spacing: Space.s) {
                    #if os(iOS)
                    remainingText(card)
                    Spacer(minLength: 0)
                    #endif
                    if let action {
                        ActionCapsule(title: action)
                            #if os(iOS)
                            // The real button sits on top (`content`).
                            .hidden()
                            #endif
                    }
                }
                // The same height with or without the capsule.
                .frame(minHeight: ContinueCardMetrics.actionHeight)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            #if os(tvOS)
            // The mockup's text inset inside the card's frame.
            .padding(.vertical, Space.s)
            .padding(.trailing, Space.s)
            #endif
        }
        // The cover's height, so the capsule row ends on the cover's bottom
        // edge; taller only when large text needs it.
        .frame(height: max(ContinueCardMetrics.coverHeight, platformValue(tv: 0, touch: textHeight)), alignment: .top)
        .padding(ContinueCardMetrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        #if os(iOS)
        .background(Color(uiColor: .secondarySystemBackground),
                    in: RoundedRectangle(cornerRadius: ContinueCardMetrics.radius))
        .contentShape(RoundedRectangle(cornerRadius: ContinueCardMetrics.radius))
        #endif
        // Apple TV: the card button's own platter is the surface; a second
        // rounded fill under it showed a darker crescent in each corner.
        // Rows that fill right to left flip only the layout, not the text.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Under the title: the chapter and page, or, until that's known, the
    /// server and library like a Home poster.
    private func placeLine(_ card: ContinueCard?) -> String {
        if Platform.isMac { return detail?.placeLine() ?? " " }
        if let card { return card.place }
        let server = model.posterServerLabel == .off ? nil : model.state.server(series.ref.serverID)?.name
        let library = model.libraryNames.name(server: series.ref.serverID, library: series.libraryID)
        let place = [server, library == server ? nil : library].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return place.isEmpty ? " " : place
    }

    private func requestLibraryNameIfNeeded() {
        guard series.libraryID != nil,
              model.libraryNames.name(server: series.ref.serverID, library: series.libraryID) == nil,
              let server = model.state.server(series.ref.serverID) else { return }
        model.libraryNames.request(server: server.id, client: model.client(for: server))
    }

    private func accessibilityTitle(_ card: ContinueCard?) -> String {
        guard let card else { return series.title }
        return [series.title, card.place, serverName].compactMap { $0 }.joined(separator: ", ")
    }

    private func accessibilityValue(_ card: ContinueCard?) -> String {
        var parts: [String] = []
        let blurNote = model.blurNote(series)
        if !blurNote.isEmpty { parts.append(blurNote) }
        if let remaining = card?.remaining { parts.append(remaining) }
        return parts.joined(separator: ", ")
    }

    /// The card's own item in the shared series menu.
    private var removeItem: some View {
        Button(role: .destructive, action: onRemove) {
            Label("Remove from Continue Reading", panelImage: "minus.circle")
        }
        .accessibilityIdentifier("poster.menu.removeFromContinueReading")
    }

    private static var titleFont: Font {
        #if os(tvOS)
        AppFont.ui(.headline, weight: .semibold)
        #else
        .headline
        #endif
    }

    private static var placeFont: Font {
        #if os(tvOS)
        TextStyle.detail
        #else
        .callout
        #endif
    }

    private func remainingText(_ card: ContinueCard?) -> some View {
        Text(card?.remaining ?? " ")
            .font(Self.remainingFont)
            #if os(tvOS)
            // Pages left is reading progress: orange.
            .foregroundStyle(AppColor.accentText)
            #else
            .foregroundStyle(.secondary)
            #endif
            .lineLimit(1) // full-text: fixed label
            // "12 chapters left" beside Read Again on a narrow card.
            .minimumScaleFactor(platformValue(tv: 1, touch: 0.85))
            .accessibilityIdentifier("continueCard.remaining.\(series.ref.seriesID)")
    }

    private static var remainingFont: Font {
        #if os(tvOS)
        TextStyle.detail(weight: .semibold)
        #else
        .caption.weight(.semibold)
        #endif
    }

    private static var serverFont: Font {
        #if os(tvOS)
        TextStyle.detail
        #else
        .caption
        #endif
    }

    /// The series' server, when the row mixes servers and Customize Home
    /// doesn't turn server names off.
    private var serverName: String? {
        guard showsServer, model.posterServerLabel != .off else { return nil }
        return model.state.server(series.ref.serverID)?.name
    }
}

/// When a card loads its chapter: for a new series or profile, after each
/// Home reload, and once a blurred series is unlocked.
private struct CardLoad: Hashable {
    let key: ContinueCardStore.Key
    let generation: Int
    let isLocked: Bool
}

/// "▶ Resume" in a filled capsule. iPhone and iPad: the Resume button's
/// label, in the app's tint. Apple TV: a label on the card, which is the
/// button, in the filled-button colours (the mockup's Home card).
/// The Read / Resume play capsule (the Continue card's; a list's Read).
struct ActionCapsule: View {
    let title: String

    var body: some View {
        Label(title, panelImage: "play.fill")
            .labelStyle(.titleAndIcon)
            .font(Self.font)
            .lineLimit(1) // full-text: fixed label
            .fixedSize()
            .padding(.horizontal, platformValue(tv: Space.m, touch: Space.m)) // margin-ok: inside a capsule
            .frame(height: ContinueCardMetrics.actionHeight)
            #if os(tvOS)
            .foregroundStyle(AppColor.onTintFill)
            .background(AppColor.tintFill, in: Capsule())
            #else
            .foregroundStyle(.white)
            .background(.tint, in: Capsule())
            #endif
    }

    private static var font: Font {
        #if os(tvOS)
        TextStyle.detail(weight: .semibold)
        #else
        .callout.weight(.semibold)
        #endif
    }
}
