import SwiftUI
import MangaCore
#if os(iOS)
import AuthenticationServices
#endif

/// Settings → Sync and Backup → Trackers: the active profile's AniList and
/// MyAnimeList accounts, and whether reading updates them (docs/TRACKERS.md).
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
                SettingsFooter("Each profile signs in to its own accounts. Sign-ins stay in this \(Platform.deviceName)'s Keychain and aren't synced or backed up.")
            }

            Section {
                Toggle("Update Progress Automatically", isOn: $model.updatesTrackersAutomatically)
                    .accessibilityIdentifier("trackers.autoUpdate")
            } footer: {
                SettingsFooter("When you finish a chapter, the series moves forward on your tracker if it's linked there. It never goes backwards, and paused, dropped or completed series are left alone.")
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
        }
    }
}

/// One tracker for the active profile: who is signed in, sign in, sign out.
struct TrackerAccountView: View {
    @Environment(AppModel.self) private var model
    let service: TrackerService

    @State private var confirmingSignOut = false
    #if os(iOS)
    @Environment(\.webAuthenticationSession) private var webAuthenticationSession
    @State private var signingIn = false
    @State private var problem: String?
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
                signInRow(again: account != nil)
                if account != nil {
                    Button("Sign Out", role: .destructive) { confirmingSignOut = true }
                        .accessibilityIdentifier("tracker.signOut")
                }
            } footer: {
                #if os(iOS)
                if let problem {
                    SettingsFooter(problem).accessibilityIdentifier("tracker.problem")
                } else {
                    SettingsFooter("Opens \(service.displayName)'s sign-in page. \(AppName.written) only reads and updates your manga list." as String)
                }
                #else
                SettingsFooter("You sign in on your phone: the Apple TV shows a code to scan. \(AppName.written) only reads and updates your manga list." as String)
                #endif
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
