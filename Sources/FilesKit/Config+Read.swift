import Foundation

extension Config {
    /// Reads one `.files`, and nothing else. Each line that sets nothing is in `errors` or in
    /// `warnings`. Nil if there is no file at the path. A directory is none: `.files` is also a
    /// usual name for a folder of settings of other programs.
    @concurrent
    public static func read(_ path: String) async -> Config? {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
            !isDirectory.boolValue
        else {
            return nil
        }
        switch text(at: path) {
            case .success(let text): return Config(text, from: path)
            case .failure(let error):
                var config = Config()
                config.errors = [error]
                return config
        }
    }

    private static func text(at path: String) -> Result<String, SettingError> {
        let unreadable = { reason in
            SettingError(
                problem: .unreadable(reason), source: .file(path, line: nil), text: "")
        }
        return Result { try Data(contentsOf: URL(filePath: path)) }
            .mapError { unreadable(FileSystemError.Reason($0).description) }
            .flatMap { data in
                String(data: data, encoding: .utf8).map(Result.success)
                    ?? .failure(unreadable("they are not UTF-8 text"))
            }
    }

    private init(_ text: String, from path: String) {
        self.init()
        loadedFiles = [path]
        // Foundation keeps a byte order mark on some platforms
        let content = text.hasPrefix("\u{FEFF}") ? text.dropFirst() : text[...]
        for (index, line) in Self.lines(of: content).enumerated() {
            let line = Self.withoutComment(line).trimmingCharacters(in: .whitespaces)
            let source = SettingSource.file(path, line: index + 1)
            guard !line.isEmpty, let problem = read(line, from: source) else {
                continue
            }
            let error = SettingError(problem: problem, source: source, text: line)
            if error.stops { errors.append(error) } else { warnings.append(error) }
        }
    }

    /// `\r\n` is one end of a line, so the numbers of the lines are the ones of an editor
    private static func lines(of content: Substring) -> [Substring] {
        content.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
    }

    /// A line up to its comment, which starts at `#`, also after a value. A `#` after a `\` is
    /// part of a pattern.
    private static func withoutComment(_ line: Substring) -> Substring {
        var isEscaped = false
        return line.prefix { character in
            defer { isEscaped = character == "\\" && !isEscaped }
            return character != "#" || isEscaped
        }
    }

    /// Sets what the line says, or returns what is wrong with it
    private mutating func read(_ line: String, from source: SettingSource)
        -> SettingError.Problem?
    {
        let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else {
            return .noEqualsSign
        }
        guard let key = ConfigKey(rawValue: parts[0]) else {
            return .unknownKey(parts[0])
        }
        return set(key, to: parts[1], from: source) ? nil : .wrongValue(parts[1], key)
    }

    /// Whether the value is one for the key. One that is not sets nothing, so an earlier value
    /// stays.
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
                // Kept as it is, also a wrong one, for `PathPatterns.parse` to refuse
                key.patternKind.map { patterns[$0] = PatternSetting(value, from: source) } != nil
        }
    }

    private static func set<Value>(_ setting: inout Value?, to value: Value?) -> Bool {
        setting = value ?? setting
        return value != nil
    }

    private static func fraction(_ value: String) -> Double? {
        Double(value).flatMap { (0...1).contains($0) ? $0 : nil }
    }

    private static func flag(_ value: String) -> Bool? {
        switch value.lowercased() {
            case "true", "yes", "1": true
            case "false", "no", "0": false
            default: nil
        }
    }

    private static func name(_ value: String, in names: [String]) -> String? {
        names.contains(value) ? value : nil
    }
}
