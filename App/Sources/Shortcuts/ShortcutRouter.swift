import Foundation
import Observation
import MangaCore

/// Hands Siri and Shortcuts commands (App Intents, `AppShortcuts.swift`) to
/// the screens. An intent runs in the app's own process: it reads the model
/// set at launch, and anything that changes what's on screen goes through
/// `pending`, which `RootView` carries out once the main tabs are showing
/// (after "Who's reading?" or the welcome). See docs/SHORTCUTS.md.
@MainActor
@Observable
final class ShortcutRouter {
    static let shared = ShortcutRouter()

    /// Set at launch (`MangaReaderApp`).
    @ObservationIgnored weak var model: AppModel?

    /// The reader on screen, for reader commands (`ReaderShortcuts.swift`).
    /// Set and cleared by `ReaderView`.
    @ObservationIgnored weak var reader: ReaderSession?
    #if os(iOS)
    /// The open chapter's ink, for Start and Stop Annotating.
    @ObservationIgnored weak var annotations: ReaderAnnotations?
    /// "Words from This Series" in the reader options: the series' tag, to
    /// open the Word List on once the reader has closed.
    @ObservationIgnored var wordsAfterReader: String?

    func readerClosed() {
        guard let tag = wordsAfterReader else { return }
        wordsAfterReader = nil
        send(.words(tag: tag))
    }
    #endif

    /// What to show next. Each command is new, even for the same screen.
    var pending: ShortcutCommand?
    /// The Collection section a command asked for. It stays until people
    /// pick another section, so a Collection screen that is built again
    /// (Apple TV can rebuild a tab after its first appearance) still opens
    /// on it.
    var collectionRequest: CollectionRequest?

    func send(_ action: ShortcutCommand.Action) {
        pending = ShortcutCommand(action: action)
    }

    /// The model as it is, for commands that don't list series.
    func loadedModel() throws -> AppModel {
        guard let model else { throw ShortcutError.notReady }
        return model
    }

    /// The model, once its content filter knows what to leave out (lists
    /// built from local data hide a server whose gate hasn't loaded).
    func readyModel() async throws -> AppModel {
        guard let model else { throw ShortcutError.notReady }
        // After the app went to the background a PIN profile waits behind
        // "Who's reading?": Siri says nothing about its series until then.
        guard !model.shortcutsLocked else { throw ShortcutError.locked }
        await model.refreshHiddenSeries()
        return model
    }
}

struct ShortcutCommand: Equatable {
    enum Action: Equatable {
        /// A tab, or a Collection section.
        case open(ShortcutScreen)
        /// A series page or the reader, like a Top Shelf item.
        case link(DeepLink)
        /// "Who's reading?"
        case pickProfile
        /// A recap page on Collection > Stats (Home's At a Glance row).
        case recap(StatsYearRoute)
        #if os(iOS)
        /// Collection > Word List narrowed to one tag ("Words from This Series").
        case words(tag: String)
        #endif
    }

    let id = UUID()
    let action: Action
}

enum ShortcutError: Error, CustomLocalizedStringResourceConvertible {
    case notReady
    case locked

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notReady: "\(AppName.spoken) is still starting. Try again in a moment."
        case .locked: "Pick who's reading in \(AppName.spoken) first."
        }
    }
}

extension AppModel {
    /// The active profile asks for the parental PIN before it opens, so
    /// Siri lists and says none of its series.
    var shortcutsLocked: Bool { needsPINToOpen(activeProfile.id) }

    /// Favorites Siri may name: never a Blurred one (it asks for the PIN).
    var speakableFavorites: [Favorite] { favorites.filter { !isBlurred($0.series) } }

    /// What "Continue reading" opens for the active profile.
    var continueTarget: ContinueTarget? {
        let profile = activeProfile.id
        return ShortcutAnswers.continueTarget(history: state.history(profile: profile, gates: contentGates)) {
            state.progress($0, profile: profile)
        }
    }

    /// The link that opens a continue target: its chapter and page, or
    /// (with no chapter id, which no chapter has) the series' own next
    /// chapter (`DeepLinkView` falls back to `continueChapter`).
    func link(for target: ContinueTarget) -> DeepLink {
        .read(target.series.ref, chapterID: target.chapterID ?? "", page: target.page, profile: activeProfile.id)
    }

    /// Series "Random manga" picks from: favorites, History and Home's rows,
    /// leaving out Blurred ones (they'd ask for the PIN).
    var randomPool: [SeriesSummary] {
        let homeSeries = home.sections(for: contentKey).flatMap { $0.rows.flatMap(\.series) }
        let pool = favorites.map(\.series) + state.history(profile: activeProfile.id, gates: contentGates).map(\.series)
            + homeSeries
        return pool.filter { !isBlurred($0) }
    }
}

/// A Collection section asked for by a command. Each request is new, even
/// for the same section, so asking again goes back to its top screen.
struct CollectionRequest: Equatable {
    let section: CollectionSection
    /// A recap page to open on Stats.
    var recap: StatsYearRoute?
    /// The one tag to narrow the Word List to.
    var wordTag: String?
    let id = UUID()
}
