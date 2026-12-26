import Foundation

/// Who is reading, as Kavita's reading history shows it. Kavita builds its
/// reading sessions from progress saves (`api/Reader/progress`) and names
/// each session's client and device from two headers: `X-Kavita-Client`
/// and `X-Device-Id`. Kavita (0.9.x) only reads the client line when it is
/// in its web app's shape, `web-app/<version> (<browser>/<version>;
/// <platform>; <device type>; <width>x<height>; <orientation>)`, with the
/// platform one of its own names (`Ios` for iOS, iPadOS and tvOS), so the
/// line names this app where the web app names its browser. Any other
/// line is stored as a bare user agent. The app sets
/// `KavitaClient.identity` once at launch; tests and tools leave it nil
/// and send neither header.
public struct KavitaClientIdentity: Equatable, Sendable {
    /// The app's version, e.g. "1.0".
    public var version: String
    /// Kavita's device types: "TV", "Tablet", "Mobile".
    public var kind: String
    /// The screen in points, e.g. 1920 x 1080.
    public var screenWidth: Int
    public var screenHeight: Int
    /// Stays the same for this install, so Kavita counts one device.
    public var deviceID: String

    public init(version: String, kind: String, screenWidth: Int, screenHeight: Int, deviceID: String) {
        self.version = version
        self.kind = kind
        self.screenWidth = screenWidth
        self.screenHeight = screenHeight
        self.deviceID = deviceID
    }

    /// "web-app/1.0 (AtoReader/1.0; Ios; TV; 1920x1080; landscape)". Header
    /// values stay ASCII, so the written name's 。 is left out.
    public var clientLine: String {
        let version = Self.ascii(self.version).isEmpty ? "0" : Self.ascii(self.version)
        let orientation = screenWidth >= screenHeight ? "landscape" : "portrait"
        return "web-app/\(version) (AtoReader/\(version); Ios; \(Self.ascii(kind)); "
            + "\(max(screenWidth, 0))x\(max(screenHeight, 0)); \(orientation))"
    }

    public var headers: [String: String] {
        ["X-Kavita-Client": clientLine, "X-Device-Id": Self.ascii(deviceID)]
    }

    /// ASCII without spaces or the line's own separators.
    static func ascii(_ text: String) -> String {
        String(text.unicodeScalars.filter { $0.isASCII && $0.value > 0x20 && !";()/".unicodeScalars.contains($0) })
    }
}

public extension KavitaClient {
    /// Set once at launch (`MangaReaderApp`), read by every Kavita request.
    nonisolated(unsafe) static var identity: KavitaClientIdentity?
}
