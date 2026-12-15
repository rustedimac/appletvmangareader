import MangaCore
import SwiftUI

/// Share Book… (docs/BOOKS-AND-PDF.md, "Share Book…"): a book chapter's
/// original EPUB or PDF in the system share sheet, so Books, Files or Mail
/// can take it. Offered in the chapter hold menu, the book reader's options
/// and, for a PDF read as pages, the image reader's Share menu.
///
/// The file comes from the device when a download already holds it, and
/// otherwise from the server, with a progress bar. It is written to a
/// temporary folder under "Series – Chapter.epub" and deleted once the
/// share sheet closes.
struct BookShareRequest: Identifiable {
    let id = UUID()
    let chapter: Chapter
    let seriesTitle: String
    let server: MangaServer
    /// The downloaded EPUB, when there is one.
    let downloaded: URL?
}

extension AppModel {
    /// Whether Share Book… is offered for `chapter`: an EPUB or PDF that its
    /// server hands out whole (not picture chapters, comic archives, text
    /// books or Kavita EPUBs). Cheap: no disk or network.
    func offersBookShare(_ chapter: Chapter) -> Bool {
        guard let server = client(for: chapter.seriesRef) else { return false }
        return BookExport.offers(chapter, on: server)
    }

    /// Share Book… for `chapter`, or nil where there's nothing to share.
    /// A downloaded EPUB is shared from the device.
    func bookShare(_ chapter: Chapter, seriesTitle: String) -> BookShareRequest? {
        guard let server = client(for: chapter.seriesRef)?.unfiltered, BookExport.offers(chapter, on: server) else {
            return nil
        }
        return BookShareRequest(chapter: chapter, seriesTitle: seriesTitle, server: server,
                                downloaded: downloads?.bookFile(for: chapter))
    }
}

extension View {
    /// Presents Share Book… while `request` is set.
    func bookShare(_ request: Binding<BookShareRequest?>) -> some View {
        sheet(item: request) { request in
            BookShareSheet(request: request)
                .presentationDetents([.medium, .large]) // sheet-ok: the share sheet draws its own header; a tap outside still closes it
        }
    }
}

struct BookShareSheet: View {
    let request: BookShareRequest
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var phase: Phase = .preparing(nil)
    @State private var folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("BookShare-\(UUID().uuidString)", isDirectory: true)

    enum Phase {
        case preparing(DownloadStatus?)
        case ready(URL)
        case failed(String)
    }

    private var barWidth: CGFloat { sizeClass == .regular ? 400 : 260 }

    var body: some View {
        Group {
            switch phase {
            case .ready(let file):
                ActivitySheet(items: [file])
            case .preparing(let status):
                preparing(status)
            case .failed(let message):
                failed(message)
            }
        }
        .task { await prepare() }
        .onDisappear { try? FileManager.default.removeItem(at: folder) }
    }

    private func preparing(_ status: DownloadStatus?) -> some View {
        VStack(spacing: Space.m) {
            Text(request.chapter.format == .pdf ? "Getting the PDF" : "Getting the Book")
                .font(AppFont.ui(.headline))
            Group {
                if let fraction = status?.fraction {
                    ProgressView(value: fraction)
                } else {
                    ProgressView()
                }
            }
            .frame(width: barWidth)
            .accessibilityValue(status?.label ?? "")
            if let status {
                Text(status.label)
                    .monospacedDigit()
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
            }
            Button("Cancel", role: .cancel) { dismiss() }
                .accessibilityIdentifier("bookShare.cancel")
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("bookShare.preparing")
    }

    private func failed(_ message: String) -> some View {
        VStack(spacing: Space.m) {
            Text("Couldn't Share the Book")
                .font(AppFont.ui(.headline))
            Text(message)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: barWidth)
            Button("Close") { dismiss() }
                .accessibilityIdentifier("bookShare.close")
        }
        .padding(Space.xl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("bookShare.failed")
    }

    private func prepare() async {
        guard case .preparing = phase else { return }
        let progress = DownloadProgress { received, expected in
            let status = DownloadStatus(received: received, expected: expected)
            guard status.isWorthShowing else { return }
            Task { @MainActor in
                if case .preparing = phase { phase = .preparing(status) }
            }
        }
        do {
            let file = try await DownloadProgress.$current.withValue(progress) {
                try await BookExport.write(request.chapter, seriesTitle: request.seriesTitle, from: request.server,
                                           downloaded: request.downloaded, into: folder)
            }
            try Task.checkCancellation()
            phase = .ready(file)
        } catch is CancellationError {
        } catch {
            phase = .failed(ConnectionErrorText.message(for: error))
        }
    }
}

/// The share glyph at a reader options header's trailing end (Share Page,
/// Share Book…): its trailing edge on the rows' trailing line, the whole
/// 44 pt square the target.
struct ReaderHeaderShareGlyph: View {
    var body: some View {
        Image(panelName: "square.and.arrow.up")
            .font(AppFont.ui(.body, weight: .semibold))
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(width: Size.minTarget, height: Size.minTarget, alignment: .trailing)
            .contentShape(Rectangle())
    }
}

/// Share Book… in the book reader options' header; nothing where the
/// chapter has no book file to share (a Kavita EPUB, a text book).
struct BookShareButton: View {
    let chapter: Chapter
    let seriesTitle: String
    @Environment(AppModel.self) private var model
    @State private var request: BookShareRequest?

    var body: some View {
        if model.offersBookShare(chapter) {
            Button {
                request = model.bookShare(chapter, seriesTitle: seriesTitle)
            } label: {
                ReaderHeaderShareGlyph()
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Share Book")
            .accessibilityIdentifier("book.menu.shareBook")
            .bookShare($request)
        }
    }
}
