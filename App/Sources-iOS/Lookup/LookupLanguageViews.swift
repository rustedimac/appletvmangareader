import SwiftUI
import MangaCore

/// The language button beside Translate Sentence (John, 2026-11-30): the
/// target language's name, the same height as Speak and Translate Sentence.
/// Picking a language changes it for this series; "Use … for All Series"
/// makes it the default too (docs/LOOKUP.md, "Target language").
struct LookupLanguageMenu: View {
    let lookup: LookupSession
    /// The system's translation languages (`LookupTranslation.supportedTargets`).
    let systemTargets: [String]

    var body: some View {
        let text = lookup.text
        let current = lookup.target
        Menu {
            Picker(text(.forThisSeries), selection: Binding(get: { lookup.languageSetting },
                                                           set: { lookup.chooseLanguage($0, forAllSeries: false) })) {
                Text(text(.deviceLanguage) + " · " + LookupLanguage.autonym(LookupLanguage.resolve(LookupLanguage.device)))
                    .tag(LookupLanguage.device)
                ForEach(LookupLanguage.targets(available: systemTargets), id: \.self) { language in
                    Text(Self.rowTitle(language)).tag(language)
                }
            }
            .pickerStyle(.inline)
            Button {
                lookup.chooseLanguage(lookup.languageSetting, forAllSeries: true)
            } label: {
                Label(text(.useForAll, LookupLanguage.autonym(current)), systemImage: "books.vertical")
            }
            .accessibilityIdentifier("lookup.language.useForAll")
        } label: {
            Label(LookupLanguage.shortLabel(current), systemImage: "globe")
        }
        .accessibilityLabel(text(.language))
        .accessibilityValue(LookupLanguage.autonym(current))
        .accessibilityIdentifier("lookup.language")
    }

    /// "Deutsch · German": its own name, then the name a person reading the
    /// rest of the app knows it by.
    static func rowTitle(_ language: String) -> String {
        let own = LookupLanguage.autonym(language)
        let local = LookupLanguage.name(language)
        return own == local ? own : "\(own) · \(local)"
    }
}

/// A machine translation under the sentence or the card's meanings, or why there isn't one.
struct LookupTranslationResult: View {
    let lookup: LookupSession
    let result: LookupSession.Translation
    /// Accessibility identifier of the translated text.
    let id: String

    var body: some View {
        let text = lookup.text
        switch result {
        case .none:
            EmptyView()
        case .working:
            ProgressView()
                .accessibilityIdentifier("\(id).working")
        case .done(let translated):
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(translated)
                    .font(.body)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(id)
                HStack(spacing: Space.xs) {
                    Text(text(.machineTranslation))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("\(id).label")
                    if LookupVoices.voice(for: lookup.target) != nil {
                        Button {
                            lookup.speak(translated, language: lookup.target)
                        } label: {
                            Image(systemName: "speaker.wave.2")
                                .font(.caption)
                                .frame(width: Size.minTarget, height: Size.minTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        // The 44 pt target reaches past the caption's line; the row keeps its height.
                        .padding(.vertical, -Space.m)
                        .accessibilityLabel(text(.speak))
                        .accessibilityIdentifier("\(id).speak")
                    }
                }
            }
        case .failed:
            message(text(.translateFailed), id: "\(id).failed")
        case .offline:
            message(text(.translateOffline), id: "\(id).offline")
        }
    }

    private func message(_ string: String, id: String) -> some View {
        Text(string)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }
}

/// Under a card whose meanings are English though another language was
/// asked for: why, and what can be done (download that language's
/// meanings, or translate these on the device, marked as machine translation).
struct LookupMeaningNote: View {
    let lookup: LookupSession
    let card: LookupCard
    /// False in the simulator, which has no translation models.
    let canTranslate: Bool
    @State private var model = LookupModel.shared
    @State private var availability: LookupTranslation.Availability = .unsupported

    private var code: String? { LookupLanguage.jmdictCode(for: lookup.target) }

    var body: some View {
        let text = lookup.text
        VStack(alignment: .leading, spacing: Space.s) {
            Text(message(text))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("lookup.card.meaningNote")
            if card.meaningSource == .englishNotDownloaded, let code {
                download(code, text)
            } else if canTranslate, availability != .unsupported, lookup.meaningTranslation == .none {
                Button {
                    lookup.requestMeaningTranslation()
                } label: {
                    Label(text(.translateMeanings), systemImage: "translate")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lookup.card.translateMeanings")
            }
            LookupTranslationResult(lookup: lookup, result: lookup.meaningTranslation, id: "lookup.card.meaningTranslation")
        }
        .task(id: lookup.target) {
            availability = await LookupTranslation.availability(from: LookupTranslation.english, to: lookup.target)
        }
        .onChange(of: code.map { model.glossState($0) }) { _, state in
            if state?.isInstalled == true { lookup.refreshCard() }
        }
    }

    private func message(_ text: LookupText) -> String {
        switch card.meaningSource {
        case .englishNotDownloaded: return text(.meaningsNotDownloaded)
        case .englishMissingForWord: return text(.meaningsMissingForWord)
        default: return text(.meaningsEnglishOnly)
        }
    }

    @ViewBuilder
    private func download(_ code: String, _ text: LookupText) -> some View {
        switch model.glossState(code) {
        case .notInstalled, .failed:
            let size = model.glossAvailable[code].map { LookupDictionaryFiles.sizeLabel(bytes: $0.compressedBytes) } ?? "…"
            Button(text(.downloadMeanings, size)) { model.downloadGlosses(code) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lookup.card.downloadMeanings")
                .task { model.refreshGlossAvailable(code) }
            if case .failed(let error) = model.glossState(code) {
                Text(LookupDictionaryState.message(for: error))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        case .downloading(let fraction):
            ProgressView(value: fraction) {
                Text(text(.downloading)).font(.caption)
            }
        case .installing:
            ProgressView()
        case .installed:
            EmptyView()
        }
    }
}
