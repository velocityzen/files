import ArgumentParser
import FilesKit
import Foundation

extension OutputFormatter {
    /// Makes text from a file safe to print.
    ///
    /// This replaces line breaks and control characters with spaces, because a control character
    /// can change the state of a terminal.
    static func printable(_ text: String) -> String {
        String(
            String.UnicodeScalarView(
                text.unicodeScalars.map { scalar in
                    [.control, .lineSeparator, .paragraphSeparator]
                        .contains(scalar.properties.generalCategory) ? " " : scalar
                }))
    }

    /// Returns a line with the pattern, and a line with a mark under the character with the error.
    static func excerpt(of pattern: String, at error: PathPatternError) -> [String] {
        guard !pattern.isEmpty else {
            return []
        }
        let before = printable(String(pattern.prefix(error.position - 1)))
        return [printable(pattern), String(repeating: " ", count: columns(before)) + "^"]
    }

    /// Returns the lines that describe an error. For an error in a pattern, they show the pattern.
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
    /// Returns the value, or prints all errors and stops the command.
    ///
    /// - Throws: The exit code 2. Every command uses it for settings that are not valid. No file
    ///   changes before this point.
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
