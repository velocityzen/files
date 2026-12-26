// swift-tools-version: 6.4
import PackageDescription

/// For the tag libraries and their tests. Async functions run on the caller's actor, as in the
/// fp packages.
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
            dependencies: [
                .product(name: "FP", package: "fp-swift"),
                .product(name: "FPBracket", package: "fp-swift-bracket"),
            ],
            swiftSettings: tagSettings
        ),
        .target(
            name: "ImageTags",
            dependencies: [
                "MediaBytes",
                .product(name: "FP", package: "fp-swift"),
            ],
            swiftSettings: tagSettings
        ),
        .target(
            name: "MusicTags",
            dependencies: [
                "MediaBytes",
                .product(name: "FP", package: "fp-swift"),
            ],
            swiftSettings: tagSettings
        ),
        .target(
            name: "VideoTags",
            dependencies: [
                "MediaBytes",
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
        // Files in many formats for the tag tests. Only tests depend on it, so no product
        // contains the samples, which have a license of their own.
        .target(
            name: "MediaSamples",
            path: "Tests/MediaSamples",
            exclude: ["expected.sh", "headers.py"],
            resources: [.copy("exiftool"), .copy("tagged"), .copy("pixls"), .copy("expected")],
            swiftSettings: tagSettings
        ),
    ]
)

// Each tag library has example tests in one target and property tests in another, as fp-swift
// has. Hegel's engine builds only on macOS and Linux.
let hegel: Target.Dependency = .product(
    name: "HegelTesting", package: "hegel-swift", condition: .when(platforms: [.macOS, .linux]))

// Damaged files for the property tests of every tag library
package.targets.append(
    .target(
        name: "MediaFuzzing",
        dependencies: ["MediaBytes", hegel],
        path: "Tests/MediaFuzzing",
        swiftSettings: tagSettings
    )
)

/// A library and the bytes that its tests make files of
func tested(_ library: String) -> [Target.Dependency] {
    Set([library, "MediaBytes"]).sorted().map { .target(name: $0) }
}

for library in ["MediaBytes", "ImageTags", "MusicTags", "VideoTags"] {
    package.targets += [
        .testTarget(
            name: "\(library)Tests",
            dependencies: tested(library) + ["MediaSamples"],
            path: "Tests/\(library)",
            swiftSettings: tagSettings
        ),
        .testTarget(
            name: "\(library)PropertyTests",
            dependencies: tested(library) + ["MediaFuzzing", "MediaSamples", hegel],
            swiftSettings: tagSettings
        ),
    ]
}
