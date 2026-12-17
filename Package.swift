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
                .product(name: "FP", package: "fp-swift"),
                .product(name: "FPBracket", package: "fp-swift-bracket"),
            ],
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
                "files",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "FP", package: "fp-swift"),
                .product(name: "ProgramStatus", package: "ProgramStatus"),
                .product(name: "HegelTesting", package: "hegel-swift"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
    ]
)
