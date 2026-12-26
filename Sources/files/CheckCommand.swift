import ArgumentParser
import FilesKit
import Foundation

extension Files {
    struct CheckCommand: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "check",
            abstract: "Check the settings and patterns in a .files, and read no other file",
            discussion: """
                Prints everything that is wrong in a .files, by its line, and a path that each
                pattern gives, with made-up tags. Ends with exit code 2 if something is wrong.

                \(PatternHelp.settings)

                \(PatternHelp.patterns)
                """
        )

        @Argument(
            help: ArgumentHelp(
                "Directories that have a .files, or paths of .files (default: the current directory)",
                valueName: "path"))
        var paths: [String] = []

        func run() async throws {
            var isRight = true
            for path in paths.isEmpty ? ["."] : paths {
                let report = await SettingsReport.check(path)
                print(report.text)
                isRight = isRight && report.problems.isEmpty
            }
            if !isRight { throw ExitCode(2) }
        }
    }
}
