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
    }

    /// Text by page identity (the page image's address), for the pages scanned so far.
    private(set) var texts: [String: PageText] = [:]
    private(set) var selection: Selection?
    private(set) var card: LookupCard?
    /// The tapped bubble's frame on screen, so the page can move clear of the sheet.
    var selectionFrame: CGRect?
    /// Turned on from the page menu for the pages on screen, whatever the setting says.
    private(set) var armedPages: Set<String> = []
    /// The panel is open without a selection: the dictionary isn't on this device yet.
    private(set) var needsDictionary = false
    var translation: Translation = .none
    /// Bumped to ask the panel's translation task to run.
    private(set) var translationRequest = 0

    @ObservationIgnored private let model: LookupModel
    @ObservationIgnored private let isGuest: Bool
    @ObservationIgnored private var speech: AVSpeechSynthesizer?

    init(model: LookupModel? = nil, isGuest: Bool) {
        self.model = model ?? .shared
        self.isGuest = isGuest
    }

    var isPanelPresented: Bool { selection != nil || needsDictionary }

    /// The selected word's character range in the bubble's text.
    var selectedRange: Range<Int>? { selection?.token?.range }

    func isActive(page: String, setting: Bool) -> Bool { setting || armedPages.contains(page) }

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
    /// (`size` points), with the same margin the paged reader's tap targets have.
    func bubble(page: String, at point: CGPoint, size: CGSize) -> (bubble: PageTextBubble, rect: CGRect)? {
        guard let text = texts[page], size.width > 0, size.height > 0 else { return nil }
        let placement = InkPlacement(frame: Extent(width: Double(size.width), height: Double(size.height)), crop: .zero, half: nil)
        for bubble in text.bubbles {
            let rect = LookupPageOverlay.rect(bubble.box, placement)
            if rect.insetBy(dx: -LookupPageOverlay.slop, dy: -LookupPageOverlay.slop).contains(point) { return (bubble, rect) }
        }
        return nil
    }

    /// "Look Up" from the page menu: the pages on screen take taps on text until the reader moves on.
    func arm(pages: [String]) {
        armedPages = Set(pages)
        if !model.isReady { needsDictionary = true }
    }

    func disarm(keeping pages: [String]) {
        guard !armedPages.isEmpty, armedPages.isDisjoint(with: pages) else { return }
        armedPages = []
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
        if let match = next.match, let finder = model.finder {
            card = LookupCard(match: match, dictionary: finder.dictionary)
        } else {
            card = nil
        }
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
        translation = .none
    }

    // MARK: Translate and speak

    func requestTranslation() {
        guard selection != nil, translation != .working else { return }
        translation = .working
        translationRequest += 1
    }

    /// Reads Japanese aloud with the system voice.
    func speak(_ text: String) {
        let synthesizer = speech ?? AVSpeechSynthesizer()
        speech = synthesizer
        synthesizer.stopSpeaking(at: .immediate)
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "ja-JP")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        speech?.stopSpeaking(at: .immediate)
    }

    /// A Japanese voice is installed (it is on every device by default; a person can remove it).
    static var canSpeak: Bool { AVSpeechSynthesisVoice(language: "ja-JP") != nil }
}
