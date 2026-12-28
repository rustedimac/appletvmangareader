import Foundation
import MangaCore

extension AppModel {
    /// Adds "Test OPDS", whose requests go to `MockOPDSTransport` instead
    /// of the network, so the real `OPDSClient` runs end to end. Used by UI
    /// tests launched with `-uiTesting -mockOPDS`.
    func installMockOPDS() {
        let mock = MockOPDSTransport()
        let previous = makeClient
        makeClient = { config, credential, scope, transport in
            guard config.kind == .opds else { return previous(config, credential, scope, transport) }
            return previous(config, credential, scope, mock)
        }
        guard !servers.contains(where: { $0.name == "Test OPDS" }) else { return }
        let server = ServerConfig(kind: .opds, name: "Test OPDS", baseURL: URL(string: "http://opds.test")!)
        try? saveServer(server, credential: nil)
        var settings = ProfileServerSettings(syncProgressToServer: false)
        // `-mockOPDSFavorite`: only All Books is picked, and "Paper Moon Post 1" was favorited when its entry had a summary.
        if ProcessInfo.processInfo.arguments.contains("-mockOPDSFavorite") {
            settings.selectedCategoryIDs = ["http://opds.test/opds/v1.2/books"]
            let entry = #"{"authors":[],"count":4,"stream":"http://opds.test/opds/v1.2/books/pm1/pages/{pageNumber}","# +
                #""summary":"A letter from the moon.","title":"Paper Moon Post 1"}"#
            let book = SeriesRef(serverID: server.id, seriesID: "b:" + Data(entry.utf8).base64EncodedString())
            let profile = activeProfile.id
            update { $0.setFavorite(SeriesSummary(ref: book, title: "Paper Moon Post 1", coverURL: nil), true, profile: profile) }
        }
        setServerSettings(settings, for: server)
    }
}
