import Foundation
import QuartzCore
import UIKit

/// `-frameTimingLog <path>`: from launch, appends a line for every frame
/// that came later than the display expected (a hitch), and the app's
/// memory footprint once a second, to that file. `GridScrollSpeedUITests`
/// reads it from the Mac to work out the hitch time ratio of a scroll
/// (docs/MEASURING.md). Times are `CACurrentMediaTime()` seconds, which the
/// test runner shares on the simulator.
@MainActor
final class FrameTimingLog {
    static var shared: FrameTimingLog?

    private let handle: FileHandle
    private var link: CADisplayLink?
    private var expected: CFTimeInterval = 0
    private var lastMemory: CFTimeInterval = 0
    private var buffer = ""

    /// Starts logging when the launch arguments ask for it.
    static func startIfAsked() {
        guard shared == nil, let path = UserDefaults.standard.string(forKey: "frameTimingLog") else { return }
        FileManager.default.createFile(atPath: path, contents: nil)
        guard let handle = FileHandle(forWritingAtPath: path) else { return }
        shared = FrameTimingLog(handle: handle)
    }

    /// Adds a line of its own ("focus=12 cols=6"), stamped with the time.
    /// Nothing happens unless the log is on.
    static func note(_ text: @autoclosure () -> String) {
        guard let shared else { return }
        shared.buffer += String(format: "t=%.4f ", CACurrentMediaTime()) + text() + "\n"
    }

    private init(handle: FileHandle) {
        self.handle = handle
        let proxy = Proxy()
        proxy.owner = self
        let link = CADisplayLink(target: proxy, selector: #selector(Proxy.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    private final class Proxy: NSObject {
        weak var owner: FrameTimingLog?
        @objc func tick(_ link: CADisplayLink) { MainActor.assumeIsolated { owner?.tick(link) } }
    }

    private func tick(_ link: CADisplayLink) {
        let now = link.timestamp
        // A frame is late by how far it missed the time the last one promised.
        if expected > 0, now - expected > link.duration * 0.5 {
            buffer += String(format: "t=%.4f hitch_ms=%.1f\n", now, (now - expected) * 1000)
        }
        expected = link.targetTimestamp
        if now - lastMemory >= 1 {
            lastMemory = now
            buffer += String(format: "t=%.4f mem_mb=%.1f\n", now, Double(Self.footprint()) / 1_048_576)
            handle.write(Data(buffer.utf8))
            buffer = ""
        }
    }

    /// The app's physical memory footprint in bytes (what Xcode's memory gauge shows).
    private static func footprint() -> UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }
}
