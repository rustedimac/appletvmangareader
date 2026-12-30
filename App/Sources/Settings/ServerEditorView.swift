import SwiftUI
import MangaCore
#if os(iOS)
import UniformTypeIdentifiers
#endif

/// One server's settings, behind the parental PIN: from Settings' lists and
/// from the server's library.
struct ServerSettingsGate: View {
    let server: ServerConfig

    var body: some View {
        PINGate(reason: "Enter the parental PIN to change \(server.kind == .folder ? "folders" : "servers").") {
            #if os(iOS)
            // Books has no address to edit: its own page.
            if BooksLibrary.isBooks(server) { BooksSettingsView(server: server) } else { editor }
            #else
            editor
            #endif
        }
    }

    @ViewBuilder
    private var editor: some View {
        if server.kind == .freeLibrary {
            FreeLibrarySettingsView(server: server)
        } else {
            ServerEditorView(editing: server)
        }
    }
}

extension View {
    /// Asks before `server` is removed for good, the same wherever it's removed.
    func confirmRemoval(of server: ServerConfig?, isPresented: Binding<Bool>, removed: @escaping () -> Void = {}) -> some View {
        modifier(RemovesServer(server: server, isPresented: isPresented, removed: removed))
    }
}

private struct RemovesServer: ViewModifier {
    @Environment(AppModel.self) private var model
    let server: ServerConfig?
    @Binding var isPresented: Bool
    let removed: () -> Void

    func body(content: Content) -> some View {
        content.confirmDestructive(question.title, isPresented: $isPresented, action: question.action, actionID: question.id, message: question.message) {
            if let server { model.removeServer(server) }
            removed()
        }
    }

    private var question: (title: String, action: String, id: String, message: String) {
        #if os(iOS)
        if let server, BooksLibrary.isBooks(server) {
            return ("Remove Books?", "Remove and Delete Books", "books.confirmRemove",
                    "Its books are deleted from this \(Platform.deviceName). The originals in other apps stay where they are. Favorites, bookmarks, highlights, drawings, tracker links and progress for its books are removed from every profile for good. Saved words stay, without their page and picture.")
        }
        #endif
        if server?.kind == .freeLibrary {
            return ("Remove the Free Library?", "Remove", "freeLibrary.confirmRemove",
                    "Favorites, bookmarks, highlights, drawings, tracker links and progress for Free Library titles are removed from every profile for good. Saved words stay, without their page and picture.")
        }
        return ("Remove \(server?.name ?? "server")?", "Remove", "serverEditor.confirmRemove",
                "Every profile's favorites, bookmarks, highlights, drawings, tracker links, local progress, downloads and logins for this server are removed for good. Saved words stay, without their page and picture. Nothing on the server changes.")
    }
}

/// Add or edit a server, and the active profile's login, sync setting and
/// which libraries/categories to import from it. The checklist appears once
/// a connection test succeeds (and right away when editing).
///
/// The only screen with a Save button: Save tests the address and login and
/// stores the credential (docs/DESIGN_GUIDE.md, "No Save buttons").
struct ServerEditorView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.verticalSizeClass) private var verticalSizeClass
    #endif

    let editing: ServerConfig?
    /// The type a new server starts on (Settings > Folders' Add Folder
    /// starts on a folder).
    var kind: ServerKind? = nil
    @State private var draft = ServerDraft(kavitaMethod: .password)
    @State private var loaded = false
    @State private var test: TestState = .idle
    /// The newest connection test: an older one finishing late doesn't
    /// overwrite its result.
    @State private var testRun = UUID()
    @State private var saving = false
    @State private var saveError: String?
    @State private var confirmingRemove = false
    @State private var categories: CategoryLoad = .idle
    /// The id a new server gets, kept for the whole visit so connection
    /// tests and the save use the same one.
    @State private var newServerID = UUID()
    /// "Available To": false = All Users (the default for a new server),
    /// true = only the active profile. Saved with the server.
    @State private var onlyForMe = false
    /// Suwayomi with several profiles: the one profile that syncs (nil: none).
    @State private var progressOwner: UUID?
    /// iOS: the Files folder picker is up.
    @State private var pickingFolder = false
    /// iOS: why the picked folder couldn't be kept.
    @State private var folderPickError: String?

    enum TestState: Equatable {
        case idle, running, success(String), failure(String)
    }

    var body: some View {
        Form {
            if editing == nil {
                Section(settingsHeader: "Server Type") {
                    kindPicker
                }
            }

            #if os(iOS)
            if draft.kind == .folder { folderPickerSection }
            #endif

            Section {
                TextField("Name (optional)", text: $draft.name)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("serverEditor.name")
                    .characterLimit(.serverName, text: $draft.name, identifier: "serverEditor.name")
                    .settingsTextFieldRow()
                if !draft.isLocalFolder {
                    TextField(addressPrompt,
                              text: $draft.address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        // Tidy the address only when typing is done, never per keystroke.
                        .onSubmit { draft.absorbOPDS() }
                        .accessibilityIdentifier("serverEditor.address")
                        .characterLimit(.address, text: $draft.address)
                        .settingsTextFieldRow()
                }
            } header: {
                SettingsHeader(addressHeader)
            } footer: {
                if !draft.isLocalFolder {
                    SettingsFooter(ServerDraft.addressHelp(for: draft.kind))
                        .accessibilityIdentifier("serverEditor.addressHelp")
                }
            }

            if !draft.isLocalFolder {
                Section {
                    switch draft.kind {
                    case .kavita:
                        // Not a system `Picker`: on tvOS its pushed list of
                        // choices came up blank inside this page (2026-11-28).
                        SettingsPicker("Sign In With", selection: $draft.kavitaMethod,
                                       options: ServerDraft.SignInMethod.choices(for: .kavita),
                                       systemImage: "person.badge.key") { $0.title(for: .kavita) }
                            .accessibilityIdentifier("serverEditor.kavitaMethod")
                        if draft.kavitaMethod == .password {
                            TextField("Kavita username", text: $draft.username)
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("serverEditor.username")
                                .characterLimit(.username, text: $draft.username)
                                .settingsTextFieldRow()
                            SecureField(draft.existing?.username == nil ? "Password" : "Password (to sign in again)",
                                        text: $draft.password)
                                .textContentType(.password)
                                .accessibilityIdentifier("serverEditor.password")
                                .characterLimit(.password, text: $draft.password)
                                .settingsTextFieldRow()
                        } else {
                            SecureField("API key", text: $draft.apiKey)
                                .textInputAutocapitalization(.never)
                                .onSubmit { draft.absorbOPDS() }
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("serverEditor.apiKey")
                                .characterLimit(.apiKey, text: $draft.apiKey)
                                .settingsTextFieldRow()
                        }
                    case .komga, .stump:
                        SettingsPicker("Sign In With", selection: $draft.komgaMethod,
                                       options: ServerDraft.SignInMethod.choices(for: draft.kind),
                                       systemImage: "person.badge.key") { $0.title(for: draft.kind) }
                            .accessibilityIdentifier("serverEditor.\(draft.kind.rawValue)Method")
                        if draft.komgaMethod == .apiKey {
                            TextField("API key", text: $draft.apiKey)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("serverEditor.apiKey")
                                .characterLimit(.apiKey, text: $draft.apiKey)
                                .settingsTextFieldRow()
                        } else {
                            TextField(draft.kind == .komga ? "Email" : "Username", text: $draft.username)
                                .keyboardType(draft.kind == .komga ? .emailAddress : .default)
                                .textContentType(.username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .accessibilityIdentifier("serverEditor.username")
                                .characterLimit(.username, text: $draft.username)
                                .settingsTextFieldRow()
                            SecureField("Password", text: $draft.password)
                                .textContentType(.password)
                                .accessibilityIdentifier("serverEditor.password")
                                .characterLimit(.password, text: $draft.password)
                                .settingsTextFieldRow()
                        }
                    case .suwayomi, .opds, .calibre, .folder:
                        TextField("Username (optional)", text: $draft.username)
                            .textContentType(.username)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("serverEditor.username")
                            .characterLimit(.username, text: $draft.username)
                            .settingsTextFieldRow()
                        SecureField("Password (optional)", text: $draft.password)
                            .textContentType(.password)
                            .accessibilityIdentifier("serverEditor.password")
                            .characterLimit(.password, text: $draft.password)
                            .settingsTextFieldRow()
                    case .freeLibrary:
                        EmptyView()
                    }
                } header: {
                    SettingsHeader("Sign-In for \(model.activeProfile.name)")
                } footer: {
                    SettingsFooter(loginFooter)
                        .accessibilityIdentifier("serverEditor.loginFooter")
                }
            }

            // On iPhone and iPad the device is the keyboard (docs/IOS.md §1).
            #if os(tvOS)
            Section {
                SettingsLink {
                    PhoneSetupView(context: PhoneSetupHTTP.Context(draft: draft, kindLocked: editing != nil),
                                   saveLabel: editing == nil ? "Add Server" : "Save",
                                   receive: receiveFromPhone)
                } label: {
                    Label("Set Up from Your Phone", panelImage: "qrcode")
                }
                .accessibilityIdentifier("serverEditor.phoneSetup")
            } footer: {
                SettingsFooter("Type the address and login on your phone instead.")
            }
            #endif

            if !draft.isLocalFolder {
                Section {
                    ForEach(Array(draft.alternateAddresses.indices), id: \.self) { index in
                        TextField("Address \(index + 2), e.g. https://manga.example.com", text: alternateBinding(index))
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .accessibilityIdentifier("serverEditor.altAddress.\(index)")
                            .characterLimit(.address, text: alternateBinding(index))
                            .settingsTextFieldRow()
                    }
                    if draft.canAddAlternateAddress {
                        Button {
                            draft.alternateAddresses.append("")
                        } label: {
                            Label("Add Another Address", panelImage: "plus")
                        }
                        .accessibilityIdentifier("serverEditor.addAddress")
                    }
                } header: {
                    SettingsHeader("Other Addresses")
                } footer: {
                    SettingsFooter("Tried in order when the first doesn't answer, such as an address for away from home. Clear one to remove it.")
                }
            }

            if draft.kind.canSyncProgress {
                Section {
                    if picksProgressOwner {
                        // Suwayomi keeps one progress per server: one profile
                        // owns it. A picker, so no rows appear above it.
                        SettingsPicker("Sync Progress With", selection: $progressOwner, options: ownerOptions,
                                       systemImage: "arrow.triangle.2.circlepath") { id in
                            id.flatMap { id in model.state.profiles.first { $0.id == id }?.name } ?? "Off"
                        }
                        .accessibilityIdentifier("serverEditor.syncOwner")
                    } else {
                        Toggle("Sync Reading Progress", isOn: $draft.syncProgress)
                            .accessibilityIdentifier("serverEditor.sync")
                    }
                } footer: {
                    SettingsFooter(syncFooter)
                }
            }

            if model.showsProfiles {
                scopeSection
            } else if let editing {
                // One person's device (Shared Device off): no "Available
                // To", and a saved server's scope is kept as it is.
                Section {
                    Toggle("Show This Server", isOn: Binding(
                        get: { !model.isServerTurnedOff(editing) },
                        set: { model.setServerTurnedOff(!$0, editing) }))
                        .accessibilityIdentifier("serverEditor.turnedOn")
                } footer: {
                    SettingsFooter("Hides this server's series without removing the server.")
                }
            }

            if categories != .idle {
                Section {
                    CategoryChecklist(kind: draft.kind, load: $categories, retry: { loadCategories() })
                } header: {
                    SettingsHeader("\(draft.kind.categoryNoun) to Import")
                } footer: {
                    if let footer = CategoryChecklist.footer(kind: draft.kind, load: categories) { SettingsFooter(footer) }
                }
            }

            Section {
                Button {
                    runTest()
                } label: {
                    HStack {
                        Text("Test Connection")
                        Spacer()
                        testStatus
                    }
                }
                // Enabled once there's an address, so focus can always move
                // down to Save and Remove; a missing login shows its message.
                .disabled(draft.resolvedURL == nil || test == .running || saving)
                .accessibilityIdentifier("serverEditor.test")

                Button {
                    save { dismiss() }
                } label: {
                    HStack {
                        Text(editing == nil ? "Add Server" : "Save")
                        if saving { Spacer(); ProgressView() }
                    }
                }
                .disabled(!draft.isValid || saving || categories.selection?.canSave == false)
                .accessibilityIdentifier("serverEditor.save")

                if editing != nil {
                    Button("Remove Server", role: .destructive) { confirmingRemove = true }
                        .accessibilityIdentifier("serverEditor.remove")
                }
            } footer: {
                if let message = draft.validationMessage, !draft.address.isEmpty {
                    SettingsFooter(message)
                } else if let saveError {
                    SettingsFooter(saveError).foregroundStyle(AppColor.errorText)
                        .accessibilityIdentifier("serverEditor.error")
                } else if case .failure(let message) = test {
                    SettingsFooter(message).foregroundStyle(AppColor.errorText)
                } else if case .success(let message) = test {
                    SettingsFooter(message)
                }
            }
        }
        .settingsPage(editing?.name ?? "Add Server", systemImage: "server.rack")
        .onAppear(perform: load)
        // The result is a line under the buttons: say it too.
        .onChange(of: test) { _, now in
            switch now {
            case .success(let message), .failure(let message): AccessibilityNotification.Announcement(message).post()
            default: break
            }
        }
        .onChange(of: draft.address) { _, _ in
            // Never rewrite the field here: this runs on every keystroke, and
            // splitting an OPDS URL mid-typing ate "/api/opds/" (2026-11-25).
            // `resolvedURL`/`resolvedAPIKey` read a full OPDS URL as it is.
            connectionChanged()
        }
        .onChange(of: draft.kind) { _, _ in connectionChanged() }
        .onChange(of: draft.alternateAddresses) { _, _ in connectionChanged() }
        .onChange(of: categories) { _, new in applyCategoriesLive(new) }
        .onChange(of: draft.apiKey) { _, _ in connectionChanged() }
        .onChange(of: draft.username) { _, _ in connectionChanged() }
        .onChange(of: draft.password) { _, _ in connectionChanged() }
        .onChange(of: draft.kavitaMethod) { _, _ in connectionChanged() }
        .onChange(of: draft.komgaMethod) { _, _ in connectionChanged() }
        .confirmRemoval(of: editing, isPresented: $confirmingRemove) { dismiss() }
        #if targetEnvironment(macCatalyst)
        // Not while it's being saved: "Don't Save" couldn't stop that.
        .modifier(MacAsksToSave(isChanged: !saving && (editing == nil ? ![draft.name, draft.address, draft.username, draft.password, draft.apiKey].allSatisfy(\.isEmpty)
                                    : opened != nil && opened != Entered(draft: draft, onlyForMe: onlyForMe, progressOwner: progressOwner)),
                                isNew: editing == nil, canSave: draft.isValid && categories.selection?.canSave != false, save: save))
        #endif
    }

    /// What Save saves of the form.
    private struct Entered: Equatable {
        let draft: ServerDraft, onlyForMe: Bool, progressOwner: UUID?
    }
    /// As the page opened.
    @State private var opened: Entered?

    @ViewBuilder private var testStatus: some View {
        switch test {
        case .idle: EmptyView()
        case .running: ProgressView()
        case .success: Image(panelName: "checkmark.circle.fill").foregroundStyle(AppColor.successText)
        case .failure: Image(panelName: "xmark.octagon.fill").foregroundStyle(AppColor.errorText)
        }
    }

    private var loginFooter: String {
        switch draft.kind {
        case .kavita:
            if let user = draft.existing?.username, draft.keepsExistingLogin || draft.kavitaMethod == .apiKey {
                return "Signed in as \(user). Each profile can sign in as its own Kavita user."
            }
            return draft.kavitaMethod == .password
                ? "Progress follows this Kavita user. The password isn't saved; the app keeps an \"\(KavitaClient.authKeyName)\" auth key you can revoke in Kavita."
                : "Each profile can sign in as its own Kavita user."
        case .komga:
            return draft.komgaMethod == .apiKey
                ? "Make a key in Komga → Account Settings → API Keys."
                : "The email and password you sign in to Komga with. Each profile can use its own Komga user."
        case .stump:
            return draft.komgaMethod == .apiKey
                ? "Make a key in Stump → Settings → API Keys."
                : "The username and password you sign in to Stump with. Each profile can use its own Stump user."
        case .suwayomi:
            return "Only needed if your Suwayomi server has a login turned on."
        case .opds:
            return "Only needed if the catalog asks for a login."
        case .calibre:
            return "Only needed if Calibre's content server requires a login."
        case .folder:
            return "The account that can read this share on the NAS or computer. Leave empty for a guest share."
        case .freeLibrary:
            return "The Free Library needs no login."
        }
    }

    /// Who has the server, and whether this profile shows it (Shared
    /// Device on, and always on tvOS).
    private var scopeSection: some View {
        Section {
            SettingsPicker("Available To", selection: $onlyForMe, options: [false, true],
                           systemImage: "person.2") { $0 ? "Only \(model.activeProfile.name)" : "All Users" }
                .accessibilityIdentifier("serverEditor.scope")
            if let editing {
                // Applies right away for this profile only, like the
                // library checklist when editing.
                Toggle("Show for \(model.activeProfile.name)", isOn: Binding(
                    get: { !model.isServerTurnedOff(editing) },
                    set: { model.setServerTurnedOff(!$0, editing) }))
                    .accessibilityIdentifier("serverEditor.turnedOn")
            }
        } footer: {
            SettingsFooter(scopeFooter)
                .accessibilityIdentifier("serverEditor.scopeFooter")
        }
    }

    private var scopeFooter: String {
        let name = model.activeProfile.name
        var text: String
        if onlyForMe {
            text = "Only \(name) can see it. It's removed with \(name)'s profile."
            if editing?.isShared == true {
                text += " Everyone else loses it when you save."
            }
        } else {
            text = "Everyone on this \(Platform.deviceName) sees it, with their own login."
        }
        if editing != nil {
            text += " Turn off \"Show for \(name)\" to hide it from \(name) only."
        }
        return text
    }

    private var syncFooter: String {
        switch draft.kind {
        case .kavita:
            return "Kavita keeps progress per user, so this is normally on."
        case .komga:
            return "Komga keeps progress per user, so this is normally on."
        case .stump:
            return "Stump keeps progress per user, so this is normally on."
        case .opds:
            return "OPDS catalogs can't store reading progress, so it's kept on this \(Platform.deviceName)."
        case .calibre:
            return "Calibre can't store it, so progress is kept on this \(Platform.deviceName)."
        case .folder:
            return "Plain folders can't store reading progress, so it's kept on this \(Platform.deviceName)."
        case .suwayomi:
            guard picksProgressOwner else {
                return "Suwayomi keeps one progress for the whole server, so only one profile syncs. Others keep theirs in the app."
            }
            return "Suwayomi keeps one progress for the whole server, so only one profile syncs. Others keep theirs in the app."
        case .freeLibrary:
            return "The Free Library keeps progress on this \(Platform.deviceName)."
        }
    }

    /// The server types as segments; on an iPhone in portrait seven don't
    /// fit ("Suwayomi" was cut off), so it's a menu row there, as Apple
    /// suggests for more than five segments. Landscape has room for them. Picking another type empties
    /// the form (switchKind); on the Mac the name and address stay.
    @ViewBuilder private var kindPicker: some View {
        #if os(iOS)
        if horizontalSizeClass == .compact && verticalSizeClass != .compact {
            MenuValueRow(title: "Type",
                         choices: ServerKind.userAddable.map { MenuChoice(id: $0, title: $0.displayName) },
                         selected: draft.kind, pick: { draft.switchKind(to: $0, keepsAddress: Platform.isMac) },
                         identifier: "serverEditor.kind", formRow: true)
        } else {
            kindSegments
        }
        #else
        kindSegments
        #endif
    }

    private var kindSegments: some View {
        #if os(tvOS)
        _ = Self.segmentsFitTheirNames
        #endif
        return Picker("Type", selection: Binding(get: { draft.kind },
                                                 set: { draft.switchKind(to: $0, keepsAddress: Platform.isMac) })) {
            ForEach(ServerKind.userAddable) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.segmented)
        .accessibilityIdentifier("serverEditor.kind")
        .settingsSegmentedRow(ownSection: true)
    }

    #if os(tvOS)
    /// Segments as wide as their names: seven of equal width cut off
    /// "Suwayomi". This is Apple TV's only segmented control. Set before it
    /// is first made, as in Collection's bar.
    private static let segmentsFitTheirNames: Void = {
        UISegmentedControl.appearance().apportionsSegmentWidthsByContent = true
    }()
    #endif

    private var addressHeader: String {
        guard draft.kind == .folder else { return "\(draft.kind.displayName) Server" }
        return draft.isLocalFolder ? "Server Name" : "Network Share"
    }

    #if os(iOS)
    /// iPhone/iPad: a folder from the Files app (which also reaches iCloud
    /// Drive, USB drives and SMB servers connected in Files), or the app's
    /// own folder there. Apple TV has no Files app, so it uses an SMB or WebDAV
    /// address only.
    @ViewBuilder private var folderPickerSection: some View {
        Section {
            if let url = draft.resolvedURL, draft.isLocalFolder {
                let folderName = url == LocalFolderAccess.onThisDeviceURL ? "\(AppName.written) Folder" : url.lastPathComponent
                // One element read as the name: the folder symbol's own
                // label ("Move") isn't read.
                Label(folderName, panelImage: "folder")
                    .lineLimit(1) // full-text: long-press menu
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(AppName.spoken(folderName))
                    .accessibilityIdentifier("serverEditor.folderName")
                    .fullTextMenu(folderName)
            }
            Button(draft.isLocalFolder ? "Choose Another Folder…" : Platform.isMac ? "Choose a Folder…" : "Choose a Folder in Files…") { pickingFolder = true }
                .accessibilityIdentifier("serverEditor.chooseFolder")
            // On the Mac that folder is inside the app's sandbox, out of reach in Finder.
            if !Platform.isMac, draft.resolvedURL != LocalFolderAccess.onThisDeviceURL {
                Button("Use the App's Own Folder") {
                    draft.address = LocalFolderAccess.onThisDeviceURL.absoluteString
                    if draft.name.isEmpty { draft.name = onThisDeviceName }
                }
                .accessibilityIdentifier("serverEditor.onThisDevice")
            }
            if draft.isLocalFolder {
                Button("Use a Network Address Instead") {
                    draft.address = ""
                    if draft.name == onThisDeviceName { draft.name = "" }
                }
                .accessibilityIdentifier("serverEditor.useWebDAV")
            }
        } header: {
            SettingsHeader("Folder")
        } footer: {
            Text(folderFooter)
                .font(TextStyle.fineDetail)
                .accessibilityIdentifier("serverEditor.folderFooter")
        }
        .fileImporter(isPresented: $pickingFolder, allowedContentTypes: [.folder]) { result in
            guard case .success(let url) = result else { return }
            if FolderBookmarks.save(url, for: serverID) {
                draft.address = url.absoluteString
                folderPickError = nil
            } else {
                folderPickError = "That folder can't be kept. Pick a folder on this \(Platform.deviceName), in iCloud Drive or on a connected server."
            }
        }
    }

    private var onThisDeviceName: String { "On This \(Platform.deviceName)" }

    private var folderFooter: String {
        if let folderPickError { return folderPickError }
        if draft.resolvedURL == LocalFolderAccess.onThisDeviceURL {
            return "Put books in Files → On My \(Platform.deviceName) → \(AppName.written), or drag them there from a computer in Finder. Each folder becomes a library or a series."
        }
        if draft.isLocalFolder {
            return "Each folder in it becomes a library or a series. Progress is kept on this \(Platform.deviceName)."
        }
        return "Pick a folder\(Platform.isMac ? "" : " in Files"), a USB drive or a connected NAS. Or type an smb:// or WebDAV address below."
    }
    #endif

    private var addressPrompt: String {
        switch draft.kind {
        case .kavita: return "Address, e.g. kavita.local:5000"
        case .komga: return "Address, e.g. komga.local:25600"
        case .stump: return "Address, e.g. stump.local:10801"
        case .suwayomi: return "Address, e.g. suwayomi.local:4567"
        case .opds: return "Catalog URL or address, e.g. books.local:8083/opds"
        case .calibre: return "Address, e.g. calibre.local:8080"
        case .folder: return "Address, e.g. smb://nas.local/manga"
        case .freeLibrary: return ""
        }
    }

    /// Suwayomi on a device with profiles picks one owner of its progress.
    private var picksProgressOwner: Bool { draft.kind == .suwayomi && model.showsProfiles }

    /// Off, then whoever has the server.
    private var ownerOptions: [UUID?] {
        let people = onlyForMe ? [model.activeProfile] : model.state.profiles
        return [nil] + people.map(\.id)
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if editing == nil, let kind { draft.switchKind(to: kind) }
        if editing == nil, let prefill = UITestingSeed.serverEditorPrefill {
            // Stands in for a paste, which the simulator can't do.
            draft.kind = prefill.kind
            draft.address = prefill.address
            draft.apiKey = prefill.apiKey
            if prefill.kind == .kavita, !prefill.apiKey.isEmpty { draft.kavitaMethod = .apiKey }
        }
        if let editing {
            // A server whose profile is gone counts as everyone's.
            onlyForMe = model.onlyForName(editing) != nil
            draft = ServerDraft(editing: editing, credential: model.credential(for: editing),
                                syncProgress: model.syncsProgress(to: editing.id))
            progressOwner = model.state.progressOwner(of: editing.id)
            savedConnectionKey = connectionKey
            if draft.isValid { loadCategories() }
        } else {
            progressOwner = model.activeProfile.id // like a new server always did
        }
        opened = Entered(draft: draft, onlyForMe: onlyForMe, progressOwner: progressOwner)
    }

    /// The address and login the edited server was saved with.
    @State private var savedConnectionKey: String?

    /// For a server that's already saved, ticks apply as they change, the
    /// same as on the Library tab's picker, so leaving without Save keeps
    /// them. Only while the address and login are the saved ones: a checklist
    /// loaded for a different address waits for Save, which validates it.
    private func applyCategoriesLive(_ load: CategoryLoad) {
        guard let editing, savedConnectionKey != nil, categoriesKey == savedConnectionKey,
              let selection = load.selection, selection.canSave,
              selection.storedValue != model.selectedCategories(for: editing) else { return }
        model.setSelectedCategories(selection.storedValue, for: editing)
    }

    /// A different address or login may see different libraries: hide the
    /// checklist until the next successful test. Ticks the user already
    /// made are kept if the same ids come back.
    private func connectionChanged() {
        saveError = nil
        // Tidying the fields (absorbOPDS) before a test changes the text but
        // not where it connects, so it keeps the running test.
        if connectionKey != testedKey {
            test = .idle
            resolvedCredential = nil
        }
        guard categoriesKey != connectionKey else { return }
        categoryTask?.cancel()
        if let selection = categories.selection { pendingSelection = .some(selection.storedValue) }
        categories = .idle
        categoriesKey = nil
    }

    /// The login a successful test signed in with (for a Kavita password,
    /// the auth key it got), reused by the checklist and Save.
    @State private var resolvedCredential: ServerCredential?
    /// The server and login the last Test Connection ran against.
    @State private var testedKey: String?
    @State private var categoryTask: Task<Void, Never>?
    /// The server and login the checklist was loaded for.
    @State private var categoriesKey: String?
    /// Ticks made before the address or login changed, applied when the
    /// checklist loads again. `.none` until then.
    @State private var pendingSelection: Set<String>??

    private var connectionKey: String {
        [draft.kind.rawValue, draft.resolvedURL?.absoluteString ?? "",
         draft.resolvedAlternateURLs.map(\.absoluteString).joined(separator: ","), draft.resolvedAPIKey,
         draft.username, draft.password, draft.kavitaMethod.rawValue, draft.komgaMethod.rawValue].joined(separator: "|")
    }

    private func loadCategories() {
        guard let config = draft.config(id: serverID) else { return }
        // A Kavita password login has nothing to list with until a test signs in.
        if draft.needsKavitaSignIn && resolvedCredential == nil { return }
        let credential = resolvedCredential ?? draft.credential
        let saved: Set<String>?
        if let selection = categories.selection {
            saved = selection.storedValue
        } else if let pending = pendingSelection {
            saved = pending
        } else {
            saved = editing.flatMap { model.selectedCategories(for: $0) }
        }
        categoriesKey = connectionKey
        categories = .loading
        categoryTask?.cancel()
        categoryTask = Task {
            do {
                let available = try await model.availableCategories(config, credential: credential)
                guard !Task.isCancelled else { return }
                categories = .loaded(CategorySelection(available: available, saved: model.asListed(saved, on: config, in: available)))
            } catch {
                guard !Task.isCancelled else { return }
                categories = .failed(ConnectionErrorText.message(for: error))
            }
        }
    }

    private func runTest() {
        draft.absorbOPDS()
        testedKey = connectionKey
        if let message = draft.validationMessage {
            test = .failure(message)
            return
        }
        guard let config = draft.config(id: serverID) else { return }
        let draft = self.draft
        let run = UUID()
        testRun = run
        test = .running
        Task {
            do {
                let credential = try await model.resolveCredential(draft, for: config)
                var message = try await model.testConnection(config, credential: credential)
                if let user = await model.suwayomiUser(config, credential: credential) {
                    message += ". Signed in as \(user), with progress of your own."
                }
                guard draft == self.draft, run == testRun else { return } // Edited or tested again meanwhile.
                resolvedCredential = credential
                test = .success(message)
                loadCategories()
            } catch {
                guard run == testRun else { return }
                test = .failure(ConnectionErrorMessage.describe(error, kind: config.kind, url: config.baseURL,
                                                                password: draft.needsKavitaSignIn))
            }
        }
    }

    private var serverID: UUID { editing?.id ?? newServerID }

    /// One "other address" field. Guards the index so a field that's being
    /// removed never reads past the end.
    private func alternateBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { index < draft.alternateAddresses.count ? draft.alternateAddresses[index] : "" },
            set: { if index < draft.alternateAddresses.count { draft.alternateAddresses[index] = $0 } })
    }

    /// The phone sent the form: fill it in here and test it, so the user
    /// only has to check it and save.
    private func receiveFromPhone(_ submission: PhoneSetupHTTP.Submission) {
        submission.apply(to: &draft, kindLocked: editing != nil)
        Task {
            // After the field changes above have reset the last test.
            try? await Task.sleep(for: .milliseconds(400))
            if draft.isValid { runTest() }
        }
    }

    private func save(done: @escaping () -> Void) {
        draft.absorbOPDS()
        guard var scoped = draft.config(id: serverID) else { return }
        scoped.onlyForProfileID = onlyForMe ? model.activeProfile.id : nil
        let config = scoped
        let turnedOff = editing.map { model.isServerTurnedOff($0) } ?? false
        let draft = self.draft
        // Without a loaded checklist, keep what was saved (all, for a new server).
        let selected = categories.selection.map(\.storedValue)
            ?? editing.flatMap { model.selectedCategories(for: $0) }
        let profile = model.activeProfile.id
        saving = true
        saveError = nil
        Task {
            defer { saving = false }
            do {
                // Reuse what a test just signed in with, rather than signing in twice.
                let credential: ServerCredential?
                if draft == self.draft, let tested = resolvedCredential {
                    credential = tested
                } else {
                    credential = try await model.resolveCredential(draft, for: config)
                }
                let owner = onlyForMe && progressOwner != model.activeProfile.id ? nil : progressOwner
                var sync = picksProgressOwner ? owner == model.activeProfile.id : draft.syncProgress
                var picksOwner = picksProgressOwner
                // A Suwayomi server with user accounts keeps this login's
                // progress apart from everyone else's, so it can sync, and
                // other profiles' logins are left alone.
                if credential != draft.existing, await model.suwayomiUser(config, credential: credential) != nil {
                    sync = true
                    picksOwner = false
                }
                // Someone else is reading now: the login would become theirs.
                guard model.activeProfile.id == profile else { return }
                try model.saveServer(config, credential: credential)
                model.setServerSettings(ProfileServerSettings(syncProgressToServer: draft.kind.canSyncProgress && sync,
                                                              selectedCategoryIDs: selected,
                                                              turnedOff: turnedOff ? true : nil), for: config)
                if picksOwner { model.update { $0.setProgressOwner(owner, server: config.id) } }
                done()
            } catch {
                saveError = ConnectionErrorMessage.describe(error, kind: config.kind, url: config.baseURL,
                                                            password: draft.needsKavitaSignIn)
            }
        }
    }
}
