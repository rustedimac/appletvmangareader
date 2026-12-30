import AVFoundation
import SwiftUI
import MangaCore

/// Settings > Default Reader Settings > All Readers > Japanese Look Up > Dictionary
/// (docs/LOOKUP.md): the dictionary on this device and the credits its
/// licences ask for.
struct LookupSettingsView: View {
    @State private var model = LookupModel.shared
    @State private var confirmingDelete = false

    var body: some View {
        Form {
            Section(settingsHeader: "About") {
                Text(DeviceName.words("\(Platform.isMac ? "Right-click" : "Tap") a speech bubble to see its words in the dictionary. It all happens on this \(Platform.deviceName); only the dictionary is downloaded."))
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
                Text("About 19 MB to download and 65 MB on this \(Platform.deviceName). Checks for a newer one once a month.")
                    .font(TextStyle.fineDetail)
            }

            Section {
                if model.isReady {
                    SettingsLink {
                        LookupMeaningsPage()
                    } label: {
                        Label("Meanings in Other Languages", panelImage: "globe")
                    }
                    .accessibilityIdentifier("lookupSettings.meanings")
                }
                SettingsLink {
                    KoreanDictionaryPage()
                } label: {
                    Label("Korean Dictionary", panelImage: "character.book.closed")
                }
                .accessibilityIdentifier("lookupSettings.korean")
                SettingsLink {
                    LookupSourcesView()
                } label: {
                    Label("Dictionary Sources", panelImage: "panel.dictionary")
                }
                .accessibilityIdentifier("lookupSettings.sources")
            }
        }
        .settingsPage(Platform.isMac ? "Dictionaries" : Platform.lookUpGroup, systemImage: "character.book.closed")
        .task { model.refreshIndex() }
        .confirmDestructive("Delete the dictionary?", isPresented: $confirmingDelete,
                            action: "Delete", actionID: "lookupSettings.confirmDelete",
                            message: "Look Up stops working until the dictionary is downloaded again. Meanings in other languages are deleted too.") {
            model.delete()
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
        Source(id: "kanjivg", title: "Stroke order",
               text: "Stroke order drawings come from KanjiVG, copyright Ulrich Apel, released under the Creative Commons Attribution-ShareAlike 3.0 licence. They are a separate download that keeps that licence.",
               links: [("KanjiVG", "https://kanjivg.tagaini.net"),
                       ("CC BY-SA 3.0", "https://creativecommons.org/licenses/by-sa/3.0/")]),
        Source(id: "krdict", title: "Korean dictionary and Korean meanings",
               text: "The Korean dictionary and the Korean meanings come from the Basic Korean Dictionary (한국어기초사전) of the National Institute of Korean Language, released under the Creative Commons Attribution-ShareAlike 2.0 Korea licence. On Korean pages it gives each word's Korean definitions, examples, level and hanja, and its human translations in eleven languages. Its Korean words also list their Japanese equivalents, which are matched to JMdict's words here. The same Korean words' human translations give the Vietnamese, Thai, Indonesian, Mongolian and Arabic meanings, each marked \"via Korean\" with the Korean word it came through. They are separate downloads that keep that licence.",
               links: [("한국어기초사전", "https://krdict.korean.go.kr"),
                       ("CC BY-SA 2.0 KR", "https://creativecommons.org/licenses/by-sa/2.0/kr/")]),
        Source(id: "zhwiktionary", title: "Chinese meanings",
               text: "Chinese meanings of Japanese words come from the Japanese entries of Chinese Wiktionary (維基詞典), by its contributors, released under the Creative Commons Attribution-ShareAlike 4.0 licence, as extracted by Kaikki.org. They are matched to JMdict's words here and shown in your script, simplified or traditional. They are a separate download that keeps that licence.",
               links: [("Chinese Wiktionary", "https://zh.wiktionary.org"),
                       ("Kaikki.org", "https://kaikki.org"),
                       ("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/")]),
        Source(id: "database", title: "The dictionary file",
               text: "The dictionary file this app downloads is built from the sources above and is distributed under CC BY-SA 4.0. The files were converted to JSON by the jmdict-simplified project.",
               links: [("CC BY-SA 4.0", "https://creativecommons.org/licenses/by-sa/4.0/"),
                       ("How it is built", "https://github.com/rustedimac/ato-reader-downloads/blob/main/docs/LOOKUP.md"),
                       ("jmdict-simplified", "https://github.com/scriptin/jmdict-simplified")]),
    ]

    var body: some View {
        Form {
            // Each source's words are its section's header, text on the
            // page, so its links are one rounded card under them
            // (`SettingsInfoHeader`).
            ForEach(Self.sources) { source in
                Section {
                    ForEach(source.links, id: \.1) { title, address in
                        if let url = URL(string: address) {
                            Link(destination: url) {
                                RowActionLabel(title, systemImage: "arrow.up.right.square")
                            }
                        }
                    }
                } header: {
                    SettingsInfoHeader(source.title) {
                        Text(source.text)
                            .accessibilityIdentifier("lookupSources.\(source.id)")
                    }
                }
            }
            LookupPackCredits()
        }
        .settingsPage("Dictionary Sources", systemImage: "panel.dictionary")
    }
}

/// Settings > Default Reader Settings > All Readers > Japanese Look Up > Voice: which
/// installed Japanese voice Speak uses, and how fast (docs/LOOKUP.md,
/// "Voices"). One setting for the whole app.
struct LookupVoiceSettingsView: View {
    @AppStorage(LookupVoices.voiceKey) private var voiceID = ""
    @AppStorage(LookupVoices.rateKey) private var rate = 1.0
    @AppStorage(LookupVoices.voiceKey(for: LookupVoices.korean)) private var koreanVoiceID = ""
    @State private var voices: [AVSpeechSynthesisVoice] = []
    @State private var koreanVoices: [AVSpeechSynthesisVoice] = []
    @State private var synthesizer = AVSpeechSynthesizer()
    @Environment(\.openURL) private var openURL

    private static let sample = "今日はいい天気ですね。"
    private static let koreanSample = "오늘은 날씨가 좋네요."

    var body: some View {
        Form {
            Section {
                SettingsPicker("Japanese Voice", selection: $voiceID, options: [""] + voices.map(\.identifier),
                               systemImage: "speaker.wave.2") { id in
                    if id.isEmpty {
                        // Short, so the row's title isn't cut on iPhone.
                        return voices.first.map { "Best: \($0.name)" } ?? "Best Installed"
                    }
                    guard let voice = voices.first(where: { $0.identifier == id }) else { return id }
                    return "\(voice.name) · \(LookupVoices.qualityLabel(voice))"
                }
                .accessibilityIdentifier("lookupVoice.voice")
                // Korean pages (docs/LOOKUP.md, "Korean pages").
                SettingsPicker("Korean Voice", selection: $koreanVoiceID, options: [""] + koreanVoices.map(\.identifier),
                               systemImage: "speaker.wave.2") { id in
                    if id.isEmpty { return koreanVoices.first.map { "Best: \($0.name)" } ?? "Best Installed" }
                    guard let voice = koreanVoices.first(where: { $0.identifier == id }) else { return id }
                    return "\(voice.name) · \(LookupVoices.qualityLabel(voice))"
                }
                .accessibilityIdentifier("lookupVoice.koreanVoice")
                SettingsPicker("Speaking Rate", selection: $rate, options: LookupVoices.rates,
                               systemImage: "gauge.with.dots.needle.50percent") { LookupVoices.rateLabel($0) }
                    .accessibilityIdentifier("lookupVoice.rate")
                Button {
                    synthesizer.stopSpeaking(at: .immediate)
                    let utterance = AVSpeechUtterance(string: Self.sample)
                    utterance.voice = LookupVoices.voice(for: LookupVoices.japanese)
                    utterance.rate = LookupVoices.rate
                    synthesizer.speak(utterance)
                } label: {
                    Label("Play Sample", panelImage: "play.circle")
                }
                .accessibilityIdentifier("lookupVoice.sample")
                Button {
                    synthesizer.stopSpeaking(at: .immediate)
                    let utterance = AVSpeechUtterance(string: Self.koreanSample)
                    utterance.voice = LookupVoices.voice(for: LookupVoices.korean)
                    utterance.rate = LookupVoices.rate
                    synthesizer.speak(utterance)
                } label: {
                    Label("Play Korean Sample", panelImage: "play.circle")
                }
                .accessibilityIdentifier("lookupVoice.koreanSample")
            } header: {
                SettingsHeader("Speak")
            } footer: {
                Text("Enhanced and Premium voices on this \(Platform.deviceName) sound the most natural. Siri's voices aren't available to apps.")
                    .font(TextStyle.fineDetail)
            }

            if voices.allSatisfy({ $0.quality == .default }) || koreanVoices.allSatisfy({ $0.quality == .default }) {
                Section {
                    if let url = LookupVoices.settingsURL {
                        Button {
                            openURL(url)
                        } label: {
                            Label(Platform.isMac ? "Open System Settings" : "Open Settings", panelImage: "gear")
                        }
                        .accessibilityIdentifier("lookupVoice.openSettings")
                    }
                } header: {
                    SettingsHeader(voices.isEmpty ? "Get a Japanese Voice" : "Get a Better Voice")
                } footer: {
                    SettingsFooter((voices.isEmpty ? "No Japanese voice is installed, so Speak can't read aloud yet. " : "")
                                   + "To add one, open \(Platform.isMac ? "System Settings" : "the Settings app") > Accessibility > Read & Speak > Voices > Japanese (or Korean).")
                        .accessibilityIdentifier("lookupVoice.tip")
                }
            }
        }
        .settingsPage("Voice", systemImage: "speaker.wave.2")
        .onAppear {
            voices = LookupVoices.voices(for: LookupVoices.japanese)
            koreanVoices = LookupVoices.voices(for: LookupVoices.korean)
            if LookupVoices.isEloquence(identifier: koreanVoiceID) { koreanVoiceID = "" }
            // A voice chosen before Eloquence voices were left out goes back to Best Installed.
            if LookupVoices.isEloquence(identifier: voiceID) { voiceID = "" }
        }
        // Back from the Settings app with a new voice downloaded.
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
            voices = LookupVoices.voices(for: LookupVoices.japanese)
            koreanVoices = LookupVoices.voices(for: LookupVoices.korean)
        }
    }
}

/// Settings > Default Reader Settings > All Readers > Japanese Look Up > Word Chip Colors
/// (Look mockup, John 2026-12-07): each colouring with sample chips under
/// it, so you see what you pick. A tap applies it at once.
struct LookupChipColorsPage: View {
    @AppStorage(LookupChipColors.key) private var chipColors = LookupChipColors.standard

    /// Sample words and what colours them in each choice.
    private static let samples: [LookupChipColors: [(String, Color?)]] = [
        .partOfSpeech: [("枕元", LookupWordColors.color(.noun)), ("坐って", LookupWordColors.color(.verb)),
                        ("静か", LookupWordColors.color(.adjective)), ("もう", LookupWordColors.color(.adverb))],
        .jlpt: [("枕元", LookupWordColors.color(2)), ("坐って", LookupWordColors.color(3)),
                ("いる", LookupWordColors.color(5)), ("静か", LookupWordColors.color(4))],
        .none: [("枕元", nil), ("坐って", nil), ("静か", nil), ("と", nil)],
    ]

    var body: some View {
        Form {
            Section {
                // The mockup's order, default first (allCases lists JLPT first).
                ForEach([LookupChipColors.partOfSpeech, .jlpt, .none]) { option in
                    Button { chipColors = option } label: { row(option) }
                        .buttonStyle(.plain)
                        #if targetEnvironment(macCatalyst)
                        .background { FormRowClick { chipColors = option } }
                        #endif
                        .accessibilityIdentifier("chipColors.\(option.rawValue)")
                        .accessibilityAddTraits(chipColors == option ? .isSelected : [])
                }
            } footer: {
                SettingsFooter(DeviceName.words("Tap the ⓘ after the chips to see what each color means."))
            }
        }
        .settingsPage("Word Chip Colors", systemImage: "paintpalette")
    }

    private func row(_ option: LookupChipColors) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack {
                Text(option.title)
                Spacer(minLength: Space.m)
                if chipColors == option {
                    Image(panelName: "checkmark").checkMarkStyle(true)
                        .accessibilityHidden(true)
                }
            }
            Text(option.subtitle)
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
            LookupFlowLayout(spacing: Space.s, lineSpacing: Space.s) {
                ForEach(Self.samples[option] ?? [], id: \.0) { word, tint in
                    Text(word).chipFace(tint: tint)
                }
            }
            .padding(.top, Space.xs)
            .accessibilityHidden(true)
        }
        .padding(.vertical, Space.xs)
        .contentShape(Rectangle())
    }
}
