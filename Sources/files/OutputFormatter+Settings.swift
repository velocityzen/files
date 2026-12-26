import ArgumentParser
import FilesKit
import Foundation

extension OutputFormatter {
    /// Without line ends, and without the characters that give orders to a terminal, for text
    /// that comes from a file
    static func printable(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar in
                    [.control, .lineSeparator, .paragraphSeparator]
                        .contains(scalar.properties.generalCategory) ? " " : scalar
                }))
    }

    /// The pattern, and a mark under the character where it is wrong
    static func excerpt(of pattern: String, at error: PathPatternError) -> [String] {
        guard !pattern.isEmpty else {
            return []
        }
        let before = printable(String(pattern.prefix(error.position - 1)))
        return [printable(pattern), String(repeating: " ", count: columns(before)) + "^"]
    }

    /// What is wrong, and the pattern below it if it is in one
    static func lines(_ error: SettingError, _ description: String) -> [String] {
        let excerpt =
            if case .invalidPattern(_, let problem) = error.problem {
                excerpt(of: error.text, at: problem)
            } else {
                [String]()
            }
        return [printable(description)] + excerpt.map { "  \($0)" }
    }
}

extension Result where Failure == SettingErrors {
    /// The value, or else all errors printed and the exit code for them: 2 in every command,
    /// before any file is touched
    func orExit() throws -> Success {
        switch self {
            case .success(let value): return value
            case .failure(let errors):
                for error in errors.all {
                    let lines = OutputFormatter.lines(error, "Error: \(error.localizedDescription)")
                    OutputFormatter.printDiagnostic(lines.joined(separator: "\n"))
                }
                if let error = errors.all.first(where: \.isUnreadable) {
                    OutputFormatter.printDiagnostic(
                        error.isAboutIgnore
                            ? "Use --no-ignore to run without a .filesignore"
                            : "Use --no-config to run without a .files")
                }
                Status.failed(errors.all.first?.localizedDescription ?? "")
                throw ExitCode(2)
        }
    }
}
