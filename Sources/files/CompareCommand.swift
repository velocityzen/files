import ArgumentParser
import FilesKit
import Foundation

extension Files {
    /// Compares two directories.
    ///
    /// The exit code is 0 if the directories are the same, 1 if they are different, and 2 if an
    /// error occurs.
    struct CompareCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "compare",
            abstract: "Compare two directories and find differences",
            discussion: """
                Recursively compares two directories and reports files that are:
                - Only in the left directory
                - Only in the right directory
                - Modified (different content)
                - Unchanged (identical)

                Options can also be set in a .files configuration file placed in either directory.
                CLI flags override .files settings. Use --no-config to disable .files loading.
                'files check' lists the settings, and checks the ones in a .files.

                \(PatternHelp.patterns)
                """
        )

        @Argument(help: "The left directory to compare")
        var leftPath: String

        @Argument(help: "The right directory to compare")
        var rightPath: String

        @Flag(
            name: .long, inversion: .prefixedNo,
            help: "Scan subdirectories recursively (default: on)")
        var recursive: Bool?

        @Flag(
            name: [.short, .long], inversion: .prefixedNo,
            help: "Show detailed output with all file paths")
        var verbose: Bool?

        @Option(name: .long, help: "Output format: text (default), json, summary")
        var format: OutputFormat?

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

        mutating func run() async throws {
            let config =
                noConfig
                ? Config()
                : await Config.load(leftPath: leftPath, rightPath: rightPath)

            // An option replaces the setting in .files, and a setting replaces the default
            let recursive = recursive ?? config.recursive ?? true
            let verbose = verbose ?? config.verbose ?? false
            let format =
                format ?? config.format.flatMap { OutputFormat(rawValue: $0) } ?? .text
            let matchPrecision = matchPrecision ?? config.matchPrecision ?? 1.0
            let sizeTolerance = sizeTolerance ?? config.sizeTolerance ?? 0.0
            let concurrentReads =
                concurrentReads ?? config.concurrentReads ?? defaultConcurrentReads
            let noIgnore = useIgnore.map { !$0 } ?? config.noIgnore ?? false

            let ignore =
                noIgnore
                ? Ignore(patterns: [])
                : try await Ignore.load(leftPath: leftPath, rightPath: rightPath).validated.orExit()

            OutputFormatter.printConfig(config, ignore: ignore, verbose: verbose)
            let patterns = try patternOptions.patterns(config).orExit()

            let subject = "\(Status.name(of: leftPath)) and \(Status.name(of: rightPath))"
            let message = "Comparing \(subject)"
            Status.working(message)

            let diffResult = await directoryDifference(
                left: leftPath,
                right: rightPath,
                recursive: recursive,
                ignore: ignore,
                matchPrecision: matchPrecision,
                sizeTolerance: sizeTolerance,
                concurrentReads: concurrentReads,
                patterns: patterns,
                onTagsRead: TagProgress(then: message).show
            )

            switch diffResult {
                case .success(let diff):
                    try OutputFormatter.printDifferenceResults(
                        diff: diff, format: format, verbose: verbose)
                    let unreadable = diff.unreadableFiles.count
                    guard unreadable == 0 else {
                        Status.failed("\(unreadable) file(s) cannot be read: \(subject)")
                        throw ExitCode(2)
                    }
                    Status.done(Status.comparison(diff, of: subject))
                    throw diff.hasDifferences ? ExitCode(1) : ExitCode.success

                case .failure(let error):
                    OutputFormatter.printError(error)
                    Status.failed(error.localizedDescription)
                    throw ExitCode(2)
            }
        }
    }
}
