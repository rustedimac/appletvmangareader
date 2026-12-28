import SwiftUI
import MangaCore

/// The language button beside Translate Sentence (John, 2026-11-30): the
/// target language's name, the same height as Speak and Translate Sentence.
/// A pick sticks until the next one: it becomes the default for every
/// series (John, 2026-12-03; docs/LOOKUP.md, "Target language").
struct LookupLanguageMenu: View {
    let lookup: LookupSession
    /// The system's translation languages (`LookupTranslation.supportedTargets`).
    let systemTargets: [String]

    var body: some View {
        #if targetEnvironment(macCatalyst)
        // The system's menu button there has no icon and another size: drawn as the
        // small bordered buttons beside it.
        menu {
            label
                .font(AppFont.ui(.subheadline))
                .foregroundStyle(.tint)
                .padding(.horizontal, 10) // margin-ok: inside the button
                .frame(height: 20)
                .background(.tint.opacity(0.055), in: RoundedRectangle(cornerRadius: Radius.small))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        #else
        menu { label }
        #endif
    }

    private var label: some View { Label(LookupLanguage.shortLabel(lookup.target), panelImage: "globe") }

    private func menu(@ViewBuilder label: () -> some View) -> some View {
        let text = lookup.text
        return Menu {
            Picker(text(.language), selection: Binding(get: { lookup.languageSetting },
                                                       set: { lookup.chooseLanguage($0) })) {
                Text(text(.deviceLanguage) + " · " + LookupLanguage.autonym(LookupLanguage.resolve(LookupLanguage.device)))
                    .tag(LookupLanguage.device)
                ForEach(LookupLanguage.targets(available: systemTargets), id: \.self) { language in
                    Text(Self.rowTitle(language)).tag(language)
                }
            }
            .pickerStyle(.inline)
        } label: {
            label()
        }
        .accessibilityLabel(text(.language))
        .accessibilityValue(LookupLanguage.autonym(lookup.target))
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
                    .font(AppFont.ui(.body))
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier(id)
                HStack(spacing: Space.xs) {
                    Text(text(.machineTranslation))
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("\(id).label")
                    if LookupVoices.installedIfLoaded != nil, LookupVoices.voice(for: lookup.target) != nil {
                        Button {
                            lookup.speak(translated, language: lookup.target, key: id)
                        } label: {
                            Image(panelName: lookup.speakerSymbol(id))
                                .font(AppFont.ui(.caption))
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
            .font(AppFont.ui(.subheadline))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(id)
    }
}

/// A card whose meanings are English though another language was asked
/// for (John, 2026-12-04: "shouldn't changing language also bring up that
/// language's dictionary?"). Before the English meanings: why, and that
/// language's own meanings (downloading, started by the pick) or, for a
/// language no dictionary has meanings in (Italian, Portuguese, Hindi…), the
/// meanings translated on this device as soon as its translation model is
/// there, marked as machine translation. The English then folds away.
struct LookupMeaningNote<English: View>: View {
    let lookup: LookupSession
    let card: LookupCard
    /// False in the simulator, which has no translation models.
    let canTranslate: Bool
    @ViewBuilder let english: () -> English
    @State private var model = LookupModel.shared
    @State private var availability: LookupTranslation.Availability = .unsupported
    @State private var showsEnglish = false

    private var code: String? { LookupLanguage.jmdictCode(for: lookup.target) }
    /// The meanings download failed (not published yet, or offline): translate meanwhile.
    private var glossesFailed: Bool {
        guard let code, case .failed = model.glossState(code) else { return false }
        return true
    }

    private var translated: Bool {
        if case .done = lookup.meaningTranslation { return true }
        return false
    }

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
            } else if canTranslate, availability == .needsDownload, lookup.meaningTranslation == .none {
                // The system asks before downloading a translation model: only on a tap.
                Button {
                    lookup.requestMeaningTranslation()
                } label: {
                    Label(text(.translateMeanings), panelImage: "translate")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lookup.card.translateMeanings")
            }
            LookupTranslationResult(lookup: lookup, result: lookup.meaningTranslation, id: "lookup.card.meaningTranslation")
            if translated {
                DisclosureGroup(isExpanded: $showsEnglish) {
                    english()
                        .padding(.top, Space.xs)
                } label: {
                    Text(text(.englishMeanings))
                        .font(AppFont.ui(.subheadline))
                }
                .accessibilityIdentifier("lookup.card.englishMeanings")
            } else {
                english()
            }
        }
        .task(id: "\(lookup.target)|\(card.word)|\(card.senses.first?.glosses.first ?? "")|\(glossesFailed)") {
            availability = await LookupTranslation.availability(from: LookupTranslation.english, to: lookup.target)
            // Installed: translate right away, nothing to ask.
            if canTranslate, availability == .installed, card.meaningSource != .englishNotDownloaded || glossesFailed || lookup.isGuest,
               lookup.meaningTranslation == .none {
                lookup.requestMeaningTranslation()
            }
        }
        .onChange(of: code.map { model.glossState($0) }) { _, state in
            if state?.isInstalled == true { lookup.refreshCard() }
        }
    }

    private func message(_ text: LookupText) -> String {
        switch card.meaningSource {
        case .englishNotDownloaded: return text(.meaningsNotDownloaded)
        case .englishMissingForWord: return text(.meaningsMissingForWord)
        default:
            // Translating, or translated: say where the meanings come from.
            guard canTranslate, availability == .installed || translated else { return text(.meaningsEnglishOnly) }
            return text(.noDictionaryInLanguage, Self.languageName(lookup.target, text))
        }
    }

    /// The language's name to go in a sentence of the panel's language:
    /// its own name when the panel is in it ("한국어"), else the English name.
    static func languageName(_ language: String, _ text: LookupText) -> String {
        guard text.language != "en" else { return LookupLanguage.name(language, in: Locale(identifier: "en")) }
        let own = LookupLanguage.autonym(language)
        // Italian and Portuguese write language names in lower case.
        return ["it", "pt"].contains(text.language) ? own.lowercased() : own
    }

    @ViewBuilder
    private func download(_ code: String, _ text: LookupText) -> some View {
        switch model.glossState(code) {
        case .notInstalled, .failed:
            let size = model.glossDownloadSize(code).map { LookupDictionaryFiles.sizeLabel(bytes: $0) } ?? "…"
            Button(text(.downloadMeanings, size)) { model.downloadGlosses(code) }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityIdentifier("lookup.card.downloadMeanings")
                .task { model.refreshIndex() }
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
