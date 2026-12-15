#if os(tvOS)
import SwiftUI
import MangaCore

/// Apple TV tracker sign-in from a phone: while this screen is open the
/// Apple TV serves a page on the local network (`TrackerPhoneSignInServer`)
/// that sends the phone to AniList or MyAnimeList, and the result comes
/// back here through the bridge page. Same layout as "Set Up from Your
/// Phone" (`PhoneSetupView`).
struct TrackerPhoneSignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let service: TrackerService

    @State private var server: TrackerPhoneSignInServer?
    @State private var address: String?
    @State private var problem: String?
    @State private var signedInAs: String?

    private var allowText: String {
        "Sign in on \(service.displayName)'s page and allow \(AppName.written). The phone comes back to this Apple TV, which finishes signing in for \(model.activeProfile.name)."
    }

    var body: some View {
        HStack(alignment: .top, spacing: Space.xxl) {
            Group {
                if let address, let qr = WiFiBackupView.qrImage(address) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 360, height: 360)
                        .accessibilityLabel("QR code for \(address)")
                        .accessibilityIdentifier("trackerSignIn.qr")
                } else {
                    RoundedRectangle(cornerRadius: Radius.card).fill(.quaternary).frame(width: 360, height: 360)
                }
            }

            VStack(alignment: .leading, spacing: Space.m) {
                Text("Sign In to \(service.displayName)").font(AppFont.ui(.title3))
                if let signedInAs {
                    Text("Signed in as \(signedInAs).")
                        .foregroundStyle(AppColor.successText)
                        .accessibilityIdentifier("trackerSignIn.done")
                } else if let address {
                    Text("On a phone on the same network, scan the code or open:")
                        .foregroundStyle(.secondary)
                    Text(address)
                        .font(.headline.monospaced()) // font-ok: a code to type, in monospaced SF
                        .accessibilityIdentifier("trackerSignIn.address")
                    Text(allowText)
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                        .accessibilityLabel(AppName.spoken(allowText))
                } else if let problem {
                    Text(problem).foregroundStyle(.secondary).accessibilityIdentifier("trackerSignIn.problem")
                } else {
                    ProgressView()
                }
                Text("The page stops working when you leave this screen.")
                    .font(TextStyle.detail)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: Size.formColumn, alignment: .leading)
            // focus-ok: only focus target, so Menu goes back; no highlight is drawn
            .focusable()
        }
        .padding(.top, Space.l)
        .task { await start() }
        .onDisappear {
            server?.stop()
            server = nil
        }
    }

    private func start() async {
        guard server == nil else { return }
        let profile = model.activeProfile.id
        let model = self.model
        let server = TrackerPhoneSignInServer(configuration: model.trackers.configuration) { attempt, outcome in
            do {
                let account = try await model.completeTrackerSignIn(attempt, outcome: outcome, profile: profile)
                await MainActor.run { signedInAs = account.userName }
                Task { @MainActor in
                    // Leave the phone's request time to finish and the
                    // person a moment to read it, then go back.
                    try? await Task.sleep(for: .seconds(2))
                    dismiss()
                }
                return .success("Signed in to \(attempt.service.displayName) as \(account.userName). You can close this page.")
            } catch {
                return .failure(error)
            }
        }
        do {
            let port = try await server.start()
            self.server = server
            guard let ip = LocalNetworkAddress.ipv4().first,
                  let url = URL(string: "http://\(ip):\(port)/\(server.code)/") else {
                problem = "This Apple TV isn't on a network right now."
                server.stop()
                return
            }
            server.begin(model.beginTrackerSignIn(service, returnTo: .localNetwork(url)))
            address = url.absoluteString
        } catch {
            problem = "Couldn't start the sign-in page: \(ConnectionErrorText.message(for: error))"
        }
    }
}
#endif
