import SwiftUI
import MangaCore
#if os(iOS)
import AuthenticationServices
#endif

/// Settings → Sync and Backup → Trackers: the active profile's AniList,
/// MyAnimeList, MangaUpdates and Hardcover accounts, and whether reading updates them (docs/TRACKERS.md).
struct TrackersSettingsView: View {
    @Environment(AppModel.self) private var model

    static let title = "Trackers"

    @State private var opened: TrackerService?

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                ForEach(model.availableTrackers) { service in
                    #if os(tvOS)
                    // A value row, so "Not Signed In" sits next to the
                    // chevron like other settings values (the system link's
                    // own chevron pushed it about 60 pt further in).
                    Button {
                        opened = service
                    } label: {
                        SettingsValueRow(title: service.displayName,
                                         value: Self.status(model.trackerAccount(service)),
                                         systemImage: TrackerSymbol.name(service))
                    }
                    .accessibilityIdentifier("trackers.\(service.rawValue)")
                    #else
                    NavigationLink {
                        TrackerAccountView(service: service)
                    } label: {
                        HStack {
                            Label(service.displayName, panelImage: TrackerSymbol.name(service))
                            Spacer()
                            Text(Self.status(model.trackerAccount(service)))
                                .foregroundStyle(Self.statusColor(model.trackerAccount(service)))
                                .lineLimit(1) // full-text: long-press menu
                                .fullTextMenu(Self.status(model.trackerAccount(service)))
                        }
                    }
                    .accessibilityIdentifier("trackers.\(service.rawValue)")
                    #endif
                }
            } header: {
                SettingsHeader("Accounts")
            } footer: {
                SettingsFooter("Each profile signs in separately. Sign-ins stay on this \(Platform.deviceName).")
            }

            Section {
                Toggle("Update Progress Automatically", isOn: $model.updatesTrackersAutomatically)
                    .accessibilityIdentifier("trackers.autoUpdate")
            } footer: {
                SettingsFooter("Finishing a chapter updates linked series. Progress never goes backwards, and paused, dropped or completed series are left alone.")
            }
        }
        .settingsPage(Self.title, systemImage: "chart.line.uptrend.xyaxis")
        .navigationDestination(item: $opened) { TrackerAccountView(service: $0) }
    }

    static func status(_ account: TrackerAccount?) -> String {
        guard let account else { return "Not Signed In" }
        return account.needsSignIn ? "Sign In Again" : account.userName
    }

    /// Signed in green, "Sign In Again" red, not signed in grey (a
    /// tracker is optional, so that isn't a warning). John, 2026-12-06.
    static func statusColor(_ account: TrackerAccount?) -> Color {
        guard let account else { return .secondary }
        return account.needsSignIn ? AppColor.errorText : AppColor.successText
    }
}

enum TrackerSymbol {
    static func name(_ service: TrackerService) -> String {
        switch service {
        case .aniList: return "list.bullet.rectangle"
        case .myAnimeList: return "books.vertical"
        case .mangaUpdates: return "checklist"
        case .hardcover: return "book.closed"
        }
    }
}

/// One tracker for the active profile: who is signed in, sign in, sign out.
struct TrackerAccountView: View {
    @Environment(AppModel.self) private var model
    let service: TrackerService

    @State private var confirmingSignOut = false
    @State private var signingIn = false
    @State private var problem: String?
    @State private var userName = ""
    @State private var password = ""
    #if os(iOS)
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    #endif

    var body: some View {
        let account = model.trackerAccount(service)
        Form {
            if let account {
                Section {
                    LabeledContent("Signed In As", value: account.userName)
                        .accessibilityIdentifier("tracker.account")
                    if account.needsSignIn {
                        LabeledContent("Status", value: "Signed out by \(service.displayName)")
                            .accessibilityIdentifier("tracker.status")
                    }
                } footer: {
                    if account.needsSignIn {
                        SettingsFooter("\(service.displayName) no longer accepts this sign-in. Sign in again; updates waiting to be sent are kept.")
                    }
                }
            }

            Section {
                if service.signsInWithPassword {
                    passwordRows(again: account != nil)
                } else if service.signsInWithCode {
                    NavigationLink {
                        TrackerCodeSignInView(service: service)
                    } label: {
                        RowActionLabel(account == nil ? "Sign In to \(service.displayName)" : "Sign In Again",
                                       systemImage: "person.crop.circle.badge.checkmark")
                    }
                    .accessibilityIdentifier("tracker.signIn")
                } else {
                    signInRow(again: account != nil)
                }
                if account != nil {
                    Button("Sign Out", role: .destructive) { confirmingSignOut = true }
                        .accessibilityIdentifier("tracker.signOut")
                }
            } footer: {
                if let problem {
                    SettingsFooter(problem).accessibilityIdentifier("tracker.problem")
                } else if service.signsInWithPassword {
                    SettingsFooter("Your password goes only to \(service.displayName), to sign in, and isn't saved. \(AppName.written) only reads and updates your reading lists." as String)
                } else if service.signsInWithCode {
                    SettingsFooter("You allow a code on \(service.displayName)'s website. \(AppName.written) marks the books and volumes you finish as read, and changes nothing else in your library." as String)
                } else {
                    #if os(iOS)
                    SettingsFooter("Opens \(service.displayName)'s sign-in page. \(AppName.written) only reads and updates your manga list." as String)
                    #else
                    SettingsFooter("You sign in on your phone: the Apple TV shows a code to scan. \(AppName.written) only reads and updates your manga list." as String)
                    #endif
                }
            }
        }
        .settingsPage(service.displayName, systemImage: TrackerSymbol.name(service))
        .confirmDestructive("Sign out of \(service.displayName)?", isPresented: $confirmingSignOut,
                            action: "Sign Out", actionID: "tracker.confirmSignOut",
                            message: "Series stay linked, so they pick up again if you sign back in.") {
            model.signOutOfTracker(service)
        }
    }

    @ViewBuilder
    private func passwordRows(again: Bool) -> some View {
        TextField("\(service.displayName) username", text: $userName)
            .textContentType(.username)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .accessibilityIdentifier("tracker.username")
            .characterLimit(.username, text: $userName)
            .settingsTextFieldRow()
        SecureField("Password", text: $password)
            .textContentType(.password)
            .accessibilityIdentifier("tracker.password")
            .characterLimit(.password, text: $password)
            .settingsTextFieldRow()
        Button {
            Task { await signInWithPassword() }
        } label: {
            HStack {
                Text(again ? "Sign In Again" : "Sign In")
                if signingIn {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(signingIn || userName.isEmpty || password.isEmpty)
        .accessibilityIdentifier("tracker.signIn")
    }

    private func signInWithPassword() async {
        problem = nil
        signingIn = true
        defer { signingIn = false }
        do {
            try await model.signInToMangaUpdates(userName: userName, password: password)
            userName = ""
            password = ""
        } catch {
            problem = ConnectionErrorText.message(for: error)
        }
    }

    @ViewBuilder
    private func signInRow(again: Bool) -> some View {
        let title = again ? "Sign In Again" : "Sign In to \(service.displayName)"
        #if os(tvOS)
        NavigationLink {
            TrackerPhoneSignInView(service: service)
        } label: {
            Label(title, panelImage: "qrcode")
        }
        .accessibilityIdentifier("tracker.signIn")
        #else
        Button {
            Task { await signIn() }
        } label: {
            HStack {
                RowActionLabel(title, systemImage: "person.crop.circle.badge.checkmark")
                if signingIn {
                    Spacer()
                    ProgressView()
                }
            }
        }
        .disabled(signingIn)
        .accessibilityIdentifier("tracker.signIn")
        #endif
    }

    #if os(iOS)
    private func signIn() async {
        let profile = model.activeProfile.id
        let attempt = model.beginTrackerSignIn(service, returnTo: .app)
        problem = nil
        signingIn = true
        defer { signingIn = false }
        do {
            let url = try attempt.authorizeURL(configuration: model.trackers.configuration)
            // Ephemeral: profiles share this device, so one person's tracker
            // login in the browser must not sign the next one in.
            let callback = try await webAuthenticationSession.authenticate(
                using: url, callbackURLScheme: TrackerConfiguration.appCallbackScheme,
                preferredBrowserSession: .ephemeral)
            let outcome = try attempt.accept(TrackerSignIn.parameters(in: callback))
            _ = try await model.completeTrackerSignIn(attempt, outcome: outcome, profile: profile)
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            // Closed the sheet: nothing to say.
        } catch {
            problem = ConnectionErrorText.message(for: error)
        }
    }
    #endif
}
