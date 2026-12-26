import Benchmark
import BenchmarkSupport
import FilesKit

// Comparing, sync planning and ignore matching on two directory trees on disk (see
// DirectoryFixture). Files are 4 KB and sit in the disk cache after warmup, so the numbers are
// FilesKit's own scanning, matching and the reads it asks for. Every call gets an explicit
// `Ignore()`, so a ~/.filesignore on the machine running them can't change the results.

let benchmarks: @Sendable () -> Void = {
    for count in [100, 1000] {
        onDirectories("directoryDifference", files: count) { fixture in
            await directoryDifference(left: fixture.left, right: fixture.right, ignore: Ignore())
        }

        onDirectories("directoryDifference fuzzy 0.8", files: count) { fixture in
            await directoryDifference(
                left: fixture.left, right: fixture.right, ignore: Ignore(), matchPrecision: 0.8)
        }

        // No name is on both sides, so every left name is compared with every right name
        onDirectories(
            "directoryDifference fuzzy 0.8, every name differs", files: count,
            everyNameDiffers: true
        ) { fixture in
            await directoryDifference(
                left: fixture.left, right: fixture.right, ignore: Ignore(), matchPrecision: 0.8)
        }

        // A dry run plans the operations without copying anything, so it measures the
        // comparison plus planning
        onDirectories("directorySync one-way dry run", files: count) { fixture in
            let plan = await directorySync(
                left: fixture.left, right: fixture.right, mode: .oneWay, dryRun: true,
                ignore: Ignore())
            return await plan.reduce(into: 0) { count, _ in count += 1 }
        }

        // Photos that are all copied already, at the paths of the left or at those that a
        // pattern gives. The second one reads the tags of every photo.
        onPhotos("directorySync of copied photos", files: count, isNamedByTags: false)
        onPhotos("directorySync of copied photos, by a pattern", files: count, isNamedByTags: true)

        let paths = projectPaths(count)
        let ignore = Ignore(patterns: readmePatterns)
        // About 0.4 µs a path, so a call takes 40 µs at 100 paths: long enough to time one
        // call at a time
        Benchmark("Ignore.shouldIgnore", configuration: .files(["n": "\(count)"])) { benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(paths.filter { ignore.shouldIgnore($0) }.count)
            }
        }
    }
}

/// Registers a benchmark that calls `body` on its own directory fixture of `count` files,
/// created before the benchmark runs and removed after
func onDirectories<Result>(
    _ name: String,
    files count: Int,
    everyNameDiffers: Bool = false,
    _ body: @escaping (DirectoryFixture) async -> Result
) {
    let fixture = DirectoryFixture(count: count, everyNameDiffers: everyNameDiffers)
    // These counts depend on the random seed that Swift hashes with, which is another one in each
    // process. At 100 files, the same code gave from 17,306 to 19,514 retains, and always 17,822
    // with SWIFT_DETERMINISTIC_HASHING=1.
    let arcTolerance = everyNameDiffers ? 15 : checkedTolerance
    Benchmark(name, configuration: .files(["n": "\(count)"], arcTolerance: arcTolerance)) {
        benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(await body(fixture))
        }
    } setup: {
        try fixture.create()
    } teardown: {
        fixture.remove()
    }
}

/// Registers a benchmark of a one-way dry run that finds nothing to copy. The operations that it
/// plans are counted once before, because a run that copies something measures another thing.
func onPhotos(_ name: String, files count: Int, isNamedByTags: Bool) {
    let fixture = PhotoFixture(count: count, isNamedByTags: isNamedByTags)
    let plan = { () async throws -> Int in
        let pattern = try PathPattern.parse(PhotoFixture.pattern, for: .image).get()
        return await directorySync(
            left: fixture.left, right: fixture.right, mode: .oneWay, dryRun: true,
            ignore: Ignore(), patterns: PathPatterns(isNamedByTags ? [pattern] : [])
        )
        .reduce(into: 0) { count, _ in count += 1 }
    }
    Benchmark(name, configuration: .files(["n": "\(count)"])) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(try await plan())
        }
    } setup: {
        try fixture.create()
        let operations = try await plan()
        precondition(operations == 0, "\(operations) photos are not where the pattern puts them")
    } teardown: {
        fixture.remove()
    }
}

/// The example .filesignore from the README
let readmePatterns = [
    "*.o", "*.class", "build/", "node_modules/", "vendor/", ".git/", ".svn/", ".DS_Store",
    "Thumbs.db", "*.log", "!important.log", "/config.json", "build/**/*.txt",
]

/// Paths of the kinds a project tree holds, a quarter each: photos and sources, which no
/// pattern ignores, and build output and logs, which patterns do
func projectPaths(_ count: Int) -> [String] {
    (0..<count).map { index in
        switch index % 4 {
            case 0: "album \(index / 10)/photo-\(index).jpg"
            case 1: "Sources/Module\(index / 10)/File\(index).swift"
            case 2: "build/out \(index / 10)/notes-\(index).txt"
            default: "logs/run-\(index).log"
        }
    }
}
