import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// "Apple TV", "iPhone", "iPad" or "Mac", for text like "This iPhone isn't
/// connected to a network" (John 2026-12-21: an iPhone said "Apple TV").
public enum DeviceName {
    public static var current: String {
        #if os(tvOS) || !canImport(UIKit)
        "Apple TV"
        #elseif targetEnvironment(macCatalyst)
        "Mac"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }

    /// `text`, written for a touch screen, in this device's words: a Mac
    /// says "click" for "tap".
    public static func words(_ text: String) -> String {
        guard isMac else { return text }
        return [("Double tap", "Double-click"), ("his device", "his Mac"), ("old a finger on", "old a click on"), ("Tap", "Click"), ("tap", "click")]
            .reduce(text) { $0.replacingOccurrences(of: $1.0, with: $1.1) }
    }

    static var isMac: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }
}
