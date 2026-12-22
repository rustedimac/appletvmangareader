import SwiftUI
import MangaCore

/// Settings > Default Reader Settings > All Readers > Japanese Look Up > Dictionary >
/// Meanings in Other Languages: every language the release index lists
/// (`LookupPackIndex`), each with its size and one button.
struct LookupMeaningsPage: View {
    @State private var model = LookupModel.shared
    @State private var deleting: LookupPack?

    var body: some View {
        Form {
            Section {
                ForEach(packs) { pack in
                    if let code = pack.glossCode { row(pack, code: code) }
                }
            } footer: {
                SettingsFooter(packs.isEmpty
                    ? "The list of languages isn't available yet. Connect to the internet and open this page again."
                    : "English comes with the dictionary. The Translate Into language downloads by itself.")
            }
        }
        .settingsPage("Meanings in Other Languages", systemImage: "globe")
        .task { model.refreshIndex() }
        .confirmDestructive("Delete \(deleting.map(title) ?? "") meanings?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            action: "Delete", actionID: "lookupMeanings.confirmDelete",
                            message: "Words show their English meanings until you download the language again.") {
            if let code = deleting?.glossCode { model.deleteGlosses(code) }
        }
    }

    private var packs: [LookupPack] {
        (model.index?.packs ?? []).filter { $0.glossCode != nil }
            .sorted { LookupLanguage.name($0.languages.last ?? "").localizedCompare(LookupLanguage.name($1.languages.last ?? "")) == .orderedAscending }
    }

    private func title(_ pack: LookupPack) -> String { LookupLanguage.name(pack.languages.last ?? "") }

    private func row(_ pack: LookupPack, code: String) -> some View {
        let state = model.glossState(code)
        return HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(LookupLanguageMenu.rowTitle(pack.languages.last ?? ""))
                Text(status(state, pack))
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("lookupMeanings.\(code).status")
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            Group {
                switch state {
                case .notInstalled, .failed: Button("Download") { model.downloadGlosses(code) }
                case .downloading: Button("Cancel") { model.cancelGlosses(code) }
                case .installing: ProgressView()
                case .installed: Button("Delete", role: .destructive) { deleting = pack }
                }
            }
            .buttonStyle(.borderless)
            .frame(minHeight: Size.minTarget)
            .accessibilityLabel(accessibilityLabel(state, pack))
            .accessibilityIdentifier("lookupMeanings.\(code).button")
        }
    }

    private func status(_ state: LookupDictionaryState, _ pack: LookupPack) -> String {
        switch state {
        case .notInstalled: LookupDictionaryFiles.sizeLabel(bytes: pack.manifest.compressedBytes)
        case .failed(let error): LookupDictionaryState.message(for: error)
        case .downloading(let fraction): "Downloading… \(Int((fraction * 100).rounded()))%"
        case .installing: "Installing…"
        case .installed(let manifest): "Downloaded · \(LookupDictionaryFiles.sizeLabel(bytes: manifest.bytes))"
        }
    }

    private func accessibilityLabel(_ state: LookupDictionaryState, _ pack: LookupPack) -> String {
        switch state {
        case .notInstalled, .failed: "Download \(title(pack))"
        case .downloading: "Cancel \(title(pack))"
        case .installing: "Installing \(title(pack))"
        case .installed: "Delete \(title(pack))"
        }
    }
}

/// Dictionary Sources' last section: every file Japanese Look Up can
/// download, with its size, licence and credit from the release index. The
/// credits above it are in the app, so they show without the internet.
struct LookupPackCredits: View {
    @State private var model = LookupModel.shared

    var body: some View {
        let packs = (model.index?.packs ?? []).filter { $0.languages.first == "ja" }
        Group {
            if !packs.isEmpty {
                Section(settingsHeader: "Files") {
                    ForEach(packs) { pack in
                        // The size stays on the name's line, however long the credit is.
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            LabeledContent(pack.name, value: LookupDictionaryFiles.sizeLabel(bytes: pack.manifest.compressedBytes))
                            Text("\(pack.licence). \(pack.credit)")
                                .font(TextStyle.detail)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("lookupSources.file.\(pack.id)")
                    }
                }
            }
        }
        .task { model.refreshIndex() }
    }
}
