#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Contents > Chapters: a manga's chapters, a PDF's own ones first. A number
/// typed goes to that chapter.
struct MacChapterList: View {
    let window: MacReadingWindowModel
    let session: ReaderSession
    /// With what's read by now; the session's are as the reader opened.
    @State private var chapters: [Chapter] = []
    @State private var typed = TypedWord()
    @State private var goesTo: String?
    @State private var deleting: Chapter?
    @State private var failure: String?

    private var model: AppModel { session.model }

    var body: some View {
        let stops = session.hasOutline ? session.outlineStops : []
        let stop = session.currentOutlineStop?.index ?? stops.first?.index
        ContentsList(current: stops.isEmpty ? session.chapter.id : stop.map { "outline.\($0)" }, isOpen: window.isOpen(.contents), goesTo: $goesTo) {
            if !stops.isEmpty {
                ContentsHeading("In This Book")
                ForEach(stops, id: \.index) { item in
                    ContentsRow(title: item.title, level: item.level, isCurrent: item.index == stop, detail: "\(item.page + 1)") {
                        session.jump(toPage: item.page)
                    }
                    .id("outline.\(item.index)")
                }
                ContentsHeading("All Chapters")
            }
            ForEach(chapters) { chapter in
                Row(session: session, chapter: chapter) { open(chapter) }
                    .contextMenu { menu(chapter).menuInk() }
                    .id(chapter.id)
            }
        }
        .background {
            ReaderChangeWatcher(value: { marks }, initial: true) { _ in chapters = applied }
        }
        .onAppear {
            window.typesNumber = { digits in
                guard typed.type(digits, at: CACurrentMediaTime()) != nil else { return }
                goesTo = session.chapters.numbered(typed.text)?.id
            }
        }
        .onDisappear { window.typesNumber = nil }
        .confirmDestructive("Delete 1 downloaded chapter?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            action: "Delete Download", actionID: "reader.contents.deleteDownload") { [deleting] in
            if let deleting { model.downloads?.delete([deleting]) }
        }
        .alert("Something went wrong", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }

    private func open(_ chapter: Chapter) {
        session.isMenuPresented = false // the popover's
        guard chapter.id != session.chapter.id else { return }
        Task { await session.load(chapter: chapter) }
    }

    /// Changes with a chapter read or marked, not with every page.
    private var marks: SeriesProgress? {
        guard var marks = model.state.progress(session.series.ref, profile: model.activeProfile.id) else { return nil }
        (marks.page, marks.updatedAt, marks.placeAt, marks.pending) = (0, .distantPast, nil, [])
        return marks
    }

    private var applied: [Chapter] {
        model.state.applyingLocalProgress(to: SeriesDetail(summary: session.series, synopsis: nil, authors: [], genres: [], status: nil, chapters: session.chapters),
                                          profile: model.activeProfile.id).chapters
    }

    @ViewBuilder private func menu(_ chapter: Chapter) -> some View {
        let before = chapters.prefix { $0.id != chapter.id }.filter { !$0.isRead }
        FullTextSection(chapter.title)
        ChapterMenuItems(chapter: chapter, hasUnreadBefore: !before.isEmpty,
                         markRead: { mark([chapter], .read) }, markUnread: { mark([chapter], .unread) }, markPreviousRead: { mark(before, .read) },
                         prefix: "reader.contents.chapter", read: { open(chapter) })
            .environment(\.chapterDownload, download(chapter))
    }

    private func mark(_ chapters: [Chapter], _ kind: ReadMarkUndo.Kind) {
        let ref = session.series.ref, mark = model.readMark(kind, chapters, of: ref, libraryID: session.series.libraryID)
        run {
            if kind == .read { try await model.markRead(chapters, in: ref, libraryID: session.series.libraryID) } else { try await model.markUnread(chapters, in: ref) }
            model.offerUndo("Marked \(chapters.count == 1 ? "1 chapter" : "\(chapters.count.formatted()) chapters") \(kind == .read ? "read" : "unread")", of: [mark])
        }
    }

    private func download(_ chapter: Chapter) -> ChapterDownloadContext? {
        guard let downloads = model.downloads else { return nil }
        let offline = downloads.isShowingSavedCopy(session.series.ref)
        return ChapterDownloadContext(state: downloads.rowState(for: chapter), canDownload: downloads.canDownload && !offline && !BooksLibrary.isBooks(session.series.ref.serverID),
                                      isAvailable: !offline || downloads.isReadableOffline(chapter),
                                      download: { run { downloads.download([chapter], of: try await model.seriesDetail(session.series.ref)) } },
                                      delete: { if downloads.rowState(for: chapter) == .downloaded { deleting = chapter } else { downloads.delete([chapter]) } },
                                      retry: { downloads.retry(chapter) })
    }

    private func run(_ action: @escaping () async throws -> Void) {
        Task {
            do { try await action() } catch { failure = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription }
        }
    }

    /// Its own view: a page turned draws only the open chapter's again.
    private struct Row: View {
        let session: ReaderSession
        let chapter: Chapter
        let action: () -> Void

        var body: some View {
            let isCurrent = chapter.id == session.chapter.id
            ContentsRow(title: chapter.title, isCurrent: isCurrent, isRead: chapter.isRead, detail: detail(isCurrent), action: action)
        }

        /// "14 of 20", where it's begun; none on its finished card, which has the tick.
        private func detail(_ isCurrent: Bool) -> String? {
            if isCurrent, session.edge == .end, chapter.isRead { return nil }
            if isCurrent { return session.pageCount > 0 ? "\(session.currentPage + 1) of \(session.pageCount)" : nil }
            if case .inProgress(let page, _) = chapter.readState, chapter.pageCount > 0 { return "\(page) of \(chapter.pageCount)" }
            return nil
        }
    }
}
#endif
