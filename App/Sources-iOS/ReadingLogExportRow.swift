import SwiftUI
import UniformTypeIdentifiers
import MangaCore

/// Settings > History and Stats > Export Reading Log (iPhone and iPad):
/// saves the profile's sittings as a CSV file through the system's export
/// sheet (`AppState.readingLogCSV`: only series that may be shown by name).
struct ReadingLogExportRow: View {
    @Environment(AppModel.self) private var model
    @State private var exporting: CSVDocument?
    @State private var problem: String?

    var body: some View {
        Button {
            problem = nil
            exporting = CSVDocument(text: model.state.readingLogCSV(profile: model.activeProfile.id,
                                                                    gates: model.contentGates))
        } label: {
            Label("Export Reading Log", panelImage: "square.and.arrow.up")
        }
        .accessibilityIdentifier("settings.exportReadingLog")
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      document: exporting, contentType: .commaSeparatedText,
                      defaultFilename: "\(AppName.written) Reading Log \(Date().formatted(.iso8601.year().month().day()))") { outcome in
            if case .failure(let error) = outcome { problem = error.localizedDescription }
        }
        .alert("Couldn't Export", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(problem ?? "")
        }
    }
}

/// CSV text as a document for `fileExporter`.
struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
