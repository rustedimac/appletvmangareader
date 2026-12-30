#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// Quick Look on the selected cover: the page left off at, what it is about and
/// Read. It changes nothing: no progress, no history, no download, nothing sent
/// (docs/MAC.md, "Quick Look").
struct MacQuickLook: View {
    @Environment(AppModel.self) private var model
    let page: MacSeriesPage
    let series: SeriesSummary
    /// The page it lies over.
    let room: CGSize
    @State private var detail: SeriesDetail?
    @State private var picture: UIImage?

    /// 640 x 480, smaller in the same shape where the page has no room for it.
    private var size: CGSize {
        CGSize(width: min(640, room.width - 2 * Space.l), height: pictureSize.height + 2 * Space.xl)
    }

    private var pictureSize: CGSize {
        let width = min(288, (room.width - 2 * Space.l) * 0.45, (room.height - 2 * (Space.l + Space.xl)) / 1.5)
        return CGSize(width: width, height: width * 1.5)
    }

    /// Behind the parental PIN: no more than its cover in the grid shows.
    private var isLocked: Bool { model.asksPIN(toOpen: shown) }

    /// The details can know more than the library: an age rating, a genre.
    private var shown: SeriesSummary { detail?.summary ?? series }

    var body: some View {
        HStack(alignment: .top, spacing: Space.xl) {
            Group {
                if let picture, !isLocked {
                    Image(uiImage: picture).resizable().scaledToFit()
                        .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                        .overlay { RoundedRectangle(cornerRadius: Radius.cover).strokeBorder(Color(uiColor: .separator)) } // chrome-ok: a white page's edge
                } else {
                    PosterImage(url: series.coverURL, server: model.client(for: series.ref), title: series.title,
                                blurred: model.isBlurred(shown))
                }
            }
            .frame(width: pictureSize.width, height: pictureSize.height, alignment: .top)
            .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
            .contentShape(Rectangle())
            .gesture(MacDoubleClick { page.read(series) })
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(series.title)
                    .font(AppFont.title(.title2, for: series.title))
                    .lineLimit(4) // full-text: tooltip
                    .help(series.title)
                    .accessibilityIdentifier("quickLook.title")
                if isLocked {
                    Label("This series asks for the parental PIN.", panelImage: "lock")
                        .foregroundStyle(.secondary)
                        .padding(.top, Space.s)
                    Spacer(minLength: 0)
                } else {
                    Group {
                        if let detail, !detail.credits.isEmpty {
                            MacAuthors(credits: detail.credits, show: open)
                        } else if let author = series.authorLine {
                            Text(author).lineLimit(1) // full-text: the details have all of them
                        }
                        if !kind.isEmpty { Text(kind) }
                    }
                    .foregroundStyle(.secondary)
                    ScrollView {
                        VStack(alignment: .leading, spacing: Space.m) {
                            Text(SeriesDetailView.plainText(detail?.synopsis ?? ""))
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if let genres = detail?.genres, !genres.isEmpty {
                                TagChips(tags: genres) { open(.genre($0, serverID: series.ref.serverID)) }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .padding(.vertical, Space.s)
                    if let detail, !detail.chapters.isEmpty {
                        Text("\(detail.chapters.count(where: \.isRead).formatted()) of \(detail.chapters.count.formatted()) read")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("quickLook.count")
                    }
                    if let stop {
                        Text("Where you stopped: \(stop.title), \(stop.place)")
                            .foregroundStyle(.secondary)
                            .accessibilityIdentifier("quickLook.stopped")
                    }
                    Button { page.read(series) } label: {
                        Label(detail?.continueAction?.label ?? "Read", panelImage: "play.fill")
                            .lineLimit(1) // full-text: the chapter is named above
                            .font(AppFont.ui(.body, weight: .semibold))
                            .foregroundStyle(AppColor.onTintFill)
                            .frame(maxWidth: .infinity, minHeight: SeriesPanelMetrics.button)
                            .background(AppColor.tintFill, in: Capsule())
                            .hoverFill(Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.top, Space.s)
                    .accessibilityIdentifier("quickLook.read")
                }
            }
            .font(AppFont.ui(.body))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .padding(Space.xl)
        .frame(width: size.width, height: size.height)
        .background {
            // The shape's own shadow: one on the whole card falls behind each text too.
            RoundedRectangle(cornerRadius: Radius.panel).fill(Color(uiColor: .systemBackground))
                .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
        }
        .overlay { RoundedRectangle(cornerRadius: Radius.panel).strokeBorder(Color(uiColor: .separator)) } // chrome-ok: the panel's edge
        .seriesMenu(series, title: [series.title]) {
            Button { page.read(series) } label: { Label("Read", panelImage: "book") }
            MacGoToSeries(series: series)
            Divider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityLabel("Quick Look")
        .accessibilityIdentifier("quickLook")
        .task { await look() }
    }

    private func open(_ query: SeriesQuery) {
        page.look()
        MacSeriesRequest.shared.open(query, profile: model.activeProfile.id)
    }

    private var kind: String {
        let format = detail?.summary.format ?? series.format
        return [format.flatMap { $0 == .images ? nil : $0.displayName }, detail?.status].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    /// Nil: not started, or the next chapter isn't.
    private var stop: (title: String, place: String)? {
        guard let chapter = detail?.continueAction?.chapter, case .inProgress = chapter.readState else { return nil }
        // "page 14 of 20"; a book's "part 4 of 20".
        return (chapter.title, chapter.readLabel.prefix(1).lowercased() + chapter.readLabel.dropFirst())
    }

    private func look() async {
        guard !isLocked else { return }
        // An arrow held down: only the last one loads.
        try? await Task.sleep(for: .milliseconds(150))
        guard !Task.isCancelled, let found = try? await model.peek(series.ref), !Task.isCancelled else { return }
        detail = found
        guard !isLocked, !model.isBlurred(shown), let chapter = found.continueAction?.chapter, stop != nil, chapter.format?.isText != true, chapter.format != .pdf else { return }
        let pixels = CGSize(width: pictureSize.width * 2, height: pictureSize.height * 2)
        let page = await MacPagePictures.shared.page(chapter, at: chapter.lastPageRead, of: series, size: pixels, model)
        if !Task.isCancelled { picture = page }
    }
}

extension AppModel {
    /// A series as its page shows it, without what opening the page does: nothing
    /// is sent, saved or downloaded.
    func peek(_ ref: SeriesRef) async throws -> SeriesDetail {
        guard let client = client(for: ref) else { throw MangaError.notFound }
        let profile = activeProfile.id
        let detail = try await client.seriesDetail(ref.seriesID)
        guard activeProfile.id == profile else { throw CancellationError() }
        guard syncsProgress(to: ref.serverID) else { return withLocalProgress(detail, profile: profile) }
        // Waiting to be sent, and only read here.
        let pending = state.pending(ref, profile: profile)
        return pending.isEmpty ? detail : ProgressSync.reconcile(detail, pending: pending).detail
    }
}
#endif
