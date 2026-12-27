import FilesKit
import Foundation

/// The result of `files check` for one `.files` file.
struct SettingsReport {
    /// The path of the file.
    let path: String
    /// The problems, in the order of their lines.
    let problems: [SettingError]
    /// A sentence with an example path for each valid pattern.
    private let examples: [String]

    /// Finds the problems in a `.files` file.
    ///
    /// - Parameter path: The path of the file or of its directory.
    static func check(_ path: String) async -> SettingsReport {
        var isDirectory: ObjCBool = false
        let isThere = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        let file =
            isThere && !isDirectory.boolValue
            ? path : URL(filePath: path).appending(path: ".files").path(percentEncoded: false)
        guard let config = await Config.read(from: isThere ? file : path) else {
            return SettingsReport(missing: isThere ? file : path)
        }
        return SettingsReport(path: isThere ? file : path, config)
    }

    /// Creates the report for a file that does not exist.
    private init(missing path: String) {
        self.path = path
        problems = [
            SettingError(
                problem: .unreadable("there is no such file"), source: .file(path, line: nil),
                text: "")
        ]
        examples = []
    }

    /// Creates the report for a file with these settings.
    private init(path: String, _ config: Config) {
        self.path = path
        // Parse each pattern separately, so that the valid ones still give an example
        let results = config.patterns.map { kind, setting in
            (kind, PathPatterns.parse([kind: setting], twoWay: config.twoWay ?? false))
        }
        let wrong = results.flatMap { _, result in
            if case .failure(let errors) = result { errors.all } else { [SettingError]() }
        }
        problems = (config.errors + config.warnings + wrong).sortedByLine()
        examples = MediaKind.allCases.compactMap { kind in
            results.first { $0.0 == kind }
                .flatMap { try? $0.1.get()[kind]?.example }
                .map { "\(kind.settingName) gives paths such as \($0)" }
        }
    }

    /// The lines to print.
    var text: String {
        let count = problems.isEmpty ? "no problems" : Status.count(problems.count, "problem")
        let lines =
            problems.flatMap { problem in
                OutputFormatter.lines(
                    problem,
                    problem.line > 0
                        ? "line \(problem.line): \(problem.message)" : problem.message)
            } + examples.map(OutputFormatter.printable)
        return (["\(OutputFormatter.printable(path)): \(count)"] + lines.map { "  \($0)" })
            .joined(separator: "\n")
    }
}
