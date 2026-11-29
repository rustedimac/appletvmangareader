// swift-tools-version: 6.0
// Throwaway research spike. Never merge into main. See README.md.
import PackageDescription

let tools = ["probe", "ocr-bench", "translate-bench", "llm-bench", "panels-bench", "misc-bench"]
let learnerTools = ["dict-build", "learner-bench"]

let package = Package(
    name: "AppleIntelligenceSpike",
    platforms: [.macOS("26.4")],
    targets: [
        .target(name: "SpikeKit", path: "Sources/SpikeKit"),
        // LearnerKit is written to be movable into the app later: Foundation + SQLite only, no AppKit/UIKit.
        .target(name: "LearnerKit", path: "Sources/LearnerKit", linkerSettings: [.linkedLibrary("sqlite3")])
    ] + tools.map {
        .executableTarget(name: $0, dependencies: ["SpikeKit"], path: "Sources/\($0)")
    } + learnerTools.map {
        .executableTarget(name: $0, dependencies: ["SpikeKit", "LearnerKit"], path: "Sources/\($0)")
    },
    swiftLanguageModes: [.v5]
)
