import CoreText
import Observation
import UIKit
import MangaCore

/// Which of the book reader's fonts (`BookTypeface`) are on this device,
/// and the download of the ones iOS fetches on request.
///
/// - Installed families are checked with `UIFont.fontNames(forFamilyName:)`.
///   Apple TV has fewer fonts than iPhone and iPad (no Mincho, no Korean
///   serif), so its lists are shorter.
/// - The app ships Japanese and Korean book fonts (Koburi, Shippori and
///   Zen Old Mincho; Nanum Myeongjo, MaruBuri, RIDIBatang, and Gowun
///   Batang for quotes) on every device, registered on first use.
/// - iPhone and iPad can download Apple's extra system fonts (Korean
///   Myeongjo, Chinese Song and Kai, Klee). A downloaded font has to be
///   registered again in every launch: asking for it again finishes at once,
///   with no download, when it's already on the device (`activate`).
/// - A picked font that isn't available yet (still downloading, or picked
///   on another device) reads in the script's first available font.
@MainActor
@Observable
final class BookFontLibrary {
    static let shared = BookFontLibrary()

    enum DownloadState: Equatable {
        case downloading(Double)
        case failed
    }

    /// Downloads in progress or failed, by typeface id.
    private(set) var downloads: [String: DownloadState] = [:]
    /// Bumped when a download finishes, so views and layouts refresh.
    private(set) var generation = 0
    @ObservationIgnored private var registered: Set<String> = []

    /// Whether the device can draw the typeface now.
    func isAvailable(_ face: BookTypeface) -> Bool {
        switch face.source {
        case .system: return true
        case .family(let family): return Self.hasFamily(family)
        case .downloadable(let family, _): return registered.contains(face.id) || Self.hasFamily(family)
        case .bundled(let family, _):
            Self.registerBundledFonts
            return Self.hasFamily(family)
        }
    }

    /// The fonts to offer for a script: installed ones, plus (iPhone and
    /// iPad) the ones the system can download.
    func choices(for script: BookScript) -> [BookTypeface] {
        BookTypeface.choices(for: script).filter { face in
            if isAvailable(face) { return true }
            #if os(iOS)
            return face.isDownloadable
            #else
            return false
            #endif
        }
    }

    /// The typeface the reader draws a script in: the picked one when the
    /// device has it, else the first available choice.
    func resolved(for script: BookScript, settings: BookSettings) -> BookTypeface {
        let all = BookTypeface.choices(for: script)
        if let id = settings.typefaceID(for: script), let picked = all.first(where: { $0.id == id }), isAvailable(picked) {
            return picked
        }
        return all.first(where: isAvailable) ?? BookTypeface("sans", "Sans Serif", .system(serif: false))
    }

    /// The picked typeface for the script when it's waiting on a download.
    func pending(for script: BookScript, settings: BookSettings) -> BookTypeface? {
        guard let id = settings.typefaceID(for: script), let face = BookTypeface.choice(id: id, for: script),
              !isAvailable(face) else { return nil }
        return face
    }

    /// Menu title for a choice: "Myeongjo (Download)" before it's on the
    /// device, with progress while it downloads.
    func menuTitle(_ face: BookTypeface) -> String {
        guard !isAvailable(face) else { return face.title }
        switch downloads[face.id] {
        case .downloading(let p)?: return "\(face.title) (\(Int((p * 100).rounded()))%)"
        case .failed?: return "\(face.title) (Try Again)"
        case nil: return "\(face.title) (Download)"
        }
    }

    // MARK: Downloads

    /// Registers (downloading if needed) the picked downloadable fonts, so
    /// they're ready before the book is laid out. iPhone and iPad only.
    func activate(_ settings: BookSettings) {
        for script in BookScript.allCases {
            guard let id = settings.fonts[script.rawValue], let face = BookTypeface.choice(id: id, for: script),
                  face.isDownloadable, !isAvailable(face) else { continue }
            download(face)
        }
    }

    func download(_ face: BookTypeface) {
        #if os(iOS)
        guard case .downloadable(_, let names) = face.source, !isAvailable(face) else { return }
        if case .downloading? = downloads[face.id] { return }
        downloads[face.id] = .downloading(0)
        let descriptors = names.map {
            CTFontDescriptorCreateWithAttributes([kCTFontNameAttribute: $0] as CFDictionary)
        } as CFArray
        let id = face.id
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descriptors, nil) { state, progress in
            let info = progress as NSDictionary
            switch state {
            case .didFinish:
                Task { @MainActor in BookFontLibrary.shared.finished(id, ok: true) }
            case .didFailWithError:
                Task { @MainActor in BookFontLibrary.shared.finished(id, ok: false) }
            case .downloading:
                let percent = (info[kCTFontDescriptorMatchingPercentage] as? NSNumber)?.doubleValue ?? 0
                Task { @MainActor in BookFontLibrary.shared.progress(id, percent / 100) }
            default:
                break
            }
            return true
        }
        #endif
    }

    private func progress(_ id: String, _ value: Double) {
        guard case .downloading? = downloads[id] else { return }
        downloads[id] = .downloading(min(1, max(0, value)))
    }

    private func finished(_ id: String, ok: Bool) {
        guard downloads[id] != nil else { return }
        // "Finished" also comes when nothing matched; only call it done
        // when the family is really there now.
        let face = BookScript.allCases.lazy.compactMap { BookTypeface.choice(id: id, for: $0) }.first
        if ok, let face, let family = face.familyName, Self.hasFamily(family) || Self.hasPostScript(face) {
            registered.insert(id)
            downloads[id] = nil
            generation += 1
        } else {
            downloads[id] = .failed
        }
    }

    /// Registers the fonts the app ships (`App/Resources/Fonts`) for this
    /// process, once, the first time a book asks for one. Registering only
    /// maps the files; nothing is read until a glyph is drawn.
    private static let registerBundledFonts: Void = {
        for file in BookTypeface.allBundledFiles {
            let name = (file as NSString).deletingPathExtension, ext = (file as NSString).pathExtension
            guard let url = Bundle.main.url(forResource: name, withExtension: ext) else {
                assertionFailure("Bundled font \(file) is missing from the app")
                continue
            }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }()

    private static func hasFamily(_ family: String) -> Bool {
        !UIFont.fontNames(forFamilyName: family).isEmpty
    }

    private static func hasPostScript(_ face: BookTypeface) -> Bool {
        guard case .downloadable(_, let names) = face.source, let first = names.first else { return false }
        return UIFont(name: first, size: 12) != nil
    }

    // MARK: Fonts

    /// The body font for a book in `script`, in the picked typeface. Other
    /// scripts in the same text (a Japanese name in an English novel) fall
    /// back to their own picked typefaces, in that order.
    ///
    /// `quote` sets block quotes in the script's quote face when it has one
    /// (Korean: Gowun Batang). Bold Text makes everything bold.
    func font(for script: BookScript, settings: BookSettings, size: CGFloat, bold: Bool = false,
              italic: Bool = false, quote: Bool = false) -> UIFont {
        let bold = bold || settings.boldText
        var primary = resolved(for: script, settings: settings)
        if quote, let face = BookTypeface.quoteTypeface(for: script), isAvailable(face) { primary = face }
        var descriptor = Self.descriptor(primary, size: size, bold: bold)
        let others = BookScript.allCases.filter { $0 != script && $0.isCJK }
            .map { resolved(for: $0, settings: settings) }
            .filter { $0.familyName != nil }
        if !others.isEmpty {
            descriptor = descriptor.addingAttributes([
                .cascadeList: others.map { Self.descriptor($0, size: size, bold: bold) },
            ])
        }
        // CJK typefaces have no italics; they stay upright.
        if italic, let slanted = descriptor.withSymbolicTraits(descriptor.symbolicTraits.union(.traitItalic)) {
            descriptor = slanted
        }
        return UIFont(descriptor: descriptor, size: size)
    }

    private static func descriptor(_ face: BookTypeface, size: CGFloat, bold: Bool) -> UIFontDescriptor {
        switch face.source {
        case .system(let serif):
            var d = UIFont.systemFont(ofSize: size, weight: bold ? .semibold : .regular).fontDescriptor
            if serif, let s = d.withDesign(.serif) { d = s }
            return d
        case .family(let family), .downloadable(let family, _), .bundled(let family, _):
            let d = UIFontDescriptor(fontAttributes: [.family: family])
            // The family's bold face when it has one (Hiragino W6, …).
            if bold, let b = d.withSymbolicTraits(.traitBold) { return b }
            return d
        }
    }
}
