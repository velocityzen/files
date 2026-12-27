import Foundation

extension Config {
    /// Reads one `.files` file.
    ///
    /// A line that cannot be used does not stop the read. It is in ``errors`` or ``warnings``.
    ///
    /// - Parameter path: The path of the file.
    /// - Returns: The settings in the file, or `nil` if there is no file at the path.
    @concurrent
    public static func read(from path: String) async -> Config? {
        switch await settingsText(at: path) {
            case .success(let text): return text.map { Config($0, from: path) }
            case .failure(let error):
                var config = Config()
                config.errors = [error]
                return config
        }
    }

    /// Creates a configuration from the text of a file.
    private init(_ text: String, from path: String) {
        self.init()
        loadedFiles = [path]
        for (index, line) in Self.lines(of: text).enumerated() {
            let line = Self.withoutComment(line).trimmingCharacters(in: .whitespaces)
            let source = SettingSource.file(path, line: index + 1)
            guard !line.isEmpty, let problem = read(line, from: source) else {
                continue
            }
            let error = SettingError(problem: problem, source: source, text: line)
            if error.isFatal { errors.append(error) } else { warnings.append(error) }
        }
    }

    /// Splits a text into lines. Empty lines stay, so the numbers are the same as in an editor.
    private static func lines(of content: String) -> [Substring] {
        content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    }

    /// Returns a line without its comment.
    ///
    /// A comment starts at a `#`, which can also be after a value. A `#` after a `\` is part of a
    /// pattern.
    private static func withoutComment(_ line: Substring) -> Substring {
        var isEscaped = false
        return line.prefix { character in
            defer { isEscaped = character == "\\" && !isEscaped }
            return character != "#" || isEscaped
        }
    }

    /// Reads one setting from a line, or returns the problem with the line.
    private mutating func read(_ line: String, from source: SettingSource)
        -> SettingError.Problem?
    {
        let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else {
            return ConfigKey(rawValue: line).map { .invalidValue("", $0) } ?? .missingEqualsSign
        }
        guard let key = ConfigKey(rawValue: parts[0]) else {
            return .unknownKey(parts[0])
        }
        return set(key, to: parts[1], from: source) ? nil : .invalidValue(parts[1], key)
    }

    /// Changes one setting. If the value is not valid, the previous value stays.
    ///
    /// - Returns: `true` if the value is valid for the key.
    private mutating func set(_ key: ConfigKey, to value: String, from source: SettingSource)
        -> Bool
    {
        switch key {
            case .matchPrecision: Self.set(&matchPrecision, to: Self.fraction(value))
            case .sizeTolerance: Self.set(&sizeTolerance, to: Self.fraction(value))
            case .concurrentReads:
                Self.set(&concurrentReads, to: Int(value).flatMap { $0 >= 1 ? $0 : nil })
            case .recursive: Self.set(&recursive, to: Self.flag(value))
            case .deletions: Self.set(&deletions, to: Self.flag(value))
            case .showMoreRight: Self.set(&showMoreRight, to: Self.flag(value))
            case .dryRun: Self.set(&dryRun, to: Self.flag(value))
            case .verbose: Self.set(&verbose, to: Self.flag(value))
            case .format: Self.set(&format, to: Self.name(value, in: Self.formats))
            case .twoWay: Self.set(&twoWay, to: Self.flag(value))
            case .conflictResolution:
                Self.set(&conflictResolution, to: Self.name(value, in: Self.conflictResolutions))
            case .noIgnore: Self.set(&noIgnore, to: Self.flag(value))
            case .imagePath, .musicPath, .videoPath:
                // Keep the text also if it is not valid. `PathPatterns.parse` reports the error.
                key.patternKind.map { patterns[$0] = PatternSetting(value, from: source) } != nil
        }
    }

    /// Changes a setting if the value is not `nil`, and returns `true` if it did.
    private static func set<Value>(_ setting: inout Value?, to value: Value?) -> Bool {
        setting = value ?? setting
        return value != nil
    }

    /// Parses a number from 0 to 1.
    private static func fraction(_ value: String) -> Double? {
        Double(value).flatMap { (0...1).contains($0) ? $0 : nil }
    }

    /// Parses a setting that is on or off.
    private static func flag(_ value: String) -> Bool? {
        switch value.lowercased() {
            case "true", "yes", "1": true
            case "false", "no", "0": false
            default: nil
        }
    }

    /// Returns the value if it is one of the names.
    private static func name(_ value: String, in names: [String]) -> String? {
        names.contains(value) ? value : nil
    }
}
