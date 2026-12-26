import ArgumentParser
import FilesKit
import Foundation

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
            - Dry-run mode for previewing changes
            """,
        version: "1.6.0",
        subcommands: [
            CompareCommand.self,
            CompareSnapshotCommand.self,
            SyncCommand.self,
            CopyCommand.self,
            CutCommand.self,
            TagsCommand.self,
        ],
        defaultSubcommand: CompareCommand.self
    )
}
