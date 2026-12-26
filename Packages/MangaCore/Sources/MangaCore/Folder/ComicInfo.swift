import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// The parts of a ComicInfo.xml (the Anansi Project schema that ComicRack,
/// Komga, Kavita, Mylar and most taggers write) the Folder type uses: the
/// synopsis and people for series detail, and genres, tags and the age
/// rating for content filters.
public struct ComicInfo: Codable, Hashable, Sendable {
    public var series: String?
    public var title: String?
    public var number: String?
    public var summary: String?
    public var writers: [String] = []
    public var artists: [String] = []
    public var genres: [String] = []
    public var tags: [String] = []
    public var ageRating: AgeRating?
    /// `Manga` is "YesAndRightToLeft".
    public var rightToLeft: Bool = false
    /// The file, or the archive it would be in, is damaged: genres, tags or
    /// the age rating may be missing, so content filters hide the series.
    /// Required when decoding, on purpose: a `FolderMetadataStore` file
    /// without it isn't used, and its series are read again.
    public var isDamaged = false
    /// Damaged only in that the read limit came first. Kept until the file
    /// changes, so it isn't read up to the limit at every launch. Renamed,
    /// so everything is read again, when fewer files reach the limit.
    var reachedReadLimit = false

    public init() {}

    /// Nothing could be made out.
    static let damaged: ComicInfo = {
        var info = ComicInfo()
        info.isDamaged = true
        return info
    }()

    static let pastReadLimit: ComicInfo = {
        var info = damaged
        info.reachedReadLimit = true
        return info
    }()

    public static func parse(_ data: Data) -> ComicInfo? {
        let delegate = Delegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        _ = parser.parse()
        guard delegate.isClosed || !delegate.values.isEmpty else { return nil }
        let v = delegate.values
        var info = ComicInfo()
        info.series = v["series"].nonEmpty
        info.title = v["title"].nonEmpty
        info.number = v["number"].nonEmpty
        info.summary = v["summary"].nonEmpty
        info.writers = list(v["writer"])
        info.artists = list(v["penciller"]) + list(v["artist"])
        info.genres = list(v["genre"])
        info.tags = list(v["tags"])
        info.ageRating = v["agerating"].flatMap(Self.ageRating)
        info.rightToLeft = v["manga"]?.lowercased() == "yesandrighttoleft"
        info.isDamaged = !delegate.isClosed
        return info
    }

    /// "Action, Comedy;Drama" → ["Action", "Comedy", "Drama"].
    static func list(_ value: String?) -> [String] {
        guard let value else { return [] }
        return value.split(whereSeparator: { $0 == "," || $0 == ";" })
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// ComicInfo's AgeRating values (the same list Kavita uses).
    static func ageRating(_ raw: String) -> AgeRating? {
        let key = raw.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "+" }
        switch key {
        case "unknown", "": return .unknown
        case "ratingpending": return .ratingPending
        case "earlychildhood": return .earlyChildhood
        case "everyone": return .everyone
        case "g": return .g
        case "everyone10+": return .everyone10Plus
        case "pg": return .pg
        case "kidstoadults": return .kidsToAdults
        case "teen": return .teen
        case "ma15+", "mature15+": return .mature15Plus
        case "mature17+": return .mature17Plus
        case "mature", "m": return .mature
        case "r18+": return .r18Plus
        case "adultsonly18+", "adultsonly": return .adultsOnly
        case "x18+": return .x18Plus
        default: return nil
        }
    }

    final class Delegate: NSObject, XMLParserDelegate {
        var values: [String: String] = [:]
        var depth = 0
        var text = ""
        /// `</ComicInfo>` was reached, so no field is missing.
        var isClosed = false

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?, qualifiedName: String?,
                    attributes: [String: String] = [:]) {
            depth += 1
            text = ""
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) { text += string }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            // Fields are the children of <ComicInfo>.
            if depth == 2 {
                let key = name.lowercased()
                let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
                if values[key] == nil, !value.isEmpty { values[key] = value }
            }
            depth -= 1
            if depth == 0, name.lowercased() == "comicinfo" { isClosed = true }
            text = ""
        }
    }
}

private extension Optional where Wrapped == String {
    var nonEmpty: String? {
        guard let s = self?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
        return s
    }
}
