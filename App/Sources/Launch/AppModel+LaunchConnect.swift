import Foundation
import MangaCore

extension AppModel {
    /// Reaches every server saved on this device at once, whichever profile
    /// uses it, while the launch splash is up and before "Who's reading?"
    /// (John 2026-12-08: splash first, then the picker). Each server's
    /// address is settled and its connection open by the time a profile is
    /// picked, so that profile's Home only has a short load left. Never
    /// longer than one server's Home timeout; a server that doesn't answer
    /// is left to Home, which flags it as usual.
    func connectAllServers() async {
        // UI tests use made-up addresses; nothing to reach.
        guard !UITestingSeed.isUITesting else { return }
        let servers = savedState.servers
        guard !servers.isEmpty else { return }
        let transport = self.transport
        // Each server's connect time and address go in Settings >
        // Diagnostics > Home Loading (`HomeLoadLog`).
        let log = AppModel.homeLoadLog
        _ = await Deadline.race(homeServerTimeout) {
            await withTaskGroup(of: Void.self) { group in
                for server in servers {
                    group.addTask {
                        let start = log.mark()
                        let answered = await ServerAddressRouter.shared.connect(server, transport: transport)
                        let url = ServerAddressRouter.shared.currentAddress(for: server)
                        let address = HomeLoadLog.address(url)
                        log.record(.launchConnect, server: server.name, since: start,
                                   outcome: answered ? "Answered at \(address)" : "No answer (\(address))",
                                   failed: !answered)
                    }
                }
            }
        }
    }
}
