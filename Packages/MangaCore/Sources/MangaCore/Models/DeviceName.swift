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

    /// Words like "click" for "tap".
    static var isMac: Bool {
        #if targetEnvironment(macCatalyst)
        true
        #else
        false
        #endif
    }
}
