import ArgumentParser
import FilesKit

/// The options that `cp` and `sync` have in common.
struct TransferOptions: ParsableArguments {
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

    @OptionGroup
    var comparison: ComparisonOptions

    /// Syncs the two directories, and prints the progress and the results.
    ///
    /// - Parameters:
    ///   - transfer: The directories and what to do with them.
    ///   - config: The settings from the `.files` files.
    /// - Throws: The exit code 1 if an operation fails, or 2 if a setting is not valid.
    func run(_ transfer: Transfer, config: Config) async throws {
        Signals.cleanUpBeforeEnd()
        let dryRun = dryRun ?? config.dryRun ?? false
        // A dry run lists the files, unless the user turned this off
        let listsFiles = verbose ?? config.verbose ?? dryRun
        let format = format ?? config.outputFormat ?? .text
        let comparison = try await comparison.resolved(
            with: config, left: transfer.source, right: transfer.destination,
            verbose: verbose ?? config.verbose ?? false, twoWay: transfer.isTwoWay)

        if transfer.isTwoWay && transfer.deletions {
            OutputFormatter.printDiagnostic(
                "Warning: a two-way sync deletes no files, so 'deletions' has no effect. A file that only one side has is copied to the other side"
            )
        }
        if dryRun {
            OutputFormatter.printDiagnostic("🔍 DRY RUN - No changes will be made", "")
        }

        let status = TransferStatus(
            transfer.action, from: transfer.source, to: transfer.destination)
        status.started()

        let stream = await directorySync(
            left: transfer.source,
            right: transfer.destination,
            mode: transfer.mode,
            recursive: transfer.recursive,
            deletions: transfer.deletions,
            allowEmptySource: transfer.allowEmptySource,
            showMoreRight: transfer.showMoreRight,
            dryRun: dryRun,
            ignore: comparison.ignore,
            matchPrecision: comparison.matchPrecision,
            sizeTolerance: comparison.sizeTolerance,
            concurrentReads: comparison.concurrentReads,
            patterns: comparison.patterns,
            onTagsRead: TagProgress(then: status.message).show
        )

        // Only the text format shows progress
        let isMute = format != .text || dryRun
        var progress = ProgressPrinter()
        let reportFile = status.fileReporter(dryRun: dryRun)
        var latestResults = LatestResults()
        for await result in stream {
            latestResults.add(result)
            if !isMute {
                progress.print(result)
            }
            reportFile(result)
        }
        progress.finish()

        let results = latestResults.all
        try OutputFormatter.printResults(
            format: format, results: results, verbose: listsFiles, dryRun: dryRun)
        status.finished(results, dryRun: dryRun)
        if case .emptySource = results.failedOperations.first?.error as? DirectorySyncError {
            OutputFormatter.printDiagnostic("If the source must be empty, use --allow-empty-source")
        }
        if results.failed > 0 {
            throw ExitCode(1)
        }
    }
}

/// Two directories, and what `cp` or `sync` does with them.
struct Transfer {
    let action: TransferStatus.Action
    let source: String
    let destination: String
    var mode: SyncMode = .oneWay
    var recursive = true
    var deletions = false
    var allowEmptySource = false
    let showMoreRight: Bool

    var isTwoWay: Bool {
        if case .twoWay = mode { true } else { false }
    }
}
