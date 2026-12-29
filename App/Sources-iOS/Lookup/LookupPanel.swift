import SwiftUI
import MangaCore

/// The Look Up panel (docs/LOOKUP.md): the tapped bubble's sentence with
/// furigana, its words, and the selected word's dictionary card. Written for
/// readers who know kana: readings are hiragana, never romaji.
struct LookupPanel: View {
    let lookup: LookupSession
    var onClose: (() -> Void)? = nil
    /// Side margin: `defaultMargin` in the iPhone sheet and the side panel;
    /// the screen margin (`Layout.contentMargin`) in the iPad bottom panel.
    var margin: CGFloat = LookupPanel.defaultMargin
    @State private var availability: LookupTranslation.Availability = .unsupported
    /// The system's translation languages, for the language menu.
    @State private var systemTargets: [String] = []
    /// No Japanese voice to speak with: Speak opens the Voice page, which
    /// says how to download one (John, 2026-12-02).
    @State private var showsVoiceSetup = false
    @State private var savedWords = WordListModel.shared
    @Environment(AppModel.self) private var model
    @AppStorage(LookupChipColors.key) private var chipColors = LookupChipColors.standard
    @Environment(\.featureAccess) private var featureAccess
    /// Share Panel's crop screen, while it's open.
    @State private var panelDraft: SharePanelDraft?
    /// The sentence going to the share sheet (Share Text).
    @State private var sharedText: SharedLookupText?
    #if targetEnvironment(macCatalyst)
    @Environment(\.cardMeasured) private var cardMeasured
    #endif

    private var text: LookupText { lookup.text }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if lookup.needsKoreanDictionary {
                    KoreanDictionaryPrompt(lookup: lookup)
                        .padding(.trailing, closeRoom)
                } else if lookup.needsDictionary {
                    LookupDictionaryPrompt(lookup: lookup)
                        .padding(.trailing, closeRoom)
                } else if let selection = lookup.selection {
                    sentence(selection)
                    if !Platform.isMac || selection.run != nil || selection.tokens.contains(where: { $0.isWord || $0.isUnknownJapanese }) {
                        words(selection)
                    }
                    if let card = lookup.card {
                        LookupCardView(card: card, lookup: lookup, candidates: selection.candidates, candidate: selection.candidate,
                                       sameReading: lookup.sameReading,
                                       misread: selection.token?.misread, furigana: selection.bubble.furigana ?? [],
                                       range: selection.token?.range,
                                       canTranslateMeanings: !LookupTranslation.isSimulator)
                    } else if let token = selection.token, token.isUnknownJapanese {
                        LookupUnknownCard(surface: token.surface, kanji: lookup.kanji(in: token.surface), lookup: lookup, text: lookup.text)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, margin)
            .padding(.top, onClose == nil && !Platform.isMac ? Space.xl : Space.l)
            .padding(.bottom, Platform.isMac ? Space.l : Space.xl)
            #if targetEnvironment(macCatalyst)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { cardMeasured?($0) }
            #endif
        }
        .overlay(alignment: .topTrailing) {
            if let onClose {
                Button(action: onClose) {
                    Image(panelName: "xmark")
                        .font(AppFont.ui(.body, weight: .semibold))
                        .frame(width: Size.minTarget, height: Size.minTarget)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel(text(.close))
                .accessibilityIdentifier("lookup.close")
                // Centred on the sentence's kanji line (below its readings),
                // and the glyph on the cards' trailing edge.
                .padding(.top, closeTop)
                .padding(.trailing, margin - (Size.minTarget - Self.closeGlyph) / 2)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.panel")
        .sheet(isPresented: $showsVoiceSetup) {
            // Closed by its grabber or a tap outside, like every sheet.
            NavigationStack { LookupVoiceSettingsView() }
                .slideUpSheet()
        }
        .fullScreenCover(item: $panelDraft) { draft in
            SharePanelEditor(draft: draft, text: text) { panelDraft = nil }
        }
        .sheet(item: $sharedText) { shared in
            ActivitySheet(items: [shared.text]) // sheet-ok: the system share sheet
                .ignoresSafeArea()
        }
        .modifier(LookupTranslationTask(lookup: lookup, kind: .sentence))
        .modifier(LookupTranslationTask(lookup: lookup, kind: .meanings))
        .task(id: "\(lookup.sourceLanguage.minimalIdentifier)|\(lookup.target)") {
            availability = await LookupTranslation.availability(from: lookup.sourceLanguage, to: lookup.target)
        }
        .task { systemTargets = await LookupTranslation.supportedTargets() }
        // Words are saved to the list of whoever is reading, wherever the
        // panel was opened (page, book, PDF, camera, Word List).
        .onAppear { savedWords.bind(model) }
        // Recently Looked Up (docs/WORD_LIST.md): a word that stays on the
        // card for a second counts once. A word reopened from the Word List
        // (`savedAppearance`) and a page with no place to reopen don't.
        .task(id: recentKey) {
            guard recentKey != nil else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, let entry = lookup.wordEntry, let appearance = lookup.appearance else { return }
            savedWords.recordLookup(entry, at: appearance,
                                    inStats: !model.statsPreferences.pausesRecording && !model.isUntracked(appearance.series))
        }
    }

    /// The word on the card and its bubble, while it can go into Recently Looked Up.
    private var recentKey: String? {
        guard lookup.savedAppearance == nil, lookup.appearance != nil, let entry = lookup.wordEntry else { return nil }
        return entry.id + "|" + (lookup.selection?.bubble.text ?? "")
    }

    /// Translate Sentence shows when the device can translate into the
    /// target (the system offers a download the first time). Never in the
    /// simulator, which has no translation models.
    private var canTranslate: Bool { availability != .unsupported && !LookupTranslation.isSimulator }

    /// The panel's side margin: the screen margin of a compact window.
    static let defaultMargin: CGFloat = 16
    /// The close glyph's width at body size (13.5 pt measured on iPhone
    /// and iPad screenshots, 2026-12-02), so its trailing edge meets the
    /// cards' trailing edge.
    private static let closeGlyph: CGFloat = 13.5
    @Environment(\.dynamicTypeSize) private var typeSize

    /// Mac: the prompts' words end before the close button.
    private var closeRoom: CGFloat { Platform.isMac && onClose != nil ? Size.minTarget - margin : 0 }

    /// The close button's top inset: its middle on the middle of the
    /// sentence's first line of kanji (`FuriganaText`).
    private var closeTop: CGFloat {
        let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(typeSize))
        let ruby = AppFont.uiFont(.caption2, family: .zenKakuGothicNew, compatibleWith: traits).lineHeight
        let base = AppFont.uiFont(.title3, family: .zenKakuGothicNew, compatibleWith: traits).lineHeight
        return max(0, Space.l + ruby + base / 2 - Size.minTarget / 2)
    }

    // MARK: Sentence

    @ViewBuilder
    private func sentence(_ selection: LookupSession.Selection) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            FuriganaText(spans: selection.furigana)
                // Clear of the close button.
                .padding(.trailing, onClose == nil ? 0 : Size.minTarget - (Size.minTarget - Self.closeGlyph) / 2)
                .contextMenu {
                    Button {
                        UIPasteboard.general.string = selection.bubble.text
                    } label: {
                        Label(text(.copySentence), panelImage: "doc.on.doc")
                    }
                    Button {
                        sharedText = SharedLookupText(text: selection.bubble.text)
                    } label: {
                        Label(text(.shareText), panelImage: "square.and.arrow.up")
                    }
                    .menuInk()
                    .accessibilityIdentifier("lookup.share.text")
                    if hasPagePicture, !featureAccess.isUnlocked(.sharePanel) {
                        Text("\(text(.sharePanel)): \(FeatureAccessChoice.lockedLabel)")
                            .accessibilityIdentifier("lookup.share.locked")
                    }
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(selection.bubble.text)
                .accessibilityIdentifier("lookup.sentence")
            // Speak, Translate Sentence and the language: one size of
            // button, wrapping onto a second line on a narrow screen.
            LookupFlowLayout(spacing: Space.m, lineSpacing: Space.s) {
                Button {
                    if LookupSession.canSpeak(lookup.speechLanguage) {
                        lookup.speak(WordFinder.spokenText(selection.furigana), language: lookup.speechLanguage, key: "sentence")
                    } else {
                        showsVoiceSetup = true
                    }
                } label: {
                    Label(text(.speak), panelImage: lookup.speakerSymbol("sentence"))
                }
                .accessibilityAddTraits(lookup.speaking == "sentence" ? .isSelected : [])
                .accessibilityIdentifier("lookup.speakSentence")
                if canTranslate {
                    Button {
                        lookup.requestTranslation()
                    } label: {
                        Label(text(.translateSentence), panelImage: "translate")
                    }
                    .accessibilityIdentifier("lookup.translate")
                }
                saveButton(lookup.phraseEntry, kind: .phrase, id: "lookup.savePhrase")
                sharePanelButton()
                LookupLanguageMenu(lookup: lookup, systemTargets: systemTargets)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            // The note names Japanese; a Korean bubble in Korean has nothing to translate.
            if !canTranslate, !LookupTranslation.isSimulator, !selection.isKorean {
                Text(text(.translateUnsupported))
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("lookup.translate.unsupported")
            }
            translation
        }
    }

    /// Text of a book or a PDF has no picture of its page to cut a panel from.
    private var hasPagePicture: Bool { lookup.selection.map { lookup.picture(of: $0.page) != nil } ?? false }

    /// Share Panel (docs/LOOKUP.md, "Share Panel"): the panel around the
    /// bubble on a card. It asks the feature gate; where it's locked the
    /// button isn't shown and the sentence's menu says so in one line.
    @ViewBuilder
    private func sharePanelButton() -> some View {
        if hasPagePicture, featureAccess.isUnlocked(.sharePanel) {
            Button {
                panelDraft = lookup.sharePanelDraft()
            } label: {
                // The crop glyph: as tall as the row's other glyphs, where
                // the share arrow made the button 2 pt taller.
                Label(text(.sharePanel), panelImage: "crop")
            }
            .accessibilityIdentifier("lookup.share.panel")
        }
    }

    /// Save Phrase / Save Word (docs/WORD_LIST.md): the Word List's book,
    /// filled once saved; a second tap takes it out again.
    private func saveButton(_ entry: WordListEntry?, kind: WordListEntry.Kind, id: String) -> some View {
        LookupSaveButton(lookup: lookup, entry: entry, kind: kind, id: id)
    }

    private var translation: some View {
        LookupTranslationResult(lookup: lookup, result: lookup.translation, id: "lookup.translation")
    }

    // MARK: Words

    /// The sentence's words in order, every one a chip (John, 2026-12-04:
    /// one kanji pair showed as plain text). Words the dictionary doesn't
    /// know (names, sound effects, misreads) get a dashed outline and open
    /// their kanji. Punctuation stays out.
    private func words(_ selection: LookupSession.Selection) -> some View {
        // Dictionary entries already in the Word List: their chips carry its
        // book, whatever spelling or reading they were saved under.
        // Japanese and Korean dictionaries number their entries apart.
        let saved = Set(savedWords.list.entries.compactMap { e in
            e.kind == .word ? e.entryID.map { WordListEntry.dictionaryKey(language: e.language, entryID: $0) } : nil
        })
        // The ⓘ at the first row's end, never wrapped onto a line of its own.
        return HStack(alignment: .top, spacing: 0) {
            LookupFlowLayout(spacing: Space.s, lineSpacing: Space.s) {
                // Hold then drag picked a run the dictionary knows whole (ご機嫌様
                // over ご機嫌 + 様): it leads, selected, while its card shows.
                if let run = selection.run {
                    Button { lookup.selectRun() } label: {
                        Text(run.surface).font(AppFont.ui(.callout, weight: .semibold, family: .zenKakuGothicNew))
                    }
                        .chipStyle(selected: true)
                        .accessibilityIdentifier("lookup.word.run")
                        .accessibilityAddTraits(.isSelected)
                }
                ForEach(Array(selection.tokens.enumerated()), id: \.offset) { index, token in
                    if token.isWord || token.isUnknownJapanese {
                        let level = lookup.jlptLevel(token)
                        // A Korean word: its KRDict level in the JLPT colours' place.
                        let koreanLevel = token.match?.korean?.entry.level
                        let kind = token.match.flatMap { match in
                            match.korean.map { LookupWordKind.of(korean: $0.entry.partOfSpeech) }
                                ?? LookupWordKind.of(match.entry.senses.first?.partsOfSpeech ?? [])
                        }
                        let tint: Color? = switch chipColors {
                        case .jlpt: koreanLevel.map(LookupWordColors.color) ?? level.map(LookupWordColors.color)
                        case .partOfSpeech: kind.map(LookupWordColors.color)
                        case .none: nil
                        }
                        // Never colour alone: VoiceOver says what the colour means.
                        let meaning: String? = switch chipColors {
                        case .jlpt: koreanLevel.map { lookup.text(LookupWordColors.label($0)) } ?? level.map { lookup.text(.jlpt, String($0)) }
                        case .partOfSpeech: kind.map { lookup.text($0.label) }
                        case .none: nil
                        }
                        let isSaved = token.match.map { saved.contains(LookupSession.dictionaryKey($0)) } ?? false
                        Button { lookup.selectToken(index) } label: {
                            HStack(spacing: Space.xs) {
                                Text(token.surface)
                                    .font(AppFont.ui(.callout, weight: selection.tokenIndex == index ? .semibold : .regular,
                                                     family: selection.isKorean ? .pretendard : .zenKakuGothicNew))
                                if isSaved {
                                    Image(panelName: "character.book.closed.fill")
                                        .font(AppFont.ui(.caption))
                                        .accessibilityHidden(true)
                                }
                            }
                        }
                            .chipStyle(selected: selection.tokenIndex == index, tentative: !token.isWord,
                                       tint: tint)
                            .accessibilityIdentifier(token.isWord ? "lookup.word.\(index)" : "lookup.unknown.\(index)")
                            .accessibilityValue([meaning ?? (token.isWord ? nil : lookup.text(.notInDictionaryShort)),
                                                 isSaved ? lookup.text(.saved) : nil]
                                                .compactMap { $0 }.joined(separator: ", "))
                            .accessibilityAddTraits(selection.tokenIndex == index ? .isSelected : [])
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            LookupWordColorsButton(text: lookup.text, colors: chipColors, korean: selection.isKorean)
                // The glyph near the cards' trailing edge, as the card's speaker.
                .padding(.trailing, -Space.m)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.words")
    }
}

private struct SharedLookupText: Identifiable {
    let id = UUID()
    let text: String
}

/// Text with small hiragana over the kanji, wrapping like a paragraph.
///
/// A reading wider than its kanji (ざいりょう over 材料) may hang over the
/// kana beside it by up to one reading character on each side, as in
/// printed Japanese; only what is left over widens the kanji's slot. Without
/// that, every long reading opened a gap in the sentence.
struct FuriganaText: View {
    let spans: [RubySpan]
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let pieces = self.pieces
        let fonts = Fonts(typeSize)
        LookupFlowLayout(spacing: 0, lineSpacing: Space.xs) {
            ForEach(Array(pieces.enumerated()), id: \.offset) { index, piece in
                let pad = padding(index, pieces, fonts)
                VStack(spacing: 0) {
                    if !Platform.isMac || spans.contains(where: { $0.ruby != nil }) {
                        Text(piece.ruby ?? " ")
                            .font(AppFont.ui(.caption2, family: .zenKakuGothicNew))
                            .foregroundStyle(.secondary)
                            .lineLimit(1) // full-text: fixedSize, never cut
                            .fixedSize()
                    }
                    Text(piece.text)
                        .font(AppFont.ui(.title3, family: .zenKakuGothicNew))
                        .lineLimit(1) // full-text: fixedSize, never cut
                        .fixedSize()
                }
                // Narrower than the reading when it hangs over its neighbours.
                .frame(width: fonts.width(piece.text, ruby: false) + pad.leading + pad.trailing)
            }
        }
    }

    /// Kana and punctuation are split into single characters so lines can
    /// break anywhere; a kanji run stays whole under its reading.
    private var pieces: [RubySpan] {
        spans.flatMap { span -> [RubySpan] in
            span.ruby == nil ? span.text.map { RubySpan(text: String($0)) } : [span]
        }
    }

    /// Room a piece needs beside its text for a reading that's wider.
    private func padding(_ index: Int, _ pieces: [RubySpan], _ fonts: Fonts) -> (leading: CGFloat, trailing: CGFloat) {
        guard let ruby = pieces[index].ruby else { return (0, 0) }
        let excess = max(0, fonts.width(ruby, ruby: true) - fonts.width(pieces[index].text, ruby: false))
        guard excess > 0 else { return (0, 0) }
        // A neighbour without a reading can sit under the overhang.
        func overhang(_ neighbour: Int) -> CGFloat {
            pieces.indices.contains(neighbour) && pieces[neighbour].ruby == nil ? min(excess / 2, fonts.rubyCharacter) : 0
        }
        return (excess / 2 - overhang(index - 1), excess / 2 - overhang(index + 1))
    }

    /// The panel's fonts at the current text size, for measuring.
    private struct Fonts {
        let ruby: UIFont
        let base: UIFont

        init(_ size: DynamicTypeSize) {
            let traits = UITraitCollection(preferredContentSizeCategory: UIContentSizeCategory(size))
            ruby = AppFont.uiFont(.caption2, family: .zenKakuGothicNew, compatibleWith: traits)
            base = AppFont.uiFont(.title3, family: .zenKakuGothicNew, compatibleWith: traits)
        }

        var rubyCharacter: CGFloat { width("あ", ruby: true) }

        func width(_ text: String, ruby isRuby: Bool) -> CGFloat {
            ceil((text as NSString).size(withAttributes: [.font: isRuby ? ruby : base]).width)
        }
    }
}

/// Lays children out left to right, wrapping to new lines.
struct LookupFlowLayout: SwiftUI.Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews)
        let width = rows.map(\.width).max() ?? 0
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews) {
            var x = bounds.minX
            for index in row.items {
                let size = subviews[index].sizeThatFits(.unspecified)
                // Bottom-aligned, so text of different heights shares a baseline row.
                subviews[index].place(at: CGPoint(x: x, y: y + row.height - size.height), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var items: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].items.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].items.isEmpty {
                rows.append(Row(items: [index], width: size.width, height: size.height))
            } else {
                rows[rows.count - 1].items.append(index)
                rows[rows.count - 1].width = needed
                rows[rows.count - 1].height = max(rows[rows.count - 1].height, size.height)
            }
        }
        return rows.filter { !$0.items.isEmpty }
    }
}

/// One word's dictionary card.
struct LookupCardView: View {
    let card: LookupCard
    let lookup: LookupSession
    let candidates: [WordMatch]
    let candidate: Int
    /// Entries the sentence can't choose between, listed first.
    var sameReading: [LookupSession.SameReading] = []
    /// What recognition read before the page's furigana mended it (`LookupToken.misread`).
    var misread: String?
    var furigana: [PageTextRuby] = []
    /// The word's characters in the bubble, to find its furigana.
    var range: Range<Int>?
    var canTranslateMeanings = true
    /// The ⓘ beside the JLPT level is showing where the levels come from.
    @State private var showsLevelNote = false

    private var text: LookupText { lookup.text }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if sameReading.count > 1 { anyOfThese }
            header
            if let form = card.formDescription {
                Text(form)
                    .font(AppFont.ui(.subheadline))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("lookup.card.form")
            }
            if let mended {
                Label(mended, panelImage: "text.viewfinder")
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("lookup.card.mended")
            }
            if card.isKorean, card.meaningSource.isFallback {
                KoreanMeaningNote(lookup: lookup, card: card)
                senses
            } else if card.meaningSource.isFallback {
                // Why the meanings aren't in the chosen language, and its
                // own dictionary or a translation, before the English (John,
                // 2026-12-04: changing language should bring that dictionary up).
                LookupMeaningNote(lookup: lookup, card: card, canTranslate: canTranslateMeanings) { senses }
            } else {
                senses
            }
            if !card.kanji.isEmpty { kanji }
            if candidates.count > sameReading.count, candidates.count > 1 { others }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.card")
    }

    /// "The page was read as 卑潤; its furigana ひわい shows this word."
    private var mended: String? {
        guard let misread, let range else { return nil }
        let reading = furigana.filter { $0.range.overlaps(range) }.map(\.reading).joined()
        return reading.isEmpty ? nil : text(.misreadMended, misread, reading)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(card.word)
                    .font(AppFont.ui(.title, weight: .semibold, family: .zenKakuGothicNew))
                    .textSelection(.enabled)
                    .accessibilityIdentifier("lookup.card.word")
                if let reading = card.reading {
                    Text(reading)
                        .font(AppFont.ui(.title3, family: .zenKakuGothicNew))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("lookup.card.reading")
                }
                if let origin = card.origin {
                    Text(origin)
                        .font(AppFont.ui(.title3))
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("lookup.card.origin")
                }
                Spacer(minLength: 0)
                if LookupSession.canSpeak(lookup.speechLanguage) {
                    Button {
                        // A Korean word's pronunciation is spelled as it sounds: the voice reads the word.
                        lookup.speak(card.isKorean ? card.word : card.reading ?? card.word, language: lookup.speechLanguage, key: "word")
                    } label: {
                        Image(panelName: lookup.speakerSymbol("word"))
                            .frame(width: Size.minTarget, height: Size.minTarget)
                            .contentShape(Rectangle())
                    }
                    .accessibilityLabel(text(.speak))
                    .accessibilityAddTraits(lookup.speaking == "word" ? .isSelected : [])
                    .accessibilityIdentifier("lookup.card.speak")
                    // The 44 pt target reaches into the card's padding; the glyph lines up with the text.
                    .padding(.vertical, -Space.m)
                    .padding(.trailing, -Space.m)
                }
            }
            if let pitch = card.pitch.first {
                PitchAccentView(pitch: pitch)
            }
            if let tags = tagLine {
                HStack(spacing: Space.xs) {
                    Text(tags)
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("lookup.card.tags")
                    if card.jlpt != nil {
                        // Where the levels come from, said once here and in
                        // Dictionary Sources instead of on every tag (John, 2026-12-03).
                        Button {
                            showsLevelNote.toggle()
                        } label: {
                            Image(panelName: "info.circle")
                                .font(AppFont.ui(.caption))
                                .frame(width: Size.minTarget, height: Size.minTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        // The 44 pt target reaches past the caption's line; the row keeps its height.
                        .padding(.vertical, -Space.m)
                        .padding(.leading, -Space.s)
                        .accessibilityLabel(text(.jlptNote))
                        .accessibilityIdentifier("lookup.card.jlptInfo")
                        .popover(isPresented: $showsLevelNote) {
                            Text(text(.jlptNote))
                                .font(AppFont.ui(.callout))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: 280)
                                .padding()
                                .presentationCompactAdaptation(.popover)
                                .accessibilityIdentifier("lookup.card.jlptNote")
                        }
                    }
                }
            }
            // Under the word's details, apart from the speaker.
            LookupSaveButton(lookup: lookup, entry: lookup.wordEntry, kind: .word, id: "lookup.card.saveWord")
                .buttonStyle(.bordered)
                .controlSize(.small)
                .padding(.top, Space.xs)
        }
    }

    /// "Common word · JLPT N4": plain text, not badges.
    private var tagLine: String? {
        var parts: [String] = []
        if card.isCommon { parts.append(text(.commonWord)) }
        if let level = card.jlpt { parts.append(text(.jlpt, String(level))) }
        if let level = card.koreanLevel {
            switch level {
            case .beginner: parts.append(text(.koreanBeginner))
            case .intermediate: parts.append(text(.koreanIntermediate))
            case .advanced: parts.append(text(.koreanAdvanced))
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// The meanings. With a pick (`LookupCard.pick`), the ones that likely
    /// fit the sentence come first under "In this sentence (likely)", and
    /// the rest are folded under "Other meanings", never hidden. Senses keep
    /// their dictionary numbers either way.
    @ViewBuilder
    private var senses: some View {
        if lookup.meaningsSettling {
            // The sentence is still being read (the background translation or
            // Apple Intelligence): grey bars where the meanings go, so they
            // appear once, already in order, instead of jumping after a tap.
            senseList(Array(card.senses.indices.prefix(3)), id: "lookup.card.settling")
                .redacted(reason: .placeholder)
                .accessibilityHidden(true)
        } else if let pick = card.pick {
            let others = card.senses.indices.filter { !pick.senses.contains($0) }
            VStack(alignment: .leading, spacing: Space.s) {
                Text(text(.inThisSentence))
                    .font(AppFont.ui(.caption, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("lookup.card.inThisSentence")
                senseList(pick.senses)
                Text(text(Self.reason(pick.source)))
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("lookup.card.pickReason")
                if !others.isEmpty {
                    DisclosureGroup(isExpanded: $showsOtherMeanings) {
                        senseList(others, id: "lookup.card.otherSenses")
                            .padding(.top, Space.s)
                    } label: {
                        Text(text(.otherMeanings, String(others.count)))
                            .font(AppFont.ui(.subheadline))
                    }
                    .accessibilityIdentifier("lookup.card.otherMeanings")
                }
            }
            // A new word starts folded again.
            .onChange(of: card) { showsOtherMeanings = false }
        } else {
            senseList(Array(card.senses.indices))
        }
    }

    @State private var showsOtherMeanings = false

    /// The line under the pick: which layer chose it.
    static func reason(_ source: LookupCard.SensePick.Source) -> LookupText.Key {
        switch source {
        case .grammar: return .pickedByGrammar
        case .translation: return .pickedByTranslation
        case .model: return .pickedByModel
        }
    }

    /// Senses by index, with their dictionary numbers; the part-of-speech
    /// line shows when it differs from the sense above it in this list.
    private func senseList(_ indices: [Int], id: String = "lookup.card.senses") -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(indices.enumerated()), id: \.element) { position, index in
                let sense = card.senses[index]
                VStack(alignment: .leading, spacing: Space.xxs) {
                    let labels = sense.partsOfSpeech + sense.notes
                    let above = position > 0 ? card.senses[indices[position - 1]] : nil
                    if !labels.isEmpty, labels != above.map({ $0.partsOfSpeech + $0.notes }) {
                        Text(labels.map { text.term($0) }.joined(separator: ", "))
                            .font(AppFont.ui(.caption))
                            .foregroundStyle(.secondary)
                    }
                    // A Korean word without meanings in the language leads with its Korean definition.
                    let lead = sense.glosses.isEmpty ? sense.definition ?? "" : sense.glosses.joined(separator: "; ")
                    Text("\(index + 1). " + lead)
                        .font(AppFont.ui(.body))
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                    ForEach(sense.explanations, id: \.self) { explanation in
                        Text(explanation)
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let via = sense.via {
                        Text(text(.viaKorean, via))
                            .font(AppFont.ui(.caption))
                            .foregroundStyle(.secondary)
                    }
                    if let definition = sense.definition, !sense.glosses.isEmpty {
                        Text(definition)
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(sense.examples, id: \.self) { example in
                        Text("“\(example)”")
                            .font(AppFont.ui(.callout))
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private var kanji: some View {
        LookupKanjiList(kanji: card.kanji, lookup: lookup, text: text)
    }

    static func readings(_ info: KanjiInfo) -> String {
        (info.on.prefix(3) + info.kun.prefix(4)).joined(separator: "・")
    }

    static func detail(_ info: KanjiInfo, _ text: LookupText = LookupText("en")) -> String? {
        var parts: [String] = []
        if let strokes = info.strokes { parts.append(text(.strokes, String(strokes))) }
        if let grade = info.grade { parts.append(grade <= 6 ? text(.grade, String(grade)) : text(.secondary)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 分かって could be 分かる or 分かつ: the other candidates, one tap away.
    /// Same reading, and the sentence can't tell which (あつい: 暑い, 熱い,
    /// 厚い): each with its first meaning; the card below is the one ticked,
    /// and a tap on another shows its card.
    private var anyOfThese: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(text(.anyOfThese))
                .font(AppFont.ui(.caption, weight: .semibold))
                .foregroundStyle(.secondary)
            ForEach(sameReading, id: \.candidate) { row in
                Button {
                    lookup.selectCandidate(row.candidate)
                } label: {
                    HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                        Text(row.word)
                            .font(AppFont.ui(.title3, weight: .semibold))
                            .foregroundStyle(.primary)
                        Text(row.meaning)
                            .font(AppFont.ui(.subheadline))
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.leading)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(panelName: "checkmark")
                            .font(AppFont.ui(.subheadline, weight: .semibold))
                            .opacity(row.candidate == candidate ? 1 : 0)
                    }
                    .frame(minHeight: Size.minTarget)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(row.candidate == candidate ? .isSelected : [])
                .accessibilityIdentifier("lookup.card.same.\(row.candidate)")
            }
            Divider()
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.card.anyOfThese")
    }

    private var others: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Divider()
            Text(text(.couldAlsoBe))
                .font(AppFont.ui(.caption))
                .foregroundStyle(.secondary)
            LookupFlowLayout(spacing: Space.s, lineSpacing: Space.s) {
                ForEach(Array(candidates.enumerated()).filter { item in !sameReading.contains { $0.candidate == item.offset } },
                        id: \.offset) { index, match in
                    Button(match.entry.kanji.contains { $0.text == match.lemma } ? match.lemma : match.entry.headword) {
                        lookup.selectCandidate(index)
                    }
                    .chipStyle(selected: index == candidate)
                    .accessibilityIdentifier("lookup.card.candidate.\(index)")
                }
            }
        }
    }
}

/// The reading with a line over the high morae: the Tokyo pitch pattern.
struct PitchAccentView: View {
    let pitch: LookupCard.Pitch
    /// The pattern's name (平板, 頭高…) after the reading; Word List rows leave it out.
    var showsName = true

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            HStack(spacing: 0) {
                ForEach(Array(pitch.morae.enumerated()), id: \.offset) { index, mora in
                    Text(mora)
                        .font(AppFont.ui(.subheadline, family: .zenKakuGothicNew))
                        .padding(.vertical, Space.xxs)
                        .overlay(alignment: pitch.pattern[index] ? .top : .bottom) {
                            Rectangle().fill(Color.secondary).frame(height: 1.5) // grey: not tappable, orange is reading progress (John 2026-12-06)
                        }
                        .overlay(alignment: .trailing) {
                            // The step between a high and a low mora.
                            if index + 1 < pitch.pattern.count, pitch.pattern[index] != pitch.pattern[index + 1] {
                                Rectangle().fill(Color.secondary).frame(width: 1.5)
                            }
                        }
                }
            }
            if showsName {
                Text(pitch.name)
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pitch accent \(pitch.name)")
        .accessibilityIdentifier("lookup.card.pitch")
    }
}

/// Shown in the panel when the dictionary isn't on this device yet.
struct LookupDictionaryPrompt: View {
    let lookup: LookupSession
    @State private var model = LookupModel.shared

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Look Up needs its dictionary")
                .font(AppFont.ui(.headline))
            Text("The Japanese dictionary is downloaded once and kept on this \(Platform.deviceName). After that Look Up works without a connection.")
                .font(AppFont.ui(.subheadline))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            LookupDictionaryStatus(model: model)
        }
        .onChange(of: model.isReady) { _, _ in lookup.dictionaryBecameReady() }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.needsDictionary")
    }
}

/// The dictionary's download button, progress and messages. Used by the
/// panel and by Settings.
struct LookupDictionaryStatus: View {
    let model: LookupModel

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            switch model.state {
            case .notInstalled, .failed:
                Button(downloadTitle) { model.download() }
                    .filledButtonStyle()
                    .accessibilityIdentifier("lookup.dictionary.download")
                if case .failed(let error) = model.state {
                    Text(LookupDictionaryState.message(for: error))
                        .font(AppFont.ui(.subheadline))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("lookup.dictionary.message")
                }
            case .downloading(let fraction):
                ProgressView(value: fraction) {
                    Text("Downloading… \(Int((fraction * 100).rounded()))%")
                        .font(AppFont.ui(.subheadline))
                }
                .accessibilityIdentifier("lookup.dictionary.progress")
                Button("Cancel", role: .cancel) { model.cancelDownload() }
                    .accessibilityIdentifier("lookup.dictionary.cancel")
            case .installing:
                ProgressView {
                    Text("Installing…").font(AppFont.ui(.subheadline))
                }
                .accessibilityIdentifier("lookup.dictionary.installing")
            case .installed:
                Label("Dictionary installed", panelImage: "checkmark.circle")
                    .font(AppFont.ui(.subheadline))
                    .accessibilityIdentifier("lookup.dictionary.installed")
            }
        }
        .task { model.refreshIndex() }
    }

    private var downloadTitle: String {
        if let size = model.available?.compressedBytes {
            return "Download Dictionary (\(LookupDictionaryFiles.sizeLabel(bytes: size)))"
        }
        return "Download Dictionary"
    }
}

/// Saves the selected word or phrase to the Word List, or adds this page to
/// one already saved. Its label says which (`WordSaveState`).
struct LookupSaveButton: View {
    let lookup: LookupSession
    let entry: WordListEntry?
    let kind: WordListEntry.Kind
    let id: String
    @State private var words = WordListModel.shared
    #if targetEnvironment(macCatalyst)
    @State private var macSave = MacAction()
    @Environment(MacReadingWindowModel.self) private var window: MacReadingWindowModel?

    /// For the Reader menu, only while its own window is in front.
    private func offer(_ canSave: Bool) {
        if let window {
            if canSave { window.saveWord = macSave } else if window.saveWord === macSave { window.saveWord = nil }
        } else {
            let front = MacFront.shared
            if canSave { front.word = macSave } else if front.word === macSave { front.word = nil }
        }
    }
    #endif

    var body: some View {
        let state = lookup.saveState(entry, in: words)
        Button {
            lookup.toggleSave(entry, in: words)
        } label: {
            Label(state.title(lookup.text, kind: kind), panelImage: state.symbol)
                .contentTransition(.symbolEffect(.replace))
        }
        .disabled(entry == nil)
        #if targetEnvironment(macCatalyst)
        .onChange(of: kind == .word && entry != nil, initial: true) { offer($1) }
        .onDisappear { offer(false) }
        .onAppear {
            macSave.run = {
                // Read now: its meanings change with the language.
                let entry = lookup.wordEntry
                // "Add": pressed twice, the word stays.
                if lookup.saveState(entry, in: words) != .saved { lookup.toggleSave(entry, in: words) }
            }
        }
        #endif
        .accessibilityAddTraits(state == .saved ? .isSelected : [])
        .accessibilityIdentifier(id)
        .sensoryFeedback(.selection, trigger: state)
    }
}

/// The card for Japanese the dictionary doesn't know: what it may be, and
/// its kanji, so a misread shows itself (潤 "wet" where the page has 猥).
struct LookupUnknownCard: View {
    let surface: String
    let kanji: [KanjiInfo]
    let lookup: LookupSession
    let text: LookupText

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text(surface)
                .font(AppFont.ui(.largeTitle, family: .zenKakuGothicNew))
                .textSelection(.enabled)
                .accessibilityIdentifier("lookup.card.word")
            Text(text(.notInDictionary))
                .font(AppFont.ui(.subheadline))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("lookup.card.unknown")
            if !kanji.isEmpty {
                LookupKanjiList(kanji: kanji, lookup: lookup, text: text)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(Space.l)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Radius.card))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.card")
    }
}

/// A word's kanji: meanings, readings, strokes and grade, under a divider.
/// A tap on one opens its page (`LookupKanjiDetail`, John 2026-12-07).
struct LookupKanjiList: View {
    let kanji: [KanjiInfo]
    let lookup: LookupSession
    let text: LookupText
    @State private var opened: LookupOpenedKanji?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Divider()
            ForEach(kanji, id: \.literal) { info in
                Button {
                    opened = LookupOpenedKanji(info: info)
                } label: {
                    row(info)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("lookup.kanji.\(info.literal)")
            }
            // KANJIDIC2 has meanings in French, Spanish and Portuguese for school kanji; others stay English.
            if text.language != "en", kanji.contains(where: { !$0.hasMeanings(in: lookup.target) }) {
                Text(text(.kanjiInEnglish))
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
            }
        }
        // A container of its own, so the rows keep their own ids (lookup.kanji.<kanji>).
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("lookup.card.kanji")
        .sheet(item: $opened) { opened in
            LookupKanjiDetail(info: opened.info, lookup: lookup, text: text)
        }
    }

    private func row(_ info: KanjiInfo) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(info.literal)
                .font(AppFont.ui(.title2, family: .zenKakuGothicNew))
            VStack(alignment: .leading, spacing: Space.xxs) {
                Text(info.meanings(in: lookup.target).prefix(4).joined(separator: ", "))
                    .font(AppFont.ui(.subheadline))
                Text(LookupCardView.readings(info))
                    .font(AppFont.ui(.caption, family: .zenKakuGothicNew))
                    .foregroundStyle(.secondary)
                if let detail = LookupCardView.detail(info, text) {
                    Text(detail)
                        .font(AppFont.ui(.caption))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // It opens a page: the chevron says so.
            Image(panelName: "chevron.forward")
                .font(AppFont.ui(.caption, weight: .semibold))
                .foregroundStyle(.tertiary)
                .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// The kanji a tap opened (`LookupKanjiList`).
struct LookupOpenedKanji: Identifiable {
    var info: KanjiInfo
    var id: String { info.literal }
}

/// One kanji's page: every meaning, its on and kun readings, strokes and
/// grade, and common words written with it. One level only (John,
/// 2026-12-07): nothing on it opens another page, so one swipe down or the
/// close button is always the way back to the card.
struct LookupKanjiDetail: View {
    let info: KanjiInfo
    let lookup: LookupSession
    let text: LookupText
    @Environment(\.dismiss) private var dismiss
    @State private var words: [LookupKanjiWord]?
    @State private var model = LookupModel.shared
    /// KanjiVG's strokes, once the stroke file is here (nil: none, or not yet).
    @State private var strokes: [String]?
    /// The character large enough to see its strokes; grows with text size.
    @ScaledMetric(relativeTo: .largeTitle) private var glyphSize: CGFloat = 72

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(alignment: .center, spacing: Space.m) {
                        Text(info.literal)
                            .font(.custom(AppFont.faceName(.zenKakuGothicNew, .regular), size: glyphSize)) // design-ok: the kanji itself, scaled with Dynamic Type
                        VStack(alignment: .leading, spacing: Space.xxs) {
                            Text(info.meanings(in: lookup.target).joined(separator: ", "))
                                .font(AppFont.ui(.title3))
                                .fixedSize(horizontal: false, vertical: true)
                            if let detail = LookupCardView.detail(info, text) {
                                Text(detail)
                                    .font(AppFont.ui(.subheadline))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("lookup.kanjiDetail.literal")
                } footer: {
                    if text.language != "en", !info.hasMeanings(in: lookup.target) { Text(text(.kanjiInEnglish)).font(TextStyle.fineDetail) }
                }
                if let strokes, !strokes.isEmpty {
                    Section(settingsHeader: text(.kanjiStrokeOrder)) {
                        LookupStrokeOrderView(strokes: strokes, text: text)
                    }
                } else if model.strokesLoading {
                    Section(settingsHeader: text(.kanjiStrokeOrder)) {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                    }
                }
                if !info.on.isEmpty {
                    Section(settingsHeader: text(.kanjiOnReadings)) {
                        Text(info.on.joined(separator: "、"))
                            .font(AppFont.ui(.title3, family: .zenKakuGothicNew))
                            .textSelection(.enabled)
                    }
                }
                if !info.kun.isEmpty {
                    Section(settingsHeader: text(.kanjiKunReadings)) {
                        Text(info.kun.joined(separator: "、"))
                            .font(AppFont.ui(.title3, family: .zenKakuGothicNew))
                            .textSelection(.enabled)
                    }
                }
                Section(settingsHeader: text(.kanjiWords)) {
                    if let words {
                        // Plain rows: nothing here opens a deeper page.
                        ForEach(words) { word in
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                HStack(alignment: .firstTextBaseline, spacing: Space.xs) {
                                    Text(word.text)
                                        .font(AppFont.ui(.title3, family: .zenKakuGothicNew))
                                    if word.reading != word.text {
                                        Text(word.reading)
                                            .font(AppFont.ui(.subheadline, family: .zenKakuGothicNew))
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Text(word.meaning)
                                    .font(AppFont.ui(.subheadline))
                                    .foregroundStyle(.secondary)
                            }
                            .accessibilityElement(children: .combine)
                        }
                    } else {
                        ProgressView()
                    }
                }
                .accessibilityIdentifier("lookup.kanjiDetail.words")
            }
            .navigationTitle(info.literal)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        Label(text(.close), panelImage: "xmark")
                            .labelStyle(.iconOnly)
                    }
                    .accessibilityIdentifier("lookup.kanjiDetail.close")
                }
            }
        }
        .presentationDragIndicator(.visible)
        .task { words = await lookup.kanjiWords(info.literal) }
        .task(id: model.hasStrokes) {
            guard let character = info.literal.first else { return }
            strokes = model.strokes(for: character)
        }
    }
}

/// Word chips coloured by JLPT level (John, 2026-12-05: "colored word chip
/// is a good idea"), easiest to hardest along the spectrum. The fill is a
/// light wash with an outline and the text stays primary, so every chip
/// reads in Light and Dark; the level is also in the chip's VoiceOver value
/// and in the legend behind the ⓘ at the end of the row.
enum LookupWordColors {
    static let levels = [5, 4, 3, 2, 1]

    static func color(_ level: Int) -> Color {
        switch level {
        case 5: return .green
        case 4: return .teal
        case 3: return .blue // color-ok: JLPT level hue, a data category, not a control
        case 2: return .purple
        default: return .pink
        }
    }

    /// KRDict levels in the JLPT hues of the same difficulty: beginner as
    /// N5, intermediate as N3, advanced as N1.
    static func color(_ level: KoreanLevel) -> Color {
        switch level {
        case .beginner: return color(5)
        case .intermediate: return color(3)
        case .advanced: return color(1)
        }
    }

    static func label(_ level: KoreanLevel) -> LookupText.Key {
        switch level {
        case .beginner: return .koreanBeginner
        case .intermediate: return .koreanIntermediate
        case .advanced: return .koreanAdvanced
        }
    }

    /// Part-of-speech hues: cool ones only, so orange keeps meaning
    /// progress and red problems.
    static func color(_ kind: LookupWordKind) -> Color {
        switch kind {
        case .noun: return .blue // color-ok: part-of-speech hue (John, PR 391), a data category
        case .verb: return .green
        case .adjective: return .purple
        case .adverb: return .teal
        }
    }
}

/// The ⓘ after the word chips: what the colours and the dashed outline mean.
struct LookupWordColorsButton: View {
    let text: LookupText
    var colors = LookupChipColors.standard
    /// The chips are Korean words: levels are KRDict's, not JLPT's.
    var korean = false
    @State private var showsLegend = false

    var body: some View {
        Button {
            showsLegend.toggle()
        } label: {
            Image(panelName: "info.circle")
                .font(AppFont.ui(.body))
                .foregroundStyle(.secondary)
                .frame(width: Size.minTarget, height: Size.minTarget)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(text(.wordColors))
        .accessibilityIdentifier("lookup.words.legend")
        .popover(isPresented: $showsLegend) {
            // Whole when it fits; scrolls when the popover is short (a
            // landscape iPad with the ⓘ low on screen, a small iPhone).
            ViewThatFits(in: .vertical) {
                legend
                ScrollView { legend }
            }
            .presentationCompactAdaptation(.popover)
            .accessibilityIdentifier("lookup.words.legendText")
        }
    }

    /// Names the colouring the chips use, the one picked in Word Chip Colors
    /// (John, 2026-12-14: it said JLPT level over part-of-speech rows).
    private var title: String {
        switch colors {
        case .jlpt: korean ? text(.wordColors) : text(.wordColorsJLPT)
        case .partOfSpeech: text(.wordColorsPartOfSpeech)
        case .none: text(.wordColors)
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title)
                .font(AppFont.ui(.headline))
            switch colors {
            case .jlpt where korean:
                ForEach(KoreanLevel.allCases, id: \.self) { level in
                    swatch(LookupWordColors.color(level), text(LookupWordColors.label(level)))
                }
            case .jlpt:
                ForEach(LookupWordColors.levels, id: \.self) { level in
                    swatch(LookupWordColors.color(level), text(.jlpt, String(level)))
                }
            case .partOfSpeech:
                ForEach(LookupWordKind.allCases, id: \.self) { kind in
                    swatch(LookupWordColors.color(kind), text(kind.label))
                }
            case .none:
                EmptyView()
            }
            HStack(spacing: Space.s) {
                Capsule().strokeBorder(Color.secondary, style: StrokeStyle(lineWidth: 1, dash: [4, 3])) // chrome-ok: sample chip in its legend
                    .frame(width: 28, height: 16)
                Text(text(.notInDictionaryShort))
                    .font(AppFont.ui(.callout))
            }
            .accessibilityElement(children: .combine)
            HStack(spacing: Space.s) {
                Image(panelName: "character.book.closed.fill")
                    .font(AppFont.ui(.caption))
                    .frame(width: 28, height: 16)
                Text(text(.saved))
                    .font(AppFont.ui(.callout))
            }
            .accessibilityElement(children: .combine)
            if colors == .jlpt {
                Text(text(.jlptNote))
                    .font(AppFont.ui(.caption))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(width: 280, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding()
    }

    private func swatch(_ color: Color, _ label: String) -> some View {
        HStack(spacing: Space.s) {
            Capsule().fill(color.opacity(0.2))
                .overlay(Capsule().strokeBorder(color.opacity(0.75), lineWidth: 1)) // chrome-ok: sample chip in its legend
                .frame(width: 28, height: 16)
            Text(label)
                .font(AppFont.ui(.callout))
        }
        .accessibilityElement(children: .combine)
    }
}
