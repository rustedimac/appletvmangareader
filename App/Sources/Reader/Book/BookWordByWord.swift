import NaturalLanguage
import SwiftUI
import UIKit
import MangaCore

/// Word by Word (speed reading) in the book reader
/// (docs/WORD_BY_WORD.md): the chapter one word at a time, from the page in
/// view, at the series' words a minute.
///
/// - Words come from the parsed sections (`BookProviding.bookSection`),
///   cut into cards by `WordByWord`; pictures pause and show.
/// - The reader follows a sentence at a time with Read Aloud's mark
///   (`followReadAloud`), so the saved place, the server's progress and
///   Stats' reading time move as when turning pages, and closing lands on
///   the page of the last word shown.
@MainActor
@Observable
final class BookWordByWord {
    enum Item: Equatable {
        /// `offset`: where the card starts in the section's text with the
        /// spaces left out (`ReadAloudText.compact`).
        case word(WordCard, offset: Int)
        case picture(URL)
    }

    /// Held both ways while it's up; `close()` (also on the view's
    /// disappearing) lets go.
    let session: BookReaderSession
    private(set) var items: [Item] = []
    private(set) var index = 0
    private(set) var section = 0
    private(set) var playing = false
    private(set) var picture: UIImage?

    /// The section's text with spaces left out, for finding a sentence on
    /// the page.
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var timer: Task<Void, Never>?
    @ObservationIgnored private var followed: Int?
    #if targetEnvironment(macCatalyst)
    private var placeKey: String { "mac.words.\(session.series.ref.serverID).\(session.series.ref.seriesID)" }
    /// The page in view, before the offset kept with it under `placeKey`.
    private var placeOnPage: String {
        "\(session.chapter.id)|\(section)|\(session.cursor.page)|\(session.pageCount)|"
    }

    /// `goOn` waits for the next section.
    @ObservationIgnored private var isGoingOn = false

    /// One Sentence (docs/MAC.md): a whole sentence stays up until the next
    /// is asked for.
    var bySentence = false {
        didSet {
            guard bySentence, !oldValue, item != nil else { return }
            pause()
            index = sentenceStart(before: index + 1)
        }
    }

    /// The sentence the current word is in.
    var sentence: String {
        let first = sentenceStart(before: index + 1)
        return WordByWord.text(of: items[min(first, items.count)...].prefix(nextSentence.map { $0 - first } ?? items.count)
            .compactMap { if case .word(let card, _) = $0 { card } else { nil } })
    }
    #endif

    init(session: BookReaderSession) {
        self.session = session
    }

    private var isUp: Bool { session.wordByWord === self }

    var item: Item? { items.indices.contains(index) ? items[index] : nil }

    var speed: Int { session.settings.wordsPerMinute(for: session.series.ref) }

    /// How far through the chapter, 0...1.
    var progress: Double {
        guard session.sectionCount > 0 else { return 0 }
        let inSection = items.isEmpty ? 0 : Double(index) / Double(items.count)
        return min(1, (Double(section) + inSection) / Double(session.sectionCount))
    }

    // MARK: Starting and stopping

    /// Puts Word by Word up over the reader, from the page in view.
    @discardableResult
    static func open(over session: BookReaderSession, playing: Bool = true) -> BookWordByWord {
        let player = BookWordByWord(session: session)
        session.wordByWord = player
        Task { await player.start(playing: playing) }
        return player
    }

    /// Starts from the first words on the page in view.
    private func start(playing: Bool) async {
        if session.isReadingAloud { BookReadAloud.shared.pause() }
        let fraction = session.cursor.fraction(pageCount: session.pageCount)
        let start = await session.readAloudStart()
        let loaded = await load(section: start.section)
        // Closed while the section loaded.
        guard isUp else { return }
        guard loaded == .found else {
            close()
            return loaded == .failed ? session.showPartNotLoaded() : session.showNoMoreText()
        }
        if case .words(let words, let ordinal) = start.start,
           let offset = ReadAloudText.offset(of: words, ordinal: ordinal, in: text) {
            index = items.lastIndex { if case .word(_, let at) = $0 { at <= offset } else { false } } ?? 0
        } else if start.section == section {
            // No words on the page, or not as the book has them.
            index = min(items.count - 1, Int(Double(items.count) * fraction))
        }
        index = sentenceStart(before: index + 1)
        #if targetEnvironment(macCatalyst)
        // Back on the page it was left on: at the sentence it was left at.
        if let left = UserDefaults.standard.string(forKey: placeKey), left.hasPrefix(placeOnPage),
           let offset = Int(left.dropFirst(placeOnPage.count)) {
            index = items.lastIndex { if case .word(_, let at) = $0 { at <= offset } else { false } } ?? index
        }
        // The page in view has this sentence, but it may start on the page
        // before: turning there lost the page on the way back.
        followed = sentenceStart(before: index + 1)
        #endif
        if playing { play() } else { show() }
    }

    func play() {
        guard item != nil else { return }
        playing = true
        timer?.cancel()
        timer = Task { [weak self] in await self?.run() }
    }

    func pause() {
        playing = false
        timer?.cancel()
        timer = nil
        #if targetEnvironment(macCatalyst)
        isGoingOn = false
        #endif
    }

    func togglePlay() { playing ? pause() : play() }

    /// Back a Sentence: to the start of this sentence, or of the one
    /// before when this one just started.
    func back() {
        move(to: sentenceStart(before: index))
    }

    /// Apple TV's Right: to the start of the next sentence, if the section
    /// has one more.
    func forward() {
        if let nextSentence { move(to: nextSentence) }
    }

    private var nextSentence: Int? {
        items.indices.first { $0 > index && sentenceStart(before: $0 + 1) == $0 }
    }

    #if targetEnvironment(macCatalyst)
    /// The reader went to another chapter: its first words.
    func startOver() {
        pause()
        UserDefaults.standard.removeObject(forKey: placeKey) // not where it was left there once
        Task { await start(playing: false) }
    }

    /// One Sentence: the next sentence, also into the next section.
    func goOn() {
        guard item != nil, !isGoingOn else { return } // still loading
        if nextSentence != nil { return forward() }
        isGoingOn = true
        timer = Task {
            let next = await load(section: section + 1)
            guard !Task.isCancelled, isUp else { return }
            isGoingOn = false
            switch next {
            case .found: show()
            case .ended: finish()
            case .failed: session.showPartNotLoaded()
            }
        }
    }
    #endif

    /// A picture stays up until Play, as when playing reaches it.
    private func move(to index: Int) {
        timer?.cancel() // `goOn` may be loading the next section
        #if targetEnvironment(macCatalyst)
        isGoingOn = false
        #endif
        self.index = index
        show()
        if case .picture = item { pause() } else if playing { play() }
    }

    func setSpeed(_ speed: Int?) {
        session.setWordsPerMinute(speed)
    }

    /// Steps of 25 words a minute, kept for this series; back at the
    /// default, the series follows it again.
    func step(_ direction: Int) {
        let speeds = WordByWord.speeds
        let at = speeds.firstIndex { $0 >= speed } ?? speeds.count - 1
        let next = speeds[min(max(0, at + direction), speeds.count - 1)]
        setSpeed(next == session.settings.wordsPerMinute ? nil : next)
    }

    /// Leaving: the reader stays on the page of the last word shown.
    func close() {
        pause()
        #if targetEnvironment(macCatalyst)
        if section == session.cursor.section, items.indices.contains(index),
           case .word(_, let offset) = items[sentenceStart(before: index + 1)] {
            UserDefaults.standard.set(placeOnPage + "\(offset)", forKey: placeKey)
        }
        #endif
        session.clearReadAloud()
        session.wordByWord = nil
    }

    // MARK: Running

    private func run() async {
        // Play on a picture goes on with what follows it.
        var first = true
        while !Task.isCancelled, playing, isUp {
            if case .word(let card, _) = item {
                show()
                let seconds = WordByWord.duration(of: card, speed: speed, byLength: session.settings.timesWordLength)
                try? await Task.sleep(for: .seconds(seconds))
                guard !Task.isCancelled, playing else { return }
            } else if !first {
                // A picture stays up until Play.
                show()
                playing = false
                return
            }
            first = false
            if index + 1 < items.count {
                index += 1
            } else {
                let next = await load(section: section + 1)
                // Paused or closed while it loaded: neither the end nor a failure.
                guard !Task.isCancelled, playing, isUp else { return }
                switch next {
                case .found: break
                case .ended: return finish()
                case .failed:
                    // The last word stays up; Play tries the next part again.
                    pause()
                    return session.showPartNotLoaded()
                }
            }
        }
    }

    /// Puts the current item up, and the reader on its sentence.
    private func show() {
        picture = nil
        switch item {
        case .word(_, let offset):
            follow(offset)
        case .picture(let url):
            Task {
                let loaded = try? await session.pipeline.load(url, server: session.server,
                                                              targetSize: CGSize(width: 1600, height: 1600), scaling: .fit)
                if self.item == .picture(url) { self.picture = loaded?.image }
            }
        case nil:
            break
        }
    }

    /// The reader turns to the sentence a card starts, once per sentence.
    private func follow(_ offset: Int) {
        let start = sentenceStart(before: index + 1)
        guard followed != start || section != session.cursor.section,
              case .word(_, let at) = items[start] else { return }
        followed = start
        // The sentence's first 16 characters, as Read Aloud finds a page's.
        let all = text as NSString
        let sentence = ReadAloudSentence(text: all.substring(with: NSRange(location: at, length: min(16, all.length - at))),
                                         start: at)
        session.followReadAloud(section: section, words: sentence.text,
                                ordinal: ReadAloudText.ordinal(of: sentence, in: text))
    }

    /// The end of the chapter: the reader shows its end card.
    private func finish() {
        pause()
        session.wordByWord = nil
        session.readAloudReachedEnd()
    }

    // MARK: Words

    private func sentenceStart(before index: Int) -> Int {
        // Pictures end a sentence too.
        var i = min(index, items.count) - 1
        while i > 0, case .word(let card, _) = items[i - 1], card.pause < .sentence { i -= 1 }
        return max(0, i)
    }

    /// The section's cards, or the next section's with any.
    private func load(section first: Int) async -> NextBookSection {
        await NextBookSection.find(from: first, count: session.sectionCount) { n in
            let parsed = try await session.server.bookSection(n, of: session.chapter)
            // Paused meanwhile: the word that's up stays.
            try Task.checkCancellation()
            let found = Self.items(in: parsed.blocks, language: session.speechLanguage)
            guard found.items.contains(where: { if case .word = $0 { true } else { false } }) else { return false }
            section = n
            items = found.items
            text = found.text
            index = 0
            followed = nil
            return true
        }
    }

    static func items(in blocks: [BookBlock], language: String) -> (items: [Item], text: String) {
        var items: [Item] = []
        var text = ""
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.setLanguage(NLLanguage(rawValue: language))
        for block in blocks {
            switch block {
            case .image(let url, _):
                items.append(.picture(url))
            case .rule, .media:
                continue
            default:
                let plain = block.plainText
                tokenizer.string = plain
                let words = tokenizer.tokens(for: plain.startIndex..<plain.endIndex)
                let base = text.utf16.count
                let isHeading = if case .heading = block { true } else { false }
                for card in WordByWord.cards(in: plain, words: words, isHeading: isHeading) {
                    items.append(.word(card, offset: base + card.offset))
                }
                text += ReadAloudText.compact(plain)
            }
        }
        return (items, text)
    }
}
