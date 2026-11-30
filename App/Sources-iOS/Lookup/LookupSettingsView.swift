import SwiftUI
import MangaCore

/// Settings > Default Reader Settings > Japanese Look Up > Dictionary
/// (docs/LOOKUP.md): the dictionary on this device and the credits its
/// licences ask for.
struct LookupSettingsView: View {
    @State private var model = LookupModel.shared
    @State private var confirmingDelete = false

    var body: some View {
        Form {
            Section(settingsHeader: "About") {
                Text("Look Up finds the words in a speech bubble you tap and shows their dictionary entries. Reading the page and looking up words happen on this \(Platform.deviceName); only the dictionary download uses the internet.")
                    .settingsInfoText()
                    .accessibilityIdentifier("lookupSettings.about")
            }

            Section {
                status
                if model.state.isInstalled, !model.usesLocalFile {
                    if let update = model.update {
                        Button("Update Dictionary (\(LookupDictionaryFiles.sizeLabel(bytes: update.compressedBytes)))") { model.download() }
                            .accessibilityIdentifier("lookupSettings.update")
                    }
                    Button("Delete Dictionary", role: .destructive) { confirmingDelete = true }
                        .accessibilityIdentifier("lookupSettings.delete")
                }
            } header: {
                SettingsHeader("Dictionary")
            } footer: {
                Text("The dictionary is downloaded once, about 20 MB, and takes about 65 MB on this \(Platform.deviceName). The app looks for a newer one once a month while Look Up is in use.")
            }

            Section {
                NavigationLink {
                    LookupSourcesView()
                } label: {
                    Label("Dictionary Sources", systemImage: "books.vertical")
                }
                .accessibilityIdentifier("lookupSettings.sources")
            }
        }
        .settingsPage("Japanese Look Up", systemImage: "character.book.closed")
        .task { model.refreshAvailable() }
        .confirmationDialog("Delete the dictionary?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete", role: .destructive) { model.delete() }
                .accessibilityIdentifier("lookupSettings.confirmDelete")
        } message: {
            Text("Look Up stops working until the dictionary is downloaded again.")
        }
    }

    @ViewBuilder
    private var status: some View {
        switch model.state {
        case .installed(let manifest):
            LabeledContent("Installed", value: installedLabel(manifest))
                .accessibilityIdentifier("lookupSettings.installed")
            if let error = model.lastUpdateError {
                Text(LookupDictionaryState.message(for: error))
                    .foregroundStyle(.secondary)
                    .settingsInfoText()
            }
        default:
            LookupDictionaryStatus(model: model)
                .padding(.vertical, Space.xs)
        }
    }

    private func installedLabel(_ manifest: LookupDictionaryManifest) -> String {
        if model.usesLocalFile { return "Test file" }
        return "\(LookupDictionaryFiles.dateLabel(version: manifest.version)) · \(LookupDictionaryFiles.sizeLabel(bytes: manifest.bytes))"
    }
}

/// The attribution the dictionary's licences ask for, with links.
struct LookupSourcesView: View {
    private struct Source: Identifiable {
        let id: String
        let title: String
        let text: String
        let links: [(String, String)]
    }

    private static let sources: [Source] = [
        Source(id: "edrdg", title: "JMdict and KANJIDIC2",
               text: "This app uses the JMdict and KANJIDIC2 dictionary files. These files are the property of the Electronic Dictionary Research and Development Group, and are used in conformance with the Group's licence (CC BY-SA 4.0).",
               links: [("EDRDG licence", "https://www.edrdg.org/edrdg/licence.html"),
                       ("JMdict project", "https://www.edrdg.org/wiki/index.php/JMdict-EDICT_Dictionary_Project"),
                       ("KANJIDIC project", "https://www.edrdg.org/wiki/index.php/KANJIDIC_Project")]),
        Source(id: "kanjium", title: "Pitch accents",
               text: "The pitch accent notation, verb particle data, phonetics, homonyms and other additions or modifications to EDICT, KANJIDIC or KRADFILE were provided by Uros O. through his free database (Kanjium, CC BY-SA 4.0).",
               links: [("Kanjium", "https://github.com/mvf/kanjium")]),
        Source(id: "jlpt", title: "JLPT levels",
               text: "JLPT levels are unofficial: no official word lists have been published since 2010. They come from Jonathan Waller's JLPT Resources (CC BY), as prepared by stephenmk (CC BY-SA 4.0).",
               links: [("JLPT Resources", "https://www.tanos.co.uk/jlpt/"),
                       ("yomitan-jlpt-vocab", "https://github.com/stephenmk/yomitan-jlpt-vocab")]),
        Source(id: "database", title: "The dictionary file",
               text: "The dictionary file this app downloads is built from the sources above and is distributed under CC BY-SA 4.0. The files were converted to JSON by the jmdict-simplified project.",
               links: [("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
                       ("How it is built", "https://github.com/rustedimac/appletvmangareader/blob/main/docs/LOOKUP.md"),
                       ("jmdict-simplified", "https://github.com/scriptin/jmdict-simplified")]),
    ]

    var body: some View {
        Form {
            ForEach(Self.sources) { source in
                Section(settingsHeader: source.title) {
                    Text(source.text)
                        .settingsInfoText()
                        .accessibilityIdentifier("lookupSources.\(source.id)")
                    ForEach(source.links, id: \.1) { title, address in
                        if let url = URL(string: address) {
                            Link(destination: url) {
                                Label(title, systemImage: "arrow.up.right.square")
                            }
                        }
                    }
                }
            }
        }
        .settingsPage("Dictionary Sources", systemImage: "books.vertical")
    }
}
