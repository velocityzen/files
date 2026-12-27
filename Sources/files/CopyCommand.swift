import ArgumentParser
import FilesKit
import Foundation

extension Files {
    /// Copies new and modified files from one directory to another.
    ///
    /// The exit code is 0 if all operations succeed, 1 if one of them fails, and 2 if a setting is
    /// not valid.
    struct CopyCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "cp",
            abstract: "Copy new and modified files from source to destination",
            discussion: """
                Copies files from source to destination directory.

                This command will:
                - Copy files that exist only in source
                - Update files that are modified (different content)

                Options can also be set in a .files configuration file placed in either directory.
                CLI flags override .files settings. Use --no-config to disable .files loading.
                'files check' lists the settings, and checks the ones in a .files.

                \(PatternHelp.patterns)
                """
        )

        @Argument(help: "The source directory")
        var sourcePath: String

        @Argument(help: "The destination directory")
        var destinationPath: String

        @Flag(
            name: .long, inversion: .prefixedNo,
            help: "Scan leaf directories on the right side for additional diff information")
        var showMoreRight: Bool?

        @Flag(
            name: .long, inversion: .prefixedNo,
            help: "List the changes, with the new path of each file, and apply none")
        var dryRun: Bool?

        @Flag(
            name: [.short, .long], inversion: .prefixedNo,
            help: "Show detailed output with all operations. A dry run lists them by default")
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
            Signals.cleanUpBeforeEnd()
            // The .files of the source cannot change settings that can cause the loss of files
            let config =
                noConfig
                ? Config()
                : await Config.load(
                    leftPath: sourcePath, rightPath: destinationPath, trustLeft: false)

            // An option replaces the setting in .files, and a setting replaces the default
            let showMoreRight = showMoreRight ?? config.showMoreRight ?? false
            let dryRun = dryRun ?? config.dryRun ?? false
            // A dry run lists the files, unless the user turned this off
            let listsFiles = verbose ?? config.verbose ?? dryRun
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
                : try await Ignore.load(leftPath: sourcePath, rightPath: destinationPath).validated
                    .orExit()

            OutputFormatter.printConfig(config, ignore: ignore, verbose: verbose)
            let patterns = try patternOptions.patterns(config).orExit()

            if dryRun {
                OutputFormatter.printDiagnostic("🔍 DRY RUN - No changes will be made", "")
            }

            let status = TransferStatus(.copy, from: sourcePath, to: destinationPath)
            status.started()

            // Only the text format shows progress
            let isMute = format != .text || dryRun
            var progress = ProgressPrinter()
            let reportFile = status.fileReporter(dryRun: dryRun)

            let progressStream = await directorySync(
                left: sourcePath,
                right: destinationPath,
                mode: .oneWay,
                recursive: true,
                deletions: false,
                showMoreRight: showMoreRight,
                dryRun: dryRun,
                ignore: ignore,
                matchPrecision: matchPrecision,
                sizeTolerance: sizeTolerance,
                concurrentReads: concurrentReads,
                patterns: patterns,
                onTagsRead: TagProgress(then: status.message).show
            )

            var latestResults: [FileOperation: OperationResult] = [:]
            for await result in progressStream {
                let operation =
                    switch result {
                        case .success(let success): success.operation
                        case .failure(let failure): failure.operation
                    }
                latestResults[operation] = result
                if !isMute {
                    progress.print(result)
                }
                reportFile(result)
            }

            progress.finish()

            let results = Array(latestResults.values)

            OutputFormatter.printResults(
                format: format,
                results: results,
                verbose: listsFiles,
                dryRun: dryRun
            )

            status.finished(results, dryRun: dryRun)
            if results.failed > 0 {
                throw ExitCode(1)
            }
        }
    }
}
