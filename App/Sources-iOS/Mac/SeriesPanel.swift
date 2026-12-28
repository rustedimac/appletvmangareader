#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The details beside the covers: the selected series' chapters and what it is,
/// drawn small for a column at the window's right (docs/MAC.md, "Details beside
/// the covers"). Loading, read marks, downloads and menus are the series page's.
struct SeriesPanel: View {
    @Environment(AppModel.self) private var model
    let page: MacSeriesPage
    /// What's drawn: at most five a second while an arrow is held, so the
    /// covers keep up. A single step shows at once.
    @State private var drawn: [SeriesSummary]?
    @State private var drawnAt = ContinuousClock.now

    var body: some View {
        let selected = drawn ?? page.selected
        VStack(spacing: 0) {
            if let aside = page.aside { aside }
            if selected.count > 1 {
                SeveralSeriesPanel(page: page, series: selected)
            } else if let series = selected.first {
                if model.asksPIN(toOpen: series) {
                    LockedSeriesPanel(page: page, series: series)
                } else {
                    SeriesDetailContent(series: series, panel: page)
                }
                Button("Open Series Page") { page.openPage(series) }
                    .font(TextStyle.detail)
                    .foregroundStyle(.tint)
                    .frame(maxWidth: .infinity, minHeight: SeriesPanelMetrics.footer)
                    .overlay(alignment: .top) { Divider() }
                    .accessibilityIdentifier("beside.openPage")
            } else {
                Text("Select a series to see its chapters and details here.")
                    .font(AppFont.ui(.body))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .padding(Space.l)
            }
        }
        // A new series is a new panel: nothing of the last one stays.
        .id(selected.count > 1 ? nil : selected.first?.ref)
        .task(id: page.selected) {
            try? await Task.sleep(until: drawnAt + .milliseconds(200))
            guard !Task.isCancelled else { return }
            drawn = page.selected
            drawnAt = .now
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("beside")
    }
}

/// The width the details were dragged to, the same on every page of covers.
@MainActor @Observable
final class DetailsWidth {
    static let shared = DetailsWidth()
    private static let key = "mac.detailsWidth"
    var wanted = UserDefaults.standard.object(forKey: key) as? Double ?? DetailsBeside.start

    func save() { UserDefaults.standard.set(wanted, forKey: Self.key) }

    func shown(on page: MacSeriesPage) -> Double { DetailsBeside.width(wanted: wanted, page: page.width) }
}

/// The details with the edge that is dragged. Only this view follows the width.
struct DetailsColumn: View {
    let page: MacSeriesPage

    var body: some View {
        let width = DetailsWidth.shared.shown(on: page)
        SeriesPanel(page: page)
            .frame(width: width)
            .overlay(alignment: .leading) { DetailsEdge(page: page).offset(x: -DetailsEdge.width / 2) }
            .onChange(of: (width / 40).rounded(.down) * 40, initial: true) { page.besideStep = $1 }
    }
}

/// The line between the covers and the details, 8 pt wide to the pointer.
private struct DetailsEdge: View {
    static let width: CGFloat = 8
    let page: MacSeriesPage
    /// How wide they were when the drag began.
    @State private var from: Double?
    @State private var isOver = false

    var body: some View {
        Color.clear
            .frame(width: Self.width)
            .contentShape(Rectangle())
            .onContinuousHover { hover in
                if case .active = hover { isOver = true } else { isOver = false }
                point()
            }
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .onChanged { drag in
                    let from = from ?? DetailsWidth.shared.shown(on: page)
                    self.from = from
                    set(from - drag.translation.width)
                    point()
                }
                .onEnded { _ in
                    from = nil
                    DetailsWidth.shared.save()
                    point()
                })
            .gesture(MacDoubleClick {
                DetailsWidth.shared.wanted = DetailsBeside.start // whole, also on a page too narrow for it
                DetailsWidth.shared.save()
            })
            .accessibilityElement()
            .accessibilityLabel("Width of the details")
            .accessibilityValue("\(Int(DetailsWidth.shared.shown(on: page))) points")
            .accessibilityAdjustableAction { direction in
                set(DetailsWidth.shared.shown(on: page) + (direction == .increment ? 40 : -40))
                DetailsWidth.shared.save()
            }
            .accessibilityIdentifier("beside.edge")
    }

    private func set(_ width: Double) { DetailsWidth.shared.wanted = DetailsBeside.width(wanted: width, page: page.width) }

    private func point() {
        if isOver || from != nil { MacBridge.shared?.setResizePointer() } else { MacBridge.shared?.setTextPointer(false) }
    }
}

enum SeriesPanelMetrics {
    static let edge: CGFloat = Space.l
    static let row: CGFloat = 28
    static let button: CGFloat = 30
    static let footer: CGFloat = MacWindowMetrics.countLine
}

/// Cover, title and what the grid already knows about the series.
private struct PanelHead: View {
    @Environment(AppModel.self) private var model
    let page: MacSeriesPage
    let series: SeriesSummary
    var author: Text?
    /// Status and format; blank until they're known, so nothing moves.
    var kind = ""
    var read = ""
    var server: String?
    /// Not behind the parental PIN.
    var enlarges = false
    @State private var showsCover = false

    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            cover
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(series.title)
                    .font(AppFont.title(.title2, for: series.title))
                    .lineLimit(4) // full-text: tooltip
                    .fixedSize(horizontal: false, vertical: true)
                    .help(series.title)
                    .accessibilityIdentifier("beside.title")
                (author ?? Text(series.authorLine ?? " ")).foregroundStyle(.tint)
                Group {
                    Text(kind.isEmpty ? " " : kind)
                    Text(read.isEmpty ? " " : read).accessibilityIdentifier("beside.read")
                    if let server { Text(server).lineLimit(1).help(server) } // full-text: tooltip
                }
                .foregroundStyle(.secondary)
            }
            .font(AppFont.ui(.body))
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding([.horizontal, .top], SeriesPanelMetrics.edge)
    }

    @ViewBuilder private var cover: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.cover)
        let image = PosterImage(url: series.coverURL, server: model.client(for: series.ref), title: series.title,
                                blurred: model.isBlurred(series))
            .coverSize(DetailsBeside.cover(width: DetailsWidth.shared.shown(on: page)))
            .clipShape(shape)
        if enlarges {
            Button { showsCover = true } label: { image.hoverFill(shape) }
                .buttonStyle(.plain)
                .help("Show the cover larger")
                .accessibilityLabel("Cover")
                .accessibilityHint("Shows the cover larger")
                .accessibilityIdentifier("beside.cover")
                .coverViewer(isPresented: $showsCover, url: series.coverURL,
                             server: model.client(for: series.ref), title: series.title)
                // The covers have the keys again.
                .onChange(of: showsCover) { if !$1 { page.selection.tookKeys() } }
        } else {
            image
        }
    }
}

/// A series behind the parental PIN: what its cover in the grid shows, no more.
private struct LockedSeriesPanel: View {
    let page: MacSeriesPage
    let series: SeriesSummary

    var body: some View {
        PanelHead(page: page, series: series)
        Text("This series asks for the parental PIN. Open its page to enter it.")
            .font(AppFont.ui(.body))
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(SeriesPanelMetrics.edge)
    }
}

private struct SeveralSeriesPanel: View {
    @Environment(AppModel.self) private var model
    let page: MacSeriesPage
    let series: [SeriesSummary]

    var body: some View {
        let unread = series.map { model.current($0).unreadChapterCount }
        let unfavorites = series.allSatisfy { model.isFavorite($0.ref) }
        VStack(spacing: Space.s) {
            ZStack {
                let top = Array(series.prefix(3))
                ForEach(Array(top.enumerated().reversed()), id: \.element.ref) { index, item in
                    PosterImage(url: item.coverURL, server: model.client(for: item.ref), title: item.title,
                                blurred: model.isBlurred(item))
                        .coverSize(112)
                        .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                        .rotationEffect(.degrees(Double(index) * 5))
                        .offset(x: CGFloat(index) * 26 - CGFloat(top.count - 1) * 13, y: CGFloat(index) * 6)
                }
            }
            .frame(height: 210)
            .accessibilityHidden(true)
            Text(LibraryStats.seriesLabel(series.count)).font(AppFont.title(.title2, for: "series"))
                .accessibilityIdentifier("beside.several")
            // Only a whole count: some servers give it once a cover was on screen.
            Text(unread.contains(nil) ? " " : "\(unread.compactMap { $0 }.reduce(0, +).formatted()) unread chapters").foregroundStyle(.secondary)
            VStack(spacing: Space.s) {
                button("Mark as Read", "checkmark.circle") { page.mark(series, read: true, model) }
                button(unfavorites ? "Remove from Favorites" : "Add to Favorites", unfavorites ? "heart.slash" : "heart") {
                    model.setFavorites(series, !unfavorites)
                }
                Menu { AddSeriesToListItems(series: series) } label: { label("Add to List…", "text.badge.plus") }
                    .buttonStyle(.plain)
                if model.downloads?.canDownload == true, series.contains(where: { !BooksLibrary.isBooks($0.ref.serverID) }) {
                    button("Download Unread", "arrow.down.circle") { page.download(.unread, of: series, model) }
                }
            }
            .padding(.top, Space.m)
            .padding(.horizontal, SeriesPanelMetrics.edge * 2)
            Spacer(minLength: 0)
        }
        .font(AppFont.ui(.body))
        .padding(.top, SeriesPanelMetrics.edge)
    }

    private func button(_ title: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { label(title, image) }.buttonStyle(.plain)
    }

    private func label(_ title: String, _ image: String) -> some View {
        Label(title, panelImage: image)
            .frame(maxWidth: .infinity, minHeight: SeriesPanelMetrics.button)
            .background(Color(uiColor: .secondarySystemFill), in: Capsule())
            .hoverFill(Capsule())
            .contentShape(Capsule())
    }
}

extension AppModel {
    /// The series with the counts and progress its poster shows now.
    func current(_ series: SeriesSummary) -> SeriesSummary {
        let counted = series.withCount(seriesCounts.count(for: series.ref))
        return withCurrentProgress(hidesServerProgress(counted.ref.serverID) ? GuestSession.withoutServerProgress(counted) : counted)
    }
}

// MARK: One series

extension SeriesDetailContent {
    @ViewBuilder
    var panelPage: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let panel {
                PanelHead(page: panel, series: summary, author: authorLinks, kind: kind, read: readLine,
                          server: model.state.server(series.ref.serverID)?.name, enlarges: true)
            }
            panelActions
            VStack(alignment: .leading, spacing: Space.m) {
                if panelTab == .chapters, let detail, let lines = panel?.descriptionLines, lines > 0 {
                    PanelAbout(synopsis: plainSynopsis(detail), genres: detail.genres, lines: lines, more: { panelTab = .details }) {
                        show(.genre($0, serverID: series.ref.serverID))
                    }
                }
                Picker("Show", selection: $panelTab) {
                    ForEach(PanelTab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, SeriesPanelMetrics.edge)
                .accessibilityIdentifier("beside.tabs")
                if let detail {
                    switch panelTab {
                    case .chapters: PanelChapters(content: self, detail: shown(detail))
                    case .details: panelDetails(detail)
                    }
                } else if let errorMessage {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text("Couldn't load this series").fontWeight(.semibold)
                        Text(errorMessage).foregroundStyle(.secondary)
                        Button("Try Again") { Task { await load() } }
                    }
                    .font(AppFont.ui(.body))
                    .padding(.horizontal, SeriesPanelMetrics.edge)
                    Spacer(minLength: 0)
                } else {
                    Spacer(minLength: 0)
                }
            }
            .frame(maxHeight: .infinity, alignment: .top)
            .onGeometryChange(for: Int.self) { DetailsBeside.descriptionLines(height: $0.size.height) } action: { panel?.descriptionLines = $0 }
        }
        .environment(\.openURL, OpenURLAction { url in
            guard let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first?.value else { return .systemAction }
            show(.search(name))
            return .handled
        })
    }

    /// Each author a link to their series.
    private var authorLinks: Text? {
        guard let credits = detail?.credits, !credits.isEmpty else { return nil }
        var names = AttributedString()
        for name in credits.flatMap(\.names) {
            if !names.characters.isEmpty { names += AttributedString(", ") }
            var link = AttributedString(name)
            link.link = Self.lookupURL(name)
            names += link
        }
        return Text(names)
    }

    private var kind: String {
        guard let detail else { return "" }
        let format = detail.summary.format ?? series.format
        return [format.flatMap { $0 == .images ? nil : $0.displayName }, detail.status].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private var readLine: String {
        if let detail {
            let shown = shown(detail)
            return "\(shown.readCount.formatted()) of \(shown.chapters.count.formatted()) read"
        }
        // What its poster knows, until the chapters are here.
        let known = model.current(series)
        guard let count = known.chapterCount, let unread = known.unreadChapterCount, unread <= count else { return "" }
        return "\((count - unread).formatted()) of \(count.formatted()) read"
    }

    private var panelActions: some View {
        let action = detail.map(shown)?.continueAction
        let favorite = model.isFavorite(series.ref)
        return HStack(spacing: Space.s) {
            Button {
                if let action { open(action.chapter, continues: !action.chapter.isRead) } // Read Again starts over
            } label: {
                Label(action?.label ?? "Read", panelImage: "play.fill")
                    .lineLimit(1) // full-text: tooltip
                    .font(AppFont.ui(.body, weight: .semibold))
                    .foregroundStyle(AppColor.onTintFill)
                    .frame(maxWidth: .infinity, minHeight: SeriesPanelMetrics.button)
                    .background(AppColor.tintFill, in: Capsule())
                    .hoverFill(Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(action?.label ?? "")
            .disabled(action == nil || model.downloads.map { downloads in
                downloads.isShowingSavedCopy(series.ref) && action.map { !downloads.isReadableOffline($0.chapter) } == true
            } ?? false)
            .accessibilityIdentifier("beside.continue")
            Button { model.toggleFavorite(summary) } label: { round(favorite ? "heart.fill" : "heart") }
                .buttonStyle(.plain)
                .help(favorite ? "Remove from Favorites" : "Add to Favorites")
                .accessibilityLabel(favorite ? "Remove from Favorites" : "Add to Favorites")
                .accessibilityIdentifier("beside.favorite")
            if let downloads = model.downloads, downloads.canDownload, !isBooks {
                Menu {
                    if let detail { downloadMenuItems(detail, downloads: downloads, offline: downloads.isShowingSavedCopy(series.ref)) }
                } label: { round("arrow.down") }
                    .buttonStyle(.plain)
                    .disabled(detail == nil)
                    .help("Download")
                    .accessibilityLabel("Download")
                    .accessibilityIdentifier("beside.download")
            }
        }
        .padding(.horizontal, SeriesPanelMetrics.edge)
    }

    private func round(_ image: String) -> some View {
        Image(panelName: image)
            .frame(width: SeriesPanelMetrics.button + Space.s, height: SeriesPanelMetrics.button)
            .background(Color(uiColor: .secondarySystemFill), in: Capsule())
            .hoverFill(Capsule())
            .contentShape(Capsule())
    }

    // MARK: Details

    private func plainSynopsis(_ detail: SeriesDetail) -> String? {
        detail.synopsis.map(SeriesDetailView.plainText).flatMap { $0.isEmpty ? nil : $0 }
    }

    private func panelDetails(_ detail: SeriesDetail) -> some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: Space.m) {
                if let synopsis = plainSynopsis(detail) {
                    SelectableText(text: synopsis, font: AppFont.uiFont(.body), color: .label, onTap: nil)
                        .accessibilityIdentifier("beside.synopsis")
                }
                SwiftUI.Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Space.m, verticalSpacing: Space.s) {
                    fact("Status", detail.status)
                    fact("Type", (detail.summary.format ?? series.format ?? .images).browseTitle)
                    fact("Server", model.state.server(series.ref.serverID)?.name)
                    fact("Library", placement?.categories.joined(separator: ", "))
                    fact("Added", detail.serverAddedDate?.formatted(.dateTime.year().month().day()))
                    fact("Lists", model.readingLists.filter { $0.contains(series.ref) }.map(\.name).joined(separator: ", "))
                    fact("Language", detail.language.flatMap(SeriesFacts.languageName))
                    fact("Year", detail.releaseYear.map(String.init))
                    fact("Age Rating", detail.facts.ageRating)
                    fact("Groups", ReleaseGroups.groups(in: detail.chapters).map(\.name).joined(separator: ", "))
                    // Some servers pass on any address, also another app's.
                    let links = detail.webLinks.filter { ["http", "https"].contains($0.scheme?.lowercased()) }
                    if !links.isEmpty {
                        GridRow {
                            Text("Links").foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                ForEach(links, id: \.self) { url in
                                    Button(url.host()?.replacing(/^www\./, with: "") ?? url.absoluteString) { UIApplication.shared.open(url) }
                                        .buttonStyle(.plain)
                                        .foregroundStyle(.tint)
                                        .help(url.absoluteString)
                                }
                            }
                        }
                    }
                }
                if !detail.genres.isEmpty {
                    TagChips(tags: detail.genres) { show(.genre($0, serverID: series.ref.serverID)) }
                }
                if model.showsTrackers, model.hasActiveTracker, !model.hidesActivity(of: series.ref) {
                    Button("Tracking…") { showsTracking = true }
                }
            }
            .font(AppFont.ui(.body))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SeriesPanelMetrics.edge)
            .padding(.bottom, Space.l)
        }
        .accessibilityIdentifier("beside.details")
    }

    @ViewBuilder
    private func fact(_ name: String, _ value: String?) -> some View {
        if let value, !value.isEmpty {
            GridRow {
                Text(name).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                Text(value).textSelection(.enabled)
            }
        }
    }
}

/// The start of the description and a line of genres, over the chapters.
private struct PanelAbout: View {
    let synopsis: String?
    let genres: [String]
    let lines: Int
    let more: () -> Void
    let pick: (String) -> Void

    var body: some View {
        if synopsis != nil || !genres.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                if let synopsis {
                    ExpandableText(text: synopsis, collapsedLines: lines, identifier: "beside.about", uiFont: AppFont.uiFont(.body), onMore: more)
                }
                if !genres.isEmpty { TagChips(tags: genres, collapsedLimit: 8, onMore: more, onTap: pick) }
            }
            .font(AppFont.ui(.body))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, SeriesPanelMetrics.edge)
        }
    }
}

enum PanelTab: String, CaseIterable, Identifiable {
    case chapters = "Chapters"
    case details = "Details"
    var id: String { rawValue }
}

// MARK: Chapters

/// The chapters as one dense list, starting at the one to read next.
private struct PanelChapters: View {
    @Environment(AppModel.self) private var model
    let content: SeriesDetailContent
    let detail: SeriesDetail

    var body: some View {
        // In reading order: it opens at the chapter to read, the next ones below.
        let chapters = detail.chapters
        let upToFirstUnread = detail.chapterIDsUpToFirstUnread
        let start = detail.continueAction?.chapter.id
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(chapters) { chapter in
                        PanelChapterRow(content: content, detail: detail, chapter: chapter,
                                        hasUnreadBefore: !upToFirstUnread.contains(chapter.id))
                    }
                }
                .padding(.horizontal, Space.s)
                .padding(.bottom, Space.s)
            }
            .onAppear {
                // Two read ones stay above it.
                if let start, let at = chapters.firstIndex(where: { $0.id == start }), at > 2 {
                    proxy.scrollTo(chapters[at - 2].id, anchor: .top)
                }
            }
        }
        .onChange(of: chapters.map(\.id), initial: true) { _, ids in
            guard let page = content.panel else { return }
            page.chapters.blocks = { [.init(ids: ids, columns: 1)] }
            page.chapters.keepShown()
            // As it is now: reading moves its page. Without the page, which
            // would keep itself.
            var content = content
            content.panel = nil
            page.openChapter = { [content] id in content.detail?.chapters.first { $0.id == id }.map { content.open($0) } }
        }
        // The covers have the keys again.
        .onDisappear { content.panel?.selection.tookKeys() }
        .accessibilityIdentifier("beside.chapters")
    }
}

private struct PanelChapterRow: View {
    @Environment(AppModel.self) private var model
    let content: SeriesDetailContent
    let detail: SeriesDetail
    let chapter: Chapter
    let hasUnreadBefore: Bool
    @State private var isOver = false

    /// What the row's menu acts on: every selected chapter, or this one.
    private var targets: [Chapter] {
        guard let selected = content.panel?.chapters.selected, selected.contains(chapter.id) else { return [chapter] }
        return detail.chapters.filter { selected.contains($0.id) }
    }

    var body: some View {
        if let page = content.panel {
            let isSelected = page.chapters.isSelected(chapter.id)
            let download = content.downloadContext(chapter, detail: detail)
            HStack(spacing: Space.s) {
                mark.frame(width: SeriesPageMetrics.hereRing)
                Text(chapter.title)
                    .foregroundStyle(isSelected ? AppColor.onTintSoft : chapter.isRead ? .secondary : .primary)
                    .lineLimit(1) // full-text: tooltip
                Spacer(minLength: Space.xs)
                if let download, isOver, download.canDownload, !download.state.isOnDevice {
                    Button(action: download.download) { Image(panelName: "arrow.down.circle") }
                        .buttonStyle(.plain)
                        .help("Download")
                } else {
                    if download?.state.isOnDevice == true {
                        Image(panelName: "arrow.down.circle").imageScale(.small)
                            .accessibilityLabel("Downloaded")
                    }
                    Text(length).textStyle(.badge, digits: true)
                }
            }
            .foregroundStyle(isSelected ? AppColor.onTintSoft : .secondary)
            .font(AppFont.ui(.body))
            .padding(.horizontal, Space.s)
            .frame(height: SeriesPanelMetrics.row - 2)
            .background(isSelected ? AppColor.tintSoft : .clear, in: RoundedRectangle(cornerRadius: Radius.small))
            .hoverFill()
            .padding(.vertical, 1) // two selected rows stay two
            .onHover { isOver = $0 }
            .contentShape(Rectangle())
            .opacity(download?.isAvailable == false ? 0.45 : 1)
            .help(chapter.title)
            .contextMenu { menu(page) }
            .environment(\.chapterDownload, download)
            .gesture(MacPress { page.chapters.press(chapter.id, $1) } released: { page.chapters.release() })
            .gesture(MacDoubleClick { content.open(chapter) })
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { page.chapters.frames[chapter.id] = $0 }
            .onDisappear { page.chapters.frames[chapter.id] = nil }
            .id(chapter.id)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(chapter.title)
            .accessibilityValue([chapter.readState == .read ? "read" : chapter.readState == .unread ? "unread" : "in progress", length]
                .joined(separator: ", "))
            .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { page.chapters.press(chapter.id, []) }
            .accessibilityAction(named: "Read") { content.open(chapter) }
            .accessibilityIdentifier("beside.chapter.\(chapter.id)")
        }
    }

    /// The series page's chapter menu; on one of several selected, for all.
    @ViewBuilder
    private func menu(_ page: MacSeriesPage) -> some View {
        let targets = targets
        if targets.count > 1 { severalMenu(page, targets) } else { ownMenu }
    }

    @ViewBuilder
    private func severalMenu(_ page: MacSeriesPage, _ chapters: [Chapter]) -> some View {
        if chapters.contains(where: { $0.readState != .read }) {
            Button { content.markSelected(chapters, read: true) } label: {
                Label("Mark \(chapters.count.formatted()) Chapters as Read", panelImage: "checkmark.circle")
            }
        }
        if chapters.contains(where: { $0.readState != .unread }) {
            Button { content.markSelected(chapters, read: false) } label: {
                Label("Mark \(chapters.count.formatted()) Chapters as Unread", panelImage: "circle")
            }
        }
        if let downloads = model.downloads {
            let missing = chapters.filter {
                content.downloadContext($0, detail: detail).map { $0.canDownload && !$0.state.isOnDevice } == true
            }
            let here = chapters.filter { downloads.rowState(for: $0).isOnDevice }
            if !missing.isEmpty {
                Button { downloads.download(missing, of: detail) } label: {
                    Label(missing.count == 1 ? "Download 1 Chapter" : "Download \(missing.count.formatted()) Chapters", panelImage: "arrow.down.circle")
                }
            }
            if !here.isEmpty {
                Button(role: .destructive) { page.deleteDownloads(here.count) { downloads.delete(here) } } label: {
                    Label("Delete Downloads", panelImage: "trash")
                }
            }
        }
    }

    @ViewBuilder
    private var ownMenu: some View {
        FullTextSection(chapter.title, chapter.detailLine(group: ReleaseGroups.name(of: chapter)),
                        copy: "\(content.summary.title) \(chapter.title)")
        ChapterMenuItems(chapter: chapter, hasUnreadBefore: hasUnreadBefore,
                         markRead: { content.markSelected([chapter], read: true) },
                         markUnread: { content.markSelected([chapter], read: false) },
                         markPreviousRead: {
                             content.bulk(.read(detail.chapters(before: chapter).filter { !$0.isRead }, previous: true))
                         },
                         prefix: "chapter.menu")
    }

    /// "32 p", or "13 of 32" on the one being read.
    private var length: String {
        guard chapter.pageCount > 0, chapter.format?.isText != true else { return "" }
        if case .inProgress(let page, _) = chapter.readState { return "\(page) of \(chapter.pageCount)" }
        return chapter.isRead ? "" : "\(chapter.pageCount) p"
    }

    @ViewBuilder private var mark: some View {
        switch chapter.readState {
        case .unread:
            Circle().fill(AppColor.progressOnPage)
                .frame(width: SeriesPageMetrics.unreadDot, height: SeriesPageMetrics.unreadDot)
        case .inProgress(let page, let count):
            ProgressRing(fraction: count.map { Double(page) / Double(max(1, $0)) } ?? 0, diameter: SeriesPageMetrics.hereRing)
        case .read: Color.clear.frame(height: 1)
        }
    }
}
#endif
