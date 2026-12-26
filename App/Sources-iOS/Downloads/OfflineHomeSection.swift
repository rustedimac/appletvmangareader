import SwiftUI
import MangaCore

extension AppModel {
    /// Servers Home couldn't reach on its last load.
    var unreachableServers: [ServerConfig] {
        servers.filter { serverIssue(for: $0)?.kind == .connection }
    }

    /// The device has no network at all.
    var hasNoNetwork: Bool { downloads?.network.isOnline == false }

    /// Home's offline mode (docs/DOWNLOADS.md §1): no network, or a server
    /// that can't be reached.
    var showsOfflineHome: Bool { hasNoNetwork || !unreachableServers.isEmpty }

    /// The note above the Downloaded row.
    var offlineHomeNote: String {
        if hasNoNetwork { return "You're offline. Downloaded chapters open; everything else comes back when you're online." }
        let names = unreachableServers.map(\.name)
        let who: String
        switch names.count {
        case 1: who = "\(names[0]) is"
        case 2: who = "\(names[0]) and \(names[1]) are"
        default: who = "\(names.count) servers are"
        }
        return "\(who) offline. Downloaded chapters still open."
    }
}

/// Home's offline mode (docs/DOWNLOADS.md §1), first on Home: a one-line
/// note saying what is offline, then a Downloaded row with the active
/// profile's downloaded series (each captioned "3 downloaded": its
/// complete downloads) (filtered like the Downloads screen: Hidden
/// never, Blurred blurred, fail closed). The other rows stay as they are;
/// an unreachable server simply has none (and Library has its "!").
struct OfflineHomeSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.showsOfflineHome {
            // The note first: it says why Home looks different, and stays
            // in view on a short iPhone landscape screen.
            Label {
                Text(model.offlineHomeNote)
            } icon: {
                Image(panelName: "wifi.slash")
            }
            .font(AppFont.ui(.footnote))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("home.offline")
            let items = model.downloadedSeriesItems
            if !items.isEmpty {
                // Under each title: what's on the device ("3 downloaded"),
                // not the series' chapter count.
                let counts = Dictionary(items.map { ($0.series.ref, $0.chapters) }, uniquingKeysWith: +)
                SeriesShelf(title: "Downloaded", series: items.map(\.series), identifier: "downloaded",
                            showsServer: model.servers.count > 1,
                            caption: { counts[$0.ref].map { "\($0) downloaded" } })
            }
        }
    }
}
