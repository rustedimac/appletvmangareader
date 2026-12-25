import SwiftUI
import MangaCore

/// Apple TV: the remote's Play/Pause does what Select does wherever Select
/// opens a chapter, and on anything that opens a series page (a poster, a
/// list row, a History or Stats row) it opens the reader straight away at
/// the chapter the series page's Continue button would (Start Reading on a
/// new series). Menu closes the reader back to the screen it was opened
/// from, never the series page (John, 2026-12-09: "the consistency is the
/// key").
///
/// The reader for a series opens from `PlaySeriesHost`, put once at the
/// top of the tabs and once in a Top Shelf link's own cover, so it stays up
/// while the screen behind it reloads (Home moves the series to the front
/// of Continue Reading as soon as reading starts). docs/CONTROLS.md, "Play
/// on posters and chapters".

/// Opens the reader for a series from anywhere under a `PlaySeriesHost`.
struct PlaySeriesAction {
    let open: (SeriesSummary) -> Void
    func callAsFunction(_ series: SeriesSummary) { open(series) }
}

private struct PlaySeriesKey: EnvironmentKey {
    static let defaultValue: PlaySeriesAction? = nil
}

// Apple TV Search hosts its page apart: a value read under it must also be
// passed in `TVSearchField.hosted` (that list is kept by hand).
extension EnvironmentValues {
    /// Set by `PlaySeriesHost`; nil where no reader can open (iPhone and
    /// iPad, which have no Play button).
    var playSeries: PlaySeriesAction? {
        get { self[PlaySeriesKey.self] }
        set { self[PlaySeriesKey.self] = newValue }
    }
}

extension View {
    /// Apple TV: Play/Pause runs `action` while this view has focus. Use it
    /// on a control whose Select opens a chapter, with the same action.
    /// Nothing on iPhone and iPad.
    @ViewBuilder func onPlayButton(perform action: @escaping () -> Void) -> some View {
        #if os(tvOS)
        onPlayPauseCommand(perform: action)
        #else
        self
        #endif
    }

    /// Apple TV: Play/Pause on this poster or row opens the reader for
    /// `series` (`PlaySeriesHost`). Use it on anything whose Select opens
    /// the series page. Nothing for nil, and nothing on iPhone and iPad.
    @ViewBuilder func playOpensReader(_ series: SeriesSummary?) -> some View {
        #if os(tvOS)
        if let series {
            modifier(PlayOpensReader(series: series))
        } else {
            self
        }
        #else
        self
        #endif
    }

    /// Lets the posters and rows inside open the reader with Play/Pause,
    /// presented full screen from here. Nothing on iPhone and iPad.
    @ViewBuilder func playSeriesHost() -> some View {
        #if os(tvOS)
        modifier(PlaySeriesHost())
        #else
        self
        #endif
    }
}

#if os(tvOS)
private struct PlayOpensReader: ViewModifier {
    let series: SeriesSummary
    @Environment(\.playSeries) private var playSeries

    func body(content: Content) -> some View {
        content.onPlayPauseCommand { playSeries?(series) }
    }
}

/// Presents `PlayReaderView` full screen over whatever is on screen.
private struct PlaySeriesHost: ViewModifier {
    @State private var request: PlayRequest?

    func body(content: Content) -> some View {
        content
            .environment(\.playSeries, PlaySeriesAction { series in
                // A second press while one is opening is the same request.
                guard request == nil else { return }
                request = PlayRequest(series: series)
            })
            .fullScreenCover(item: $request) { request in
                PlayReaderView(series: request.series)
                    .opened(from: request.id)
                    // tvOS gives a full-screen cover no background of its
                    // own: the screen behind showed through while the
                    // series loaded (as DeepLinkHost found). The tvOS app
                    // is dark only.
                    .background(Color.black.ignoresSafeArea())
            }
    }
}

#endif

/// A series to open the reader for: from Play on Apple TV, or a list's
/// Start Reading.
struct PlayRequest: Identifiable {
    let id = UUID()
    let series: SeriesSummary
    /// A list's Start Reading: after each series' last chapter (or the
    /// list's number of chapters), reading moves on to the list's next series.
    var queue: ListPlayQueue? = nil
}

extension PlayRequest: OpensReader {
    var readerSeries: SeriesRef? { series.ref }
    // A list's Start Reading brings the list's order along.
    var continues: Bool { queue == nil }
}

/// Loads the series, then shows the reader at its Continue chapter, asking
/// for the parental PIN first on a Blurred and Locked series. Menu (✕ on iPhone and
/// iPad) while it loads, or on its message, goes back to where Play or
/// Start Reading was pressed.
struct PlayReaderView: View {
    /// The series to open first.
    let first: SeriesSummary
    /// A list's Start Reading: what comes after each series.
    var queue: ListPlayQueue?

    @Environment(AppModel.self) private var model
    @ReaderDismiss private var dismiss
    @State private var detail: SeriesDetail?
    @State private var errorMessage: String?
    /// The series open now: `first`, then each next one in the list.
    @State private var playing: SeriesSummary?

    init(series: SeriesSummary, queue: ListPlayQueue? = nil) {
        self.first = series
        self.queue = queue
    }

    private var series: SeriesSummary { playing ?? first }

    var body: some View {
        Group {
            if let detail {
                content(detail)
            } else if let errorMessage {
                BrowseMessage(title: "Couldn't open this series", message: errorMessage,
                              systemImage: "exclamationmark.triangle") { Task { await load() } }
                    .modalExit(identifier: "play.close") { dismiss() }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("play.loading")
                    .modalExit(identifier: "play.close") { dismiss() }
            }
        }
        // No accessibilityIdentifier on this Group: it would land on each
        // child and replace theirs (the reader's "reader.paged").
        // A new series is a new reader and a new load.
        .id(series.ref)
        .task(id: series.ref) { await load() }
        .environment(\.readerUpNext, upNext)
    }

    /// In a list's Start Reading: the list's next series once this one's
    /// last chapter (or the list's Move to Next Series count) is open, which opens at its Continue chapter (the first
    /// unread one) in place of this reader.
    private var upNext: ReaderUpNext? {
        guard let queue else { return nil }
        let current = series.ref
        return ReaderUpNext(next: { [model] in model.listPlayNext(queue, after: current) },
                            open: { next in
                                detail = nil
                                errorMessage = nil
                                playing = next
                                #if targetEnvironment(macCatalyst)
                                MacReaders.shared.movedOn(from: first.ref)
                                #endif
                            },
                            moveOnAfter: model.listMoveOnAfter(queue.list))
    }

    @ViewBuilder
    private func content(_ detail: SeriesDetail) -> some View {
        // The chapters the series page lists (the picked release), and the
        // one its Continue button opens.
        let shown = detail.filtered(by: model.releaseChoice(for: series.ref))
        let summary = summary(detail)
        if let chapter = shown.continueAction?.chapter {
            if model.asksPIN(toOpen: summary) {
                PINGate(reason: "Enter the parental PIN to open \(summary.title).", onCancel: { dismiss() }) {
                    reader(summary, chapters: shown.chapters, start: chapter)
                }
            } else {
                reader(summary, chapters: shown.chapters, start: chapter)
            }
        } else {
            BrowseMessage(title: "No chapters yet", message: "\(summary.title) has no chapters to read.")
                .modalExit(identifier: "play.close") { dismiss() }
        }
    }

    private func reader(_ series: SeriesSummary, chapters: [Chapter], start: Chapter) -> some View {
        ReaderHost(route: ReaderRoute(series: series, chapters: chapters, start: start))
    }

    /// The poster's summary (it has the library id and cover), with a
    /// better title from the server when there is one, as the series page
    /// does.
    private func summary(_ detail: SeriesDetail) -> SeriesSummary {
        var s = series
        s.title = detail.summary.title.isEmpty ? s.title : detail.summary.title
        s.coverURL = s.coverURL ?? detail.summary.coverURL
        s.libraryID = s.libraryID ?? detail.summary.libraryID
        // The detail's level is fresh; the poster's may predate a new lock.
        s.filterLevel = max(s.filterLevel, detail.summary.filterLevel)
        return s
    }

    private func load() async {
        errorMessage = nil
        do {
            detail = try await model.seriesDetail(series.ref)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
