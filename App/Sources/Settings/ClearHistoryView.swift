import SwiftUI
import MangaCore

/// Settings > History and Stats > Clear History & Stats: pick how far back
/// (Time Range) and what (History List, Reading Time), then Clear, which
/// asks first. The page opens with History List on, Reading Time off and
/// All Time each time. Progress, read chapters, favorites and bookmarks
/// are never touched (`AppState.clearHistoryAndStats`).
struct ClearHistoryView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choices = ClearChoices()
    @State private var confirming = false

    var body: some View {
        Form {
            Section {
                SettingsPicker("Time Range", selection: $choices.range, options: ClearRange.allCases,
                               systemImage: "clock") { $0.title }
                    .accessibilityIdentifier("clearHistory.range")
                Toggle("History List", isOn: $choices.history)
                    .accessibilityIdentifier("clearHistory.history")
                Toggle("Reading Time", isOn: $choices.readingTime)
                    .accessibilityIdentifier("clearHistory.readingTime")
            } footer: {
                SettingsFooter("History List takes the series read in the range out of History until you read them again. Reading Time removes the time, pages and sittings in the range, and with them their part of the streak, the charts, Most Read, Genres and Tags. Your place in each series, read chapters, favorites and bookmarks stay.")
            }
            Section {
                Button(role: .destructive) {
                    confirming = true
                } label: {
                    RowActionLabel("Clear", systemImage: "clock.arrow.circlepath")
                }
                .disabled(choices.isEmpty)
                .accessibilityIdentifier("clearHistory.clear")
                .confirmDestructive("Clear History & Stats?", isPresented: $confirming,
                                    action: "Clear", actionID: "clearHistory.confirm",
                                    message: "Clears \(model.activeProfile.name)'s \(choices.summary) on every device that syncs. This can't be undone.") {
                    model.clearHistoryAndStats(choices)
                    dismiss()
                }
            }
        }
        .settingsPage("Clear History & Stats", systemImage: "clock.arrow.circlepath")
    }
}
