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
    /// The series' genres and tags, when the caller has them (Panel by Panel).
    var tags: [String]? = nil
    var continues = false
}

/// Something that opens a reader (`readerCover`).
protocol OpensReader: Identifiable {
    /// The series it reads; nil when it opens something else.
    var readerSeries: SeriesRef? { get }
    /// Who it opens for, when that isn't who reads now.
    var readerProfile: UUID? { get }
    /// Continues the series, not a chapter somebody picked: on the Mac a
    /// window that has it open only comes forward, wherever it has got to.
    var continues: Bool { get }
}

extension OpensReader {
    var readerProfile: UUID? { nil }
}

extension ReaderRoute: OpensReader {
    var readerSeries: SeriesRef? { series.ref }
}

extension View {
    /// Opens `reader` for `item`: full screen over this page, or on the Mac
    /// in the series' own window (docs/MAC.md, "Reading windows").
    func readerCover<Item: OpensReader, Reader: View>(item: Binding<Item?>, onDismiss: (() -> Void)? = nil,
                                                      @ViewBuilder reader: @escaping (Item) -> Reader) -> some View {
        #if targetEnvironment(macCatalyst)
        modifier(MacReaderOpener(item: item, onDismiss: onDismiss, reader: reader))
        #else
        fullScreenCover(item: item, onDismiss: onDismiss, content: reader)
        #endif
    }
}

/// The Mac: what the panels beside the page take on each side.
struct ReaderSides: Equatable {
    var leading: CGFloat = 0
    var trailing: CGFloat = 0
    var width: CGFloat { leading + trailing }
}

extension EnvironmentValues {
    /// The Mac: the reader has a window of its own, whose buttons close it.
    @Entry var readerIsInWindow = false
    /// The Mac: a window too narrow for two bars has one, along the top.
    @Entry var readerBarIsSmall = false
    /// The reader's bars are up, over the page (`readerBarsDocked` aren't).
    @Entry var readerBarsAreUp = false
    /// The Mac, outside full screen: the bars are rows above and below the
    /// page, always there, and never cover it.
    @Entry var readerBarsDocked = false
    /// The bars look like those rows: also in full screen, where they come in
    /// over the page from its top and bottom edge (`ReaderStrips`).
    @Entry var readerBarsAreRows = false
    /// They're away, past those edges.
    @Entry var readerRowsAreAway = false
    /// What those rows stand on: the page's own background.
    @Entry var readerBarGround = Color.clear
}

/// `dismiss` for the readers and what leads to them. On the Mac it closes the
/// reading window through its scene: `dismiss` does nothing while that's the
/// app's only window.
@MainActor @propertyWrapper
struct ReaderDismiss: DynamicProperty {
    @Environment(\.dismiss) private var dismiss
    #if targetEnvironment(macCatalyst)
    @Environment(\.readerIsInWindow) private var isInWindow
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?
    #endif

    var wrappedValue: () -> Void {
        #if targetEnvironment(macCatalyst)
        if isInWindow, let window { return { window.closeWindow() } }
        #endif
        return { dismiss() }
    }
}

/// Presents the reader full screen from series detail.
struct ReaderHost: View {
    let route: ReaderRoute

    var body: some View {
        ReaderView(series: route.series, chapters: route.chapters, start: route.start, startPage: route.startPage,
                   startBookOffset: route.startBookOffset, seriesTags: route.tags)
            .opened(from: route.id)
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
}

/// A chapter opened from a row (a bookmark, a new chapter, a saved word, a
/// server's reading list), not from its series' page: the PIN first where the
/// series asks.
struct ChapterReader: View {
    @Environment(AppModel.self) private var model
    @ReaderDismiss private var dismiss
    let route: ReaderRoute

    var body: some View {
        if model.asksPIN(toOpen: route.series) {
            PINGate(reason: "Enter the parental PIN to open \(route.series.title).", onCancel: { dismiss() }) { ReaderHost(route: route) }
                #if os(tvOS)
                .tvCoverGround()
                #endif
        } else {
            ReaderHost(route: route)
        }
    }
}
