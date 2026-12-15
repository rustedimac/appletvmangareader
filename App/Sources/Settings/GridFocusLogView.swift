import SwiftUI
import MangaCore

#if os(tvOS)
/// Settings > Diagnostics > Grid Focus (Apple TV): each focus move in a
/// poster grid, with how many rows the grid had built below it and the
/// time since the move before, and each pause of the screen while a grid
/// was showing (`GridFocusLog`, `GridFocusRecorder`). Made to find what a
/// Down press waits on (John 2026-12-09). Kept in memory only.
struct GridFocusLogView: View {
    @AppStorage(GridFocusRecording.defaultsKey) private var records = false
    @State private var events: [GridFocusEvent] = []

    var body: some View {
        Form {
            Section {
                Toggle("Record", isOn: $records)
                    .accessibilityIdentifier("gridFocusLog.record")
                if records {
                    Button {
                        GridFocusLog.shared.clear()
                        events = []
                    } label: {
                        RowActionLabel("Clear Log", systemImage: "arrow.counterclockwise")
                    }
                    .accessibilityIdentifier("gridFocusLog.clear")
                }
            } footer: {
                SettingsFooter("While this is on, each move in a poster grid is listed with how many rows were ready below it, and any pause of the screen. Turn it off when you're done.")
            }

            if records {
                Section(settingsHeader: "Moves") {
                    if events.isEmpty {
                        Text("Open a library and move around its posters.")
                            .foregroundStyle(.secondary)
                            .settingsTrailingInfoText()
                            .accessibilityIdentifier("gridFocusLog.empty")
                    }
                    // Newest first: the presses just made are at the top.
                    ForEach(events.reversed()) { event in
                        Text(GridFocusLogText.line(event))
                            .font(TextStyle.detail)
                            .monospacedDigit()
                            .foregroundStyle(isStall(event) ? AppColor.errorText : Color.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityIdentifier("gridFocusLog.event.\(event.id)")
                    }
                }
            }
        }
        .settingsPage("Grid Focus", systemImage: "list.bullet")
        .task {
            while !Task.isCancelled {
                let latest = GridFocusLog.shared.events
                if latest != events { events = latest }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func isStall(_ event: GridFocusEvent) -> Bool {
        if case .stall = event.kind { return true }
        return false
    }
}
#endif
