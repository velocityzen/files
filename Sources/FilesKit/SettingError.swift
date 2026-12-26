import Foundation

/// Where a user wrote a setting
public enum SettingSource: Sendable, Equatable {
    case commandLine
    /// The path of a `.files`, and the line in it, counted from 1. No line means the whole file.
    case file(String, line: Int?)
}

/// A setting that does not do what the user wanted, and where it is
public struct SettingError: Error, Sendable, Equatable, LocalizedError {
    public enum Problem: Sendable, Equatable {
        case invalidPattern(MediaKind, PathPatternError)
        /// A pattern leads from a file's tags to its path, and nothing leads back
        case patternInTwoWaySync(MediaKind)
        case unknownKey(String)
        case wrongValue(String, ConfigKey)
        case noEqualsSign
        /// The file is there, but nothing in it can be used. The text says why.
        case unreadable(String)
    }

    public let problem: Problem
    public let source: SettingSource
    /// The pattern, or the line in the file, as the user wrote it
    public let text: String

    /// Counted from 1, or 0 if it is not about one line
    public var line: Int {
        if case .file(_, let line?) = source { line } else { 0 }
    }

    public init(problem: Problem, source: SettingSource, text: String) {
        self.problem = problem
        self.source = source
        self.text = text
    }

    /// Whether a command stops at it, and does not only warn. Without its pattern, each file
    /// would get a wrong name, so a line that looks like one stops it too. A file that can't be
    /// read could have had a pattern or `dryRun = true` in it.
    var stops: Bool {
        switch problem {
            case .invalidPattern, .patternInTwoWaySync, .unreadable: true
            case .unknownKey, .noEqualsSign: text.contains("{")
            case .wrongValue: false
        }
    }

    /// Whether it is of no interest to a run without patterns
    public var isAboutPattern: Bool {
        !isUnreadable && stops
    }

    /// Whether nobody knows what the file has in it
    public var isUnreadable: Bool {
        if case .unreadable = problem { true } else { false }
    }

    /// Whether the file is a `.filesignore`, and not a `.files`
    public var isAboutIgnore: Bool {
        if case .file(let path, _) = source { path.hasSuffix(".filesignore") } else { false }
    }

    /// "/Photos/.files, line 3: unknown setting `deletons`. Did you mean `deletions`?"
    public var errorDescription: String? {
        switch source {
            case .commandLine: message
            case .file(let path, let line?): "\(path), line \(line): \(message)"
            case .file(let path, nil): "\(path): \(message)"
        }
    }

    /// What is wrong, without the place
    public var message: String {
        switch problem {
            case .invalidPattern(let kind, let error):
                "\(name(of: kind)) is not a valid pattern: \(error.localizedDescription)"
            case .patternInTwoWaySync(let kind):
                "\(name(of: kind)) names files in one direction only, and two-way sync"
                    + " needs both. Turn off one of them with --no-patterns or --no-two-way"
            case .unknownKey(let name):
                "unknown setting `\(name)`. " + Self.hint(for: name)
            case .wrongValue("", let key):
                "`\(key.rawValue)` has no value. After `\(key.rawValue) =`, write \(key.allowed)"
            case .wrongValue(let value, let key):
                "`\(value)` is not a value for `\(key.rawValue)`. Write \(key.allowed)"
            case .noEqualsSign:
                "`\(text)` sets nothing. Write `key = value`, or a `#` before a comment"
            case .unreadable(let reason): "the file cannot be read: \(reason)"
        }
    }

    private func name(of kind: MediaKind) -> String {
        source == .commandLine ? "--\(kind.rawValue)-path" : kind.settingName
    }

    private static func hint(for name: String) -> String {
        let keys = ConfigKey.allCases.map(\.rawValue)
        return name.misspelled(oneOf: keys).map { "Did you mean `\($0)`?" }
            ?? "The settings are \(keys.joined(separator: ", "))"
    }
}

/// Everything that stops a command before it starts
public struct SettingErrors: Error, Sendable, Equatable {
    /// Those of the command line first, then in the order of the lines
    public let all: [SettingError]

    public init(_ all: [SettingError]) {
        self.all = all.sortedByLine()
    }
}

extension [SettingError] {
    public func sortedByLine() -> [SettingError] {
        sorted { $0.line < $1.line }
    }
}
