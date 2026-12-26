import ArgumentParser
import FP
import FilesKit
import Foundation

extension Files {
    struct TagsCommand: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "tags",
            abstract: "Show the tags of media files, and the path that a pattern gives them",
            discussion: """
                Prints each tag that has a value, by its name in a pattern, such as
                "camera: Canon EOS R5". With --pattern, also prints the path that the pattern
                gives the file, or the tags that it needs and the file does not have.

                The files count as one copy: the tracks of an album get as many digits as the
                biggest track number among them needs.

                \(PatternHelp.patterns)
                """
        )

        enum Format: String, ExpressibleByArgument, CaseIterable {
            case text
            case json
        }

        @Argument(help: ArgumentHelp("The image, music or video files", valueName: "file"))
        var paths: [String]

        @Option(name: .long, help: "A pattern to try, such as '{year}/{month}/{file}'")
        var pattern: String?

        @Option(name: .long, help: "Output format: text, json")
        var format: Format = .text

        /// Ends with 2 for a pattern that is not valid, and with 1 if a file could not be read
        func run() throws {
            let patterns = try patterns().get()
            let reports = TagsReport.all(paths, patterns: patterns)
            switch format {
                case .text: reports.forEach { print($0.text) }
                case .json: OutputFormatter.printJSON(reports.map(\.json))
            }
            if reports.contains(where: \.isFailed) { throw ExitCode(1) }
        }

        /// The pattern for each kind among the files. The kinds have different tags, so a
        /// pattern can be right for one of them and wrong for another.
        private func patterns() -> Result<PathPatterns, ExitCode> {
            guard let pattern else {
                return .success(PathPatterns())
            }
            let kinds = Set(paths.compactMap { MediaKind(fileName: $0) })
            return MediaKind.allCases.filter(kinds.contains)
                .traverse { kind in
                    PathPattern.parse(pattern, for: kind).tapError { error in
                        let description =
                            "Error: --pattern is not a valid pattern for \(kind.rawValue) files: \(error.localizedDescription)"
                        let excerpt = OutputFormatter.excerpt(of: pattern, at: error)
                        OutputFormatter.printDiagnostic(
                            ([description] + excerpt.map { "  \($0)" }).joined(separator: "\n"))
                    }
                }
                .map(PathPatterns.init)
                .mapError { _ in ExitCode(2) }
        }
    }
}
