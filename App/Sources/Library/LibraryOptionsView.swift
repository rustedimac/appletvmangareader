import SwiftUI
import MangaCore

/// A library's publication status and read progress filters: chips on
/// iPhone and iPad, rows on Apple TV's Library Defaults. (Genres are picked
/// per library.)
struct LibraryFilterSections: View {
    let filter: LibraryFilter
    let support: LibraryFilterSupport
    let change: ((inout LibraryFilter) -> Void) -> Void

    var body: some View {
        if support.contains(.status) {
            Section {
                // "Any" is picked while no status is, so "showing everything"
                // reads as a choice instead of four unpicked ones.
                choices([FilterChoice(title: Platform.isTV ? "Any Status" : "Any", isOn: filter.statuses.isEmpty,
                                      identifier: "libraryFilter.status.any") {
                    change { $0.statuses.removeAll() }
                }] + PublicationStatus.allCases.map { status in
                    FilterChoice(title: status.title, isOn: filter.statuses.contains(status),
                                 identifier: "libraryFilter.status.\(status.rawValue)") {
                        change { $0.statuses.formSymmetricDifference([status]) }
                    }
                })
            } header: {
                SettingsHeader("Status")
            } footer: {
                if !filter.statuses.isEmpty { SettingsFooter("Series without a status are hidden.") }
            }
        }

        if support.contains(.readProgress) {
            Section {
                #if targetEnvironment(macCatalyst)
                SettingsPicker("Read Progress", selection: Binding(get: { filter.readProgress }, set: { read in change { $0.readProgress = read } }),
                               options: ReadProgressFilter.allCases) { $0.title }
                    .settingsRow("libraryFilter.read")
                #else
                choices(ReadProgressFilter.allCases.map { read in
                    FilterChoice(title: read.title, isOn: filter.readProgress == read,
                                 identifier: "libraryFilter.read.\(read.rawValue)") {
                        change { $0.readProgress = read }
                    }
                })
                #endif
            } header: {
                if !Platform.isMac { SettingsHeader("Read Progress") }
            } footer: {
                SettingsFooter("Not Finished includes series you haven't started.")
            }
        }
    }

    @ViewBuilder
    private func choices(_ choices: [FilterChoice]) -> some View {
        #if os(tvOS)
        ForEach(choices) { choice in
            ChoiceRow(title: choice.title, isSelected: choice.isOn, identifier: choice.identifier, action: choice.pick)
        }
        #else
        FilterChips(choices: choices)
        #endif
    }
}

/// One choice of a filter.
struct FilterChoice: Identifiable {
    let title: String
    let isOn: Bool
    let identifier: String
    let pick: () -> Void

    var id: String { identifier }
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
                        ChoiceRow(title: genre, isSelected: filter.includes(genre: genre), identifier: "genreFilter.\(genre)") {
                            update { $0.toggle(genre: genre) }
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
