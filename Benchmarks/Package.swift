// swift-tools-version: 6.4

import PackageDescription

// This is a separate package, so that FilesKit does not depend on the benchmark package. To run the
// benchmarks, use `swift package benchmark` in this directory.
let package = Package(
    name: "files-benchmarks",
    platforms: [.macOS(.v27)],
    dependencies: [
        .package(name: "Files", path: ".."),
        .package(
            url: "https://github.com/ordo-one/benchmark",
            .upToNextMajor(from: "1.38.1")
        ),
    ],
    targets: [
        .target(
            name: "BenchmarkSupport",
            dependencies: [
                .product(name: "Benchmark", package: "benchmark")
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)

// Each suite is a separate program in Benchmarks/, because the benchmark plugin looks for them
// there. It depends on the product that it measures.
let suites = [
    ("DirectoryBenchmarks", "FilesKit"),
    ("CueBenchmarks", "FilesKit"),
    ("ImageTagsBenchmarks", "ImageTags"),
    ("MusicTagsBenchmarks", "MusicTags"),
    ("VideoTagsBenchmarks", "VideoTags"),
]

for (suite, product) in suites {
    package.targets.append(
        .executableTarget(
            name: suite,
            dependencies: [
                "BenchmarkSupport",
                .product(name: product, package: "Files"),
                .product(name: "Benchmark", package: "benchmark"),
            ],
            path: "Benchmarks/\(suite)",
            swiftSettings: [.swiftLanguageMode(.v6)],
            plugins: [
                .plugin(name: "BenchmarkPlugin", package: "benchmark")
            ]
        )
    )
}
