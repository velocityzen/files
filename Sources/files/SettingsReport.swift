import FilesKit
import Foundation

/// What `files check` says about one `.files`
struct SettingsReport {
    let path: String
    /// In the order of the lines
    let problems: [SettingError]
    /// What each right pattern does
    private let examples: [String]

    /// - Parameter path: Of a `.files`, or of the directory that it is in
    static func check(_ path: String) async -> SettingsReport {
        var isDirectory: ObjCBool = false
        let isThere = FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory)
        let file =
            isThere && !isDirectory.boolValue
            ? path : URL(filePath: path).appending(path: ".files").path(percentEncoded: false)
        guard let config = await Config.read(isThere ? file : path) else {
            return SettingsReport(missing: isThere ? file : path)
        }
        return SettingsReport(path: isThere ? file : path, config)
    }

    private init(missing path: String) {
        self.path = path
        problems = [
            SettingError(
                problem: .unreadable("there is no such file"), source: .file(path, line: nil),
                text: "")
        ]
        examples = []
    }

    private init(path: String, _ config: Config) {
        self.path = path
        // Each pattern alone, so that one wrong pattern does not hide what the others do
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
