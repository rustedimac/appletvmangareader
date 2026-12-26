import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Kavita keeps book highlights per user as annotations (`api/Annotation`,
/// Kavita 0.8.8 and later). Kavita's five highlight slots map to the app's
/// colours nearest Kavita's default slot colours (cyan, green, yellow,
/// orange, magenta). A note goes as plain text in Kavita's editor format.
extension KavitaClient: BookHighlightSyncing {
    static let slotColors: [BookHighlightColor] = [.blue, .green, .yellow, .pink, .purple]

    public func bookHighlights(for chapter: Chapter) async throws -> [ServerBookHighlight] {
        let items: [KavitaAnnotationDTO] = try await withAuth {
            try await $0.get("api/Annotation/all", query: ["chapterId": chapter.id])
        }
        return items.map { dto in
            ServerBookHighlight(id: dto.id, section: dto.pageNumber, path: dto.xPath, endPath: dto.endingXPath ?? dto.xPath,
                                text: dto.selectedText ?? "",
                                note: dto.note,
                                color: Self.slotColors[min(max(0, dto.selectedSlotIndex), Self.slotColors.count - 1)],
                                createdAt: BookScrollMark.kavitaDate(dto.createdUtc) ?? Date())
        }
    }

    public func addBookHighlight(_ highlight: BookHighlight, chapter: Chapter) async throws -> Int {
        let saved: KavitaAnnotationDTO = try await withAuth {
            try await $0.post("api/Annotation/create", body: KavitaAnnotationDTO(highlight, volumeID: chapter.volumeID))
        }
        return saved.id
    }

    public func updateBookHighlight(_ highlight: BookHighlight) async throws {
        try await withAuth {
            try await $0.postIgnoringResponse("api/Annotation/update", body: KavitaAnnotationDTO(highlight, volumeID: nil))
        }
    }

    public func removeBookHighlight(serverID: Int) async throws {
        try await withAuth { client in
            _ = try await client.send(try client.request("DELETE", "api/Annotation",
                                                         query: ["annotationId": String(serverID)]))
        }
    }
}

/// Kavita's AnnotationDto. Kavita fills in the series, volume and library
/// from the chapter, but its JSON needs them present.
struct KavitaAnnotationDTO: Codable {
    var id: Int
    var xPath: String
    var endingXPath: String?
    var selectedText: String?
    var comment: String?
    var commentHtml: String?
    var commentPlainText: String?
    var highlightCount: Int
    var containsSpoiler: Bool
    var pageNumber: Int
    var selectedSlotIndex: Int
    var chapterId: Int
    var volumeId: Int
    var seriesId: Int
    var libraryId: Int
    var ownerUserId: Int
    var createdUtc: String?

    /// The note as typed. Kavita makes `commentPlainText` from the HTML, so
    /// it comes back with &lt; &gt; &amp; still escaped (Kavita 0.9.1).
    var note: String {
        (commentPlainText ?? "").replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    init(_ h: BookHighlight, volumeID: String?) {
        id = h.serverID ?? 0
        xPath = h.path
        endingXPath = h.endPath
        selectedText = h.text
        let note = h.note
        // Kavita's editor (Quill) keeps a note as a delta, and shows the HTML.
        comment = note.isEmpty ? "" : (try? String(data: JSONEncoder().encode(["ops": [["insert": note + "\n"]]]), encoding: .utf8)) ?? ""
        commentHtml = note.isEmpty ? "" : "<p>" + note.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\n", with: "</p><p>") + "</p>"
        commentPlainText = note
        highlightCount = h.text.count
        containsSpoiler = false
        pageNumber = h.section
        selectedSlotIndex = KavitaClient.slotColors.firstIndex(of: h.color) ?? 0
        chapterId = Int(h.chapterID) ?? 0
        volumeId = volumeID.flatMap(Int.init) ?? 0
        seriesId = Int(h.series.ref.seriesID) ?? 0
        libraryId = h.series.libraryID.flatMap(Int.init) ?? 0
        ownerUserId = 0
        createdUtc = nil
    }
}
