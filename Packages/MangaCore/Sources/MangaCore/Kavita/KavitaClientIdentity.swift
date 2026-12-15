import Foundation

/// Who is reading, as Kavita's reading history shows it. Kavita builds its
/// reading sessions from progress saves (`api/Reader/progress`) and names
/// each session's client and device from two headers: `X-Kavita-Client`
/// (a line like a browser's user agent) and `X-Device-Id`. The app sets
/// `KavitaClient.identity` once at launch; tests and tools leave it nil and
/// send neither header.
public struct KavitaClientIdentity: Equatable, Sendable {
    /// The app's version, e.g. "1.0".
    public var version: String
    /// "tvOS 27.2", "iOS 27.2", "iPadOS 27.2".
    public var system: String
    /// "Apple TV", "iPhone", "iPad".
    public var model: String
    /// Kavita's device kinds: "TV", "Mobile", "Tablet", "Desktop".
    public var kind: String
    /// Stays the same for this install, so Kavita counts one device.
    public var deviceID: String

    public init(version: String, system: String, model: String, kind: String, deviceID: String) {
        self.version = version
        self.system = system
        self.model = model
        self.kind = kind
        self.deviceID = deviceID
    }

    /// "AtoReader/1.0 (tvOS 27.2; Apple TV; TV)". Header values stay ASCII,
    /// so the written name's 。 is left out.
    public var clientLine: String {
        "AtoReader/\(Self.ascii(version)) (\(Self.ascii(system)); \(Self.ascii(model)); \(Self.ascii(kind)))"
    }

    public var headers: [String: String] {
        ["X-Kavita-Client": clientLine, "X-Device-Id": Self.ascii(deviceID)]
    }

    static func ascii(_ text: String) -> String {
        String(text.unicodeScalars.filter { $0.isASCII && $0.value >= 0x20 && $0 != ";" && $0 != "(" && $0 != ")" })
    }
}

public extension KavitaClient {
    /// Set once at launch (`MangaReaderApp`), read by every Kavita request.
    nonisolated(unsafe) static var identity: KavitaClientIdentity?
}
