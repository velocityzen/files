// swift-tools-version: 6.4
import PackageDescription

let package = Package(
    name: "Files",
    platforms: [
        .macOS(.v27)
    ],
    products: [
        .library(
            name: "FilesKit",
            targets: ["FilesKit"]
        ),
        // Each kind of media tags is a library of its own, to use without FilesKit
        .library(
            name: "ImageTags",
            targets: ["ImageTags"]
        ),
        .library(
            name: "MusicTags",
            targets: ["MusicTags"]
        ),
        .library(
            name: "VideoTags",
            targets: ["VideoTags"]
        ),
        .executable(
            name: "files",
            targets: ["files"]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        .package(url: "https://github.com/velocityzen/fp-swift", from: "4.9.0"),
        .package(url: "https://github.com/velocityzen/fp-swift-bracket", from: "3.0.3"),
        .package(url: "https://github.com/velocityzen/ProgramStatus", from: "0.4.1"),
        // Property-based tests. Test targets only, so FilesKit's users never fetch it.
        .package(url: "https://github.com/velocityzen/hegel-swift", from: "0.53.0"),
    ],
    targets: [
        .target(
            name: "FilesKit",
            dependencies: [
                "ImageTags",
                "MusicTags",
                "VideoTags",
                .product(name: "FP", package: "fp-swift"),
                .product(name: "FPBracket", package: "fp-swift-bracket"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // What the tag libraries share: reading bytes that a damaged file can't lead astray
        .target(
            name: "MediaBytes",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "ImageTags",
            dependencies: ["MediaBytes"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "MusicTags",
            dependencies: ["MediaBytes"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "VideoTags",
            dependencies: ["MediaBytes"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "files",
            dependencies: [
                "FilesKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "FP", package: "fp-swift"),
                .product(name: "ProgramStatus", package: "ProgramStatus"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "FilesTests",
            dependencies: [
                "FilesKit",
                "ImageTags",
                "MusicTags",
                "VideoTags",
                "files",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "FP", package: "fp-swift"),
                .product(name: "ProgramStatus", package: "ProgramStatus"),
                .product(name: "HegelTesting", package: "hegel-swift"),
            ],
            path: "Tests/FilesKit",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // Files in many formats for the tag tests. Only tests depend on it, so no product
        // contains the samples, which have a license of their own.
        .target(
            name: "MediaSamples",
            path: "Tests/MediaSamples",
            exclude: ["expected.sh"],
            resources: [.copy("exiftool"), .copy("tagged"), .copy("expected")],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
    ]
)

for library in ["MediaBytes", "ImageTags", "MusicTags", "VideoTags"] {
    package.targets.append(
        .testTarget(
            name: "\(library)Tests",
            dependencies: [
                .target(name: library),
                "MediaSamples",
                .product(name: "HegelTesting", package: "hegel-swift"),
            ],
            path: "Tests/\(library)",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    )
}
