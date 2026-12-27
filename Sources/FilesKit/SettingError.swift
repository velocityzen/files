import Foundation

/// The place where a user wrote a setting.
public enum SettingSource: Sendable, Equatable {
    /// An option on the command line.
    case commandLine
    /// A file at this path.
    ///
    /// The first line has the number 1. The line is `nil` for a problem with the whole file.
    case file(String, line: Int?)
}

/// A problem with a setting, and the place of the setting.
public struct SettingError: Error, Sendable, Equatable, LocalizedError {
    /// A problem with a setting.
    public enum Problem: Sendable, Equatable {
        /// The path pattern for this kind of media is not valid.
        case invalidPattern(MediaKind, PathPatternError)
        /// The user has a path pattern for this kind of media, but the sync has two directions.
        ///
        /// A pattern makes a path from the tags of a file. The opposite direction is not possible.
        case patternInTwoWaySync(MediaKind)
        /// There is no setting with this name.
        case unknownKey(String)
        /// The value is not valid for the setting.
        case invalidValue(String, ConfigKey)
        /// The line has no equals sign.
        case missingEqualsSign
        /// The file exists but cannot be read. The text gives the reason.
        case unreadable(String)
    }

    /// The problem.
    public let problem: Problem
    /// The place where the user wrote the setting.
    public let source: SettingSource
    /// The pattern or the line of the file, as the user wrote it.
    public let text: String

    /// The number of the line, counted from 1, or 0 if the problem does not belong to one line.
    public var line: Int {
        if case .file(_, let line?) = source { line } else { 0 }
    }

    /// Creates an error.
    ///
    /// - Parameters:
    ///   - problem: The problem.
    ///   - source: The place where the user wrote the setting.
    ///   - text: The pattern or the line of the file, as the user wrote it.
    public init(problem: Problem, source: SettingSource, text: String) {
        self.problem = problem
        self.source = source
        self.text = text
    }

    /// A Boolean value that indicates whether a command must stop because of this problem.
    ///
    /// Without its pattern, a sync gives each file a wrong path. A command must therefore also stop
    /// at an unknown line that looks like a pattern, which is a line with a brace. It must stop at
    /// a file that cannot be read, because the file can contain a pattern or `dryRun = true`.
    var isFatal: Bool {
        switch problem {
            case .invalidPattern, .patternInTwoWaySync, .unreadable: true
            case .unknownKey, .missingEqualsSign: text.contains("{")
            case .invalidValue: false
        }
    }

    /// A Boolean value that indicates whether the problem matters only to a command with patterns.
    public var isAboutPattern: Bool {
        !isUnreadable && isFatal
    }

    /// A Boolean value that indicates whether the file cannot be read.
    public var isUnreadable: Bool {
        if case .unreadable = problem { true } else { false }
    }

    /// A Boolean value that indicates whether the problem is in a `.filesignore` file.
    public var isAboutIgnore: Bool {
        if case .file(let path, _) = source { path.hasSuffix(".filesignore") } else { false }
    }

    /// A description of the problem and its place, for the user.
    ///
    /// For example: "/Photos/.files, line 3: unknown setting `deletons`. Did you mean `deletions`?"
    public var errorDescription: String? {
        switch source {
            case .commandLine: message
            case .file(let path, let line?): "\(path), line \(line): \(message)"
            case .file(let path, nil): "\(path): \(message)"
        }
    }

    /// A description of the problem without its place.
    public var message: String {
        switch problem {
            case .invalidPattern(let kind, let error):
                "\(name(of: kind)) is not a valid pattern: \(error.localizedDescription)"
            case .patternInTwoWaySync(let kind):
                "\(name(of: kind)) names files in one direction only, and two-way sync"
                    + " needs both. Turn off one of them with --no-patterns or --no-two-way"
            case .unknownKey(let name):
                "unknown setting `\(name)`. " + Self.hint(for: name)
            case .invalidValue("", let key):
                "`\(key.rawValue)` has no value. After `\(key.rawValue) =`, write \(key.valueDescription)"
            case .invalidValue(let value, let key):
                "`\(value)` is not a value for `\(key.rawValue)`. Write \(key.valueDescription)"
            case .missingEqualsSign:
                "`\(text)` sets nothing. Write `key = value`, or a `#` before a comment"
            case .unreadable(let reason): "the file cannot be read: \(reason)"
        }
    }

    /// Returns the name of the pattern setting, as an option or as a line in a file.
    private func name(of kind: MediaKind) -> String {
        source == .commandLine ? "--\(kind.rawValue)-path" : kind.settingName
    }

    /// Returns a sentence with the setting that the user probably wanted, or with all settings.
    private static func hint(for name: String) -> String {
        let keys = ConfigKey.allCases.map(\.rawValue)
        return name.misspelled(oneOf: keys).map { "Did you mean `\($0)`?" }
            ?? "The settings are \(keys.joined(separator: ", "))"
    }
}

/// All the settings errors for which a command cannot start.
public struct SettingErrors: Error, Sendable, Equatable {
    /// The errors: first those of the command line, then the others by the number of their line.
    public let all: [SettingError]

    /// Creates an error from several settings errors. Their order does not matter.
    ///
    /// - Parameter all: The errors.
    public init(_ all: [SettingError]) {
        self.all = all.sortedByLine()
    }
}

extension [SettingError] {
    /// Returns the errors in the order of their lines. Errors without a line come first.
    package func sortedByLine() -> [SettingError] {
        sorted { $0.line < $1.line }
    }
}
