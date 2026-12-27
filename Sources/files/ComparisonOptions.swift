import ArgumentParser
import FilesKit

/// The options that `compare`, `cp` and `sync` have in common.
///
/// An option replaces the setting in the `.files` files, and a setting replaces the default.
struct ComparisonOptions: ParsableArguments {
    @Option(
        name: .long,
        help:
            "Fuzzy filename matching threshold from 0.0 to 1.0 (default: 1.0 for exact matching)"
    )
    var matchPrecision: Double?

    @Option(
        name: .long,
        help:
            "File size difference tolerance for fuzzy matches from 0.0 to 1.0 (default: 0.0 for exact comparison)"
    )
    var sizeTolerance: Double?

    @Option(
        name: .long,
        help:
            "How many files to read and compare at once, at least 1 (default: \(defaultConcurrentReads)). Raise it for network volumes"
    )
    var concurrentReads: Int?

    @Flag(
        name: .customLong("ignore"), inversion: .prefixedNo,
        help: "Apply .filesignore patterns (default: on)")
    var useIgnore: Bool?

    @OptionGroup
    var patternOptions: PatternOptions

    @Flag(name: .long, help: "Disable .files configuration loading")
    var noConfig: Bool = false

    func validate() throws {
        if let concurrentReads, concurrentReads < 1 {
            throw ValidationError("--concurrent-reads must be at least 1")
        }
        if let matchPrecision, !(0...1).contains(matchPrecision) {
            throw ValidationError("--match-precision must be from 0.0 to 1.0")
        }
        if let sizeTolerance, !(0...1).contains(sizeTolerance) {
            throw ValidationError("--size-tolerance must be from 0.0 to 1.0")
        }
    }

    /// Loads the settings from the `.files` files of two directories.
    ///
    /// - Parameters:
    ///   - left: The path of the left directory.
    ///   - right: The path of the right directory.
    ///   - trustLeft: Pass `false` if the left directory is the source of a sync. Its `.files` then
    ///     cannot change settings that can cause the loss of files.
    /// - Returns: The settings, or no settings if the user gives `--no-config`.
    func config(left: String, right: String, trustLeft: Bool) async -> Config {
        noConfig
            ? Config()
            : await Config.load(leftPath: left, rightPath: right, trustLeft: trustLeft)
    }

    /// Combines the options with the settings, and prints the settings and their problems.
    ///
    /// - Parameters:
    ///   - config: The settings from ``config(left:right:trustLeft:)``.
    ///   - left: The path of the left directory.
    ///   - right: The path of the right directory.
    ///   - verbose: Pass `true` to print all settings.
    ///   - twoWay: Pass `true` for a two-way sync, which cannot use patterns.
    /// - Returns: The values for the comparison.
    /// - Throws: An exit code if a setting or a `.filesignore` file is not valid.
    func resolved(
        with config: Config, left: String, right: String, verbose: Bool, twoWay: Bool = false
    ) async throws -> ResolvedComparison {
        let noIgnore = useIgnore.map { !$0 } ?? config.noIgnore ?? false
        let ignore =
            noIgnore
            ? Ignore(patterns: [])
            : try await Ignore.load(leftPath: left, rightPath: right).validated.orExit()
        OutputFormatter.printConfig(config, ignore: ignore, verbose: verbose)
        return ResolvedComparison(
            ignore: ignore,
            matchPrecision: matchPrecision ?? config.matchPrecision ?? 1.0,
            sizeTolerance: sizeTolerance ?? config.sizeTolerance ?? 0.0,
            concurrentReads: concurrentReads ?? config.concurrentReads ?? defaultConcurrentReads,
            patterns: try patternOptions.patterns(config, twoWay: twoWay).orExit())
    }
}

/// The values for a comparison, from the options, the settings and the defaults.
struct ResolvedComparison {
    let ignore: Ignore
    let matchPrecision: Double
    let sizeTolerance: Double
    let concurrentReads: Int
    let patterns: PathPatterns
}

extension Config {
    /// The setting for the output format, or `nil` if there is none.
    var outputFormat: OutputFormat? {
        format.flatMap { OutputFormat(rawValue: $0) }
    }
}
