import AppIntents
import MangaCore

// Commands for the open reader (docs/SHORTCUTS.md): one intent with a
// choice, so they take a single App Shortcut slot. They act on the reader
// that's on screen (`ShortcutRouter.reader`) and never open one.

enum ReaderCommandChoice: String, CaseIterable, AppEnum {
    case nextChapter, previousChapter, bookmarkPage, nightModeOn, nightModeOff, startAnnotating, stopAnnotating

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Reader Command"
    static let caseDisplayRepresentations: [ReaderCommandChoice: DisplayRepresentation] = [
        .nextChapter: "Next Chapter",
        .previousChapter: "Previous Chapter",
        .bookmarkPage: "Bookmark This Page",
        .nightModeOn: "Night Mode On",
        .nightModeOff: "Night Mode Off",
        .startAnnotating: "Start Annotating",
        .stopAnnotating: "Stop Annotating",
    ]

    var command: ReaderCommand { ReaderCommand(rawValue: rawValue) ?? .nextChapter }
}

struct ReaderCommandIntent: AppIntent {
    static let title: LocalizedStringResource = "Reader Command"
    static let description: IntentDescription? = IntentDescription("In the open reader: next or previous chapter, bookmark the page, night mode on or off, start or stop annotating (iPhone and iPad).")
    static let openAppWhenRun = false

    @Parameter(title: "Command", default: .nextChapter)
    var command: ReaderCommandChoice

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$command)")
    }

    init() {}

    init(command: ReaderCommandChoice) {
        self.command = command
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let answer = await ShortcutRouter.shared.runReaderCommand(command.command)
        return .result(dialog: "\(answer)")
    }
}

extension ShortcutRouter {
    /// A Blurred series' chapter isn't named: its title can be the book's.
    private func spokenTitle(_ reader: ReaderSession) -> String {
        model?.isBlurred(reader.series) == true ? "" : reader.chapter.title
    }

    /// Carries out a reader command and returns what to say.
    func runReaderCommand(_ command: ReaderCommand) async -> String {
        guard let reader, !reader.isTutorial else { return ReaderCommand.noReader }
        switch command {
        case .nextChapter:
            return await reader.nextChapter() ? ReaderCommand.opened(spokenTitle(reader)) : ReaderCommand.lastChapter
        case .previousChapter:
            return await reader.previousChapter() ? ReaderCommand.opened(spokenTitle(reader)) : ReaderCommand.firstChapter
        case .bookmarkPage:
            guard reader.loadState == .loaded, reader.pageCount > 0, reader.edge == nil else { return ReaderCommand.noPage }
            if reader.isShowingBookmarkedPage { return ReaderCommand.alreadyBookmarked }
            reader.toggleBookmark()
            return ReaderCommand.bookmarked(page: min(reader.currentPage, reader.pageCount - 1) + 1)
        case .nightModeOn, .nightModeOff:
            let color: PictureColorMode = command == .nightModeOn ? .inverted : .normal
            if reader.settings.picture.color != color {
                reader.updateSettings(reader.settings.with(\.picture.color, color).normalizedPairing)
            }
            return command == .nightModeOn ? ReaderCommand.nightOn : ReaderCommand.nightOff
        case .startAnnotating, .stopAnnotating:
            #if os(iOS)
            guard let annotations, annotations.session != nil else { return ReaderCommand.noAnnotations }
            annotations.isAnnotating = command == .startAnnotating
            return command == .startAnnotating ? ReaderCommand.annotating : ReaderCommand.doneAnnotating
            #else
            return ReaderCommand.annotationsNotHere
            #endif
        }
    }
}
