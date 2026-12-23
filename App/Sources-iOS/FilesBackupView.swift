import SwiftUI
import UniformTypeIdentifiers
import MangaCore

/// iPhone and iPad backup (docs/IOS.md §1): export a backup file to Files
/// (or AirDrop, Mail…) and import one. Same `MangaBackup` JSON as the Apple
/// TV's Wi-Fi backup page, so a backup made on either restores on the other.
struct FilesBackupView: View {
    @Environment(AppModel.self) private var model
    @State private var exporting: BackupDocument?
    @State private var importing = false
    @State private var result: String?
    @State private var problem: String?
    @State private var restoreProblem: String?

    var body: some View {
        ScrollViewReader { proxy in form(proxy) }
    }

    private func form(_ proxy: ScrollViewProxy) -> some View {
        Form {
            Section {
                Button {
                    exporting = BackupDocument(data: model.exportBackup())
                } label: {
                    Label("Export Backup", panelImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("backup.export")
                Button {
                    result = nil
                    importing = true
                } label: {
                    Label("Restore from a Backup File", panelImage: "square.and.arrow.down")
                }
                .accessibilityIdentifier("backup.import")
            } footer: {
                Text("Saves your profiles, servers, progress, bookmarks and settings, not logins, downloads or servers with a login or key in their address. Restoring deletes nothing: the furthest reading position wins, and settings come from the backup.")
                    .font(TextStyle.fineDetail)
            }
            if let result {
                Section {
                    Label(result, panelImage: "checkmark.circle")
                        .accessibilityIdentifier("backup.restored")
                        .id(Self.restoredID)
                }
            }
            if let problem {
                Section {
                    Label(problem, panelImage: "exclamationmark.triangle")
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("backup.problem")
                }
            }
        }
        .iPadReadingFormColumn()
        .onAppear { // Temporary: removed before the pull request.
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            try? Data("not a backup".utf8).write(to: docs.appendingPathComponent("broken.json"))
            try? model.exportBackup().write(to: docs.appendingPathComponent("good.json"))
        }
        .navigationTitle("Back Up and Restore")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      document: exporting, contentType: .json,
                      defaultFilename: "\(AppName.written) Backup \(Date().formatted(.iso8601.year().month().day()))") { outcome in
            if case .failure(let error) = outcome { problem = error.localizedDescription }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json, .data]) { outcome in
            restore(outcome)
        }
        .scrolls(proxy, to: Self.restoredID, whenSet: result)
        .restoreFailureAlert($restoreProblem)
    }

    private static let restoredID = "restored"

    private func restore(_ outcome: Result<URL, Error>) {
        problem = nil
        do {
            let url = try outcome.get()
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            result = "Restored: " + (try model.restoreBackup(Data(contentsOf: url)))
        } catch {
            restoreProblem = error.localizedDescription
        }
    }
}

/// The backup JSON as a document for `fileExporter`.
struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
