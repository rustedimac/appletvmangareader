import SwiftUI
import MangaCore

/// Sizes of a Continue Reading card. The corner radii are concentric: the
/// cover's radius is the card's minus the padding between them.
enum ContinueCardMetrics {
    /// Card edge to the cover and the text.
    static let padding: CGFloat = Space.m
    /// The card's corners (iPhone, iPad). Apple TV's card button draws its
    /// own.
    static let radius: CGFloat = Radius.panel
    static var coverRadius: CGFloat { platformValue(tv: Radius.small, touch: radius - padding) }
    static let coverWidth: CGFloat = platformValue(tv: 150, touch: 76)
    static var coverHeight: CGFloat { coverWidth * 1.5 }
    /// Cover to the text column.
    static let gap: CGFloat = Space.m
    /// The widest a card gets: about two lines of a phone's width, so an
    /// iPad shows several side by side.
    static let maxWidth: CGFloat = platformValue(tv: 760, touch: 400)
    /// How much of the next card shows at the row's end, when a card would
    /// otherwise fill the row (iPhone in portrait).
    static let peek: CGFloat = Space.xl
    /// Cards side by side.
    static let spacing: CGFloat = platformValue(tv: Space.l, touch: Space.m)
    /// The Resume capsule's height (iPhone, iPad); its touch area is
    /// `Size.minTarget`.
    static let actionHeight: CGFloat = platformValue(tv: 50, touch: 32)

    /// A card's width in a row `available` points wide holding `count`
    /// cards: the whole row for a single card, else enough less that the
    /// next card peeks in, and never wider than `maxWidth`.
    static func width(available: CGFloat, count: Int) -> CGFloat {
        guard available > 0 else { return maxWidth }
        let fitted = count > 1 ? available - spacing - peek : available
        return min(maxWidth, max(coverWidth * 3, fitted)).rounded(.down)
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
    var onRemove: (SeriesSummary) -> Void
    /// Opens the series page (the card itself).
    var onOpenSeries: (SeriesSummary) -> Void
    /// Opens the reader at the card's chapter (Resume).
    var onResume: (ReaderRoute) -> Void
    /// The row's width, measured; 0 until the first layout.
    @State private var available: CGFloat = 0

    var body: some View {
        let width = ContinueCardMetrics.width(available: available, count: series.count)
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.headline).foregroundStyle(.secondary)
                .accessibilityIdentifier("shelf.\(identifier ?? title)")
            ScrollView(.horizontal) {
                LazyHStack(alignment: .top, spacing: ContinueCardMetrics.spacing) {
                    ForEach(series) { item in
                        ContinueReadingCard(series: item, width: width, onRemove: { onRemove(item) },
                                            onOpenSeries: { onOpenSeries(item) }, onResume: onResume)
                    }
                }
                // Lazy stacks can keep cells at their old size; rebuild.
                .id(width)
                .padding(.vertical, platformValue(tv: 30, touch: Space.s))
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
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
    var onRemove: () -> Void
    var onOpenSeries: () -> Void
    var onResume: (ReaderRoute) -> Void
    @State private var markError: String?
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

    private var isLocked: Bool { model.isBlurred(series) && model.hasParentalPIN }

    /// What Resume opens, or nil while the card can't open the reader.
    private var route: ReaderRoute? {
        guard let detail, let card else { return nil }
        #if os(iOS)
        // Offline, only a downloaded chapter opens.
        if let downloads = model.downloads, downloads.isShowingSavedCopy(series.ref),
           !downloads.isDownloaded(card.chapter) {
            return nil
        }
        #endif
        return ReaderRoute(series: series, chapters: detail.chapters, start: card.chapter)
    }

    var body: some View {
        content
            .frame(width: width)
            .alert("Couldn't mark as unread", isPresented: Binding(get: { markError != nil }, set: { if !$0 { markError = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(markError ?? "")
            }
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
        }
        .buttonStyle(.card)
        .accessibilityLabel(accessibilityTitle(card))
        .accessibilityValue(accessibilityValue(card))
        .accessibilityHint(route == nil ? "Opens the series" : "Opens the reader")
        .accessibilityIdentifier("continueCard.\(series.ref.seriesID)")
        .contextMenu {
            Button(action: onOpenSeries) {
                Label("Open Series", systemImage: "book")
            }
            .accessibilityIdentifier("continueCard.menu.openSeries")
            menuItems
        }
        #else
        ZStack(alignment: .bottomTrailing) {
            Button(action: onOpenSeries) {
                face(card, action: route == nil ? nil : card?.action)
            }
            .buttonStyle(PressDimButtonStyle())
            .accessibilityLabel(accessibilityTitle(card))
            .accessibilityValue(accessibilityValue(card))
            .accessibilityIdentifier("continueCard.\(series.ref.seriesID)")
            .contextMenu { menuItems }
            if let route, let card {
                // Over the label's hidden copy of the capsule, so the two
                // buttons aren't nested. The touch area is 44 pt tall.
                let reach = (Size.minTarget - ContinueCardMetrics.actionHeight) / 2
                Button {
                    onResume(route)
                } label: {
                    ActionCapsule(title: card.action)
                        .padding(.vertical, reach)
                        .padding(.leading, reach)
                        .contentShape(Rectangle())
                }
                .buttonStyle(PressDimButtonStyle())
                .padding(.trailing, ContinueCardMetrics.padding)
                .padding(.bottom, ContinueCardMetrics.padding - reach)
                .accessibilityLabel("\(card.action) \(series.title)")
                .accessibilityIdentifier("continueCard.resume.\(series.ref.seriesID)")
            }
        }
        #endif
    }

    /// The card's look: cover, title, where the profile is, the bar, and
    /// what's left beside the action capsule (`action` nil: no capsule).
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
                    .lineLimit(1)
                    .accessibilityIdentifier("continueCard.title.\(series.ref.seriesID)")
                Text(placeLine(card))
                    .font(Self.placeFont)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.top, Space.xxs)
                    .accessibilityIdentifier("continueCard.place.\(series.ref.seriesID)")
                Spacer(minLength: Space.s)
                TitleProgressBar(fraction: card?.fraction ?? 0)
                    .padding(.bottom, Space.s)
                HStack(spacing: Space.s) {
                    Text(card?.remaining ?? " ")
                        .font(Self.remainingFont)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .accessibilityIdentifier("continueCard.remaining.\(series.ref.seriesID)")
                    Spacer(minLength: 0)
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
        }
        // The cover's height, so the capsule row ends on the cover's bottom
        // edge; taller only when large text needs it.
        .frame(height: max(ContinueCardMetrics.coverHeight, platformValue(tv: 0, touch: textHeight)), alignment: .top)
        .padding(ContinueCardMetrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Self.surface, in: RoundedRectangle(cornerRadius: ContinueCardMetrics.radius))
        .contentShape(RoundedRectangle(cornerRadius: ContinueCardMetrics.radius))
        // Rows that fill right to left flip only the layout, not the text.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// Under the title: the chapter and page, or, until that's known, the
    /// server and library like a Home poster.
    private func placeLine(_ card: ContinueCard?) -> String {
        if let card { return card.place }
        let server = model.posterServerLabel == .off ? nil : model.state.server(series.ref.serverID)?.name
        let library = model.libraryNames.name(server: series.ref.serverID, library: series.libraryID)
        let place = [server, library].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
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
        return "\(series.title), \(card.place)"
    }

    private func accessibilityValue(_ card: ContinueCard?) -> String {
        var parts: [String] = []
        if isLocked || model.isBlurred(series) { parts.append("blurred, needs the parental PIN") }
        if let remaining = card?.remaining { parts.append(remaining) }
        return parts.joined(separator: ", ")
    }

    @ViewBuilder
    private var menuItems: some View {
        Button(role: .destructive, action: onRemove) {
            Label("Remove from Continue Reading", systemImage: "minus.circle")
        }
        .accessibilityIdentifier("poster.menu.removeFromContinueReading")
        Button {
            Task {
                do {
                    try await model.markSeriesUnread(series.ref)
                } catch {
                    markError = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                }
            }
        } label: {
            Label("Mark Series as Unread", systemImage: "circle")
        }
        .accessibilityIdentifier("poster.menu.seriesUnread")
    }

    private static var titleFont: Font {
        #if os(tvOS)
        .body.weight(.semibold)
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

    private static var remainingFont: Font {
        #if os(tvOS)
        TextStyle.detail
        #else
        .caption.weight(.semibold)
        #endif
    }

    /// The card's fill: the system's raised surface on iPhone and iPad, a
    /// quiet platter on Apple TV. Follows Light and Dark.
    private static var surface: AnyShapeStyle {
        #if os(tvOS)
        AnyShapeStyle(.quaternary)
        #else
        AnyShapeStyle(Color(uiColor: .secondarySystemBackground))
        #endif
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
/// button; flat, so it doesn't read as a second control.
private struct ActionCapsule: View {
    let title: String

    var body: some View {
        Label(title, systemImage: "play.fill")
            .labelStyle(.titleAndIcon)
            .font(Self.font)
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, platformValue(tv: Space.m, touch: Space.m)) // margin-ok: inside a capsule
            .frame(height: ContinueCardMetrics.actionHeight)
            #if os(tvOS)
            .foregroundStyle(.primary)
            .background(.quaternary, in: Capsule())
            #else
            .foregroundStyle(.white)
            .background(.tint, in: Capsule())
            #endif
    }

    private static var font: Font {
        #if os(tvOS)
        TextStyle.detail.weight(.semibold)
        #else
        .callout.weight(.semibold)
        #endif
    }
}
