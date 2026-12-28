import AVFoundation
import CoreGraphics
import Foundation
import Observation
import os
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
        /// A run a hold-then-drag covered that the dictionary knows whole but
        /// the bubble's words split (`LookupDrag`); its card shows instead of
        /// a token's.
        var run: LookupToken?
        /// The characters a hold-then-drag covers now, while the finger is
        /// down: the page tints them (`LookupPageOverlay`).
        var dragged: Range<Int>?

        var token: LookupToken? { run ?? tokenIndex.map { tokens[$0] } }

        /// The entries the selected word could be, best first.
        var candidates: [WordMatch] {
            guard let token, let match = token.match else { return [] }
            return [match] + token.alternatives
        }

        var match: WordMatch? {
            let all = candidates
            return all.indices.contains(candidate) ? all[candidate] : all.first
        }

        /// A Korean bubble (`LookupSession.selectKorean`).
        var isKorean: Bool { LookupSession.isKorean(bubble.text) }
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

    /// How long a finger stays on text before Look Up opens: 0.5 s by
    /// default (John, 2026-12-05; 0.8 s before), never shorter than the
    /// page hold (`ReaderTouch.holdDuration`). Settings > Default Reader
    /// Settings > Japanese Look Up > Hold Time (`LookupHold`).
    static var holdDuration: Double { LookupHold.duration }

    /// Whole pages read for VoiceOver, by page identity (the page image's
    /// address). Without VoiceOver nothing is read ahead: a hold reads the
    /// part of the page under the finger (`read(at:)`).
    private(set) var texts: [String: PageText] = [:]
    /// A PDF chapter's highlights by page address, where their lines are
    /// on the page (`PDFTextSelection.marks`); the page draws them.
    var pdfMarks: [String: [PDFHighlightMark]] = [:]
    /// The text picked on a PDF page, for ⌘C and Escape.
    @ObservationIgnored weak var pdfText: PDFTextSelection?
    /// The open PDF's words for Read Aloud, once its file is whole on the
    /// device.
    var readAloudPDF: PDFReadAloud?
    /// What Read Aloud says, by page address, as `pdfMarks`.
    var spokenMarks: [String: [PDFSpokenMark]] = [:]
    private(set) var selection: Selection?
    private(set) var card: LookupCard? {
        didSet {
            // A language picked before its meanings file existed (Korean, say):
            // the first card that needs them starts the download, once a launch.
            if card?.meaningSource == .englishNotDownloaded, !isGuest {
                if card?.isKorean == true {
                    korean.downloadOnce(meanings: KoreanDictionaryRelease.packCode(for: target))
                } else if let code = LookupLanguage.jmdictCode(for: target) {
                    model.downloadGlossesOnce(code)
                }
            }
        }
    }
    /// The tapped bubble's frame on screen, so the page can move clear of the sheet.
    var selectionFrame: CGRect?
    /// The bubble a finger is holding, before the hold opens Look Up: the
    /// page draws it filling in (`LookupPageOverlay`).
    private(set) var pressing: Hit?
    /// How long the held bubble takes to fill in from `pressStart`.
    private(set) var pressDuration = LookupHold.standard
    /// How full the held bubble starts (0...1): the part of the hold that
    /// passed while its text was read, so the bubble fills in at the
    /// hold's own pace.
    private(set) var pressStart = 0.0
    /// The panel is open without a selection: the dictionary isn't on this device yet.
    private(set) var needsDictionary = false
    /// The same, for a Korean bubble: the Korean dictionary isn't here yet.
    private(set) var needsKoreanDictionary = false
    /// The series' Page Language (`ReaderSettings.lookUpPageLanguage`): how
    /// a held page is read. A change forgets what was read in the other
    /// language, so the next hold reads again.
    var pageLanguage = LookUpPageLanguage.automatic {
        didSet {
            guard pageLanguage != oldValue else { return }
            texts = [:]
            readAreas = [:]
            refinement?.task?.cancel()
            refinement = nil
        }
    }
    var translation: Translation = .none
    /// Bumped to ask the panel's translation task to run.
    private(set) var translationRequest = 0
    /// Bubbles translated into English in the background, by their text, so
    /// the card can lead with the meaning the translation uses
    /// (`TranslationMatch`, docs/LOOKUP.md "Meaning in context"). Only with
    /// Japanese and English already on the device; never asks to download.
    @ObservationIgnored private var contextTranslations: [String: String] = [:]
    /// Apple Intelligence's picks (`ModelPick`), by bubble text and word
    /// range: the candidate entry and its sense.
    @ObservationIgnored private var modelPicks: [String: (candidate: Int, sense: Int)] = [:]
    /// Works out every word's pick for the open bubble, one at a time,
    /// the selected word first (`precompute`).
    @ObservationIgnored private var modelTask: Task<Void, Never>?
    /// The word the model is answering now.
    @ObservationIgnored private var pickingKey: String?
    /// Bubble texts whose background translation is still running.
    @ObservationIgnored private var translating: Set<String> = []
    /// Words (`modelKey`) the model has answered or can't answer.
    @ObservationIgnored private var modelDone: Set<String> = []
    /// Words whose meanings have shown: their card no longer moves on its
    /// own when a late answer comes (John, 2026-12-07: the card jumped as
    /// the context pick landed after the tap).
    @ObservationIgnored private var revealed: Set<String> = []
    /// Words that waited the longest allowed and showed what was there.
    @ObservationIgnored private var settleTimedOut: Set<String> = []
    @ObservationIgnored private var settleTask: Task<Void, Never>?
    @ObservationIgnored private var settleKey: String?
    /// The selected word's meanings are still being worked out (the
    /// background translation or the model): the card holds them back,
    /// briefly, so they show once, already in order.
    private(set) var meaningsSettling = false
    /// The longest a card waits for its meanings to settle.
    static let settleLimit: Duration = .milliseconds(1500)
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

    /// Which series, chapter and page a page identity is, for the Word List
    /// (set by the reader, `ReaderSession.lookup`). Nil for a page it can't
    /// place: the word is still saved, without a page to open.
    @ObservationIgnored var wordSource: ((String) -> LookupPageSource?)?

    /// The pages above and below a vertical-reader page in its chapter, by
    /// image address (set by the strip): Share Panel joins them to the held
    /// page so a crop can cross the seams.
    @ObservationIgnored var stripNeighbours: ((String) -> (above: String?, below: String?))?

    /// The page a Word List entry was last saved from, while the panel
    /// shows it (`show(_:)`): saving again keeps that page.
    @ObservationIgnored var savedAppearance: WordAppearance?

    /// Saves a language picked in the panel (set by the reader, `ReaderSession.lookup`).
    @ObservationIgnored var onChooseLanguage: ((String) -> Void)?

    func chooseLanguage(_ language: String) {
        languageSetting = language
        onChooseLanguage?(language)
        // A language with its own meanings brings them up: the download
        // starts with the pick (a few MB), and the card switches when it lands.
        if let code = LookupLanguage.jmdictCode(for: target), code != "eng", model.glosses(for: code) == nil,
           !isGuest, !model.glossState(code).isBusy {
            model.downloadGlosses(code)
        }
    }

    /// A word chip's JLPT level (its best entry's), for its colour.
    func jlptLevel(_ token: LookupToken) -> Int? {
        guard let entry = token.match?.entry.id, token.match?.korean == nil else { return nil }
        return model.finder?.dictionary.jlpt(entry)
    }

    /// The dictionary's entries for the kanji in some text, for a word it doesn't know.
    func kanji(in text: String) -> [KanjiInfo] {
        guard let dictionary = model.finder?.dictionary else { return [] }
        var seen: Set<Character> = []
        return text.filter { JapaneseText.isKanji($0) && seen.insert($0).inserted }.compactMap { dictionary.kanji($0) }
    }

    /// Common words written with a kanji, for its detail page, read off the
    /// main thread (the dictionary scans its forms for this).
    func kanjiWords(_ literal: String) async -> [LookupKanjiWord] {
        guard let dictionary = model.finder?.dictionary, let character = literal.first else { return [] }
        return await Task.detached(priority: .userInitiated) {
            dictionary.words(containing: character).compactMap { word in
                guard let entry = dictionary.entry(word.entry) else { return nil }
                return LookupKanjiWord(id: word.entry, text: word.text, reading: entry.reading(for: word.text),
                                       meaning: entry.senses.first?.glosses.prefix(3).joined(separator: "; ") ?? "")
            }
        }.value
    }

    /// The language results are shown in (`LookupLanguage.resolve`).
    var target: String { LookupLanguage.resolve(languageSetting) }
    /// The open bubble's language, for its voice and its translation.
    var speechLanguage: String { selection?.isKorean == true ? "ko-KR" : LookupVoices.japanese }
    var sourceLanguage: Locale.Language { Locale.Language(identifier: selection?.isKorean == true ? "ko" : "ja") }
    /// The panel's own words in `target`.
    var text: LookupText { LookupText(target) }

    @ObservationIgnored private let model: LookupModel
    @ObservationIgnored private let korean = KoreanLookupModel.shared
    /// Guests never download, so their cards translate on the device instead.
    @ObservationIgnored let isGuest: Bool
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
        LookupVoices.preload()
    }

    var isPanelPresented: Bool { selection != nil || needsDictionary || needsKoreanDictionary }

    /// The selected word's character range in the bubble's text.
    var selectedRange: Range<Int>? { selection?.token?.range }

    // MARK: Pages

    /// A page on screen whose picture Look Up may read when a finger holds
    /// it. Nothing is read until then (John, 2026-12-02).
    enum Source: @unchecked Sendable {
        case image(CGImage)
        /// A vertical-reader page, kept as tiles (`WebtoonPageImage`).
        case strip(WebtoonPageImage)
        /// Vertical-reader pages joined top to bottom, so Share Panel can
        /// crop across the seam between them.
        indirect case stack([Source], SharePanelStack)

        var pixelSize: (width: Int, height: Int)? {
            switch self {
            case .image(let image): return (image.width, image.height)
            case .strip(let image): return WebtoonLookup.pixelSize(of: image)
            case .stack(_, let stack): return (stack.width, stack.height)
            }
        }

        func render(_ rect: CGRect) -> CGImage? {
            switch self {
            case .image(let image):
                return rect == CGRect(x: 0, y: 0, width: image.width, height: image.height) ? image : image.cropping(to: rect)
            case .strip(let image): return WebtoonLookup.render(image, rect: rect)
            case .stack(let pages, let stack): return Self.render(pages, stack, rect: rect)
            }
        }

        /// The part of joined pages in `rect` (pixels of the joined picture,
        /// top-left origin), each page drawn at the joined width.
        private static func render(_ pages: [Source], _ stack: SharePanelStack, rect: CGRect) -> CGImage? {
            let width = Int(rect.width.rounded(.up)), height = Int(rect.height.rounded(.up))
            guard width > 0, height > 0, stack.width > 0,
                  let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .high
            for (page, part) in zip(pages, stack.parts) {
                let top = CGFloat(part.top), bottom = top + CGFloat(part.height)
                let y0 = max(top, rect.minY), y1 = min(bottom, rect.maxY)
                guard y1 > y0, let size = page.pixelSize, size.width > 0 else { continue }
                // The page's own pixels for that band.
                let scale = CGFloat(size.width) / CGFloat(stack.width)
                let band = CGRect(x: rect.minX * scale, y: (y0 - top) * scale, width: rect.width * scale, height: (y1 - y0) * scale)
                    .integral.intersection(CGRect(x: 0, y: 0, width: size.width, height: size.height))
                guard !band.isEmpty, let image = page.render(band) else { continue }
                // Core Graphics puts the origin at the bottom-left.
                context.draw(image, in: CGRect(x: 0, y: CGFloat(height) - (y1 - rect.minY), width: rect.width, height: y1 - y0))
            }
            return context.makeImage()
        }
    }

    /// A point a finger holds on a page: where it is on the page, and how
    /// the page's boxes sit on screen.
    struct Spot {
        var page: String
        /// The point in page fractions.
        var x: Double
        var y: Double
        /// The point on screen.
        var point: CGPoint
        /// A box in page fractions as a rectangle on screen.
        var toScreen: (TextBox) -> CGRect
    }

    /// What a hold read: the part of a page and the complete bubbles in it.
    private struct ReadArea {
        var box: TextBox
        var bubbles: [PageTextBubble]
    }

    /// The pages' pictures, newest last (`maxSources` of them).
    @ObservationIgnored private var sources: [(page: String, source: Source)] = []
    /// The parts of each page holds have read, newest last.
    @ObservationIgnored private var readAreas: [String: [ReadArea]] = [:]
    private static let maxSources = 6
    private static let log = Logger(subsystem: "com.rustedimac.MangaReader", category: "LookUp")
    /// A hold reads at most this many times, the area growing each time a
    /// bubble runs past its edge.
    private static let maxReads = 4

    /// A page came on screen: keep its picture for a hold, without reading it.
    func register(page: String, source: Source) {
        PageTextRecognizer.warmUp()
        sources.removeAll { $0.page == page }
        sources.append((page, source))
        if sources.count > Self.maxSources { sources.removeFirst(sources.count - Self.maxSources) }
    }

    /// The kept picture of a page on screen (Share Panel crops from it).
    func picture(of page: String) -> Source? {
        sources.last(where: { $0.page == page })?.source
    }

    /// Reads a whole page that came on screen, for VoiceOver only: its
    /// bubbles become elements that look up their words (`LookupPageOverlay`).
    func recognizeForVoiceOver(page: String) async {
        guard texts[page] == nil, let source = sources.last(where: { $0.page == page })?.source,
              let size = source.pixelSize else { return }
        let render: @Sendable (CGRect) -> CGImage? = { source.render($0) }
        guard let text = try? await model.recognizer(guest: isGuest)
            .text(identity: page, pixelWidth: size.width, pixelHeight: size.height, language: pageLanguage, render: render),
              !Task.isCancelled else { return }
        texts[page] = text
    }

    /// The bubble under a held point that Look Up has already read, else
    /// reads the part of the page around it and looks there. Nil when there
    /// is no Japanese text under the finger.
    func read(at spot: Spot) async -> Hit? {
        if let hit = hit(at: spot) { return hit }
        guard let source = sources.last(where: { $0.page == spot.page })?.source,
              let size = source.pixelSize, size.width > 0, size.height > 0 else {
            Self.log.debug("read: no picture for the held page (\(self.sources.count) kept)")
            return nil
        }
        let recognizer = model.recognizer(guest: isGuest)
        let render: @Sendable (CGRect) -> CGImage? = { source.render($0) }
        let width = Double(size.width), height = Double(size.height)
        var area = Self.area(around: spot, width: width, height: height)
        let started = ContinuousClock.now
        for attempt in 0..<Self.maxReads {
            let rect = CGRect(x: area.x * width, y: area.y * height, width: area.width * width, height: area.height * height)
            let read: PageTextRecognizer.HeldRead
            let readStart = ContinuousClock.now
            do {
                // One read per area: a cut-off bubble's area is read again
                // anyway, so only the last read gets a second, furigana-free pass.
                read = try await recognizer.heldText(in: rect, pixelWidth: size.width, pixelHeight: size.height,
                                                     language: pageLanguage, render: render)
            } catch {
                Self.log.debug("read: recognition failed: \(String(describing: error), privacy: .public)")
                return nil
            }
            let text = read.text
            Self.log.debug("read \(attempt + 1): \(text.bubbles.count) bubbles in \(Int(rect.width))x\(Int(rect.height)) px, \(Self.ms(since: readStart)) ms (hold \(Self.ms(since: started)) ms)")
            guard !Task.isCancelled else { return nil }
            let found = text.bubbles.first { contains($0, spot) }
            // A bubble cut off by the read area's edge: read again around all of it.
            if let found, attempt < Self.maxReads - 1, Self.touchesInnerEdge(found.box, of: area, aspect: width / height) {
                area = Self.grown(area, toHold: found.box, aspect: width / height)
                continue
            }
            let hit = keep(text, area: area, spot: spot, aspect: width / height)
            if let hit, let refine = read.refine { refineLater(hit, refine: refine, area: area, spot: spot, aspect: width / height) }
            return hit
        }
        return nil
    }

    /// Keeps what a read found in `area` for later holds; the held bubble
    /// under `spot`, if any.
    private func keep(_ text: PageText, area: TextBox, spot: Spot, aspect: Double) -> Hit? {
        let complete = text.bubbles.filter { !Self.touchesInnerEdge($0.box, of: area, aspect: aspect) }
        let found = text.bubbles.first { contains($0, spot) }
        let bubbles = found.map { complete.contains($0) ? complete : complete + [$0] } ?? complete
        var areas = readAreas[spot.page] ?? []
        if let same = areas.lastIndex(where: { $0.box == area }) { areas[same].bubbles = bubbles } else { areas.append(ReadArea(box: area, bubbles: bubbles)) }
        readAreas[spot.page] = areas
        return found.map { hit($0, spot) }
    }

    /// A hold's second read (furigana painted out), still running or done.
    /// Its text replaces the first read's in what later holds find, and in
    /// the panel when it opened on the first read and nobody has changed it.
    private final class Refinement {
        let quick: Hit
        var better: Hit?
        var done = false
        /// The panel as it opened on the first read.
        var opened: Selection?
        var task: Task<Void, Never>?
        init(quick: Hit) { self.quick = quick }
    }

    @ObservationIgnored private var refinement: Refinement?

    private func refineLater(_ quick: Hit, refine: @escaping @Sendable () async throws -> PageText,
                             area: TextBox, spot: Spot, aspect: Double) {
        refinement?.task?.cancel()
        let job = Refinement(quick: quick)
        refinement = job
        let start = ContinuousClock.now
        job.task = Task { [weak self] in
            let text = try? await refine()
            guard let self, !Task.isCancelled, self.refinement === job else { return }
            job.done = true
            guard let text else { return }
            job.better = self.keep(text, area: area, spot: spot, aspect: aspect)
            Self.log.debug("second read (furigana out): \(Self.ms(since: start)) ms, \(job.better?.bubble.text == quick.bubble.text ? "same text" : "text changed", privacy: .public)")
            // The panel switches only when the text changed, nothing was
            // picked or started on it (a word, Speak, Translate), and it is
            // still the panel that opened: a new bubble stops speech and
            // resets the card.
            guard let better = job.better, let opened = job.opened, self.selection == opened,
                  better.bubble.text != opened.bubble.text,
                  self.speaking == nil, self.translation == .none else { return }
            self.select(page: better.page, bubble: better.bubble, x: better.x, y: better.y, frame: better.frame)
        }
    }

    private static func ms(since start: ContinuousClock.Instant) -> Int {
        Int(start.duration(to: .now) / .milliseconds(1))
    }

    /// The part of a page read around a held point: half the page's width
    /// across and 0.6 of it down (about a speech bubble or two on a
    /// page; the same on a tall vertical-reader strip), kept on the page.
    static func area(around spot: Spot, width: Double, height: Double) -> TextBox {
        let w = 0.5, h = min(1, 0.6 * width / height)
        let x = min(max(spot.x - w / 2, 0), 1 - w), y = min(max(spot.y - h / 2, 0), 1 - h)
        return TextBox(x: x, y: y, width: w, height: h)
    }

    /// A bubble ends at the read area's edge where that edge isn't the
    /// page's: it may go on beyond it.
    static func touchesInnerEdge(_ box: TextBox, of area: TextBox, aspect: Double) -> Bool {
        let mx = 0.01, my = 0.01 * aspect
        return (area.x > 0 && box.x - area.x < mx) || (area.maxX < 1 && area.maxX - box.maxX < mx)
            || (area.y > 0 && box.y - area.y < my) || (area.maxY < 1 && area.maxY - box.maxY < my)
    }

    /// The read area grown to hold a bubble: by half the page's width on
    /// each side the bubble runs into (a speech line can cross most of the
    /// page), so one more read usually holds all of it.
    static func grown(_ area: TextBox, toHold box: TextBox, aspect: Double) -> TextBox {
        let edge = { (cut: Bool) -> Double in cut ? 0.5 : 0 }
        let m = 0.01, mY = 0.01 * aspect
        let x0 = max(0, area.x - edge(area.x > 0 && box.x - area.x < m))
        let x1 = min(1, area.maxX + edge(area.maxX < 1 && area.maxX - box.maxX < m))
        let y0 = max(0, area.y - edge(area.y > 0 && box.y - area.y < mY) * aspect)
        let y1 = min(1, area.maxY + edge(area.maxY < 1 && area.maxY - box.maxY < mY) * aspect)
        return TextBox(x: x0, y: y0, width: x1 - x0, height: y1 - y0)
    }

    /// A bubble already read under the held point.
    func hit(at spot: Spot) -> Hit? {
        let known = (texts[spot.page]?.bubbles ?? []) + (readAreas[spot.page] ?? []).reversed().flatMap(\.bubbles)
        return known.first { contains($0, spot) }.map { hit($0, spot) }
    }

    private func contains(_ bubble: PageTextBubble, _ spot: Spot) -> Bool {
        spot.toScreen(bubble.box).insetBy(dx: -LookupPageOverlay.slop, dy: -LookupPageOverlay.slop).contains(spot.point)
    }

    private func hit(_ bubble: PageTextBubble, _ spot: Spot) -> Hit {
        Hit(page: spot.page, bubble: bubble, x: spot.x, y: spot.y, frame: spot.toScreen(bubble.box))
    }

    /// A page overlay's place on screen (the paged reader; it moves with
    /// page turns and zoom). `key` tells the halves of a split page apart.
    func place(page: String, key: String, frame: CGRect, size: CGSize, crop: CropInsets, half: PageHalf?) {
        placements[key] = Placement(page: page, frame: frame, size: size, crop: crop, half: half)
    }

    func unplace(key: String) { placements[key] = nil }

    /// The page point under a point on screen in the paged reader.
    func spot(atScreen point: CGPoint) -> Spot? {
        for placement in placements.values where placement.frame.contains(point) {
            let frame = placement.frame, size = placement.size
            guard frame.width > 0, frame.height > 0, size.width > 0, size.height > 0 else { continue }
            // The frame may be zoomed: back to the page's own points.
            let local = CGPoint(x: (point.x - frame.minX) * size.width / frame.width,
                                y: (point.y - frame.minY) * size.height / frame.height)
            let ink = InkPlacement(frame: Extent(width: Double(size.width), height: Double(size.height)), crop: placement.crop, half: placement.half)
            let x = (Double(local.x) - ink.originX) / ink.width, y = (Double(local.y) - ink.originY) / ink.height
            guard (0...1).contains(x), (0...1).contains(y) else { continue }
            return Spot(page: placement.page, x: x, y: y, point: point) { box in
                LookupPageOverlay.onScreen(LookupPageOverlay.rect(box, ink), in: frame, size: size)
            }
        }
        return nil
    }

    /// A finger came down on text: draw the hold filling in from `start`
    /// (0...1) over `duration` (what is left of the hold once the text
    /// under it was read).
    func beginPress(_ hit: Hit, duration: Double, start: Double = 0) {
        pressDuration = duration
        pressStart = min(1, max(0, start))
        pressing = hit
    }

    func endPress() { if pressing != nil { pressing = nil } }

    // MARK: Hold then drag

    /// A finger has held text long enough that its moves belong to Look Up:
    /// they extend the selection (`drag(to:)`) instead of swiping the page,
    /// scrolling the strip or closing the reader. Set by `ReaderPageMenu`
    /// once the page hold (`ReaderTouch.holdDuration`) passed on text, and
    /// cleared a moment after the finger lifts, so the readers' own drag
    /// endings still see it.
    private(set) var holdsTouch = false
    /// Look Up opened under a finger that is still down: the side panel
    /// floats over the page until it lifts, so the page doesn't slide out
    /// from under the finger (`LookupPresentation`).
    private(set) var openedUnderFinger = false
    /// The held word's characters, where a drag starts from.
    @ObservationIgnored private var dragAnchor: Range<Int>?

    func holdTouch() { if !holdsTouch { holdsTouch = true } }

    /// The finger lifted: the selection stays where the drag left it.
    func releaseTouch() {
        dragAnchor = nil
        if var current = selection, current.dragged != nil {
            current.dragged = nil
            selection = current
        }
        if holdsTouch { holdsTouch = false }
        if openedUnderFinger { openedUnderFinger = false }
    }

    /// The held finger moved to `spot`: the selection runs from the held
    /// word to the character under the finger, and the card shows that run
    /// when the dictionary knows it whole, else the word under the finger
    /// (`LookupDrag.target`). Stays in the held bubble: past its edge the
    /// nearest character counts. True when the card changed.
    @discardableResult
    func drag(to spot: Spot) -> Bool {
        guard var current = selection, !current.isKorean, current.page == spot.page, let finder = model.finder,
              let finger = current.bubble.characterIndex(atX: spot.x, y: spot.y) else { return false }
        let anchor = dragAnchor ?? current.token?.range ?? finger..<(finger + 1)
        dragAnchor = anchor
        let range = LookupDrag.range(anchor: anchor, to: finger)
        guard let target = LookupDrag.target(range: range, finger: finger, text: current.bubble.text,
                                             tokens: current.tokens, finder: finder) else { return false }
        let before = current.token?.range
        current.dragged = range
        switch target {
        case .token(let index):
            current.run = nil
            current.tokenIndex = index
        case .run(let run):
            current.run = run
            current.tokenIndex = nil
        }
        let changed = current.token?.range != before
        if changed { current.candidate = settledCandidate(current) }
        guard current != selection else { return false }
        if changed { apply(current) } else { selection = current }
        return changed
    }

    /// The hold on text lasted: open Look Up on it. When the hold's second
    /// read (furigana painted out) is already done, on its text; otherwise
    /// on the first read's, and the panel switches when the second lands
    /// (`Refinement`).
    func select(_ hit: Hit) {
        pressing = nil
        let refinement = refinement?.quick == hit ? refinement : nil
        let open = refinement?.better ?? hit
        select(page: open.page, bubble: open.bubble, x: open.x, y: open.y, frame: open.frame)
        if let refinement, !refinement.done { refinement.opened = selection }
    }

    // MARK: Selection

    /// A tap on a bubble, at a point in page fractions.
    func select(page: String, bubble: PageTextBubble, x: Double, y: Double, frame: CGRect?) {
        model.checkForUpdateIfDue()
        if holdsTouch, !isPanelPresented { openedUnderFinger = true }
        // The Mac's card points there also while it offers the dictionary.
        if Platform.isMac { selectionFrame = frame }
        if Self.isKorean(bubble.text) {
            selectKorean(page: page, bubble: bubble, x: x, y: y, frame: frame)
            return
        }
        needsKoreanDictionary = false
        guard let finder = model.finder else {
            needsDictionary = true
            return
        }
        needsDictionary = false
        selectionFrame = frame
        // Bubbles read by different holds can share an id: compare them whole.
        if selection?.page == page, selection?.bubble == bubble, var current = selection {
            // The same bubble again: move to the word under the finger.
            if let index = Self.tokenIndex(in: current.tokens, bubble: bubble, x: x, y: y) {
                current.tokenIndex = index
                current.run = nil
                current.dragged = nil
                current.candidate = settledCandidate(current)
                apply(current)
            }
            return
        }
        stopSpeaking()
        translation = .none
        meaningTranslation = .none
        let text = bubble.text
        // The page's furigana mends kanji recognition misread (卑猥 read as 卑潤).
        let tokens = finder.segment(text, furigana: bubble.furigana ?? [])
        var next = Selection(page: page, bubble: bubble, tokens: tokens, furigana: WordFinder.furigana(tokens))
        next.tokenIndex = Self.tokenIndex(in: tokens, bubble: bubble, x: x, y: y) ?? tokens.firstIndex(where: \.isWord) ?? tokens.firstIndex(where: \.isUnknownJapanese)
        if LookupModelPick.isOn { OnDeviceSensePicker.prewarm() }
        if contextTranslations[text] == nil, !LookupTranslation.isSimulator { translating.insert(text) }
        apply(next)
        translateForContext(text)
    }

    /// Text Look Up reads as Korean: Hangul and no kana or kanji.
    nonisolated static func isKorean(_ text: String) -> Bool {
        KoreanText.hasHangul(text) && !JapaneseText.hasJapanese(text)
    }

    /// The bubble a Korean hold opened on while the Korean dictionary was
    /// still downloading: it opens when the dictionary lands.
    @ObservationIgnored private var pendingKorean: Hit?
    /// A Korean Word List entry waiting for the Korean dictionary.
    @ObservationIgnored private var pendingKoreanEntry: WordListEntry?

    /// A Korean bubble: its words (`KoreanWordFinder.tokens`) and the card
    /// of the one under the finger. No furigana, sentence translation into
    /// English or model picks: those are for Japanese.
    private func selectKorean(page: String, bubble: PageTextBubble, x: Double, y: Double, frame: CGRect?) {
        needsDictionary = false
        guard let finder = korean.finder else {
            needsKoreanDictionary = true
            // The prompt shows the size; nothing downloads until Download is tapped.
            pendingKorean = Hit(page: page, bubble: bubble, x: x, y: y, frame: frame ?? .zero)
            return
        }
        needsKoreanDictionary = false
        selectionFrame = frame
        if selection?.page == page, selection?.bubble == bubble, var current = selection {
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
        let tokens = finder.tokens(bubble.text)
        var next = Selection(page: page, bubble: bubble, tokens: tokens, furigana: tokens.map { RubySpan(text: $0.surface) })
        next.tokenIndex = Self.tokenIndex(in: tokens, bubble: bubble, x: x, y: y) ?? tokens.firstIndex(where: \.isWord)
            ?? tokens.firstIndex(where: \.isUnknownJapanese)
        apply(next)
    }

    /// Opens the panel on a Word List entry (docs/WORD_LIST.md): a word's
    /// card inside the sentence it was last saved from, or a phrase with its
    /// words, the way Look Up showed them on the page. A word whose sentence
    /// no longer finds it (a dictionary update) shows on its own.
    func show(_ entry: WordListEntry) {
        stopSpeaking()
        translation = .none
        meaningTranslation = .none
        savedAppearance = entry.latest
        if entry.language == "ko" { showKorean(entry); return }
        guard let finder = model.finder else {
            needsDictionary = true
            return
        }
        needsDictionary = false
        selectionFrame = nil
        let sentence = entry.latest?.sentence ?? ""
        var next: Selection?
        switch entry.kind {
        case .word:
            for text in [sentence, entry.text] where !text.isEmpty {
                if let found = Self.selection(of: entry, in: text, finder: finder) { next = found; break }
            }
        case .phrase:
            let tokens = finder.segment(entry.text)
            var phrase = Self.selection(text: entry.text, tokens: tokens, key: entry.id)
            phrase.tokenIndex = tokens.firstIndex(where: \.isWord) ?? tokens.firstIndex(where: \.isUnknownJapanese)
            next = phrase
            if let saved = entry.translation, !saved.isEmpty { translation = .done(saved) }
        }
        if next == nil {
            // Not in this dictionary any more: the word alone, its first word picked.
            let tokens = finder.segment(entry.text)
            var alone = Self.selection(text: entry.text, tokens: tokens, key: entry.id)
            alone.tokenIndex = tokens.firstIndex(where: \.isWord) ?? tokens.firstIndex(where: \.isUnknownJapanese)
            next = alone
        }
        guard let next else { return }
        apply(next)
        translateForContext(next.bubble.text)
    }

    /// A Korean Word List entry: the word inside the sentence it was saved
    /// from (or alone), or a phrase with its words. Without the Korean
    /// dictionary the panel shows its download prompt and opens the entry
    /// when it lands.
    private func showKorean(_ entry: WordListEntry) {
        needsDictionary = false
        let sentence = entry.latest?.sentence ?? ""
        guard let finder = korean.finder else {
            needsKoreanDictionary = true
            pendingKoreanEntry = entry
            return
        }
        needsKoreanDictionary = false
        pendingKoreanEntry = nil
        selectionFrame = nil
        var next: Selection?
        if entry.kind == .word {
            for text in [sentence, entry.text] where !text.isEmpty {
                let tokens = finder.tokens(text)
                for (index, token) in tokens.enumerated() {
                    let candidates = token.match.map { [$0] + token.alternatives } ?? []
                    guard let found = candidates.firstIndex(where: { $0.korean?.entry.id == entry.entryID }) else { continue }
                    var selection = Self.selection(text: text, tokens: tokens, key: entry.id, korean: true)
                    selection.tokenIndex = index
                    selection.candidate = found
                    next = selection
                    break
                }
                if next != nil { break }
            }
        } else if let saved = entry.translation, !saved.isEmpty {
            translation = .done(saved)
        }
        if next == nil {
            let tokens = finder.tokens(entry.text)
            var alone = Self.selection(text: entry.text, tokens: tokens, key: entry.id, korean: true)
            alone.tokenIndex = tokens.firstIndex(where: \.isWord) ?? tokens.firstIndex(where: \.isUnknownJapanese)
            next = alone
        }
        guard let next else { return }
        apply(next)
    }

    /// Opens the panel on text picked in a book (a hold on its text): its
    /// words, the first one picked, as a Word List phrase shows.
    func show(text: String) {
        stopSpeaking()
        translation = .none
        meaningTranslation = .none
        savedAppearance = nil
        guard let finder = model.finder else {
            needsDictionary = true
            return
        }
        needsDictionary = false
        selectionFrame = nil
        let tokens = finder.segment(text)
        var next = Self.selection(text: text, tokens: tokens, key: "book")
        next.tokenIndex = tokens.firstIndex(where: \.isWord) ?? tokens.firstIndex(where: \.isUnknownJapanese)
        apply(next)
        translateForContext(text)
    }

    /// The saved word inside `text`: the token whose entries hold its
    /// dictionary entry (or, without one, its written form), that entry picked.
    private static func selection(of entry: WordListEntry, in text: String, finder: WordFinder) -> Selection? {
        let tokens = finder.segment(text)
        // The form saved first (生 read なま, not せい), then any form of its entry.
        let tests: [(WordMatch) -> Bool] = [
            { $0.entry.id == entry.entryID && $0.lemma == entry.text && $0.reading == (entry.reading ?? $0.lemma) },
            { entry.entryID == nil ? $0.lemma == entry.text : $0.entry.id == entry.entryID },
        ]
        for test in tests {
            for (index, token) in tokens.enumerated() {
                let candidates = token.match.map { [$0] + token.alternatives } ?? []
                guard let found = candidates.firstIndex(where: test) else { continue }
                var selection = Self.selection(text: text, tokens: tokens, key: entry.id)
                selection.tokenIndex = index
                selection.candidate = found
                return selection
            }
        }
        return nil
    }

    /// A selection on text that isn't on a page on screen (a Word List
    /// entry, book text): one line, no boxes.
    private static func selection(text: String, tokens: [LookupToken], key: String, korean: Bool = false) -> Selection {
        let box = TextBox(x: 0, y: 0, width: 0, height: 0)
        let line = PageTextLine(text: text, box: box, characterBoxes: Array(repeating: nil, count: text.count), isVertical: false)
        // Korean has no furigana: each word as written.
        return Selection(page: "wordList|\(key)", bubble: PageTextBubble(id: 0, lines: [line], box: box),
                         tokens: tokens, furigana: korean ? tokens.map { RubySpan(text: $0.surface) } : WordFinder.furigana(tokens))
    }

    /// Translates the bubble into English in the background, once per text,
    /// then works out every word's pick with it (`precompute`).
    private func translateForContext(_ text: String) {
        guard contextTranslations[text] == nil else { precompute(text); return }
        Task {
            let english = await LookupTranslation.translateInstalled(text)
            translating.remove(text)
            if let english {
                if contextTranslations.count > 40 { contextTranslations.removeAll() }
                contextTranslations[text] = english
            }
            guard selection?.bubble.text == text else { return }
            settleIfWaiting()
            precompute(text)
        }
    }

    /// Asks the model about every word of the open bubble in the background,
    /// the selected one first, so a tap on a chip finds its meaning already
    /// settled (John, 2026-12-07).
    private func precompute(_ text: String) {
        guard let current = selection, current.bubble.text == text else { return }
        // Already answering this word, from a queue that starts with it.
        if let picking = pickingKey, picking == Self.modelKey(current), modelTask?.isCancelled == false { return }
        var queue: [Selection] = [current]
        for index in current.tokens.indices where current.tokens[index].isWord && index != current.tokenIndex {
            var word = current
            word.tokenIndex = index
            word.run = nil
            word.candidate = 0
            queue.append(word)
        }
        runPicks(queue)
    }

    /// One worker for the model, so picks never race each other; a new
    /// bubble or word replaces what is left of the queue.
    private func runPicks(_ queue: [Selection]) {
        modelTask?.cancel()
        modelTask = Task {
            for word in queue {
                guard !Task.isCancelled else { return }
                let key = Self.modelKey(word)
                guard !modelDone.contains(key) else { continue }
                guard let plan = modelPlan(word), let token = word.token else {
                    modelDone.insert(key)
                    continue
                }
                pickingKey = key
                let result = await OnDeviceSensePicker.pick(sentence: word.bubble.text, surface: token.surface, options: plan.options)
                if pickingKey == key { pickingKey = nil }
                guard !Task.isCancelled else { return }
                if modelPicks.count > 200 { modelPicks.removeAll() }
                if modelDone.count > 400 { modelDone.removeAll() }
                if let result {
                    Self.log.info("Model pick \(result.seconds, format: .fixed(precision: 2)) s, \(plan.options.count) options")
                    modelPicks[key] = (result.option.candidate, result.option.sense)
                }
                modelDone.insert(key)
                if let current = selection, Self.modelKey(current) == key { settleIfWaiting() }
            }
        }
    }

    /// A late answer for the word on screen: show it only while the card is
    /// still holding its meanings back, never once they have shown.
    private func settleIfWaiting() {
        guard let current = selection, !revealed.contains(Self.modelKey(current)) else { return }
        refreshCard()
    }

    /// The word token under a point; a tap on punctuation picks the nearest word.
    private static func tokenIndex(in tokens: [LookupToken], bubble: PageTextBubble, x: Double, y: Double) -> Int? {
        guard let character = bubble.characterIndex(atX: x, y: y) else { return nil }
        // A word the dictionary doesn't know is still the one under the finger.
        if let exact = tokens.firstIndex(where: { $0.range.contains(character) && ($0.isWord || $0.isUnknownJapanese) }) {
            return exact
        }
        return tokens.indices.filter { tokens[$0].isWord }.min {
            distance(tokens[$0].range, character) < distance(tokens[$1].range, character)
        }
    }

    private static func distance(_ range: Range<Int>, _ index: Int) -> Int {
        index < range.lowerBound ? range.lowerBound - index : max(0, index - range.upperBound + 1)
    }

    func selectToken(_ index: Int) {
        guard var current = selection, current.tokens.indices.contains(index),
              current.tokens[index].isWord || current.tokens[index].isUnknownJapanese else { return }
        current.tokenIndex = index
        current.run = nil
        current.dragged = nil
        current.candidate = settledCandidate(current)
        apply(current)
    }

    /// The dragged run's chip: back to its own card (after another entry
    /// of it was picked under Could Also Be).
    func selectRun() {
        guard var current = selection, current.run != nil, current.candidate != 0 else { return }
        current.candidate = settledCandidate(current)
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
        if let match = selection?.match?.korean {
            meaningsSettling = false
            let code = KoreanDictionaryRelease.packCode(for: target)
            card = LookupCard(korean: match, language: target, glosses: code.flatMap { korean.glosses(for: $0) })
            return
        }
        guard var selection, selection.match != nil, let finder = model.finder else { card = nil; return }
        let key = Self.modelKey(selection)
        if !revealed.contains(key) {
            if isSettling(selection), !settleTimedOut.contains(key) {
                // Hold the meanings back until they are worked out, or the
                // limit passes; the card's word shows meanwhile.
                meaningsSettling = true
                buildCard(selection, finder: finder)
                // A tap on a word the queue hasn't reached yet: it goes first.
                if !translating.contains(selection.bubble.text), !modelDone.contains(key), pickingKey != key {
                    precompute(selection.bubble.text)
                }
                // One limit per word, counted from its first wait.
                guard settleKey != key else { return }
                settleKey = key
                settleTask?.cancel()
                settleTask = Task {
                    try? await Task.sleep(for: Self.settleLimit)
                    guard !Task.isCancelled, let current = self.selection, Self.modelKey(current) == key else { return }
                    settleTimedOut.insert(key)
                    refreshCard()
                }
                return
            }
            // First showing: the entry the sentence settled on leads.
            if revealed.count > 400 { revealed.removeAll(); settleTimedOut.removeAll() }
            revealed.insert(key)
            settleTask?.cancel()
            settleKey = nil
            let settled = settledCandidate(selection)
            if selection.candidate != settled {
                selection.candidate = settled
                self.selection = selection
            }
        }
        meaningsSettling = false
        buildCard(selection, finder: finder)
    }

    private func buildCard(_ selection: Selection, finder: WordFinder) {
        guard let match = selection.match else { card = nil; return }
        let code = LookupLanguage.jmdictCode(for: target)
        let picked = modelPicks[Self.modelKey(selection)]
        card = LookupCard(match: match, dictionary: finder.dictionary,
                          meaningLanguage: code ?? "", glosses: code.flatMap { model.glosses(for: $0) },
                          script: LookupChineseScript(target: target), usage: selection.token?.usage,
                          translation: contextTranslations[selection.bubble.text],
                          modelSense: picked?.candidate == selection.candidate ? picked?.sense : nil)
    }

    private static func modelKey(_ selection: Selection) -> String {
        let range = selection.token?.range
        return "\(selection.bubble.text)|\(range?.lowerBound ?? -1)-\(range?.upperBound ?? -1)"
    }

    /// The translation or the model is still working on this word.
    private func isSettling(_ selection: Selection) -> Bool {
        if translating.contains(selection.bubble.text) { return true }
        guard modelPlan(selection) != nil else { return false }
        return !modelDone.contains(Self.modelKey(selection))
    }

    /// What Apple's on-device model is asked for a word (iOS 26, Apple
    /// Intelligence on, `LookupModelPick` on): the entries the sentence
    /// can't choose between and their meanings. Nil when there's nothing to ask.
    private func modelPlan(_ selection: Selection) -> (options: [ModelPick.Option], group: [Int])? {
        guard LookupModelPick.isOn, OnDeviceSensePicker.isAvailable, let token = selection.token else { return nil }
        let matches = selection.candidates
        let english = contextTranslations[selection.bubble.text]
        var group = LookupCandidates.undecided(matches, usage: token.usage, translation: english)
        if group.isEmpty { group = [0] }
        let options = ModelPick.options(matches, candidates: group, usage: token.usage)
        return options.count > 1 ? (options, group) : nil
    }

    /// The entry a word opens on, from what is already worked out: the one
    /// the translation uses, then the model's pick among the entries the
    /// sentence can't choose between.
    private func settledCandidate(_ selection: Selection) -> Int {
        var candidate = 0
        if let english = contextTranslations[selection.bubble.text],
           let better = TranslationMatch.betterCandidate(selection.candidates, translation: english) {
            candidate = better
        }
        if let picked = modelPicks[Self.modelKey(selection)],
           let plan = modelPlan(selection), plan.group.contains(candidate), selection.candidates.indices.contains(picked.candidate) {
            candidate = picked.candidate
        }
        return candidate
    }

    /// One of the entries the sentence can't choose between, for the card's
    /// "any of these" list: how it is written and its first meaning.
    struct SameReading: Equatable {
        var candidate: Int
        var word: String
        var meaning: String
    }

    /// Entries equally likely for the selected word (`LookupCandidates`),
    /// listed together on the card (John, 2026-12-03: "it can just show all
    /// 3"). Empty when one stands alone.
    var sameReading: [SameReading] {
        guard let selection, !selection.isKorean, let finder = model.finder else { return [] }
        let candidates = selection.candidates
        let english = contextTranslations[selection.bubble.text]
        let glosses = LookupLanguage.jmdictCode(for: target).flatMap { model.glosses(for: $0) }
        return LookupCandidates.undecided(candidates, usage: selection.token?.usage, translation: english).map { i in
            let m = candidates[i]
            let card = LookupCard(match: m, dictionary: finder.dictionary, meaningLanguage: LookupLanguage.jmdictCode(for: target) ?? "",
                                  glosses: glosses, script: LookupChineseScript(target: target))
            return SameReading(candidate: i, word: card.word, meaning: card.senses.first?.glosses.prefix(3).joined(separator: "; ") ?? "")
        }
    }

    /// The dictionary arrived while the panel was asking for it.
    func dictionaryBecameReady() {
        if needsDictionary, model.isReady { needsDictionary = false }
    }

    /// The Korean dictionary arrived while the panel was asking for it: open
    /// the bubble that asked.
    func koreanDictionaryBecameReady() {
        guard needsKoreanDictionary, korean.isReady else { return }
        if let entry = pendingKoreanEntry { show(entry); return }
        guard let pending = pendingKorean else { return }
        pendingKorean = nil
        select(page: pending.page, bubble: pending.bubble, x: pending.x, y: pending.y, frame: pending.frame)
    }

    func dismiss() {
        stopSpeaking()
        savedAppearance = nil
        modelTask?.cancel()
        settleTask?.cancel()
        settleKey = nil
        meaningsSettling = false
        selection = nil
        card = nil
        selectionFrame = nil
        needsDictionary = false
        needsKoreanDictionary = false
        pendingKorean = nil
        pendingKoreanEntry = nil
        pressing = nil
        dragAnchor = nil
        openedUnderFinger = false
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
    /// What is being read aloud now (the `key` passed to `speak`), so its
    /// button shows a filled speaker until the voice stops (John, 2026-12-03).
    private(set) var speaking: String?
    @ObservationIgnored private var spoken: AVSpeechUtterance?
    @ObservationIgnored private lazy var speechEvents = LookupSpeechEvents { [weak self] utterance in
        guard let self, utterance === self.spoken else { return }
        Self.log.debug("speak: \(self.speaking ?? "-", privacy: .public) ended")
        self.spoken = nil
        self.speaking = nil
    }

    /// Reads `text` aloud. `key` names the button that asked (defaults to the
    /// text); asking again while that button's text is playing stops it.
    func speak(_ text: String, language: String = LookupVoices.japanese, key: String? = nil) {
        let key = key ?? text
        let synthesizer = speech ?? AVSpeechSynthesizer()
        speech = synthesizer
        synthesizer.delegate = speechEvents
        let again = speaking == key
        spoken = nil
        speaking = nil
        synthesizer.stopSpeaking(at: .immediate)
        if again {
            Self.log.debug("speak: \(key, privacy: .public) stopped by a second tap")
            return
        }
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = LookupVoices.voice(for: language)
        utterance.rate = LookupVoices.rate
        spoken = utterance
        speaking = key
        Self.log.debug("speak: \(key, privacy: .public) with \(utterance.voice?.identifier ?? "no voice", privacy: .public)")
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        spoken = nil
        speaking = nil
        speech?.stopSpeaking(at: .immediate)
    }

    /// The speaker glyph for a button: filled while its text is read aloud.
    func speakerSymbol(_ key: String) -> String { speaking == key ? "speaker.wave.2.fill" : "speaker.wave.2" }

    /// A Japanese voice is installed (it is on every device by default; a person can remove it).
    /// Never blocks: until the voices are read (in the background) it
    /// assumes the Japanese voice every device comes with.
    static var canSpeak: Bool { canSpeak(LookupVoices.japanese) }

    /// The same for any language Look Up speaks ("ko-KR").
    static func canSpeak(_ language: String) -> Bool {
        guard LookupVoices.installedIfLoaded != nil else { LookupVoices.preload(); return true }
        return LookupVoices.voice(for: language) != nil
    }
}

/// Tells the session when an utterance ends, finished or stopped.
private final class LookupSpeechEvents: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let ended: @MainActor (AVSpeechUtterance) -> Void

    init(ended: @escaping @MainActor (AVSpeechUtterance) -> Void) {
        self.ended = ended
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didStart utterance: AVSpeechUtterance) {
        Logger(subsystem: "com.rustedimac.MangaReader", category: "LookUp").debug("speak: voice started")
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        end(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        end(utterance)
    }

    private func end(_ utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        Task { @MainActor in self.ended(utterance) }
    }
}

/// A common word written with a kanji, on the kanji's detail page.
struct LookupKanjiWord: Identifiable, Equatable, Sendable {
    var id: Int
    var text: String
    var reading: String
    var meaning: String
}
