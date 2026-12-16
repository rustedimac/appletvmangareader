import SwiftUI
import CoreImage.CIFilterBuiltins
import Observation
import MangaCore

/// Serves the backup page on the local network while this screen is open.
struct WiFiBackupView: View {
    @Environment(AppModel.self) private var model
    @State private var server: BackupWebServer?
    @State private var address: String?
    @State private var problem: String?
    @State private var restores = RestoreLog()

    var body: some View {
        HStack(alignment: .top, spacing: 80) {
            Group {
                if let address, let qr = Self.qrImage(address) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 360, height: 360)
                        .accessibilityLabel("QR code for \(address)")
                        .accessibilityIdentifier("backup.qr")
                } else {
                    RoundedRectangle(cornerRadius: Radius.card).fill(.quaternary).frame(width: 360, height: 360)
                }
            }

            VStack(alignment: .leading, spacing: 24) {
                Text("Back Up and Restore over Wi‑Fi").font(AppFont.ui(.title3))
                if let address {
                    Text("On a phone or computer on the same network, scan the code or open:")
                        .foregroundStyle(.secondary)
                    Text(address)
                        .font(.headline.monospaced()) // font-ok: a code to type, in monospaced SF
                        .accessibilityIdentifier("backup.address")
                    Text("You can download a backup file there, or upload one to restore. Restoring merges: nothing is deleted, the furthest reading position wins, and settings take the backup's values. Logins and API keys aren't included.")
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                } else if let problem {
                    Text(problem).foregroundStyle(.secondary).accessibilityIdentifier("backup.problem")
                } else {
                    ProgressView()
                }
                if let lastRestore = restores.last {
                    Label(lastRestore, panelImage: "checkmark.circle")
                        .accessibilityIdentifier("backup.restored")
                }
                Text("The page stops working when you leave this screen.")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: Size.formColumn, alignment: .leading)
            // focus-ok: only focus target, so Menu goes back; no highlight is drawn
            .focusable()
        }
        .padding(.top, 40)
        .task { await start() }
        .alert("Restore from This Backup?", isPresented: Binding(
            get: { restores.asking != nil },
            // The buttons answer: SwiftUI may close the alert before a
            // button's action runs, and a "no" here would beat the Restore.
            set: { _ in })) {
            Button("Restore") { restores.reply(true) }
                .accessibilityIdentifier("backup.confirmRestore")
            Button("Cancel", role: .cancel) { restores.reply(false) }
        } message: {
            Text("A backup was uploaded from another device. It would add or change: \(restores.asking ?? "").")
        }
        .onDisappear {
            restores.reply(false)
            server?.stop()
            server = nil
        }
    }

    private func start() async {
        guard server == nil else { return }
        let model = self.model
        let restores = self.restores
        let server = BackupWebServer(
            export: { await MainActor.run { model.exportBackup() } },
            restore: { data in
                // Parsed here, off the main thread: an upload can be 8 MB.
                let records: [SyncRecord]
                do { records = try MangaBackup.parse(data) } catch { return .failure(error) }
                let patch = await MainActor.run { model.restorePatch(records) }
                guard !patch.records.isEmpty else { return .success(MangaBackup.summary(SyncApplyEffects())) }
                // Anyone on the Wi-Fi with the code can upload, so the
                // person at the TV says yes first.
                guard await restores.confirm(MangaBackup.preview(patch)) else {
                    return .failure(MangaBackup.BackupError.declined)
                }
                return await MainActor.run {
                    let summary = model.applyRestore(patch)
                    restores.last = "Restored: \(summary)"
                    return .success(summary)
                }
            })
        do {
            let port = try await server.start()
            self.server = server
            guard let ip = LocalNetworkAddress.ipv4().first else {
                problem = "This Apple TV isn't on a network right now."
                server.stop()
                return
            }
            address = "http://\(ip):\(port)/\(server.code)/"
        } catch {
            problem = "Couldn't start the backup page: \(error.localizedDescription)"
        }
    }

    @MainActor @Observable
    final class RestoreLog {
        var last: String?
        /// The changes an upload would make, while the TV asks about them.
        var asking: String?
        private var answer: CheckedContinuation<Bool, Never>?

        /// Asks on screen; false when turned down or the screen closes.
        func confirm(_ changes: String) async -> Bool {
            answer?.resume(returning: false)
            return await withCheckedContinuation { c in
                answer = c
                asking = changes
            }
        }

        func reply(_ yes: Bool) {
            asking = nil
            answer?.resume(returning: yes)
            answer = nil
        }
    }

    static func qrImage(_ string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
