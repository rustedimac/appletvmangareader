import SwiftUI
import MangaCore

/// Settings > Guides (John 2026-12-08): every how-to the app has, on one
/// page instead of scattered through Settings. Each opens the guide
/// itself; the Servers page still links its own Tailscale guide when a
/// server can't be reached.
struct GuidesPage: View {
    var body: some View {
        Form {
            Section(settingsHeader: "Reading") {
                // Replays the gesture demo the reader shows the first time
                // annotations open.
                AnnotationGesturesRow()
            }
            Section {
                NavigationLink {
                    AwayFromHomeView()
                } label: {
                    Label("Reading Away from Home", panelImage: "house")
                }
                .accessibilityIdentifier("guides.awayFromHome")
            } header: {
                SettingsHeader("Servers")
            } footer: {
                SettingsFooter("How to reach a home server from outside your home network.")
            }
        }
        .settingsPage("Guides", systemImage: "questionmark.circle")
    }
}
