import Foundation
import CryptoKit

/// One Look Up download: the dictionary, a language's meanings, stroke
/// order, or a Korean file no screen uses yet.
public struct LookupPack: Codable, Hashable, Sendable, Identifiable {
    /// "German meanings".
    public var name: String
    /// The language being read, then the one it is explained in: ["ja", "de"].
    public var languages: [String]
    /// "CC BY-SA 4.0".
    public var licence: String
    /// Who made the data, as their licence asks.
    public var credit: String
    public var manifest: LookupDictionaryManifest

    public var id: String { manifest.file }

    /// JMdict's code ("ger") when this is a language's meanings of Japanese words that this app can read.
    public var glossCode: String? {
        guard manifest.schema == LookupGlossSchema.version, let language = languages.last else { return nil }
        return LookupLanguage.jmdictCode(for: language)
    }
}

/// `learner-index.json` in the release: every pack in one file
/// (tools/learner-dict/index.py; docs/LOOKUP.md, "One index of every pack").
public struct LookupPackIndex: Codable, Hashable, Sendable {
    /// Bumped when the index changes shape (`INDEX_SCHEMA` in index.py).
    public static let version = "i1"
    public static let url = LookupDictionaryRelease.base.appendingPathComponent("learner-index.json")

    public var schema: String
    public var packs: [LookupPack]

    /// An index from the release. Every pack must name a plain file and
    /// carry a good signature, since its checksum comes from the same place
    /// as the file.
    public static func verified(_ data: Data, key: Curve25519.Signing.PublicKey = LookupDictionaryRelease.signingKey) throws -> LookupPackIndex {
        guard let index = try? JSONDecoder().decode(LookupPackIndex.self, from: data) else { throw LookupDictionaryInstallError.badManifest }
        guard index.schema == version else { throw LookupDictionaryInstallError.needsNewerApp }
        guard index.packs.allSatisfy({ pack in
            pack.manifest.hasSafeFileName && pack.manifest.sha256.count == 64 && pack.manifest.bytes > 0 && pack.manifest.isSigned(by: key)
        }) else { throw LookupDictionaryInstallError.badManifest }
        return index
    }

    /// The manifest to download `files` with.
    public func manifest(for files: LookupDictionaryFiles) throws -> LookupDictionaryManifest {
        guard let manifest = packs.first(where: { $0.id == files.assetName })?.manifest else { throw LookupDictionaryInstallError.notPublished }
        guard manifest.schema == files.schema else { throw LookupDictionaryInstallError.needsNewerApp }
        return manifest
    }
}
