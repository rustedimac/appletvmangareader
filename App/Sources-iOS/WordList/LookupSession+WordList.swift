import Foundation
import UIKit
import MangaCore

/// The series, chapter and page a Look Up page is (`LookupSession.wordSource`).
struct LookupPageSource {
    var series: SeriesSummary
    var chapter: Chapter
    var page: Int
}

/// Saving from the Look Up panel to the Word List (docs/WORD_LIST.md).
extension LookupSession {
    /// Where the selected bubble is: the page it can reopen.
    var appearance: WordAppearance? {
        if let savedAppearance { return savedAppearance }
        guard let selection, let source = wordSource?(selection.page) else { return nil }
        return WordAppearance(series: source.series, chapter: source.chapter, page: source.page,
                              sentence: selection.bubble.text, box: selection.bubble.box)
    }

    /// A word chip's dictionary entry, as `WordListEntry.dictionaryKey` names it.
    static func dictionaryKey(_ match: WordMatch) -> String {
        if let korean = match.korean { return WordListEntry.dictionaryKey(language: "ko", entryID: korean.entry.id) }
        return WordListEntry.dictionaryKey(language: "ja", entryID: match.entry.id)
    }

    /// The selected word as a Word List entry.
    var wordEntry: WordListEntry? {
        guard let card, let match = selection?.match else { return nil }
        if let korean = match.korean { return Self.koreanEntry(card, korean, target: target) }
        let code = LookupLanguage.jmdictCode(for: target)
        let inTarget = card.meaningSource == .target
        return .word(entryID: match.entry.id, text: card.word, reading: card.reading,
                     meanings: card.senses.map { $0.glosses.joined(separator: "; ") },
                     meaningLanguage: inTarget ? (code ?? "eng") : "eng",
                     partsOfSpeech: card.senses.first?.partsOfSpeech ?? [], jlpt: card.jlpt, isCommon: card.isCommon,
                     pitch: card.pitch.first)
    }

    /// A Korean word's entry: KRDict's entry id, its meanings in the
    /// panel's language (or its Korean definitions), and its level.
    static func koreanEntry(_ card: LookupCard, _ match: KoreanMatch, target: String) -> WordListEntry {
        let hasGlosses = card.senses.contains { !$0.glosses.isEmpty }
        // A sense without a meaning in that language keeps its Korean definition, as the card shows it.
        let meanings = card.senses.map { sense in
            sense.glosses.isEmpty ? (sense.definition ?? "") : sense.glosses.joined(separator: "; ")
        }
        let language = hasGlosses && card.meaningSource == .target
            ? (KoreanDictionaryRelease.packCode(for: target) ?? "kor") : (hasGlosses ? "eng" : "kor")
        return .word(language: "ko", entryID: match.entry.id, text: card.word, reading: card.reading,
                     meanings: meanings, meaningLanguage: language,
                     partsOfSpeech: card.senses.first?.partsOfSpeech ?? [], koreanLevel: card.koreanLevel?.rawValue)
    }

    /// The selected bubble as a phrase, with its translation when shown.
    var phraseEntry: WordListEntry? {
        guard let selection else { return nil }
        var translated: String?
        if case .done(let text) = translation { translated = text }
        return .phrase(language: selection.isKorean ? "ko" : "ja", text: selection.bubble.text, translation: translated)
    }

    /// What the save button shows for an entry.
    func saveState(_ entry: WordListEntry?, in words: WordListModel) -> WordSaveState {
        guard let entry, words.list.contains(entry.id) else { return .notSaved }
        guard let appearance else { return .saved }
        return words.list.contains(entry.id, at: appearance) ? .saved : .savedElsewhere
    }

    /// Saves the entry (or adds this page to it); a second tap on an entry
    /// already saved from this page takes it out of the list again.
    func toggleSave(_ entry: WordListEntry?, in words: WordListModel) {
        guard let entry else { return }
        switch saveState(entry, in: words) {
        case .saved: words.remove(entry.id)
        case .notSaved, .savedElsewhere:
            // The bubble's picture, from the page on screen (not from the Word List's sheet).
            words.save(entry, at: appearance, crop: savedAppearance == nil ? { [weak self] in self?.bubbleCrop() } : nil)
        }
    }

    /// The selected bubble with room around it (as Share Panel first crops
    /// it), as a JPEG at most `cropSide` pixels on its longer side.
    func bubbleCrop() -> Data? {
        guard let selection, let source = picture(of: selection.page), let size = source.pixelSize,
              size.width > 0, size.height > 0 else { return nil }
        let box = SharePanelCrop.initial(bubble: selection.bubble.box, region: TextBox(x: 0, y: 0, width: 1, height: 1),
                                         pixelWidth: Double(size.width), pixelHeight: Double(size.height))
        let px = SharePanelCrop.pixels(box, pixelWidth: size.width, pixelHeight: size.height)
        guard let image = source.render(CGRect(x: px.x, y: px.y, width: px.width, height: px.height)) else { return nil }
        let scale = min(1, Self.cropSide / CGFloat(max(image.width, image.height)))
        let out = CGSize(width: CGFloat(image.width) * scale, height: CGFloat(image.height) * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: out, format: format).jpegData(withCompressionQuality: 0.7) { _ in
            UIImage(cgImage: image).draw(in: CGRect(origin: .zero, size: out))
        }
    }

    static let cropSide: CGFloat = 480
}

enum WordSaveState {
    case notSaved
    /// Saved, from this page.
    case saved
    /// Saved from other pages: a tap adds this one.
    case savedElsewhere

    var isFilled: Bool { self != .notSaved }

    /// The Word List's book; filled once saved. Not a +, which other
    /// readers put beside the speaker.
    var symbol: String { isFilled ? "character.book.closed.fill" : "character.book.closed" }

    func title(_ text: LookupText, kind: WordListEntry.Kind) -> String {
        switch self {
        case .notSaved: text(kind == .word ? .saveWord : .savePhrase)
        case .saved: text(.saved)
        case .savedElsewhere: text(.addThisPage)
        }
    }
}
