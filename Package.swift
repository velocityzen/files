// swift-tools-version: 6.4
import PackageDescription

/// The settings for the tag libraries and their tests.
///
/// Async functions run on the actor of the caller, as in the fp-swift packages.
let tagSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v6),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
]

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
        // You can use each tag library without FilesKit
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
        // Before version 1.0.0, a new minor version of Bytes can change its API
        .package(url: "https://github.com/velocityzen/Bytes", .upToNextMinor(from: "0.5.0")),
        // Finds the format of a file from its content
        .package(url: "https://github.com/velocityzen/FileType", from: "3.1.0"),
        .package(url: "https://github.com/velocityzen/fp-swift", from: "4.9.0"),
        .package(url: "https://github.com/velocityzen/fp-swift-bracket", from: "3.0.3"),
        .package(url: "https://github.com/velocityzen/ProgramStatus", from: "0.4.1"),
        // Property-based tests. Only test targets use this package.
        .package(url: "https://github.com/velocityzen/hegel-swift", from: "0.53.0"),
    ],
    targets: [
        .target(
            name: "FilesKit",
            dependencies: [
                "ImageTags",
                "MusicTags",
                "VideoTags",
                .product(name: "Bytes", package: "Bytes"),
                .product(name: "FileType", package: "FileType"),
                .product(name: "FP", package: "fp-swift"),
                .product(name: "FPBracket", package: "fp-swift-bracket"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        // The code that several tag libraries share, such as the error and the dates. The Bytes
        // package reads the files.
        .target(
            name: "BytesReader",
            dependencies: [
                .product(name: "Bytes", package: "Bytes"),
                .product(name: "FileType", package: "FileType"),
                .product(name: "FP", package: "fp-swift"),
                .product(name: "FPBracket", package: "fp-swift-bracket"),
            ],
            swiftSettings: tagSettings
        ),
        .target(
            name: "ImageTags",
            dependencies: [
                "BytesReader",
                .product(name: "Bytes", package: "Bytes"),
                .product(name: "FileType", package: "FileType"),
                .product(name: "FP", package: "fp-swift"),
            ],
            swiftSettings: tagSettings
        ),
        .target(
            name: "MusicTags",
            dependencies: [
                "BytesReader",
                .product(name: "Bytes", package: "Bytes"),
                .product(name: "FileType", package: "FileType"),
                .product(name: "FP", package: "fp-swift"),
            ],
            swiftSettings: tagSettings
        ),
        .target(
            name: "VideoTags",
            dependencies: [
                "BytesReader",
                .product(name: "Bytes", package: "Bytes"),
                .product(name: "FileType", package: "FileType"),
                .product(name: "FP", package: "fp-swift"),
            ],
            swiftSettings: tagSettings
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
                "MediaSamples",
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
        // Media files in many formats for the tag tests. The files have their own license, so no
        // product contains them.
        .target(
            name: "MediaSamples",
            path: "Tests/MediaSamples",
            exclude: ["expected.sh", "headers.py"],
            resources: [
                .copy("exiftool"), .copy("tagged"), .copy("taglib"), .copy("pixls"),
                .copy("expected"),
            ],
            swiftSettings: tagSettings
        ),
    ]
)

// Each tag library has one target with example tests and one with property tests, as in fp-swift.
// The engine of Hegel is available only on macOS and Linux.
let hegel: Target.Dependency = .product(
    name: "HegelTesting", package: "hegel-swift", condition: .when(platforms: [.macOS, .linux]))

let bytes: Target.Dependency = .product(name: "Bytes", package: "Bytes")
let fileType: Target.Dependency = .product(name: "FileType", package: "FileType")

// Makes damaged files for the property tests of all tag libraries
package.targets.append(
    .target(
        name: "MediaFuzzing",
        dependencies: ["BytesReader", bytes, fileType, hegel],
        path: "Tests/MediaFuzzing",
        swiftSettings: tagSettings
    )
)

/// Returns the dependencies that all tests of a library need.
func tested(_ library: String) -> [Target.Dependency] {
    Set([library, "BytesReader"]).sorted().map { .target(name: $0) }
}

for library in ["BytesReader", "ImageTags", "MusicTags", "VideoTags"] {
    package.targets += [
        .testTarget(
            name: "\(library)Tests",
            dependencies: tested(library) + ["MediaSamples", bytes, fileType],
            path: "Tests/\(library)",
            swiftSettings: tagSettings
        ),
        .testTarget(
            name: "\(library)PropertyTests",
            dependencies: tested(library) + [
                "MediaFuzzing", "MediaSamples", bytes, fileType, hegel,
            ],
            swiftSettings: tagSettings
        ),
    ]
}
