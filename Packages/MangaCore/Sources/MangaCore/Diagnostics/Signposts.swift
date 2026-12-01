import Foundation
#if canImport(os)
import os
#endif

/// Timing markers for Instruments (docs/MEASURING.md). Each interval shows
/// under Points of Interest in the "MangaReader" subsystem, so a recording
/// says how long downloads, decodes and filters took on a real device.
/// When nothing is recording, a signpost costs a few nanoseconds.
public enum Signposts {
    #if canImport(os)
    public static let signposter = OSSignposter(subsystem: "com.rustedimac.MangaReader", category: .pointsOfInterest)
    #endif

    /// Runs `body` inside a named interval.
    @inline(__always)
    public static func interval<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        #if canImport(os)
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        defer { signposter.endInterval(name, state) }
        #endif
        return try body()
    }

    /// Runs async `body` inside a named interval. (A separate name, so a
    /// synchronous `interval` inside an async function is never ambiguous.)
    @inline(__always)
    public static func asyncInterval<T>(_ name: StaticString, _ body: () async throws -> T) async rethrows -> T {
        #if canImport(os)
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        defer { signposter.endInterval(name, state) }
        #endif
        return try await body()
    }

    /// A single moment (a page turn, a cache miss).
    @inline(__always)
    public static func event(_ name: StaticString) {
        #if canImport(os)
        signposter.emitEvent(name)
        #endif
    }
}
