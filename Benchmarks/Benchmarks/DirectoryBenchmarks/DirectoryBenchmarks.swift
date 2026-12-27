import Benchmark
import BenchmarkSupport
import FilesKit

// These benchmarks measure the comparison, the plan of a sync, and the rules for ignored files.
// They use the two directories that DirectoryFixture makes.
//
// The files have 4 KB and are in the disk cache after the warmup, so the disk has little effect on
// the numbers. Each call gets an empty `Ignore()`, so that a ~/.filesignore cannot change the
// results.

let benchmarks: @Sendable () -> Void = {
    for count in [100, 1000] {
        onDirectories("directoryDifference", files: count) { fixture in
            await directoryDifference(left: fixture.left, right: fixture.right, ignore: Ignore())
        }

        onDirectories("directoryDifference fuzzy 0.8", files: count) { fixture in
            await directoryDifference(
                left: fixture.left, right: fixture.right, ignore: Ignore(), matchPrecision: 0.8)
        }

        // No name exists on both sides, so each left name is compared with each right name
        onDirectories(
            "directoryDifference fuzzy 0.8, every name differs", files: count,
            everyNameDiffers: true
        ) { fixture in
            await directoryDifference(
                left: fixture.left, right: fixture.right, ignore: Ignore(), matchPrecision: 0.8)
        }

        // A dry run copies nothing, so this measures only the comparison and the plan
        onDirectories("directorySync one-way dry run", files: count) { fixture in
            let plan = await directorySync(
                left: fixture.left, right: fixture.right, mode: .oneWay, dryRun: true,
                ignore: Ignore())
            return await plan.reduce(into: 0) { count, _ in count += 1 }
        }

        // All photos are already copied, to their own paths or to the paths from a pattern. The
        // second benchmark reads the tags of each photo.
        onPhotos("directorySync of copied photos", files: count, isNamedByTags: false)
        onPhotos("directorySync of copied photos, by a pattern", files: count, isNamedByTags: true)

        let paths = projectPaths(count)
        let ignore = Ignore(patterns: readmePatterns)
        // A path takes about 0.4 µs, so a call with 100 paths takes 40 µs. This is long enough to
        // measure each call separately.
        Benchmark("Ignore.shouldIgnore", configuration: .files(["n": "\(count)"])) { benchmark in
            for _ in benchmark.scaledIterations {
                blackHole(paths.filter { ignore.shouldIgnore($0) }.count)
            }
        }
    }
}

/// Registers a benchmark that runs a function with two directories of `count` files.
///
/// The directories exist only while the benchmark runs.
func onDirectories<Result>(
    _ name: String,
    files count: Int,
    everyNameDiffers: Bool = false,
    _ body: @escaping (DirectoryFixture) async -> Result
) {
    let fixture = DirectoryFixture(count: count, everyNameDiffers: everyNameDiffers)
    // These counts depend on the random seed of the hashes in Swift, which is different in each
    // process. With 100 files, the same code gave from 17,306 to 19,514 retains. With
    // SWIFT_DETERMINISTIC_HASHING=1, it always gave 17,822.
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

/// Registers a benchmark of a one-way dry run that finds nothing to copy.
///
/// Before the first run, this makes sure that the sync has no operations. A sync with operations
/// measures something else.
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

/// The example of a .filesignore file from the README.
let readmePatterns = [
    "*.o", "*.class", "build/", "node_modules/", "vendor/", ".git/", ".svn/", ".DS_Store",
    "Thumbs.db", "*.log", "!important.log", "/config.json", "build/**/*.txt",
]

/// Makes paths as in the folder of a project.
///
/// A quarter each are photos, source files, build products and logs. The rules ignore only the
/// build products and the logs.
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
