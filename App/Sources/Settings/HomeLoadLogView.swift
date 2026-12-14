import SwiftUI
import MangaCore
import os

/// Settings > Diagnostics > Home Loading: every timed step of getting
/// Home's rows since the app opened (`HomeLoadLog`), oldest first: the
/// launch connect for each server, the preparation, each server's load
/// with the address it used, and each feed with its series count or its
/// error. Made to find out why Apple TV showed only Continue Reading and
/// Favorites for minutes after a relaunch (John 2026-12-09). Kept in
/// memory only.
struct HomeLoadLogView: View {
    @State private var events: [HomeLoadEvent] = []
    #if os(iOS)
    @State private var copied = false
    #endif

    var body: some View {
        Form {
            Section {
                Button {
                    AppModel.homeLoadLog.clear()
                    events = []
                } label: {
                    RowActionLabel("Clear Log", systemImage: "arrow.counterclockwise")
                }
                .accessibilityIdentifier("homeLoadLog.clear")
                #if os(iOS)
                Button {
                    UIPasteboard.general.string = HomeLoadLogText.make(events)
                    copied = true
                } label: {
                    RowActionLabel(copied ? "Copied" : "Copy Log", systemImage: "doc.on.doc")
                }
                .disabled(events.isEmpty)
                .accessibilityIdentifier("homeLoadLog.copy")
                #endif
            } footer: {
                SettingsFooter("Each step of loading Home since the app opened, with how long it took. Times on the left count from launch.")
            }

            Section(settingsHeader: "Steps") {
                if events.isEmpty {
                    Text("Nothing has loaded yet.")
                        .foregroundStyle(.secondary)
                        .settingsTrailingInfoText()
                        .accessibilityIdentifier("homeLoadLog.empty")
                }
                ForEach(events) { event in
                    HomeLoadEventRow(event: event)
                        .settingsTrailingInfoText()
                        .accessibilityIdentifier("homeLoadLog.event.\(event.id)")
                }
            }
        }
        .settingsPage("Home Loading", systemImage: "list.bullet")
        .task {
            // New steps show while the page is open (a reload or recheck).
            while !Task.isCancelled {
                let latest = AppModel.homeLoadLog.events
                if latest != events { events = latest }
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
}

/// One step: when it ended, which server and step, how long it took, and
/// what came of it (in red when it failed).
private struct HomeLoadEventRow: View {
    let event: HomeLoadEvent

    var body: some View {
        VStack(alignment: .leading, spacing: Space.xxs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(HomeLoadLogText.title(event))
                Spacer(minLength: Space.s)
                Text(HomeLoadLog.format(event.seconds))
                    .font(TextStyle.value)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Text(event.outcome)
                .font(TextStyle.detail)
                .foregroundStyle(event.failed ? AppColor.errorText : Color.secondary)
                #if os(iOS)
                .textSelection(.enabled)
                #endif
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// The log as text: the rows' titles, and the whole log for Copy Log.
enum HomeLoadLogText {
    /// "+3.52 s · Harbor · Newly Added".
    static func title(_ event: HomeLoadEvent) -> String {
        (["+" + HomeLoadLog.format(event.at)] + [event.server, event.step.title].compactMap { $0 })
            .joined(separator: " · ")
    }

    static func make(_ events: [HomeLoadEvent]) -> String {
        events.map { "\(title($0)) · took \(HomeLoadLog.format($0.seconds)) · \($0.failed ? "FAILED " : "")\($0.outcome)" }
            .joined(separator: "\n")
    }
}

extension AppModel {
    /// The app's `HomeLoadLog`. Each step also goes to the system log
    /// (subsystem com.rustedimac.MangaReader, category HomeLoad), so a Mac
    /// can read it from Console or `log stream` while the device runs.
    nonisolated static let homeLoadLog: HomeLoadLog = {
        let log = HomeLoadLog.shared
        let logger = Logger(subsystem: "com.rustedimac.MangaReader", category: "HomeLoad")
        log.onRecord = { event in
            let line = HomeLoadLogText.make([event])
            if event.failed {
                logger.error("\(line, privacy: .public)")
            } else {
                logger.notice("\(line, privacy: .public)")
            }
        }
        return log
    }()
}
