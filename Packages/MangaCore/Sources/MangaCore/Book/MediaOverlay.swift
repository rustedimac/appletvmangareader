import Foundation
#if canImport(FoundationXML)
import FoundationXML
#endif

/// Recorded narration for one section of an EPUB 3 book (a media overlay,
/// written in SMIL): a list of clips, each pairing a piece of the text (by
/// its element id) with a stretch of an audio file. Read Aloud plays the
/// clips in order and highlights the piece being read.
public struct MediaOverlay: Hashable, Sendable {
    public struct Clip: Hashable, Sendable {
        /// The SMIL `par` id, if any.
        public var id: String?
        /// The document holding the text.
        public var textURL: URL
        /// The element being read (`#fragment` of the text reference). Nil
        /// means the whole document.
        public var textAnchor: String?
        /// Nil when the book wants this piece read by text-to-speech (a
        /// `par` with no audio).
        public var audioURL: URL?
        /// Seconds into the audio file.
        public var begin: TimeInterval
        /// Nil plays to the end of the file.
        public var end: TimeInterval?
        /// `epub:type` values of the clip and the `seq`s around it, e.g.
        /// `pagebreak`, `footnote`, `sidebar`: parts a listener may skip.
        public var types: [String]

        public init(id: String? = nil, textURL: URL, textAnchor: String? = nil, audioURL: URL? = nil,
                    begin: TimeInterval = 0, end: TimeInterval? = nil, types: [String] = []) {
            self.id = id
            self.textURL = textURL
            self.textAnchor = textAnchor
            self.audioURL = audioURL
            self.begin = begin
            self.end = end
            self.types = types
        }

        /// Length in seconds, when the clip says where it stops.
        public var duration: TimeInterval? { end.map { max(0, $0 - begin) } }

        /// Parts the EPUB spec lets a listener skip: page numbers, notes,
        /// sidebars, tables and the like.
        public var isSkippable: Bool {
            types.contains { Self.skippable.contains($0) }
        }

        static let skippable: Set<String> = [
            "pagebreak", "footnote", "endnote", "rearnote", "note", "noteref", "annotation", "sidebar",
            "practice", "help", "table", "table-row", "table-cell", "list", "list-item", "figure",
        ]
    }

    public var clips: [Clip]

    public init(clips: [Clip]) {
        self.clips = clips
    }

    /// Audio files the narration plays, in first-use order.
    public var audioFiles: [URL] {
        var seen = Set<URL>()
        return clips.compactMap(\.audioURL).filter { seen.insert($0).inserted }
    }

    /// Declared length of all clips, when every clip has one.
    public var duration: TimeInterval? {
        var total: TimeInterval = 0
        for clip in clips where clip.audioURL != nil {
            guard let d = clip.duration else { return nil }
            total += d
        }
        return total
    }

    /// The clip that reads the element with `anchor` (starting playback
    /// from a tapped sentence).
    public func clipIndex(forAnchor anchor: String) -> Int? {
        clips.firstIndex { $0.textAnchor == anchor }
    }

    /// The clip playing at `time` seconds of `audio`.
    public func clipIndex(at time: TimeInterval, in audio: URL) -> Int? {
        clips.firstIndex { clip in
            clip.audioURL == audio && time >= clip.begin && time < (clip.end ?? .infinity)
        }
    }

    /// Reads a SMIL document. `base` is the SMIL file's own URL; paths
    /// inside it are relative to that. References leaving `folder` are
    /// dropped.
    public init(smil data: Data, base: URL, folder: URL? = nil) {
        let delegate = Delegate(base: base, folder: folder)
        let parser = XMLParser(data: data)
        parser.shouldProcessNamespaces = false
        parser.delegate = delegate
        parser.parse()
        clips = delegate.clips
    }

    private final class Delegate: NSObject, XMLParserDelegate {
        let base: URL
        let folder: URL?
        var clips: [Clip] = []
        private var seqTypes: [[String]] = []
        private var current: Clip?
        private var hasText = false

        init(base: URL, folder: URL?) {
            self.base = base
            self.folder = folder
        }

        private func resolve(_ src: String) -> URL? {
            guard let url = EPUBPackage.resolve(src, relativeTo: base) else { return nil }
            if let folder, !EPUBPackage.isInside(url, folder) { return nil }
            return url
        }

        private static func types(_ attributes: [String: String]) -> [String] {
            (attributes["epub:type"] ?? "").split(whereSeparator: \.isWhitespace).map(String.init)
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?,
                    qualifiedName qName: String?, attributes: [String: String] = [:]) {
            switch XMLScan.local(elementName) {
            case "seq":
                seqTypes.append(Self.types(attributes))
            case "par":
                current = Clip(id: attributes["id"], textURL: base, types: seqTypes.flatMap { $0 } + Self.types(attributes))
                hasText = false
            case "text":
                guard current != nil, let src = attributes["src"], let url = resolve(src) else { return }
                current?.textURL = url
                current?.textAnchor = EPUBPackage.fragment(src)
                hasText = true
            case "audio":
                guard current != nil, let src = attributes["src"], let url = resolve(src) else { return }
                current?.audioURL = url
                current?.begin = attributes["clipBegin"].flatMap(SMILClock.seconds) ?? 0
                current?.end = attributes["clipEnd"].flatMap(SMILClock.seconds)
            default:
                break
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            switch XMLScan.local(elementName) {
            case "seq":
                if !seqTypes.isEmpty { seqTypes.removeLast() }
            case "par":
                if let clip = current, hasText { clips.append(clip) }
                current = nil
            default:
                break
            }
        }
    }
}

/// SMIL clock values: `1:02:03.5`, `02:03.5`, `12.5s`, `90min`, `2h`,
/// `250ms`, or bare seconds.
public enum SMILClock {
    public static func seconds(_ value: String) -> TimeInterval? {
        let v = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return nil }
        // "inf" and "nan" are numbers to Swift, and no time to a player.
        func number(_ text: some StringProtocol) -> Double? {
            Double(text).flatMap { (0..<1e9).contains($0) ? $0 : nil }
        }
        if v.contains(":") {
            let parts = v.split(separator: ":", omittingEmptySubsequences: false).map { number($0) }
            guard parts.count == 2 || parts.count == 3, !parts.contains(nil) else { return nil }
            return parts.reduce(0) { $0 * 60 + $1! }
        }
        for (suffix, scale) in [("ms", 0.001), ("min", 60.0), ("h", 3600.0), ("s", 1.0)] where v.hasSuffix(suffix) {
            return number(v.dropLast(suffix.count)).map { $0 * scale }
        }
        return number(v)
    }
}

extension EPUBPackage {
    /// The recorded narration for section `index`, or nil when it has none
    /// (Read Aloud then uses text-to-speech).
    public func mediaOverlay(forSection index: Int) -> MediaOverlay? {
        guard details.spine.indices.contains(index), let url = details.spine[index].mediaOverlay,
              let data = FileManager.default.contents(atPath: url.path) else { return nil }
        let overlay = MediaOverlay(smil: data, base: url, folder: folder)
        return overlay.clips.isEmpty ? nil : overlay
    }
}
