import SwiftUI
import MangaCore

/// "Only <name>" beside the name of a server added for one profile only
/// (docs/SERVERS.md, "All users or just you"). A server every user has
/// shows nothing, so the badge stands out where it appears.
struct ServerScopeBadge: View {
    @Environment(AppModel.self) private var model
    let server: ServerConfig
    /// Settings' server rows sit above the Shared Device switch: they show
    /// it whatever that switch says, so turning it on or off doesn't change
    /// their height and move the switch (docs/DESIGN_GUIDE.md, "Switches
    /// add rows below themselves"). Only a device that had profiles has
    /// one-profile servers.
    var evenWithoutProfiles = false

    var body: some View {
        if model.showsProfiles || evenWithoutProfiles, let name = model.onlyForName(server) {
            Label(ServerScopeBadge.text(name), systemImage: "person.fill")
                .font(TextStyle.detail)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("serverScope.\(server.name)")
        }
    }

    static func text(_ name: String) -> String { "Only \(name)" }
}

/// "Off" beside a server the profile turned off (Settings only: nothing
/// else lists it).
struct ServerTurnedOffBadge: View {
    var body: some View {
        Label("Turned off", systemImage: "eye.slash")
            .font(TextStyle.detail)
            .foregroundStyle(.secondary)
    }
}
