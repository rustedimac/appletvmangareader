import SwiftUI
import MangaCore

/// Signing in to Hardcover: a code to allow on its page, opened here on
/// iPhone and iPad, and on a phone from the Apple TV (a QR code, laid out
/// like `TrackerPhoneSignInView`). Waits for it while this page is open,
/// then goes back (docs/TRACKERS.md, "Sign-in").
struct TrackerCodeSignInView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let service: TrackerService

    @State private var code: HardcoverAuth.Code?
    @State private var problem: String?
    @State private var signedInAs: String?

    var body: some View {
        content
            .task { await signIn() }
    }

    private func signIn() async {
        let profile = model.activeProfile.id
        do {
            let code = try await model.trackers.beginHardcoverSignIn(isGuest: model.isGuest)
            self.code = code
            signedInAs = try await model.finishHardcoverSignIn(code, profile: profile).userName
            // A moment to read it, then back.
            try await Task.sleep(for: .seconds(2))
            dismiss()
        } catch {
            // Left the page: nothing to say.
            guard !Task.isCancelled else { return }
            code = nil
            problem = ConnectionErrorText.message(for: error)
        }
    }

    #if os(tvOS)
    private var content: some View {
        HStack(alignment: .top, spacing: Space.xxl) {
            Group {
                if let code, let qr = WiFiBackupView.qrImage(code.page.absoluteString) {
                    Image(uiImage: qr)
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 360, height: 360)
                        .accessibilityLabel("QR code for \(code.page.absoluteString)")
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
                } else if let code {
                    Text("Scan the code with a phone, or open \(address(code)) and type:")
                        .foregroundStyle(.secondary)
                    Text(code.user_code)
                        .font(.headline.monospaced()) // font-ok: a code to type, in monospaced SF
                        .accessibilityIdentifier("trackerSignIn.code")
                    Text("Allow \(AppName.written) there, and this Apple TV finishes signing in for \(model.activeProfile.name)." as String)
                        .font(AppFont.ui(.callout))
                        .foregroundStyle(.secondary)
                } else if let problem {
                    Text(problem).foregroundStyle(.secondary).accessibilityIdentifier("trackerSignIn.problem")
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: Size.formColumn, alignment: .leading)
            // focus-ok: only focus target, so Menu goes back; no highlight is drawn
            .focusable()
        }
        .padding(.top, Space.l)
    }

    /// "hardcover.app/link", short enough to type.
    private func address(_ code: HardcoverAuth.Code) -> String {
        (code.verification_uri.host ?? "") + code.verification_uri.path
    }
    #else
    private var content: some View {
        Form {
            Section {
                if let signedInAs {
                    Text("Signed in as \(signedInAs).")
                        .foregroundStyle(AppColor.successText)
                        .accessibilityIdentifier("trackerSignIn.done")
                } else if let code {
                    LabeledContent("Code", value: code.user_code)
                        .accessibilityIdentifier("trackerSignIn.code")
                    Link(destination: code.page) {
                        RowActionLabel("Open \(service.displayName)", systemImage: "safari")
                    }
                    .accessibilityIdentifier("trackerSignIn.open")
                } else if let problem {
                    Text(problem)
                        .foregroundStyle(.secondary)
                        .settingsInfoText()
                        .accessibilityIdentifier("trackerSignIn.problem")
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                }
            } footer: {
                if code != nil, signedInAs == nil {
                    SettingsFooter("Check that \(service.displayName) shows the same code, allow \(AppName.written), then come back here." as String)
                }
            }
        }
        .settingsPage("Sign In to \(service.displayName)", systemImage: TrackerSymbol.name(service))
    }
    #endif
}
