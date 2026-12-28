import SwiftUI
import UniformTypeIdentifiers
import MangaCore

/// Settings > History and Stats > Export Reading Log and Export Finished
/// Books (iPhone and iPad): saves a CSV file through the system's export
/// sheet (`AppState.readingLogCSV` and `finishedBooksCSV`: only series that
/// may be shown by name).
struct CSVExportRow: View {
    /// "Reading Log", in the row's title and the file's name.
    let name: String
    let id: String
    let text: () -> String
    @State private var exporting: CSVDocument?
    @State private var problem: String?

    var body: some View {
        Button {
            problem = nil
            exporting = CSVDocument(text: text())
        } label: {
            Label("Export \(name)\(Platform.isMac ? "…" : "")", panelImage: "square.and.arrow.up")
        }
        .settingsRow(id)
        .fileExporter(isPresented: Binding(get: { exporting != nil }, set: { if !$0 { exporting = nil } }),
                      document: exporting, contentType: .commaSeparatedText,
                      defaultFilename: "\(AppName.written) \(name) \(Date().formatted(.iso8601.year().month().day()))") { outcome in
            if case .failure(let error) = outcome { problem = error.localizedDescription }
        }
        .failureAlert("Couldn't Export", $problem)
    }
}

/// CSV (or tab-separated) text as a document for `fileExporter`.
struct CSVDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.commaSeparatedText, .tabSeparatedText] }
    var text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
