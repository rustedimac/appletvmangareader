import AVFoundation
import NaturalLanguage
import os
import UIKit
import MangaCore
#if os(iOS)
#if !targetEnvironment(macCatalyst)
import ActivityKit
#endif
import MediaPlayer
#endif

/// Read Aloud for books, and for PDFs on iPhone and iPad (docs/READ_ALOUD.md): speaks an
/// EPUB or a PDF's words sentence by sentence from where the reader stopped, with the voice
/// and speed Look Up uses (`LookupVoices`).
///
/// - It reads the parsed sections (`BookProviding.bookSection`), so it keeps
///   going with the reader closed, from On Deck, the Lock Screen and Control
///   Center, and in the background.
/// - While the book's reader is open it follows along: the sentence is
///   marked on the page and the page turns with it (`followReadAloud`).
/// - It stops at the end of the chapter, as the reader stops at its end card.
/// - Pause and play again starts the sentence over.
/// - A section with recorded narration (an EPUB 3 media overlay) plays
///   the book's own audio instead, phrase by phrase, marked the same way.
/// - Apple TV reads only while the book is open: no On Deck, Now Playing or
///   Live Activity. Its reader takes the remote (`BookReaderContent`).
@MainActor
@Observable
final class BookReadAloud {
    static let shared = BookReadAloud()

    /// What's being read.
    struct Book {
        let server: MangaServer
        #if os(iOS)
        /// The open PDF, whose pages are the sections; nil for a book.
        var pdf: PDFReadAloud?
        #endif
        let series: SeriesSummary
        let chapter: Chapter
        let sectionCount: Int
        var language: String?

        func section(_ n: Int) async throws -> BookSection {
            #if os(iOS)
            if let pdf { return await pdf.section(n) }
            #endif
            guard let books = server as? BookProviding else { throw MangaError.notFound }
            return try await books.bookSection(n, of: chapter)
        }
    }

    typealias Start = BookReadingStart

    private(set) var book: Book?
    private(set) var speaking = false
    /// Waiting for a section or a book to load.
    private(set) var isLoading = false
    /// A part of the book didn't load with the reader closed: the tabs say
    /// so (`IOSMainTabs`).
    var couldNotLoad = false

    @ObservationIgnored weak var model: AppModel?
    /// The open book reader; it follows along when it shows this chapter.
    @ObservationIgnored weak var reader: (any ReadAloudReader)?
    @ObservationIgnored private var section = 0
    @ObservationIgnored private var index = 0
    @ObservationIgnored private var sentences: [ReadAloudSentence] = []
    /// The narration clip for each sentence, when the section has recorded
    /// narration; empty when it's spoken.
    @ObservationIgnored private var clips: [MediaOverlay.Clip] = []
    /// Plays narration clips (`play(_:audio:)`).
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var playerFile: URL?
    /// Seeks not finished yet: until they are, the time is the old clip's.
    @ObservationIgnored private var seeks = 0
    /// The section's text without spaces (`ReadAloudText`).
    @ObservationIgnored private var text = ""
    @ObservationIgnored private var synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var utterance: AVSpeechUtterance?
    @ObservationIgnored private lazy var events = ReadAloudSpeechEvents { [weak self] utterance in
        guard let self, utterance === self.utterance else { return }
        self.next()
    } word: { [weak self] utterance, range in
        guard let self, utterance === self.utterance else { return }
        self.followWord(range)
    }
    /// The saved place when reading paused: if it's still the saved place
    /// on play, reading picks up at the same sentence, else at the place.
    @ObservationIgnored private var pausedAt: BookPosition?
    /// `ReadAloudReader.moves` when it paused, or when the reader opened
    /// again on that page.
    @ObservationIgnored private var pausedMoves: Int?
    @ObservationIgnored private var lastRecordedSection: Int?
    /// The reader's visit it goes on from, or its own when started without
    /// the reader (`ReadingVisit`).
    @ObservationIgnored private var visit = ReadingVisit()
    @ObservationIgnored private var remoteReady = false
    /// Bumped by every start and pause, so a load that finishes after
    /// either doesn't start speaking.
    @ObservationIgnored private var run = 0
    @ObservationIgnored private var lastBack: Date?

    #if os(iOS)
    /// iPhone/iPad app start: Read Aloud plugs into On Deck.
    static func install(model: AppModel) {
        #if !targetEnvironment(macCatalyst)
        // Left from a run that ended without stopping (the app was closed).
        if shared.book == nil {
            for activity in Activity<ReadAloudActivityAttributes>.activities {
                Task { await activity.end(nil, dismissalPolicy: .immediate) }
            }
        }
        #endif
        let first = shared.model == nil
        shared.model = model
        if first { observeAppLife() }
        LookupVoices.preload() // Reader Options' Voice row lists them.
        if ReadAloudSlot.shared.player == nil { ReadAloudSlot.shared.player = shared }
    }

    private static func observeAppLife() {
        #if !targetEnvironment(macCatalyst)
        // Force-quit: a Live Activity outlives the app unless it's ended.
        // Best effort, as a suspended app isn't told.
        NotificationCenter.default.addObserver(forName: UIApplication.willTerminateNotification, object: nil,
                                               queue: .main) { _ in
            let done = DispatchSemaphore(value: 0)
            Task.detached {
                for activity in Activity<ReadAloudActivityAttributes>.activities {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                done.signal()
            }
            _ = done.wait(timeout: .now() + 1)
        }
        #endif
        NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil,
                                               queue: .main) { _ in
            MainActor.assumeIsolated { BookReadAloud.shared.stopIfPausedLong() }
        }
    }
    #endif

    func isPlaying(chapter: Chapter, series: SeriesRef) -> Bool {
        (speaking || isLoading) && book?.chapter.id == chapter.id && book?.series.ref == series
    }

    /// How far through the chapter, 0...1 (Now Playing, the Live Activity).
    var progress: Double {
        guard let book, book.sectionCount > 0, sentences.indices.contains(index) else { return 0 }
        return (Double(section) + ReadAloudText.fraction(of: sentences[index], in: text)) / Double(book.sectionCount)
    }

    // MARK: Starting

    /// The reader's Read Aloud button: reads from the page in view, or from
    /// `place`.
    func play(from reader: any ReadAloudReader, at place: (section: Int, start: Start)? = nil) {
        guard let book = reader.readAloudBook else { return }
        self.reader = reader
        model = model ?? reader.model
        if place == nil, resumes(book.chapter) { return carryOn() }
        let mine = run
        Task {
            let start = if let place { place } else { await reader.readAloudStart() }
            guard mine == run else { return }
            await begin(book, section: start.section, start: start.start)
        }
    }

    /// Starts again where it paused, if nobody moved the place since.
    private func resumes(_ chapter: Chapter) -> Bool {
        guard let book, book.chapter.id == chapter.id, let pausedAt, sentences.indices.contains(index) else { return false }
        if let reader, reader.chapter.id == chapter.id {
            // Not moved, or turned back to the page.
            return reader.moves == pausedMoves || showsPausedPage(reader)
        }
        guard let saved = savedPosition(book.chapter) else { return false }
        return saved.section == pausedAt.section && abs(saved.fraction - pausedAt.fraction) < 0.0001
    }

    private func showsPausedPage(_ reader: any ReadAloudReader) -> Bool {
        guard let pausedAt else { return false }
        // A finished PDF opens at page 1 again, its saved place too.
        return reader.shows(book?.chapter.format == .pdf ? BookPosition(section: section, fraction: 0) : pausedAt)
    }

    /// Paused, and pages were turned by hand since: reads from the page
    /// turned to. False when it goes on where it paused.
    private func playsFromTurnedPage() -> Bool {
        guard let book, pausedAt != nil, !resumes(book.chapter) else { return false }
        // The saved share of the section, when the reader is closed or its
        // page is loading again.
        var turnedTo = savedPosition(book.chapter)
        if let reader, reader.chapter.id == book.chapter.id, let place = reader.readAloudPlace {
            if UIApplication.shared.applicationState != .background {
                play(from: reader)
                return true
            }
            // Behind the Lock Screen its page may not answer: its share.
            turnedTo = place
        }
        guard let place = turnedTo else { return false }
        if place.section == section {
            index = ReadAloudText.index(atFraction: place.fraction, in: sentences, text: text)
            speak()
        } else {
            let mine = run
            Task {
                guard mine == run else { return }
                await begin(book, section: place.section, start: .fraction(place.fraction))
            }
        }
        return true
    }

    private func savedPosition(_ chapter: Chapter) -> BookPosition? {
        guard let model else { return nil }
        // A PDF's place is its page.
        if chapter.format == .pdf { return BookPosition(section: model.resumePage(for: chapter, sessionPage: nil), fraction: 0) }
        return model.bookPositionStore.position(profile: model.activeProfile.id, chapter: chapter)
    }

    private func begin(_ book: Book, section: Int, start: Start) async {
        stopSpeaking()
        reader?.clearReadAloud()
        self.book = book
        visit = reader?.visit ?? ReadingVisit()
        pausedAt = nil
        // The last book's text is never spoken or saved under this one.
        sentences = []
        clips = []
        text = ""
        index = 0
        self.section = section
        lastRecordedSection = section
        run += 1
        let mine = run
        isLoading = true
        defer { if mine == run { isLoading = false } }
        let loaded = await load(section: section, run: mine)
        guard mine == run else { return }
        guard loaded == .found else {
            if loaded == .failed { sayCouldNotLoad() } else { reader?.showNoMoreText() }
            return stop()
        }
        switch start {
        case .words(let words, let ordinal):
            index = ReadAloudText.offset(of: words, ordinal: ordinal, in: text)
                .map { ReadAloudText.index(at: $0, in: sentences) } ?? 0
        case .fraction(let fraction):
            index = ReadAloudText.index(atFraction: fraction, in: sentences, text: text)
        }
        speak()
    }

    /// The section's sentences, or the next one with any text. `mine` is
    /// the `run` it loads for: after a pause, a stop or another start,
    /// what's being read stays as it was.
    private func load(section first: Int, run mine: Int) async -> NextBookSection {
        guard let book else { return .failed }
        return await NextBookSection.find(from: first, count: book.sectionCount) { n in
            let parsed = try await book.section(n)
            guard mine == run else { throw CancellationError() }
            let spoken = zip(parsed.blocks, ReadAloudText.spokenBlocks(parsed.blocks)).compactMap { block, text in text.map { (block, $0) } }
            let blocks = spoken.map(\.1)
            let headings = Set(spoken.indices.filter { if case .heading = spoken[$0].0 { true } else { false } })
            if self.book?.language == nil {
                self.book?.language = (parsed.language ?? BookScript.detect(in: parsed.sampleText())?.languageTag) ?? "en"
            }
            let found = ReadAloudText.sentences(in: blocks, headings: headings, split: Self.splitter(self.book?.language))
            let narrated = parsed.narration.map { ReadAloudText.narration($0, in: parsed) } ?? []
            guard !found.sentences.isEmpty || !narrated.isEmpty else { return false }
            // Before the first word: after a restart the speech service can
            // take a minute, and the screen would freeze for it.
            if narrated.isEmpty || narrated.contains(where: { $0.clip.audioURL == nil }) {
                await LookupVoices.ready()
                guard mine == run else { throw CancellationError() }
            }
            section = n
            sentences = narrated.isEmpty ? found.sentences : narrated.map(\.sentence)
            clips = narrated.map(\.clip)
            text = found.text
            index = 0
            return true
        }
    }

    private static func splitter(_ language: String?) -> (String) -> [String] {
        { text in
            let tokenizer = NLTokenizer(unit: .sentence)
            tokenizer.string = text
            if let language { tokenizer.setLanguage(NLLanguage(rawValue: language)) }
            return tokenizer.tokens(for: text.startIndex..<text.endIndex).map { String(text[$0]) }
        }
    }

    // MARK: Speaking

    /// Play after a pause: on from the paused word, or the sentence again.
    private func carryOn() {
        Self.log.info("carry on: paused \(self.synthesizer.isPaused), utterance \(self.utterance != nil)")
        guard (utterance != nil && synthesizer.isPaused) || clipPaused else { return speak() }
        speaking = true
        pausedAt = nil
        pausedSince = nil
        // The icons change before the audio session wakes, which blocks.
        updateNowPlaying()
        activateAudio()
        if clipPaused {
            player?.playImmediately(atRate: Float(LookupVoices.rateMultiplier))
        } else {
            synthesizer.continueSpeaking()
        }
        follow()
    }

    private func speak() {
        guard let book, sentences.indices.contains(index) else { return }
        #if os(iOS)
        if reader == nil { ReaderCard.forgetPicture() }
        #endif
        activateAudio()
        if clips.indices.contains(index), let audio = clips[index].audioURL {
            stopSpeech()
            play(clips[index], audio: audio)
        } else {
            stopSpeaking()
            // A narration clip with neither audio nor text: nothing to say.
            guard !sentences[index].text.isEmpty else { return next() }
            let utterance = AVSpeechUtterance(string: sentences[index].text)
            utterance.voice = LookupVoices.voice(for: book.language ?? "en")
            utterance.rate = LookupVoices.rate
            self.utterance = utterance
            synthesizer.delegate = events
            synthesizer.speak(utterance)
        }
        Self.log.info("speak \(self.index) of \(self.sentences.count) in section \(self.section)")
        speaking = true
        couldNotLoad = false
        pausedAt = nil
        pausedSince = nil
        follow()
        updateNowPlaying()
    }

    private func next() {
        Self.log.info("sentence \(self.index) finished")
        utterance = nil
        if index + 1 < sentences.count {
            index += 1
            return speak()
        }
        let following = section + 1
        player?.pause()
        let mine = run
        isLoading = true
        Task {
            defer { if mine == run { isLoading = false } }
            let next = await load(section: following, run: mine)
            guard mine == run else { return }
            switch next {
            case .found:
                save()
                speak()
            case .ended:
                finish()
            case .failed:
                // Paused on the last sentence read; Play tries again.
                pause()
                sayCouldNotLoad()
            }
        }
    }

    /// The chapter ended: reading stops there.
    private func finish() {
        Self.log.info("chapter finished")
        speaking = false
        utterance = nil
        if let book, reader?.chapter.id == book.chapter.id {
            reader?.readAloudReachedEnd()
        } else if !sentences.isEmpty {
            index = sentences.count - 1
            save(completed: true)
        }
        pausedAt = nil
        releaseAudio()
        endActivity()
        updateNowPlaying()
    }

    /// Over the book's open reader, or by the tabs with the reader closed.
    private func sayCouldNotLoad() {
        if let reader, reader.chapter.id == book?.chapter.id { reader.showPartNotLoaded() } else { couldNotLoad = true }
    }

    /// Stops the sentence or the narration.
    private func stopSpeaking() {
        player?.pause()
        stopSpeech()
    }

    /// Stops the spoken sentence and swaps in a fresh synthesizer: one
    /// stopped mid-sentence can drop the next utterance it's given.
    private func stopSpeech() {
        guard utterance != nil else { return }
        utterance = nil
        synthesizer.stopSpeaking(at: .immediate)
        synthesizer = AVSpeechSynthesizer()
    }

    // MARK: Recorded narration

    /// Plays a narration clip at the Speaking Rate. A clip that starts
    /// where the one playing ends carries on without a seek, so phrases
    /// run together as recorded.
    private func play(_ clip: MediaOverlay.Clip, audio: URL) {
        let player = player ?? makePlayer()
        let continues = playerFile == audio && player.rate > 0 && abs(player.currentTime().seconds - clip.begin) < 0.3
        if playerFile != audio {
            player.replaceCurrentItem(with: AVPlayerItem(url: audio))
            playerFile = audio
        }
        if !continues {
            seeks += 1
            player.seek(to: CMTime(seconds: clip.begin, preferredTimescale: 1000), toleranceBefore: .zero, toleranceAfter: .zero) { _ in
                Task { @MainActor in BookReadAloud.shared.seeks -= 1 }
            }
        }
        player.playImmediately(atRate: Float(LookupVoices.rateMultiplier))
    }

    private func makePlayer() -> AVPlayer {
        let player = AVPlayer()
        player.automaticallyWaitsToMinimizeStalling = false // The book's own files.
        // shortcut: the player lives as long as the app; the observer is never removed.
        _ = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 20), queue: .main) { time in
            MainActor.assumeIsolated { BookReadAloud.shared.clipTick(time.seconds) }
        }
        self.player = player
        return player
    }

    /// A narration clip paused partway: Play carries on from there.
    private var clipPaused: Bool {
        guard let player, player.rate == 0, seeks == 0, clips.indices.contains(index),
              clips[index].audioURL == playerFile else { return false }
        let time = player.currentTime().seconds
        return time >= clips[index].begin && time < (clips[index].end ?? .infinity)
    }

    /// The clip playing reached its end (or its file's): on to the next.
    private func clipTick(_ time: Double) {
        guard speaking, seeks == 0, clips.indices.contains(index), let player, clips[index].audioURL == playerFile else { return }
        let end = clips[index].end ?? player.currentItem?.duration.seconds ?? .nan
        if end.isFinite, time >= end - 0.02 { next() }
    }

    // MARK: ReadAloudPlaying (On Deck, iPhone and iPad)

    #if os(iOS)
    func canReadAloud(_ entry: OnDeckEntry) -> Bool {
        guard let model else { return false }
        // A PDF only while it's being read or paused: its file opens with the reader.
        let readsPDF = book?.pdf != nil && (isPlaying(entry) || (isOf(entry) && pausedAt != nil))
        return (entry.isEPUB || readsPDF) && !model.asksPIN(toOpen: entry.summary)
    }

    func isPlaying(_ entry: OnDeckEntry) -> Bool {
        (speaking || isLoading) && isOf(entry)
    }

    private func isOf(_ entry: OnDeckEntry) -> Bool {
        book?.series.ref == entry.series && book?.chapter.id == entry.chapterID
    }

    /// On Deck's play: the book on deck from its saved place.
    func play(_ entry: OnDeckEntry) {
        if let book, book.series.ref == entry.series, resumes(book.chapter) { return carryOn() }
        if book?.pdf != nil, isOf(entry), playsFromTurnedPage() { return }
        guard let model, let client = model.client(for: entry.series),
              // Downloaded and cached books are read from the device, as in the reader.
              let server = (model.downloads?.offlineBookServer(client) ?? client as MangaServer).unfiltered as? BookProviding
        else { return }
        run += 1
        let mine = run
        isLoading = true
        Task {
            defer { if mine == run { isLoading = false } }
            guard let detail = try? await model.seriesDetail(entry.series),
                  let chapter = detail.chapters.first(where: { $0.id == entry.chapterID }),
                  let manifest = try? await server.bookManifest(for: chapter), manifest.sectionCount > 0 else {
                if mine == run {
                    couldNotLoad = true
                    stop()
                }
                return
            }
            guard mine == run else { return }
            let saved = BookPositionStore.resume(chapter: chapter, saved: savedPosition(chapter),
                                                 sectionCount: manifest.sectionCount)
            let book = Book(server: server, series: entry.summary, chapter: chapter,
                            sectionCount: manifest.sectionCount, language: manifest.language)
            await begin(book, section: saved.section, start: .fraction(saved.fraction))
        }
    }
    #endif

    func pause() {
        guard book != nil else { return }
        // Nothing loaded yet: there's no sentence to pause on.
        guard !sentences.isEmpty else { return stop() }
        run += 1
        isLoading = false
        // Paused, not stopped: Play carries on from the word it stopped on
        // (`carryOn`), and the synthesizer isn't torn down and rebuilt,
        // which left the sentence after a pause unspoken.
        let paused = utterance != nil && synthesizer.pauseSpeaking(at: .immediate)
        Self.log.info("pause: synthesizer paused \(paused)")
        if utterance != nil, !paused { stopSpeaking() }
        player?.pause()
        let wasSpeaking = speaking
        speaking = false
        updateNowPlaying() // Before the save, so the icons change at once.
        // Paused already: the place was saved then, and may have moved since.
        if wasSpeaking {
            if let reader, reader.chapter.id == book?.chapter.id {
                reader.flushProgress()
                pausedMoves = reader.moves
            } else {
                save()
            }
            pausedAt = book.flatMap { savedPosition($0.chapter) }
        }
        // The audio session stays active while paused, as a music app's
        // does: given up, it can't be taken back from the background, so
        // Play on the Lock Screen or Dynamic Island stayed silent. A long
        // pause stops Read Aloud (`stopIfPausedLong`).
        pausedSince = Date()
        let mine = run
        Task {
            try? await Task.sleep(for: .seconds(Self.longPause))
            guard mine == run else { return }
            stopIfPausedLong()
        }
    }

    /// Ten minutes paused, as Podcasts gives up: checked by a timer, and
    /// when the app comes back (a suspended app's timer doesn't run).
    private static let longPause: TimeInterval = 600
    @ObservationIgnored private var pausedSince: Date?

    private func stopIfPausedLong() {
        guard !speaking, let pausedSince, Date().timeIntervalSince(pausedSince) >= Self.longPause - 1 else { return }
        stop()
    }

    /// Read Aloud is over: the Live Activity and Now Playing go, the audio
    /// is handed back, and On Deck's play starts again from the saved
    /// place. After a long pause, when another book or a manga opens, or
    /// when someone else is about to read (`AppModel.finishReading`).
    func stop() {
        guard book != nil else {
            // On Deck's play may still be loading its book: it doesn't start.
            run += 1
            isLoading = false
            return
        }
        if !sentences.isEmpty, speaking || isLoading { pause() }
        speaking = false
        isLoading = false
        stopSpeaking()
        run += 1
        pausedSince = nil
        reader?.clearReadAloud()
        endActivity()
        releaseAudio()
        book = nil
        updateNowPlaying()
    }

    #if os(iOS)
    func restartSentence(_ entry: OnDeckEntry) {
        isPlaying(entry) || resumes(entry) ? speak() : play(entry)
    }

    func previousSentence(_ entry: OnDeckEntry) {
        guard isPlaying(entry) || resumes(entry) else { return play(entry) }
        index = max(0, index - 1)
        speak()
    }

    /// The Live Activity's play button. Waits for the activity's update:
    /// iOS shows the tapped toggle's new icon until the intent returns,
    /// then the activity's own state.
    func togglePlayPause() async {
        if speaking { pause() } else { _ = resume() }
        #if !targetEnvironment(macCatalyst)
        await activityUpdate?.value
        #endif
    }
    #endif

    /// A tap on the page while it reads: goes on from the tapped sentence.
    /// False when that's the one being read (the tap is the reader's).
    func jump(section: Int, words: String, ordinal: Int) async -> Bool {
        guard speaking, let book else { return false }
        guard section == self.section, !isLoading else {
            await begin(book, section: section, start: .words(words, ordinal: ordinal))
            return true
        }
        guard let offset = ReadAloudText.offset(of: words, ordinal: ordinal, in: text) else { return false }
        let tapped = ReadAloudText.index(at: offset, in: sentences)
        guard tapped != index else { return false }
        index = tapped
        speak()
        return true
    }

    /// Back, as On Deck's (`ReadAloudBackRule`): the sentence again, or
    /// pressed again within the window, the one before.
    func back() {
        guard book != nil, !sentences.isEmpty, !playsFromTurnedPage() else { return }
        let now = Date()
        if ReadAloudBackRule.action(lastPress: lastBack, now: now) == .previousSentence {
            index = max(0, index - 1)
        }
        lastBack = now
        speak()
    }

    func nextSentence() {
        // Another press while the next part loads would start it twice.
        guard book != nil, !isLoading, !sentences.isEmpty, !playsFromTurnedPage() else { return }
        stopSpeaking()
        next()
    }

    private func resumes(_ entry: OnDeckEntry) -> Bool {
        guard let book, book.series.ref == entry.series, book.chapter.id == entry.chapterID else { return false }
        return resumes(book.chapter)
    }

    // MARK: Following the reader

    private func follow(word: Range<Int>? = nil) {
        guard let reader, let book, reader.chapter.id == book.chapter.id, reader.series.ref == book.series.ref,
              sentences.indices.contains(index), !sentences[index].text.isEmpty else { return }
        let sentence = sentences[index]
        reader.followReadAloud(section: section, words: ReadAloudText.compact(sentence.text),
                               ordinal: ReadAloudText.ordinal(of: sentence, in: text), word: word)
    }

    /// The synthesizer is about to say a word (`range` in the sentence's
    /// text): with word highlighting on, it's marked on the page.
    private func followWord(_ range: NSRange) {
        guard ReadAloudHighlight.current.marksWords, sentences.indices.contains(index) else { return }
        let sentence = sentences[index].text as NSString
        guard range.location != NSNotFound, NSMaxRange(range) <= sentence.length else { return }
        let start = ReadAloudText.compact(sentence.substring(to: range.location)).utf16.count
        let length = ReadAloudText.compact(sentence.substring(with: range)).utf16.count
        guard length > 0 else { return }
        follow(word: start..<(start + length))
    }

    /// A reader opened on the book being read (closed and opened again
    /// while it reads, or while paused): it follows the sentence again.
    func readerOpened(_ session: any ReadAloudReader) {
        guard let book else { return stop() }
        guard session.chapter.id == book.chapter.id, session.series.ref == book.series.ref else { return stop() }
        reader = session
        pausedMoves = showsPausedPage(session) ? session.moves : nil
        if speaking { follow() }
    }

    /// The reader closed: reading goes on without it.
    func readerClosed(_ session: any ReadAloudReader) {
        if reader === session {
            // Closed on the page it paused on: closing saved that page's start.
            if resumes(session.chapter) { pausedAt = savedPosition(session.chapter) }
            visit = session.visit
            reader = nil
        }
    }

    // MARK: Saving the place

    /// With the reader closed, Read Aloud keeps the book's place itself:
    /// on this device every pause and section, on the server each section
    /// (as the reader does).
    private func save(completed: Bool = false) {
        guard let book, let model, sentences.indices.contains(index),
              reader?.chapter.id != book.chapter.id else { return }
        if book.chapter.format != .pdf {
            let place = completed ? BookPositionStore.end(sectionCount: book.sectionCount)
                : BookPosition(section: section, fraction: ReadAloudText.fraction(of: sentences[index], in: text))
            model.bookPositionStore.setPosition(place, profile: model.activeProfile.id, chapter: book.chapter)
        }
        guard lastRecordedSection != section || completed else { return }
        lastRecordedSection = section
        _ = model.startRecordingProgress(chapter: book.chapter, series: book.series, page: section, completed: completed,
                                         visit: visit)
    }

    // MARK: Lock Screen, Control Center, headphones

    private func activateAudio() {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
        } catch {
            Self.log.error("Audio session didn't start: \(error.localizedDescription, privacy: .public)")
        }
        guard !remoteReady else { return }
        remoteReady = true
        // shortcut: the player lives as long as the app, so these targets
        // and observers are never removed.
        #if os(iOS)
        // Not on Apple TV, where the reader takes Play/Pause itself: one
        // press would act twice.
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { _ in
            MainActor.assumeIsolated { BookReadAloud.shared.resume() }
        }
        center.pauseCommand.addTarget { _ in
            MainActor.assumeIsolated { BookReadAloud.shared.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { _ in
            MainActor.assumeIsolated {
                let player = BookReadAloud.shared
                if player.speaking { player.pause(); return .success }
                return player.resume()
            }
        }
        center.nextTrackCommand.addTarget { _ in
            MainActor.assumeIsolated { BookReadAloud.shared.nextSentence() }
            return .success
        }
        center.previousTrackCommand.addTarget { _ in
            MainActor.assumeIsolated { BookReadAloud.shared.back() }
            return .success
        }
        #endif
        // Taking headphones out pauses (Apple's rule for spoken audio).
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil,
                                               queue: .main) { note in
            let reason = (note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt)
                .flatMap { AVAudioSession.RouteChangeReason(rawValue: $0) }
            guard reason == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated { BookReadAloud.shared.pause() }
        }
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil,
                                               queue: .main) { note in
            let type = (note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt)
                .flatMap { AVAudioSession.InterruptionType(rawValue: $0) }
            guard type == .began else { return }
            MainActor.assumeIsolated { BookReadAloud.shared.pause() }
        }
    }

    private static let log = Logger(subsystem: "com.rustedimac.MangaReader", category: "ReadAloud")

    /// At the chapter's end: back to the app's quiet session, so audio Read
    /// Aloud interrupted (a podcast, Music) carries on.
    private func releaseAudio() {
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        AudioSessionSetup.configure()
    }

    #if os(tvOS)
    private func updateNowPlaying() {}
    private func endActivity() {}
    #else
    /// Play from the Lock Screen: the sentence it paused on, or the page
    /// turned to since.
    private func resume() -> MPRemoteCommandHandlerStatus {
        guard book != nil, sentences.indices.contains(index) else { return .noActionableNowPlayingItem }
        if !playsFromTurnedPage() { carryOn() }
        return .success
    }

    @ObservationIgnored private var artwork: (url: URL, image: MPMediaItemArtwork, thumbnail: Data?)?

    private func updateNowPlaying() {
        guard let book else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            MPNowPlayingInfoCenter.default().playbackState = .stopped
            return
        }
        let card = ReadAloudCard(title: title(book), series: book.series.title,
                                 level: model?.contentLevel(of: book.series) ?? .hidden)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: card.title,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyPlaybackRate: speaking ? 1.0 : 0.0,
            MPNowPlayingInfoPropertyPlaybackProgress: progress,
        ]
        if let series = card.series { info[MPMediaItemPropertyAlbumTitle] = series }
        if card.showsCover, let artwork, artwork.url == book.series.coverURL { info[MPMediaItemPropertyArtwork] = artwork.image }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
        MPNowPlayingInfoCenter.default().playbackState = speaking ? .playing : .paused
        if card.showsCover { loadArtwork(book) }
        updateActivity(book, card)
    }

    /// The chapter, or the book's own chapter while its reader is open.
    private func title(_ book: Book) -> String {
        reader?.chapter.id == book.chapter.id ? (reader?.readAloudTitle ?? book.chapter.title) : book.chapter.title
    }

    // MARK: Live Activity (Lock Screen, Dynamic Island)

    #if targetEnvironment(macCatalyst)
    // Mac Catalyst has Live Activities only from macOS 27.3.
    private func updateActivity(_ book: Book, _ card: ReadAloudCard) {}
    private func endActivity() {}
    #else
    @ObservationIgnored private var activity: Activity<ReadAloudActivityAttributes>?
    @ObservationIgnored private var shownState: ReadAloudActivityAttributes.ContentState?
    @ObservationIgnored private var activityUpdate: Task<Void, Never>?

    /// Starts the Live Activity when reading starts, updates it when the
    /// percent, title or play state changes, and ends it with the chapter or
    /// for a new book (`GatedFeature.readAloudLiveActivity`).
    private func updateActivity(_ book: Book, _ card: ReadAloudCard) {
        guard AppFeatureAccess.current.isUnlocked(.readAloudLiveActivity) else { return }
        let cover = card.showsCover && artwork?.url == book.series.coverURL ? artwork?.thumbnail : nil
        let state = ReadAloudActivityAttributes.ContentState(series: card.series, title: card.title,
                                                             progress: (progress * 100).rounded() / 100,
                                                             isPlaying: speaking, cover: cover)
        if activity?.attributes.chapterID != book.chapter.id { endActivity() }
        if activity == nil {
            guard speaking, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            let attributes = ReadAloudActivityAttributes(chapterID: book.chapter.id)
            do {
                activity = try Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil))
            } catch {
                Self.log.error("Live Activity didn't start: \(error.localizedDescription, privacy: .public)")
            }
            shownState = state
            return
        }
        guard let activity, state != shownState else { return }
        shownState = state
        // Off the main actor, so audio starting up doesn't hold it back;
        // one after another, so the last state stays.
        let previous = activityUpdate
        activityUpdate = Task.detached {
            await previous?.value
            await activity.update(.init(state: state, staleDate: nil))
        }
    }

    /// The chapter ended, or another one starts: its card goes.
    private func endActivity() {
        guard let current = activity else { return }
        activity = nil
        shownState = nil
        Task { await current.end(nil, dismissalPolicy: .immediate) }
    }
    #endif

    /// The cover for the Dynamic Island: tiny, because a Live Activity's
    /// whole state must stay under 4 KB.
    private static func thumbnail(_ image: UIImage) -> Data? {
        let size = CGSize(width: 60, height: 60 * image.size.height / max(1, image.size.width))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.45).flatMap { $0.count <= 1500 ? $0 : nil }
    }

    private func loadArtwork(_ book: Book) {
        guard let url = book.series.coverURL, artwork?.url != url else { return }
        Task {
            guard let loaded = try? await ImagePipeline.shared.load(url, server: book.server,
                                                                    targetSize: CGSize(width: 600, height: 600),
                                                                    scaling: .fit) else { return }
            let image = UIImage(cgImage: loaded.cgImage)
            artwork = (url, MPMediaItemArtwork(boundsSize: image.size) { _ in image }, Self.thumbnail(image))
            updateNowPlaying()
        }
    }
    #endif
}

#if os(iOS)
extension BookReadAloud: ReadAloudPlaying {}
#endif

/// An open reader Read Aloud follows: a book's or a PDF's.
@MainActor
protocol ReadAloudReader: AnyObject {
    var model: AppModel { get }
    var series: SeriesSummary { get }
    var chapter: Chapter { get }
    var visit: ReadingVisit { get }
    /// Changes when the page is turned by hand.
    var moves: Int { get }
    /// What Read Aloud reads here; nil when there's nothing it can read.
    var readAloudBook: BookReadAloud.Book? { get }
    /// The part of the book in view, for Now Playing.
    var readAloudTitle: String? { get }
    /// The page in view, as a place; nil while it loads.
    var readAloudPlace: BookPosition? { get }
    func shows(_ place: BookPosition) -> Bool
    func readAloudStart() async -> (section: Int, start: BookReadAloud.Start)
    func followReadAloud(section: Int, words: String, ordinal: Int, word: Range<Int>?)
    func clearReadAloud()
    func readAloudReachedEnd()
    func showNoMoreText()
    func showPartNotLoaded()
    func flushProgress()
}

/// Tells Read Aloud when a sentence ends; a stopped one doesn't count
/// (it isn't the current utterance any more).
private final class ReadAloudSpeechEvents: NSObject, AVSpeechSynthesizerDelegate, @unchecked Sendable {
    private let finished: @MainActor (AVSpeechUtterance) -> Void
    private let word: @MainActor (AVSpeechUtterance, NSRange) -> Void

    init(finished: @escaping @MainActor (AVSpeechUtterance) -> Void,
         word: @escaping @MainActor (AVSpeechUtterance, NSRange) -> Void) {
        self.finished = finished
        self.word = word
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, willSpeakRangeOfSpeechString characterRange: NSRange,
                           utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        Task { @MainActor in self.word(utterance, characterRange) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        nonisolated(unsafe) let utterance = utterance
        Task { @MainActor in self.finished(utterance) }
    }
}

/// What Read Aloud marks on the page (Reader Options > Highlight), as
/// Spoken Content's Highlight Content: one setting for the whole app.
enum ReadAloudHighlight: String, CaseIterable {
    case sentences, words, wordsAndSentences

    static let key = "readAloud.highlight"

    static var current: ReadAloudHighlight {
        UserDefaults.standard.string(forKey: key).flatMap(ReadAloudHighlight.init) ?? .sentences
    }

    var title: String {
        switch self {
        case .sentences: return "Sentences"
        case .words: return "Words"
        case .wordsAndSentences: return "Words and Sentences"
        }
    }

    var marksWords: Bool { self != .sentences }
    var marksSentences: Bool { self != .words }
}
