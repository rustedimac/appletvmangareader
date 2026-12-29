#if targetEnvironment(macCatalyst)
import SwiftUI
import MangaCore

/// The authors in the details and on a series' page: a click opens their
/// series, a right-click also searches the web. `rest`: what stands after them.
struct MacAuthors: View {
    let credits: [SeriesCredit]
    var rest: [String] = []
    let show: (SeriesQuery) -> Void

    var body: some View {
        FlowLayout(spacing: 0, lineSpacing: 0) {
            ForEach(Array(credits.enumerated()), id: \.offset) { group, credit in
                ForEach(Array(credit.names.enumerated()), id: \.offset) { index, name in
                    HStack(spacing: 0) {
                        if index == 0, let role = credit.role {
                            Image(systemName: role.symbol) // system-symbol: no Panel paintbrush; the pair stays one style
                                .padding(.trailing, Space.xs)
                                .accessibilityLabel(role.title)
                        }
                        MacAuthor(name: name, show: show)
                        Text(index < credit.names.count - 1 ? ", " : group < credits.count - 1 || !rest.isEmpty ? MetaLine.separator : "")
                    }
                }
            }
            if !rest.isEmpty { Text(MetaLine.join(rest)).accessibilityIdentifier("series.meta") }
        }
    }
}

private struct MacAuthor: View {
    let name: String
    let show: (SeriesQuery) -> Void
    @Environment(\.openURL) private var openURL

    var body: some View {
        Button { show(.search(name)) } label: { Text(name).foregroundStyle(.tint).hoverFill(past: Space.xxs) }
            .buttonStyle(.plain)
            .contextMenu {
                FullTextSection(name)
                Button { show(.search(name)) } label: { Label("Search in App", panelImage: "magnifyingglass") }
                Button { if let url = SeriesDetailContent.webSearchURL(name) { openURL(url) } } label: { Label("Search the Web", panelImage: "globe") }
            }
            .accessibilityHint("Shows this author's series")
            .accessibilityIdentifier("series.author.\(name)")
    }
}

/// "Go to Chapter 241" on a series' page, while that row is out of view. Its own
/// view: it follows the scrolling, not the page.
struct MacGoToChapter: View {
    let chapter: Chapter
    @Binding var onScreen: Set<Chapter.ID>
    let go: () -> Void

    var body: some View {
        if !onScreen.isEmpty, !onScreen.contains(chapter.id) {
            Button(action: go) {
                Text("Go to \(chapter.title)").lineLimit(1).hoverFill(past: Space.xs) // full-text: tooltip
            }
            .buttonStyle(.plain)
            .foregroundStyle(.tint)
            .help("Go to \(chapter.title)")
            .accessibilityIdentifier("series.goToChapter")
        }
    }
}

/// In the menu of whatever stands for a series away from its page.
struct MacGoToSeries: View {
    @Environment(AppModel.self) private var model
    let series: SeriesSummary

    var body: some View {
        Button { MacSeriesRequest.shared.open(series, profile: model.activeProfile.id) } label: { Label("Go to Series", panelImage: "books.vertical") }
    }
}
#endif
