import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// "Apple TV", "iPhone" or "iPad", for text like "This iPhone isn't
/// connected to a network" (John 2026-12-21: an iPhone said "Apple TV").
public enum DeviceName {
    public static var current: String {
        #if os(tvOS) || !canImport(UIKit)
        "Apple TV"
        #else
        UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        #endif
    }
}
