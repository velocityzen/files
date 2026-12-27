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

        @OptionGroup
        var comparison: ComparisonOptions

        mutating func run() async throws {
            let config = await comparison.config(left: leftPath, right: rightPath, trustLeft: true)

            // An option replaces the setting in .files, and a setting replaces the default
            let recursive = recursive ?? config.recursive ?? true
            let verbose = verbose ?? config.verbose ?? false
            let format = format ?? config.outputFormat ?? .text
            let comparison = try await comparison.resolved(
                with: config, left: leftPath, right: rightPath, verbose: verbose)

            let subject = "\(Status.name(of: leftPath)) and \(Status.name(of: rightPath))"
            let message = "Comparing \(subject)"
            Status.working(message)

            let diffResult = await directoryDifference(
                left: leftPath,
                right: rightPath,
                recursive: recursive,
                ignore: comparison.ignore,
                matchPrecision: comparison.matchPrecision,
                sizeTolerance: comparison.sizeTolerance,
                concurrentReads: comparison.concurrentReads,
                patterns: comparison.patterns,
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
