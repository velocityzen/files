import ArgumentParser
import FilesKit
import Foundation

/// The `files` command. Each subcommand is in an extension of this type.
@main
struct Files: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "files",
        abstract: "Files Toolbox",
        discussion: """
            - Directory comparison and difference reporting
            - Snapshot comparison
            - One-way and two-way directory synchronization
            - Copy new and modified files without deletion
            - Conflict resolution strategies
            - Cue sheet splitting of album images
            - Tags of images, music and videos, and names made from them
            - Checks of settings and patterns before a copy
            - Dry-run mode for previewing changes
            """,
        // The release workflow writes the version from the tag here
        version: "dev",
        subcommands: [
            CompareCommand.self,
            CompareSnapshotCommand.self,
            SyncCommand.self,
            CopyCommand.self,
            CutCommand.self,
            TagsCommand.self,
            CheckCommand.self,
        ],
        defaultSubcommand: CompareCommand.self
    )

    /// Starts the program.
    ///
    /// The signals belong to the process and not to a command. A test can therefore run a command in
    /// its own process, and its signals stay the same.
    static func main() async {
        Signals.cleanUpBeforeEnd()
        await main(nil)
    }
}
