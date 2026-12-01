// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MangaCore",
    platforms: [.tvOS(.v17), .macOS(.v14), .iOS(.v17)],
    products: [
        .library(name: "MangaCore", targets: ["MangaCore"]),
    ],
    targets: [
        // libarchive 3.7.7 (BSD 2-clause, Sources/CArchive/COPYING), cut
        // down to its RAR, RAR5, ZIP and 7z readers for CBR/RAR comics
        // (docs/FOLDERS.md). Configuration: Sources/CArchive/config.h.
        .target(name: "CArchive",
                exclude: ["COPYING"],
                cSettings: [.define("HAVE_CONFIG_H"), .headerSearchPath(".")],
                linkerSettings: [.linkedLibrary("z")]),
        .target(name: "MangaCore",
                dependencies: ["CArchive"],
                resources: [.copy("FreeLibrary/catalog.json")]),
        .testTarget(name: "MangaCoreTests", dependencies: ["MangaCore"],
                    resources: [.copy("Fixtures")]),
    ]
)
