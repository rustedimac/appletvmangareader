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
            .closesIntoOnDeck(route.series.ref)
            // The reader draws its bars in the page's scheme
            // (`readerChrome`); it needs the app's look for Automatic.
            .readerKnowsAppLook()
    }
}

extension View {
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
