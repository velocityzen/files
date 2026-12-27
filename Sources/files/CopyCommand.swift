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

        @OptionGroup
        var transfer: TransferOptions

        mutating func run() async throws {
            let config = await transfer.comparison.config(
                left: sourcePath, right: destinationPath, trustLeft: false)
            try await transfer.run(
                Transfer(
                    action: .copy,
                    source: sourcePath,
                    destination: destinationPath,
                    showMoreRight: showMoreRight ?? config.showMoreRight ?? false
                ),
                config: config)
        }
    }
}
