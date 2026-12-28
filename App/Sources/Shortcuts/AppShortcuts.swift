import AppIntents
import MangaCore

// Siri and Shortcuts commands that need no series name (docs/SHORTCUTS.md).
// Each runs in the app; the ones that show something open the app and hand
// the screen to `ShortcutRouter`, the ones that only answer (today's
// reading, new chapters) speak without opening it.

struct ContinueReadingIntent: AppIntent {
    static let title: LocalizedStringResource = "Continue Reading"
    static let description: IntentDescription? = IntentDescription("Opens the series you read last, on the page where you left off.")
    static let openAppWhenRun = true

    /// "Continue reading as Mina": switches to that profile first.
    @Parameter(title: "Profile")
    var profile: ProfileEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Continue reading as \(\.$profile)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        if let profile {
            let model = try ShortcutRouter.shared.loadedModel()
            if profile.id != model.activeProfile.id || model.isPickingProfile {
                switch ShortcutRouter.shared.switchProfile(to: profile.id, in: model) {
                case .switched: break
                case .picker: return .result(dialog: "Who's reading?")
                case .needsPIN(let name): return .result(dialog: "\(name) asks for the parental PIN. Pick \(name) to enter it.")
                case .unavailable(let reason): return .result(dialog: "\(reason)")
                }
            }
        }
        let model = try await ShortcutRouter.shared.readyModel()
        guard let target = model.continueTarget else {
            return .result(dialog: "There's nothing to continue yet. Open a series to start reading.")
        }
        ShortcutRouter.shared.send(.link(model.link(for: target)))
        return .result(dialog: "\(ShortcutAnswers.opening(target, blurred: model.isBlurred(target.series)))")
    }
}

/// The screens "Open … in Ato Reader" reaches.
enum ShortcutScreenChoice: String, CaseIterable, AppEnum {
    case home, library, favorites, updates, bookmarks, history, stats, search, settings

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Screen"
    static let caseDisplayRepresentations: [ShortcutScreenChoice: DisplayRepresentation] = [
        .home: "Home",
        .library: "Library",
        .favorites: "Favorites",
        .updates: "Updates",
        .bookmarks: "Bookmarks",
        .history: "History",
        .stats: "Stats",
        .search: "Search",
        .settings: "Settings",
    ]

    var screen: ShortcutScreen { ShortcutScreen(rawValue: rawValue) ?? .home }
}

struct OpenScreenIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Screen"
    static let description: IntentDescription? = IntentDescription("Opens Home, Library, a Collection section (Favorites, Updates, Bookmarks, History, Stats), Search or Settings.")
    static let openAppWhenRun = true

    @Parameter(title: "Screen", default: .library)
    var screen: ShortcutScreenChoice

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$screen)")
    }

    init() {}

    init(screen: ShortcutScreenChoice) {
        self.screen = screen
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        ShortcutRouter.shared.send(.open(screen.screen))
        return .result()
    }
}

struct ReadingTodayIntent: AppIntent {
    static let title: LocalizedStringResource = "Reading Today"
    static let description: IntentDescription? = IntentDescription("Says how long you read today, how many pages and chapters, and your streak.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<Int> {
        let model = try await ShortcutRouter.shared.readyModel()
        let stats = model.readingStats
        // The minutes, for shortcuts that use the number.
        return .result(value: Int((stats.today.seconds / 60).rounded()), dialog: "\(ShortcutAnswers.today(stats))")
    }
}

struct CheckNewChaptersIntent: AppIntent {
    static let title: LocalizedStringResource = "Check for New Chapters"
    static let description: IntentDescription? = IntentDescription("Checks your favorites on their servers and says which have new chapters.")
    static let openAppWhenRun = false

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog & ReturnsValue<[String]> {
        let model = try await ShortcutRouter.shared.readyModel()
        let before = model.speakableFavorites
        await model.refreshStaleFavorites(maxAge: 0)
        let found = ShortcutAnswers.newChapters(before: before, after: model.speakableFavorites)
        return .result(value: found.map(\.title),
                       dialog: "\(ShortcutAnswers.newChaptersSentence(found, checked: before.count))")
    }
}

struct ShowUnreadIntent: AppIntent {
    static let title: LocalizedStringResource = "Show Unread"
    static let description: IntentDescription? = IntentDescription("Opens Favorites sorted by unread chapters and says which series have some.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await ShortcutRouter.shared.readyModel()
        // Unread counts more than an hour old are fetched again first.
        await model.refreshStaleFavorites()
        let answer = ShortcutAnswers.unread(model.speakableFavorites)
        if !answer.titles.isEmpty {
            model.setFavoritesSort(FavoritesSort(key: .unread, ascending: FavoritesSortKey.unread.defaultAscending))
        }
        ShortcutRouter.shared.send(.open(.favorites))
        return .result(dialog: "\(answer.sentence)")
    }
}

struct RandomSeriesIntent: AppIntent {
    static let title: LocalizedStringResource = "Random Manga"
    static let description: IntentDescription? = IntentDescription("Opens a random series from your favorites, History and Home.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try await ShortcutRouter.shared.readyModel()
        var rng = SystemRandomNumberGenerator()
        guard let pick = ShortcutAnswers.randomPick(from: model.randomPool, using: &rng) else {
            ShortcutRouter.shared.send(.open(.library))
            return .result(dialog: "Here's your library.")
        }
        ShortcutRouter.shared.send(.link(.series(pick.ref, profile: model.activeProfile.id)))
        return .result(dialog: "How about \(pick.title)?")
    }
}

/// The phrases Siri knows without any setup. Every phrase names the app;
/// people can also make their own in the Shortcuts app (iPhone, iPad) with
/// any wording. At most ten App Shortcuts per app: nine are used (the
/// reader commands share one); keep the last for the Word List.
struct MangaReaderShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ContinueReadingIntent(), phrases: [
            "Continue reading in \(.applicationName)",
            "Continue reading \(.applicationName)",
            "Resume reading in \(.applicationName)",
            "Keep reading in \(.applicationName)",
            "Open my last book in \(.applicationName)",
            "Read \(.applicationName)",
            "Continue reading as \(\.$profile) in \(.applicationName)",
            "Continue reading for \(\.$profile) in \(.applicationName)",
        ], shortTitle: "Continue Reading", systemImageName: "book")
        AppShortcut(intent: ReadSeriesIntent(), phrases: [
            "Read \(\.$series) in \(.applicationName)",
            "Continue \(\.$series) in \(.applicationName)",
            "Open the series \(\.$series) in \(.applicationName)",
            "Read a series in \(.applicationName)",
            "Read a manga in \(.applicationName)",
        ], shortTitle: "Read Series", systemImageName: "books.vertical")
        AppShortcut(intent: SwitchProfileIntent(), phrases: [
            "Switch profile in \(.applicationName)",
            "Who's reading in \(.applicationName)",
            "Switch to \(\.$profile) in \(.applicationName)",
            "Switch profile to \(\.$profile) in \(.applicationName)",
            "I'm \(\.$profile) in \(.applicationName)",
        ], shortTitle: "Switch Profile", systemImageName: "person.2")
        AppShortcut(intent: OpenScreenIntent(), phrases: [
            "Open \(\.$screen) in \(.applicationName)",
            "Show \(\.$screen) in \(.applicationName)",
            "Go to \(\.$screen) in \(.applicationName)",
            "Show my \(\.$screen) in \(.applicationName)",
            "Open my \(\.$screen) in \(.applicationName)",
        ], shortTitle: "Open Screen", systemImageName: "rectangle.stack")
        AppShortcut(intent: ReadingTodayIntent(), phrases: [
            "How much did I read today in \(.applicationName)",
            "How much did I read in \(.applicationName)",
            "My reading today in \(.applicationName)",
            "\(.applicationName) reading stats",
        ], shortTitle: "Reading Today", systemImageName: "chart.bar")
        AppShortcut(intent: CheckNewChaptersIntent(), phrases: [
            "Check for new chapters in \(.applicationName)",
            "Any new chapters in \(.applicationName)",
            "Check \(.applicationName) for new chapters",
        ], shortTitle: "New Chapters", systemImageName: "arrow.clockwise")
        AppShortcut(intent: ShowUnreadIntent(), phrases: [
            "Show unread in \(.applicationName)",
            "What's unread in \(.applicationName)",
            "Show unread chapters in \(.applicationName)",
        ], shortTitle: "Show Unread", systemImageName: "circle.badge")
        AppShortcut(intent: ReaderCommandIntent(), phrases: [
            "\(\.$command) in \(.applicationName)",
            "\(.applicationName) \(\.$command)",
            "Reader \(\.$command) in \(.applicationName)",
        ], shortTitle: "Reader Command", systemImageName: "book.pages")
        AppShortcut(intent: RandomSeriesIntent(), phrases: [
            "Random manga in \(.applicationName)",
            "Pick a random manga in \(.applicationName)",
            "Surprise me in \(.applicationName)",
        ], shortTitle: "Random Manga", systemImageName: "shuffle")
    }
}
