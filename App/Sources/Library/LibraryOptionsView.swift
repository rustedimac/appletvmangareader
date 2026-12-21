import SwiftUI
import MangaCore

/// The filter rows of Library Defaults: publication status and read
/// progress (genres are picked per library).
struct LibraryFilterSections: View {
    let filter: LibraryFilter
    let support: LibraryFilterSupport
    let change: ((inout LibraryFilter) -> Void) -> Void

    var body: some View {
        if support.contains(.status) {
            Section {
                // "Any Status" is checked while no status is picked, so "showing
                // everything" reads as a choice instead of four unchecked rows.
                ChoiceRow(title: "Any Status", isSelected: filter.statuses.isEmpty,
                          identifier: "libraryFilter.status.any") {
                    change { $0.statuses.removeAll() }
                }
                ForEach(PublicationStatus.allCases) { status in
                    ChoiceRow(title: status.title, isSelected: filter.statuses.contains(status),
                              identifier: "libraryFilter.status.\(status.rawValue)") {
                        change { f in
                            if f.statuses.contains(status) { f.statuses.remove(status) } else { f.statuses.insert(status) }
                        }
                    }
                }
            } header: {
                SettingsHeader("Status")
            } footer: {
                SettingsFooter(filter.statuses.isEmpty
                     ? "Pick one or more to show only those."
                     : "Showing series that are \(PublicationStatus.allCases.filter(filter.statuses.contains).map(\.title).joined(separator: " or ")). Series without a status are hidden.")
            }
        }

        if support.contains(.readProgress) {
            Section {
                ForEach(ReadProgressFilter.allCases) { read in
                    ChoiceRow(title: read.title, isSelected: filter.readProgress == read,
                              identifier: "libraryFilter.read.\(read.rawValue)") {
                        change { $0.readProgress = read }
                    }
                }
            } header: {
                SettingsHeader("Read Progress")
            } footer: {
                SettingsFooter("Not Finished shows series with chapters left to read, started or not.")
            }
        }
    }
}

/// Picks the genres one library shows. Loads the list from the server.
struct GenreFilterView: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    let category: MangaCategory

    @State private var genres: [String]?
    @State private var errorMessage: String?

    var body: some View {
        let options = model.libraryOptions(server, category)
        let filter = options.filter ?? model.libraryDefaults.filter
        Form {
            if let errorMessage {
                Section {
                    BrowseMessage(title: "Couldn't load genres", message: errorMessage,
                                  systemImage: "exclamationmark.triangle") { Task { await load() } }
                }
            } else if let genres {
                Section {
                    ChoiceRow(title: "Any Genre", isSelected: filter.genres.isEmpty, identifier: "genreFilter.any") {
                        update { $0.genres = [] }
                    }
                    // Picked genres the server no longer lists stay visible so they can be cleared.
                    let picked = Set(genres.map(LibraryFilter.fold))
                    let stale = LibraryFilter.genreList(filter.genres.filter { !picked.contains(LibraryFilter.fold($0)) })
                    ForEach(stale + genres, id: \.self) { genre in
                        let folded = LibraryFilter.fold(genre)
                        let isSelected = filter.genres.contains { LibraryFilter.fold($0) == folded }
                        ChoiceRow(title: genre, isSelected: isSelected, identifier: "genreFilter.\(genre)") {
                            update { f in
                                if isSelected {
                                    f.genres = f.genres.filter { LibraryFilter.fold($0) != folded }
                                } else {
                                    f.genres.insert(genre)
                                }
                            }
                        }
                    }
                } footer: {
                    SettingsFooter(genres.isEmpty ? "\(category.name) has no genres yet." : "Series in any picked genre are shown.")
                }
            } else {
                Section { ProgressView().frame(maxWidth: .infinity) }
            }
        }
        .settingsPage("\(category.name): Genres", systemImage: "tag")
        .task { await load() }
    }

    private func update(_ change: (inout LibraryFilter) -> Void) {
        var options = model.libraryOptions(server, category)
        var filter = options.filter ?? model.libraryDefaults.filter
        change(&filter)
        options.filter = filter
        model.setLibraryOptions(options, server, category)
    }

    private func load() async {
        do {
            genres = try await model.client(for: server).filterGenres(in: category)
            errorMessage = nil
        } catch {
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }
}

/// A list row that picks one option, with a check on the picked one.
struct ChoiceRow: View {
    let title: String
    let isSelected: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).choiceTitleStyle()
                Spacer()
                if isSelected { Image(panelName: "checkmark") }
            }
        }
        .accessibilityIdentifier(identifier)
        .accessibilityValue(isSelected ? "selected" : "")
    }
}
