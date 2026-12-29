import AppIntents
import MangaCore

// Switching profile by voice (docs/SHORTCUTS.md): "Switch profile in Ato
// Reader" shows Who's reading?, "Switch to Mina in Ato Reader" picks that
// profile (a profile that asks for its PIN shows the picker instead), and
// "Continue reading as Mina" picks it and opens its last series.

struct ProfileEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Profile"
    static let defaultQuery = ProfileQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct ProfileQuery: EntityStringQuery {
    func entities(for identifiers: [UUID]) async throws -> [ProfileEntity] {
        await MainActor.run { Self.all().filter { identifiers.contains($0.id) } }
    }

    func entities(matching string: String) async throws -> [ProfileEntity] {
        await MainActor.run { SpokenNameMatcher.rank(Self.all(), query: string) { [$0.name] } }
    }

    func suggestedEntities() async throws -> [ProfileEntity] {
        await MainActor.run { Self.all() }
    }

    /// The profiles this device can pick in the app, also while a guest reads.
    @MainActor
    static func all() -> [ProfileEntity] {
        guard let model = ShortcutRouter.shared.model, model.showsProfiles else { return [] }
        return model.savedState.profiles.map { ProfileEntity(id: $0.id, name: $0.name) }
    }
}

struct SwitchProfileIntent: AppIntent {
    static let title: LocalizedStringResource = "Switch Profile"
    static let description: IntentDescription? = IntentDescription("Picks a profile by name, or shows Who's reading? to choose one.")
    static let openAppWhenRun = true

    @Parameter(title: "Profile")
    var profile: ProfileEntity?

    static var parameterSummary: some ParameterSummary {
        Summary("Switch to \(\.$profile)")
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = try ShortcutRouter.shared.loadedModel()
        switch ShortcutRouter.shared.switchProfile(to: profile?.id, in: model) {
        case .switched(let name): return .result(dialog: "Switched to \(name).")
        case .picker: return .result(dialog: "Who's reading?")
        case .needsPIN(let name): return .result(dialog: "\(name) asks for the parental PIN. Pick \(name) to enter it.")
        case .unavailable(let reason): return .result(dialog: "\(reason)")
        }
    }
}

extension ShortcutRouter {
    enum ProfileSwitch: Equatable {
        case switched(String)
        case picker
        case needsPIN(String)
        case unavailable(String)
    }

    /// Picks a profile, or shows the picker when none is named or the named
    /// one asks for its PIN (the PIN is only ever typed in the app).
    func switchProfile(to id: UUID?, in model: AppModel) -> ProfileSwitch {
        guard model.showsProfiles, model.savedState.profiles.count > 1 else {
            return .unavailable(model.perAppleTVUser
                ? "Profiles here follow the Apple TV user that's signed in. Switch users in Control Center."
                : "There's only one profile. Add one in Settings, or turn on Shared Device in Settings > \(Platform.isMac ? "Profile" : "Advanced").")
        }
        // A guest session ends, as with a Top Shelf link.
        if model.isGuest { model.endGuestSession(showPicker: false) }
        guard let id, let target = model.state.profiles.first(where: { $0.id == id }) else {
            send(.pickProfile)
            return .picker
        }
        if model.needsPINToOpen(id) {
            send(.pickProfile)
            return .needsPIN(target.name)
        }
        model.pickProfile(id)
        return .switched(target.name)
    }
}
