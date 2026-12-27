import ArgumentParser
import FilesKit
import Foundation

extension Files {
    /// Syncs two directories, in one direction or in both.
    ///
    /// The exit code is 0 if all operations succeed, 1 if one of them fails, and 2 if a setting is
    /// not valid.
    struct SyncCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "sync",
            abstract: "Synchronize two directories",
            discussion: """
                Synchronizes two directories with support for one-way and two-way sync modes.

                One-way sync: Mirrors source to destination (source -> destination)
                Two-way sync: Bidirectional sync with conflict resolution for modified files

                Conflict resolution strategies for two-way sync:
                - newest: Keep the file with the most recent modification time (default)
                - source: Always prefer the source file
                - destination: Always prefer the destination file
                - skip: Skip conflicting files, leave both unchanged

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
            help: "Enable two-way sync (bidirectional)")
        var twoWay: Bool?

        @Option(
            name: .long, help: "Conflict resolution: newest (default), source, destination, skip")
        var conflictResolution: ConflictResolutionOption?

        @Flag(
            name: .long, inversion: .prefixedNo,
            help: "Scan subdirectories recursively (default: on)")
        var recursive: Bool?

        @Flag(
            name: .long, inversion: .prefixedNo,
            help: "Delete files in destination that don't exist in source (one-way sync only)")
        var deletions: Bool?

        @Flag(
            name: .long,
            help:
                "Let --deletions delete all files in destination if the source has no files. Without this, the sync stops, because an empty source is often a drive that is not connected"
        )
        var allowEmptySource: Bool = false

        @Flag(
            name: .long, inversion: .prefixedNo,
            help:
                "Scan leaf directories on the right side for additional diff information (one-way sync without deletions only)"
        )
        var showMoreRight: Bool?

        @OptionGroup
        var transfer: TransferOptions

        mutating func run() async throws {
            let config = await transfer.comparison.config(
                left: sourcePath, right: destinationPath, trustLeft: false)

            // An option replaces the setting in .files, and a setting replaces the default
            let conflictResolution =
                conflictResolution
                ?? config.conflictResolution.flatMap { ConflictResolutionOption(argument: $0) }
                ?? .newest
            let isTwoWay = twoWay ?? config.twoWay ?? false

            try await transfer.run(
                Transfer(
                    action: .sync,
                    source: sourcePath,
                    destination: destinationPath,
                    mode: isTwoWay
                        ? .twoWay(conflictResolution: conflictResolution.resolution) : .oneWay,
                    recursive: recursive ?? config.recursive ?? true,
                    deletions: deletions ?? config.deletions ?? false,
                    allowEmptySource: allowEmptySource,
                    showMoreRight: showMoreRight ?? config.showMoreRight ?? false
                ),
                config: config)
        }
    }
}
