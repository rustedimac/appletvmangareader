import SwiftUI
import MangaCore
#if os(iOS)
import UIKit
#endif

/// What series detail hands to the reader.
struct ReaderRoute: Identifiable {
    let id = UUID()
    let series: SeriesSummary
    let chapters: [Chapter]
    let start: Chapter
    /// Page to open at (a bookmark). Nil resumes saved progress.
    var startPage: Int? = nil
    /// A book bookmark's place in section `startPage` (`Bookmark.bookOffset`).
    var startBookOffset: Int? = nil
    /// The series' genres and tags, when the caller has them (4-Koma Tag Only).
    var tags: [String]? = nil
}

/// Presents the reader full screen from series detail.
struct ReaderHost: View {
    let route: ReaderRoute

    var body: some View {
        ReaderView(series: route.series, chapters: route.chapters, start: route.start, startPage: route.startPage,
                   startBookOffset: route.startBookOffset, seriesTags: route.tags)
            .opened(from: route.id)
            .closesIntoOnDeck(route.series.ref)
            // The reader draws its bars in the page's scheme
            // (`readerChrome`); it needs the app's look for Automatic.
            .readerKnowsAppLook()
    }
}

extension EnvironmentValues {
    /// Who opened the cover this is in (`opened(from:)`), or who a link's
    /// cover is for (`DeepLinkRoute.profile`).
    @Entry var openedBy: UUID? = nil
}

/// Keeps who opened a cover, by its route's id.
private struct OpenedBy: ViewModifier {
    let route: UUID
    @Environment(AppModel.self) private var model
    @Environment(\.openedBy) private var outer

    func body(content: Content) -> some View {
        content.environment(\.openedBy, outer ?? model.opener(of: route))
    }
}

extension View {
    /// For a cover that can show a reader. When the profile changes, SwiftUI
    /// builds the cover's content once more as it goes away with the tabs;
    /// by then someone else is active, and that reader mustn't open.
    func opened(from route: UUID) -> some View { modifier(OpenedBy(route: route)) }

    /// iPhone/iPad: the reader closes into the On Deck bar, however it was
    /// opened (`OnDeckCloseHost`).
    func closesIntoOnDeck(_ series: SeriesRef) -> some View {
        #if os(iOS)
        modifier(OnDeckCloseHost(series: series))
        #else
        self
        #endif
    }
}
