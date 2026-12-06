// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MangaCore",
    platforms: [.tvOS("26.0"), .macOS(.v14), .iOS("26.0")],
    products: [
        .library(name: "MangaCore", targets: ["MangaCore"]),
    ],
    targets: [
        // libarchive 3.7.7 (BSD 2-clause, Sources/CArchive/COPYING), cut
        // down to its RAR, RAR5, ZIP and 7z readers for CBR/RAR and CB7 comics
        // (docs/FOLDERS.md). Configuration: Sources/CArchive/config.h.
        // liblzma from XZ Utils 5.8.5 (0BSD, Sources/CLZMA/COPYING.0BSD),
        // decoders only: LZMA/LZMA2 for 7z and CB7 in CArchive.
        // Configuration: Sources/CLZMA/config.h.
        .target(name: "CLZMA",
                exclude: ["COPYING", "COPYING.0BSD"],
                cSettings: [
                    .define("HAVE_CONFIG_H"), .headerSearchPath("."),
                    .headerSearchPath("common"), .headerSearchPath("check"), .headerSearchPath("lz"),
                    .headerSearchPath("lzma"), .headerSearchPath("rangecoder"), .headerSearchPath("delta"),
                    .headerSearchPath("simple"), .headerSearchPath("tuklib"),
                ]),
        .target(name: "CArchive",
                dependencies: ["CLZMA"],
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
