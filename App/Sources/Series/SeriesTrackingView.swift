import SwiftUI
import MangaCore

/// "Tracking" from a series' More menu: which tracker entry
/// the series is linked to for the active profile, and picking or removing
/// one (docs/TRACKERS.md, "Linking series to entries"). Nothing is linked
/// without the person picking it, except links the server itself names.
struct SeriesTrackingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let series: SeriesSummary

    var body: some View {
        NavigationStack {
            Form {
                ForEach(model.availableTrackers) { service in
                    section(service)
                }
            }
            .settingsPage("Tracking", systemImage: "chart.line.uptrend.xyaxis")
        }
        #if os(iOS)
        // No Done button (John, 2026-12-01): links apply as they're picked;
        // drag the sheet down, tap outside it, or press Escape to close it.
        .slideUpSheet()
        #endif
    }

    private static let place = Platform.isMac ? "Settings > Servers > Trackers" : "Settings → Sync and Backup → Trackers"

    @ViewBuilder
    private func section(_ service: TrackerService) -> some View {
        let account = model.trackerAccount(service)
        let link = model.trackerLinks(series.ref)[service]
        Section {
            if account == nil || account?.needsSignIn == true {
                Text(account == nil ? "Not signed in. Sign in under \(Self.place)."
                                    : "\(service.displayName) signed you out. Sign in again under \(Self.place).")
                    .foregroundStyle(.secondary)
                    .settingsInfoText()
                    .accessibilityIdentifier("tracking.\(service.rawValue).signedOut")
            } else if let link {
                LabeledContent("Linked To", value: link.title.isEmpty ? "#\(link.mediaID)" : link.title)
                    .accessibilityIdentifier("tracking.\(service.rawValue).linked")
                SettingsLink {
                    TrackerSearchView(service: service, series: series, done: { dismiss() })
                } label: {
                    Label("Change", panelImage: "arrow.triangle.2.circlepath")
                }
                .accessibilityIdentifier("tracking.\(service.rawValue).change")
                Button("Remove Link", role: .destructive) {
                    model.unlinkTracker(service, from: series.ref)
                }
                .accessibilityIdentifier("tracking.\(service.rawValue).unlink")
            } else {
                SettingsLink {
                    TrackerSearchView(service: service, series: series, done: { dismiss() })
                } label: {
                    Label("Find on \(service.displayName)", panelImage: "magnifyingglass")
                }
                .accessibilityIdentifier("tracking.\(service.rawValue).find")
            }
        } header: {
            SettingsHeader(service.displayName)
        } footer: {
            if let link, link.fromServerMetadata, account?.needsSignIn == false {
                SettingsFooter("Linked from the server's own links for this series.")
            }
        }
    }
}

/// Searches one tracker for a series, starting from its title, and links
/// the one the person picks.
struct TrackerSearchView: View {
    @Environment(AppModel.self) private var model
    let service: TrackerService
    let series: SeriesSummary
    let done: () -> Void

    @State private var query = ""
    @State private var results: [TrackerMedia] = []
    @State private var loading = false
    @State private var problem: String?

    var body: some View {
        searchPage
            .characterLimit(.search, text: $query)
            .settingsPage("Find on \(service.displayName)", systemImage: "magnifyingglass")
            .onAppear { if query.isEmpty { query = series.title } }
            .task(id: query) {
                // Wait for typing to pause; the services rate-limit.
                try? await Task.sleep(for: .milliseconds(500))
                guard !Task.isCancelled else { return }
                await search(query)
            }
    }

    /// The matches under the search field.
    @ViewBuilder
    private var searchPage: some View {
        #if os(tvOS)
        // UIKit's search field, not `.searchable`, which broke Korean
        // syllables as they were typed (`TVSearchField`, John 2026-12-09).
        TVSearchField(text: $query, prompt: prompt, onSubmit: {}) { matches }
            .ignoresSafeArea()
        #else
        // On the Mac under the bar: in it, the sheet's ✕ covered its end.
        matches.searchable(text: $query, placement: Platform.isMac ? .navigationBarDrawer(displayMode: .always) : .automatic,
                           prompt: prompt)
        #endif
    }

    /// Says where a Korean title goes besides the tracker itself.
    private var koreanNote: String {
        service != .mangaUpdates && KoreanText.hasHangul(query)
            ? " A Korean title it doesn't know is looked up on MangaUpdates." : ""
    }

    private var prompt: String { "Title on \(service.displayName)" }

    private var matches: some View {
        Form {
            Section {
                if loading && results.isEmpty {
                    ProgressView().frame(maxWidth: .infinity)
                } else if let problem {
                    Text(problem)
                        .foregroundStyle(.secondary)
                        .settingsInfoText()
                        .accessibilityIdentifier("trackerSearch.problem")
                } else if results.isEmpty {
                    Text("No matches. Try another title, such as the English or original one.")
                        .foregroundStyle(.secondary)
                        .settingsInfoText()
                        .accessibilityIdentifier("trackerSearch.empty")
                }
                ForEach(results) { media in
                    Button {
                        model.linkTracker(media, to: series)
                        done()
                    } label: {
                        TrackerMediaRow(media: media)
                    }
                    .accessibilityIdentifier("trackerSearch.result.\(media.id)")
                }
            } header: {
                SettingsHeader("Matches")
            } footer: {
                if service.tracksBooks {
                    SettingsFooter("Pick the book, or any volume of “\(series.title)”. Each volume you finish is then marked as read on \(service.displayName). Matches come from \(service.displayName).\(koreanNote)")
                } else {
                    SettingsFooter("Pick the entry for “\(series.title)”. Finished chapters then update it on \(service.displayName). Matches come from \(service.displayName).\(koreanNote)")
                }
            }
        }
    }

    private func search(_ text: String) async {
        let title = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else { results = []; return }
        guard let client = await model.trackers.client(service, profile: model.activeProfile.id, isGuest: model.isGuest) else {
            problem = "Sign in to \(service.displayName) in Settings first."
            return
        }
        loading = true
        defer { loading = false }
        do {
            let found = try await client.searchByAnyName(title)
            guard !Task.isCancelled else { return }
            results = found
            problem = nil
        } catch {
            guard !Task.isCancelled else { return }
            problem = ConnectionErrorText.message(for: error)
        }
    }
}

private struct TrackerMediaRow: View {
    let media: TrackerMedia

    var body: some View {
        HStack(spacing: Space.m) {
            RemoteImage(url: media.coverURL, server: nil, contentMode: .fill)
                .frame(width: Size.icon * 1.4, height: Size.icon * 2.1)
                .clipShape(RoundedRectangle(cornerRadius: Radius.cover))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xxs) {
                #if os(tvOS)
                Text(media.title).fullTextOnFocus(2)
                #else
                Text(media.title).fullTextOnFocus(2).foregroundStyle(Color(uiColor: .label))
                #endif
                Text(details)
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .fullTextOnFocus(1)
                if let other = media.alternativeTitles.first {
                    Text(other).font(TextStyle.detail).foregroundStyle(.secondary).fullTextOnFocus(1)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
        .fullTextMenu(media.title, details, media.alternativeTitles.first)
    }

    private var details: String {
        var parts: [String] = []
        if let format = media.format { parts.append(format) }
        if let year = media.year { parts.append(String(year)) }
        if let chapters = media.totalChapters { parts.append("\(chapters) chapters") }
        else if let volumes = media.totalVolumes { parts.append("\(volumes) volumes") }
        return parts.joined(separator: " · ")
    }
}
