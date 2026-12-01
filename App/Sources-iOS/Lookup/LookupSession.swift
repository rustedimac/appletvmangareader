import AVFoundation
import CoreGraphics
import Foundation
import Observation
import MangaCore

/// Look Up for one open reader (docs/LOOKUP.md): the text found on the
/// pages on screen, the bubble and word the person tapped, and the card.
@MainActor
@Observable
final class LookupSession {
    struct Selection: Equatable {
        /// The page's identity (its image address).
        var page: String
        var bubble: PageTextBubble
        var tokens: [LookupToken]
        var furigana: [RubySpan]
        /// Index into `tokens` of the word whose card shows.
        var tokenIndex: Int?
        /// Which of the word's candidate entries shows (0 = the best).
        var candidate = 0

        var token: LookupToken? { tokenIndex.map { tokens[$0] } }

        /// The entries the selected word could be, best first.
        var candidates: [WordMatch] {
            guard let token, let match = token.match else { return [] }
            return [match] + token.alternatives
        }

        var match: WordMatch? {
            let all = candidates
            return all.indices.contains(candidate) ? all[candidate] : all.first
        }
    }

    enum Translation: Equatable {
        case none
        case working
        case done(String)
        case failed
        /// The language isn't on the device and it couldn't be downloaded (no connection).
        case offline
    }

    /// A bubble under a point on screen: what a hold on it would look up.
    struct Hit: Equatable {
        var page: String
        var bubble: PageTextBubble
        /// The point in page fractions (picks the word under the finger).
        var x: Double
        var y: Double
        /// The bubble's frame on screen.
        var frame: CGRect
    }

    /// How long a finger stays on text before Look Up opens (John,
    /// 2026-11-30: "a second or two hold on text whenever I don't know").
    /// Longer than the page hold (`ReaderTouch.holdDuration`, bookmark), so
    /// a hold on text never bookmarks. Settings > Default Reader Settings >
    /// Japanese Look Up > Hold to Look Up (`LookupHold`).
    static var holdDuration: Double { LookupHold.duration }

    /// Text by page identity (the page image's address), for the pages scanned so far.
    private(set) var texts: [String: PageText] = [:]
    private(set) var selection: Selection?
    private(set) var card: LookupCard?
    /// The tapped bubble's frame on screen, so the page can move clear of the sheet.
    var selectionFrame: CGRect?
    /// The bubble a finger is holding, before the hold opens Look Up: the
    /// page draws it filling in (`LookupPageOverlay`).
    private(set) var pressing: Hit?
    /// The panel is open without a selection: the dictionary isn't on this device yet.
    private(set) var needsDictionary = false
    var translation: Translation = .none
    /// Bumped to ask the panel's translation task to run.
    private(set) var translationRequest = 0
    /// The card's meanings machine-translated (languages JMdict has no meanings in).
    var meaningTranslation: Translation = .none
    private(set) var meaningTranslationRequest = 0
    /// The series' Look Up language setting (`ReaderSettings.lookUpLanguage`; empty = device).
    var languageSetting = LookupLanguage.device {
        didSet {
            guard languageSetting != oldValue else { return }
            translation = .none
            meaningTranslation = .none
            refreshCard()
        }
    }

    /// Saves a language picked in the panel: for this series, or as the
    /// default for every series too (set by the reader, `ReaderLookupPresentation`).
    @ObservationIgnored var onChooseLanguage: ((String, _ forAllSeries: Bool) -> Void)?

    func chooseLanguage(_ language: String, forAllSeries: Bool) {
        languageSetting = language
        onChooseLanguage?(language, forAllSeries)
    }

    /// The language results are shown in (`LookupLanguage.resolve`).
    var target: String { LookupLanguage.resolve(languageSetting) }
    /// The panel's own words in `target`.
    var text: LookupText { LookupText(target) }

    @ObservationIgnored private let model: LookupModel
    @ObservationIgnored private let isGuest: Bool
    @ObservationIgnored private var speech: AVSpeechSynthesizer?
    /// Where each page overlay sits on screen, for hit-testing a hold.
    @ObservationIgnored private var placements: [String: Placement] = [:]

    private struct Placement {
        var page: String
        var frame: CGRect
        var size: CGSize
        var crop: CropInsets
        var half: PageHalf?
    }

    init(model: LookupModel? = nil, isGuest: Bool) {
        self.model = model ?? .shared
        self.isGuest = isGuest
    }

    var isPanelPresented: Bool { selection != nil || needsDictionary }

    /// The selected word's character range in the bubble's text.
    var selectedRange: Range<Int>? { selection?.token?.range }

    // MARK: Pages

    /// Scans a page that came on screen (or returns at once from the cache).
    func recognize(page: String, image: CGImage) async {
        guard texts[page] == nil else { return }
        guard let text = try? await model.recognizer(guest: isGuest).text(for: image, identity: page),
              !Task.isCancelled else { return }
        texts[page] = text
    }

    /// Scans a vertical-reader page, which is kept as tiles (`WebtoonPageImage`).
    func recognize(page: String, strip image: WebtoonPageImage) async {
        guard texts[page] == nil, let size = WebtoonLookup.pixelSize(of: image) else { return }
        guard let text = try? await model.recognizer(guest: isGuest)
            .text(identity: page, pixelWidth: size.width, pixelHeight: size.height, render: { WebtoonLookup.render(image, rect: $0) }),
              !Task.isCancelled else { return }
        texts[page] = text
    }

    /// The bubble of a scanned page under a point in the page's frame
    /// (`size` points), with a little margin (`LookupPageOverlay.slop`).
    func bubble(page: String, at point: CGPoint, size: CGSize, crop: CropInsets = .zero,
                half: PageHalf? = nil) -> (bubble: PageTextBubble, rect: CGRect)? {
        guard let text = texts[page], size.width > 0, size.height > 0 else { return nil }
        let placement = InkPlacement(frame: Extent(width: Double(size.width), height: Double(size.height)), crop: crop, half: half)
        for bubble in text.bubbles {
            let rect = LookupPageOverlay.rect(bubble.box, placement)
            if rect.insetBy(dx: -LookupPageOverlay.slop, dy: -LookupPageOverlay.slop).contains(point) { return (bubble, rect) }
        }
        return nil
    }

    /// A page overlay's place on screen (the paged reader; it moves with
    /// page turns and zoom). `key` tells the halves of a split page apart.
    func place(page: String, key: String, frame: CGRect, size: CGSize, crop: CropInsets, half: PageHalf?) {
        placements[key] = Placement(page: page, frame: frame, size: size, crop: crop, half: half)
    }

    func unplace(key: String) { placements[key] = nil }

    /// The bubble under a point on screen in the paged reader.
    func hit(atScreen point: CGPoint) -> Hit? {
        for placement in placements.values where placement.frame.contains(point) {
            let frame = placement.frame, size = placement.size
            guard frame.width > 0, frame.height > 0 else { continue }
            // The frame may be zoomed: back to the page's own points.
            let local = CGPoint(x: (point.x - frame.minX) * size.width / frame.width,
                                y: (point.y - frame.minY) * size.height / frame.height)
            guard let found = bubble(page: placement.page, at: local, size: size, crop: placement.crop, half: placement.half) else { continue }
            let ink = InkPlacement(frame: Extent(width: Double(size.width), height: Double(size.height)), crop: placement.crop, half: placement.half)
            return Hit(page: placement.page, bubble: found.bubble,
                       x: (Double(local.x) - ink.originX) / ink.width, y: (Double(local.y) - ink.originY) / ink.height,
                       frame: LookupPageOverlay.onScreen(found.rect, in: frame, size: size))
        }
        return nil
    }

    /// A finger came down on text: draw the hold filling in.
    func beginPress(_ hit: Hit) { pressing = hit }

    func endPress() { if pressing != nil { pressing = nil } }

    /// The hold on text lasted: open Look Up on it.
    func select(_ hit: Hit) {
        pressing = nil
        select(page: hit.page, bubble: hit.bubble, x: hit.x, y: hit.y, frame: hit.frame)
    }

    // MARK: Selection

    /// A tap on a bubble, at a point in page fractions.
    func select(page: String, bubble: PageTextBubble, x: Double, y: Double, frame: CGRect?) {
        model.checkForUpdateIfDue()
        guard let finder = model.finder else {
            needsDictionary = true
            return
        }
        needsDictionary = false
        selectionFrame = frame
        if selection?.page == page, selection?.bubble.id == bubble.id, var current = selection {
            // The same bubble again: move to the word under the finger.
            if let index = Self.tokenIndex(in: current.tokens, bubble: bubble, x: x, y: y) {
                current.tokenIndex = index
                current.candidate = 0
                apply(current)
            }
            return
        }
        stopSpeaking()
        translation = .none
        meaningTranslation = .none
        let text = bubble.text
        let tokens = finder.segment(text)
        var next = Selection(page: page, bubble: bubble, tokens: tokens, furigana: WordFinder.furigana(tokens))
        next.tokenIndex = Self.tokenIndex(in: tokens, bubble: bubble, x: x, y: y) ?? tokens.firstIndex(where: \.isWord)
        apply(next)
    }

    /// The word token under a point; a tap on punctuation picks the nearest word.
    private static func tokenIndex(in tokens: [LookupToken], bubble: PageTextBubble, x: Double, y: Double) -> Int? {
        guard let character = bubble.characterIndex(atX: x, y: y) else { return nil }
        if let exact = tokens.firstIndex(where: { $0.range.contains(character) && $0.isWord }) { return exact }
        return tokens.indices.filter { tokens[$0].isWord }.min {
            distance(tokens[$0].range, character) < distance(tokens[$1].range, character)
        }
    }

    private static func distance(_ range: Range<Int>, _ index: Int) -> Int {
        index < range.lowerBound ? range.lowerBound - index : max(0, index - range.upperBound + 1)
    }

    func selectToken(_ index: Int) {
        guard var current = selection, current.tokens.indices.contains(index), current.tokens[index].isWord else { return }
        current.tokenIndex = index
        current.candidate = 0
        apply(current)
    }

    func selectCandidate(_ index: Int) {
        guard var current = selection, current.candidates.indices.contains(index) else { return }
        current.candidate = index
        apply(current)
    }

    private func apply(_ next: Selection) {
        selection = next
        meaningTranslation = .none
        refreshCard()
    }

    /// The selected word's card, with meanings in the target language when
    /// the dictionary has them (`LookupModel.glosses(for:)`).
    func refreshCard() {
        guard let match = selection?.match, let finder = model.finder else { card = nil; return }
        let code = LookupLanguage.jmdictCode(for: target)
        card = LookupCard(match: match, dictionary: finder.dictionary,
                          meaningLanguage: code ?? "", glosses: code.flatMap { model.glosses(for: $0) })
    }

    /// The dictionary arrived while the panel was asking for it.
    func dictionaryBecameReady() {
        if needsDictionary, model.isReady { needsDictionary = false }
    }

    func dismiss() {
        stopSpeaking()
        selection = nil
        card = nil
        selectionFrame = nil
        needsDictionary = false
        pressing = nil
        translation = .none
        meaningTranslation = .none
    }

    // MARK: Translate and speak

    func requestTranslation() {
        guard selection != nil, translation != .working else { return }
        translation = .working
        translationRequest += 1
    }

    /// Machine-translates the card's English meanings into the target language.
    func requestMeaningTranslation() {
        guard card != nil, meaningTranslation != .working else { return }
        meaningTranslation = .working
        meaningTranslationRequest += 1
    }

    /// The card's English meanings, one numbered line each, for `requestMeaningTranslation`.
    var meaningsToTranslate: String? {
        guard let card else { return nil }
        return card.senses.enumerated().map { "\($0.offset + 1). " + $0.element.glosses.joined(separator: "; ") }.joined(separator: "\n")
    }

    /// Reads text aloud: Japanese with the chosen Japanese voice, a
    /// translation with the best voice for its language (`LookupVoices`).
    func speak(_ text: String, language: String = LookupVoices.japanese) {
        let synthesizer = speech ?? AVSpeechSynthesizer()
        speech = synthesizer
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = LookupVoices.voice(for: language)
        utterance.rate = LookupVoices.rate
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        speech?.stopSpeaking(at: .immediate)
    }

    /// A Japanese voice is installed (it is on every device by default; a person can remove it).
    static var canSpeak: Bool { LookupVoices.voice(for: LookupVoices.japanese) != nil }
}
