import SwiftUI
import MangaCore

/// Shown in the panel when a Korean bubble was held and the Korean
/// dictionary isn't on this device yet (docs/LOOKUP.md, "Korean pages").
struct KoreanDictionaryPrompt: View {
    let lookup: LookupSession
    @State private var model = KoreanLookupModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Look Up needs its Korean dictionary")
                .font(AppFont.ui(.headline))
            Text("The Korean dictionary is downloaded once and kept on this \(Platform.deviceName). After that Look Up works on Korean pages without a connection.")
                .font(AppFont.ui(.subheadline))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            KoreanDictionaryStatus(model: model)
        }
        .onChange(of: model.isReady) { _, _ in lookup.koreanDictionaryBecameReady() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.needsKoreanDictionary")
    }
}

/// The Korean dictionary's download button, progress and messages: the
/// panel's prompt and the settings page.
struct KoreanDictionaryStatus: View {
    let model: KoreanLookupModel
    @State private var lookupModel = LookupModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            switch model.state {
            case .notInstalled, .failed:
                Button(downloadTitle) { model.download() }
                    .filledButtonStyle()
                    .accessibilityIdentifier("lookup.korean.download")
                if case .failed(let error) = model.state {
                    Text(LookupDictionaryState.message(for: error))
                        .font(AppFont.ui(.subheadline))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("lookup.korean.message")
                }
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading… \(Int((fraction * 100).rounded()))%")
                        .font(AppFont.ui(.subheadline))
                }
                .accessibilityIdentifier("lookup.korean.progress")
                Button("Cancel", role: .cancel) { model.cancel(.korean) }
                    .accessibilityIdentifier("lookup.korean.cancel")
            case .installing:
                ProgressView {
                    Text("Installing…").font(AppFont.ui(.subheadline))
                }
            case .installed:
                Label("Korean dictionary installed", panelImage: "checkmark.circle")
                    .font(AppFont.ui(.subheadline))
                    .accessibilityIdentifier("lookup.korean.installed")
            }
        }
        .task { lookupModel.refreshIndex() }
    }

    private var downloadTitle: String {
        guard let size = model.downloadSize(.korean) else { return "Download Korean Dictionary" }
        return "Download Korean Dictionary (\(LookupDictionaryFiles.sizeLabel(bytes: size)))"
    }
}

/// Why a Korean word's meanings aren't in the chosen language, and the
/// download that brings them (`LookupCard.init(korean:)`).
struct KoreanMeaningNote: View {
    let lookup: LookupSession
    let card: LookupCard
    @State private var model = KoreanLookupModel.shared

    private var code: String? { KoreanDictionaryRelease.packCode(for: lookup.target) }

    var body: some View {
        let text = lookup.text
        VStack(alignment: .leading, spacing: Space.s) {
            Text(message(text))
                .font(AppFont.ui(.caption))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("lookup.card.meaningNote")
            if card.meaningSource == .englishNotDownloaded, let code {
                download(code, text)
            }
        }
        .onChange(of: code.map { model.glossState($0) }) { _, state in
            if state?.isInstalled == true { lookup.refreshCard() }
        }
    }

    private func message(_ text: LookupText) -> String {
        switch card.meaningSource {
        case .englishNotDownloaded: return text(.koreanMeaningsNotDownloaded)
        case .englishMissingForWord: return text(.koreanMeaningMissing)
        default: return text(.meaningsEnglishOnly)
        }
    }

    @ViewBuilder
    private func download(_ code: String, _ text: LookupText) -> some View {
        switch model.glossState(code) {
        case .notInstalled, .failed:
            let size = model.downloadSize(.koreanGlosses(code)).map { LookupDictionaryFiles.sizeLabel(bytes: $0) } ?? "…"
            Button(text(.downloadMeanings, size)) { model.downloadGlosses(code) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lookup.card.downloadMeanings")
            if case .failed(let error) = model.glossState(code) {
                Text(LookupDictionaryState.message(for: error))
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lookup.card.downloadFailed")
            }
        case .downloading(let fraction):
            ProgressView(value: fraction) {
                Text(text(.downloading)).font(AppFont.ui(.caption))
            }
        case .installing:
            ProgressView()
        case .installed:
            EmptyView()
        }
    }
}

/// Settings > Default Reader Settings > All Readers > Japanese Look Up > Dictionary >
/// Korean Dictionary: the Korean dictionary and its meanings in other
/// languages, each a download with its size and one button.
struct KoreanDictionaryPage: View {
    @State private var model = KoreanLookupModel.shared
    @State private var lookupModel = LookupModel.shared
    @State private var confirmingDelete = false
    @State private var deleting: String?

    var body: some View {
        Form {
            Section {
                switch model.state {
                case .installed(let manifest):
                    LabeledContent("Installed", value: "\(LookupDictionaryFiles.dateLabel(version: manifest.version)) · \(LookupDictionaryFiles.sizeLabel(bytes: manifest.bytes))")
                        .accessibilityIdentifier("koreanDictionary.installed")
                    Button("Delete Korean Dictionary", role: .destructive) { confirmingDelete = true }
                        .accessibilityIdentifier("koreanDictionary.delete")
                default:
                    KoreanDictionaryStatus(model: model)
                        .padding(.vertical, Space.xs)
                }
            } footer: {
                let ask = Platform.isMac ? "look up" : "hold"
                SettingsFooter("Every word of the Basic Korean Dictionary, with definitions, examples, level and hanja. The first time you \(ask) Korean text, Look Up offers this download.")
            }
            Section {
                ForEach(codes, id: \.self) { code in row(code) }
            } header: {
                SettingsHeader("Meanings in Other Languages")
            } footer: {
                SettingsFooter("The Translate Into language downloads by itself the first time a Korean word needs it. Languages the dictionary has no meanings in use English.")
            }
        }
        .settingsPage("Korean Dictionary", systemImage: "character.book.closed")
        .task { lookupModel.refreshIndex() }
        .confirmDestructive("Delete the Korean dictionary?", isPresented: $confirmingDelete,
                            action: "Delete", actionID: "koreanDictionary.confirmDelete",
                            message: "Look Up stops working on Korean pages until it is downloaded again. Its meanings in other languages are deleted too.") {
            model.delete()
        }
        .confirmDestructive("Delete \(deleting.map(name) ?? "") meanings?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            action: "Delete", actionID: "koreanDictionary.confirmDeleteMeanings",
                            message: "Korean words show their Korean definitions until you download the language again.") {
            if let deleting { model.deleteGlosses(deleting) }
        }
    }

    /// KRDict's languages, by name.
    private var codes: [String] {
        KoreanDictionaryRelease.languages.sorted { name($0).localizedCompare(name($1)) == .orderedAscending }
    }

    private static let languages = ["eng": "en", "jpn": "ja", "zho": "zh-Hans", "fre": "fr", "spa": "es", "rus": "ru",
                                    "mon": "mn", "vie": "vi", "tha": "th", "ind": "id", "ara": "ar"]

    private func name(_ code: String) -> String {
        code == "zho" ? "Chinese" : LookupLanguage.name(Self.languages[code] ?? code)
    }

    private func row(_ code: String) -> some View {
        let state = model.glossState(code)
        return HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(name(code))
                Text(status(state, code))
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("koreanDictionary.\(code).status")
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Space.s)
            Group {
                switch state {
                case .notInstalled, .failed: Button("Download") { model.downloadGlosses(code) }
                case .downloading: Button("Cancel") { model.cancel(.koreanGlosses(code)) }
                case .installing: ProgressView()
                case .installed: Button("Delete", role: .destructive) { deleting = code }
                }
            }
            .buttonStyle(.borderless)
            .frame(minHeight: Size.minTarget)
            .accessibilityIdentifier("koreanDictionary.\(code).button")
        }
    }

    private func status(_ state: LookupDictionaryState, _ code: String) -> String {
        switch state {
        case .notInstalled: model.downloadSize(.koreanGlosses(code)).map { LookupDictionaryFiles.sizeLabel(bytes: $0) } ?? "Not downloaded"
        case .failed(let error): LookupDictionaryState.message(for: error)
        case .downloading(let fraction): "Downloading… \(Int((fraction * 100).rounded()))%"
        case .installing: "Installing…"
        case .installed(let manifest): "Downloaded · \(LookupDictionaryFiles.sizeLabel(bytes: manifest.bytes))"
        }
    }
}
