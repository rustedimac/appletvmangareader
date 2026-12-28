import NaturalLanguage
import PDFKit
import SwiftUI
import MangaCore

/// A PDF's words for Read Aloud (docs/READ_ALOUD.md): each page is a
/// section, its text made ready to speak by `PDFReadAloudText`. Read Aloud
/// keeps it when the reader closes.
@MainActor
final class PDFReadAloud {
    let document: PDFDocument
    private var strings: [Int: String] = [:]
    private var pages: [Int: PDFReadAloudPage] = [:]

    init(_ document: PDFDocument) { self.document = document }

    func page(_ index: Int) -> PDFReadAloudPage {
        if let known = pages[index] { return known }
        let page = PDFReadAloudText.page(index) { string($0) }
        pages[index] = page
        return page
    }

    private func string(_ index: Int) -> String? {
        guard (0..<document.pageCount).contains(index) else { return nil }
        if let known = strings[index] { return known }
        let string = document.page(at: index)?.string ?? ""
        strings[index] = string
        return string
    }

    func section(_ index: Int) async -> BookSection {
        // A long scanned PDF is searched to its end for words: the screen
        // gets its turn between pages.
        await Task.yield()
        return BookSection(index: index, blocks: [.preformatted(page(index).text)])
    }

    /// The language of the first pages with words; a PDF rarely says.
    private(set) lazy var language: String = {
        var sample = ""
        for index in 0..<min(document.pageCount, 20) where sample.count < 1000 { sample += (string(index) ?? "") + "\n" }
        return NLLanguageRecognizer.dominantLanguage(for: sample)?.rawValue ?? "en"
    }()

    var languageName: String {
        Locale.current.localizedString(forLanguageCode: LookupLanguage.normalized(language)) ?? language
    }
}

/// The rows of a PDF's Read Aloud group in Reader Options.
enum ReadAloudSetting: Hashable { case voice, speechRate, highlight }

/// The sentence or word Read Aloud says on a PDF page, in page fractions.
struct PDFSpokenMark: Equatable {
    var isWord: Bool
    var boxes: [TextBox]
}

extension ReaderSession: ReadAloudReader {
    var readAloudPDF: PDFReadAloud? { lookup.readAloudPDF }

    /// Opens the PDF's words, and follows Read Aloud if it's reading them.
    /// A big PDF opens before all of it is here: it looks again until then.
    func loadReadAloud(chapter: Chapter) {
        guard chapter.format == .pdf, !isTutorial else { return }
        Task { [weak self] in
            while let self, self.chapter.id == chapter.id, !self.refreshedOnClose {
                if let document = await PDFTextSelection.open(self) {
                    guard self.chapter.id == chapter.id, !self.refreshedOnClose else { return }
                    self.lookup.readAloudPDF = PDFReadAloud(document)
                    return BookReadAloud.shared.readerOpened(self)
                }
                // Only pages kept beside the PDF have a file on its way.
                guard self.pages.first?.url.isFileURL == true else { return }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    var readAloudBook: BookReadAloud.Book? {
        guard loadState == .loaded, let pdf = readAloudPDF else { return nil }
        return BookReadAloud.Book(server: server, pdf: pdf, series: series, chapter: chapter,
                                  sectionCount: pageCount, language: pdf.language)
    }

    /// The page bar's speaker.
    func toggleReadAloud() {
        let player = BookReadAloud.shared
        if player.isPlaying(chapter: chapter, series: series.ref) { return player.pause() }
        stopAutoPlay()
        player.play(from: self)
    }

    var readAloudTitle: String? { currentOutlineStop?.title }

    var moves: Int { currentPage }

    var readAloudPlace: BookPosition? {
        loadState == .loaded ? BookPosition(section: currentPage, fraction: 0) : nil
    }

    func shows(_ place: BookPosition) -> Bool { loadState == .loaded && visiblePages.contains(place.section) }

    func readAloudStart() async -> (section: Int, start: BookReadAloud.Start) { (currentPage, .fraction(0)) }

    /// A sentence turns to the page it starts on; a word only from there to
    /// the next page, where the sentence goes on.
    func followReadAloud(section: Int, words: String, ordinal: Int, word: Range<Int>?) {
        guard loadState == .loaded, let pdf = readAloudPDF else { return }
        let page = pdf.page(section)
        guard let start = ReadAloudText.offset(of: words, ordinal: ordinal, in: ReadAloudText.compact(page.text)) else { return }
        let sentence = start..<(start + words.utf16.count)
        let spoken = word.map { (start + $0.lowerBound)..<(start + $0.upperBound) }
        let highlight = ReadAloudHighlight.current
        var marks: [String: [PDFSpokenMark]] = [:]
        for next in [false, true] {
            guard let address = self.page(section + (next ? 1 : 0))?.url.absoluteString,
                  let sheet = pdf.document.page(at: section + (next ? 1 : 0)) else { continue }
            func mark(_ range: Range<Int>, isWord: Bool) {
                guard let on = page.characters(range, next: next),
                      let selection = sheet.selection(for: NSRange(on)) else { return }
                marks[address, default: []].append(PDFSpokenMark(isWord: isWord,
                                                                 boxes: PDFTextSelection.lineBoxes(selection, on: sheet)))
            }
            if highlight.marksSentences { mark(sentence, isWord: false) }
            if let spoken { mark(spoken, isWord: true) }
        }
        lookup.spokenMarks = marks
        if let spoken {
            if spoken.lowerBound >= page.places.count, visiblePages.contains(section) { turnForReadAloud(to: section + 1) }
        } else {
            turnForReadAloud(to: section)
        }
    }

    private func turnForReadAloud(to page: Int) {
        guard !visiblePages.contains(page), !pageTurnsLocked, page < pageCount else { return }
        go(toPage: page)
        if settings.mode == .webtoon { pageJump = PageJump(chapterID: chapter.id, page: page) }
    }

    func clearReadAloud() { lookup.spokenMarks = [:] }

    /// The end card, as turning past the last page shows it; the vertical
    /// reader stops on the last page, read to its end however tall it is.
    func readAloudReachedEnd() {
        clearReadAloud()
        turnForReadAloud(to: pageCount - 1)
        if settings.mode == .paged { forward() } else { reportVisiblePage(currentPage, atEnd: true) }
    }

    func showNoMoreText() {
        guard let pdf = readAloudPDF else { return }
        let pages = 0..<currentPage
        Task {
            var hasText = false
            for page in pages where !hasText { hasText = await !pdf.section(page).sampleText().allSatisfy(\.isWhitespace) }
            show(ReaderNotice(text: hasText ? "No more text in this PDF" : "This PDF has no text to read",
                              systemImage: "text.page.slash"))
        }
    }

    func showPartNotLoaded() {
        show(ReaderNotice(text: "Couldn't load this part of the PDF", systemImage: "exclamationmark.triangle"))
    }

    /// The page timer and auto-scroll stop: Read Aloud turns the pages.
    func stopAutoPlay() {
        stopAutoTurn()
        webtoonInput?.stopAutoScroll()
    }
}
