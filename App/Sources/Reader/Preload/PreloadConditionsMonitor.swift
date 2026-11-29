import Foundation
import Network
import UIKit
import MangaCore

/// Watches what decides how much the chapter preloader may do: Low Data
/// Mode and cellular (NWPathMonitor), Low Power Mode, heat and memory
/// warnings. `PreloadPlan` turns these into page counts.
final class PreloadConditionsMonitor: @unchecked Sendable {
    static let shared = PreloadConditionsMonitor()

    /// How long after a memory warning preloading stays modest.
    static let memoryWarningCooldown: TimeInterval = 5 * 60

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var path: (constrained: Bool, expensive: Bool) = (false, false)
    private var lastMemoryWarning: Date?
    private var observer: NSObjectProtocol?

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.withLock { self.path = (path.isConstrained, path.isExpensive) }
        }
        monitor.start(queue: DispatchQueue(label: "PreloadConditionsMonitor"))
        observer = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { [weak self] _ in
            guard let self else { return }
            self.lock.withLock { self.lastMemoryWarning = Date() }
        }
    }

    var current: PreloadConditions {
        let info = ProcessInfo.processInfo
        return lock.withLock {
            PreloadConditions(
                isConstrained: path.constrained || Self.forcedLimit == "constrained",
                isExpensive: path.expensive || Self.forcedLimit == "limited",
                isLowPowerMode: info.isLowPowerModeEnabled,
                isHot: info.thermalState == .serious || info.thermalState == .critical,
                hadRecentMemoryWarning: lastMemoryWarning.map { Date().timeIntervalSince($0) < Self.memoryWarningCooldown } ?? false)
        }
    }

    /// UI tests: `-preloadConditions constrained|limited`.
    private static let forcedLimit = UserDefaults.standard.string(forKey: "preloadConditions")
}
