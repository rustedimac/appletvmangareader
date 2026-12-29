import Foundation

/// The parts of Settings > Reader on the Mac. Each has a reset of its own,
/// which puts back what its page shows and nothing else.
public enum ReaderPart: String, CaseIterable, Sendable, Identifiable {
    case allReaders, manga, pdf, books

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .allReaders: "All Readers"
        case .manga: "Manga"
        case .pdf: "PDF"
        case .books: "Books"
        }
    }
}

public extension ReaderDefaults {
    /// Not Look Up, whose choices took a download or a search. Books are
    /// `BookSettings.resettingDefaults`. `layout`: what manga starts with here.
    func resetting(_ part: ReaderPart, layout: PageLayout = .platformDefault) -> ReaderDefaults {
        var copy = self
        let factory = ReaderDefaults().main
        switch part {
        case .allReaders:
            copy.main.tapZones = factory.tapZones
            copy.main.tapZoneInvert = factory.tapZoneInvert
            copy.main.doubleTapZoom = factory.doubleTapZoom
            copy.main.zoomScale = factory.zoomScale
            copy.main.showsDirectionCue = factory.showsDirectionCue
            copy.main.showsProgressStrip = factory.showsProgressStrip
        case .manga:
            copy.main = main.withPages(of: factory)
            copy.main.layout = layout
            copy.main.fourKoma = factory.fourKoma
            copy.main.komaView = factory.komaView
        case .pdf:
            copy.pdf = nil // Manga's, left to right, until something is changed.
        case .books:
            break
        }
        return copy
    }
}

public extension BookSettings {
    /// The Books page's rows as the app came; what a series set for itself
    /// and what only the reader's own options have stay.
    func resettingDefaults() -> BookSettings {
        var copy = self
        let factory = BookSettings()
        copy.fonts = factory.fonts
        copy.font = factory.font
        copy.fontSize = factory.fontSize
        copy.lineSpacing = factory.lineSpacing
        copy.theme = factory.theme
        copy.automaticTheme = factory.automaticTheme
        copy.lightTheme = factory.lightTheme
        copy.darkTheme = factory.darkTheme
        copy.boldText = factory.boldText
        copy.publisherStyles = factory.publisherStyles
        copy.margins = factory.margins
        copy.firstLineIndent = factory.firstLineIndent
        copy.hyphenation = factory.hyphenation
        copy.direction = factory.direction
        copy.writing = factory.writing
        copy.wordsPerMinute = factory.wordsPerMinute
        copy.timesWordLength = factory.timesWordLength
        return copy
    }
}
