import Foundation

/// The rules that say which files and directories to ignore.
///
/// The rules use the same syntax as a `.gitignore` file:
///
/// - `*.log` ignores all files with this extension.
/// - `/build` ignores the item only at the top level.
/// - `docs/notes.txt` also has a slash before its end, so it ignores this item only in the folder
///   `docs` at the top level. Use `**/docs/notes.txt` for each level.
/// - `cache/` ignores only directories.
/// - `logs/**/debug` ignores the item at any level in `logs`.
/// - `!keep.log` includes a file that a previous rule ignores. This has no effect for a file in
///   an ignored folder.
/// - A line that starts with `#` is a comment.
///
/// ```swift
/// let ignore = Ignore(patterns: ["*.log", "!keep.log"])
/// ignore.shouldIgnore("build/debug.log")  // true
/// ignore.shouldIgnore("keep.log")  // false
/// ```
public struct Ignore: Sendable {
    private let patterns: [Pattern]
    /// The rules that a negation cannot change. See ``init(patterns:)``.
    private let alwaysIgnored: [Pattern]

    /// The paths of the `.filesignore` files that were read.
    public var loadedFiles: [String] = []

    /// The errors for `.filesignore` files that exist but cannot be read.
    ///
    /// Do not sync without the rules of such a file. The rules can protect files that a sync with
    /// deletions deletes. Use ``validated`` to stop in this case.
    public var errors: [SettingError] = []

    /// These rules, or the errors if a `.filesignore` file cannot be read.
    public var validated: Result<Ignore, SettingErrors> {
        errors.isEmpty ? .success(self) : .failure(SettingErrors(errors))
    }

    /// A Boolean value that indicates whether at least one `.filesignore` file was read.
    public var hasLoadedFiles: Bool { !loadedFiles.isEmpty }

    /// One rule, which is one line of a `.filesignore` file.
    private struct Pattern: Sendable {
        /// The line, as the user wrote it.
        let original: String
        /// A Boolean value that indicates whether the rule includes files again.
        let isNegation: Bool
        /// A Boolean value that indicates whether the rule applies only to directories.
        let isDirectoryOnly: Bool
        /// A Boolean value that indicates whether the letter case does not matter.
        let ignoresCase: Bool
        let regex: NSRegularExpression
        /// The UTF-8 bytes of a text that each matching path contains.
        ///
        /// The text is lowercase if the rule ignores the letter case. See ``translate(_:)``.
        let requiredText: [UInt8]

        /// Parses one line. The result is `nil` for an empty line or a comment.
        ///
        /// This reads Unicode scalars, not characters. A backslash must escape the next scalar also
        /// if both combine to one `Character`, for example if the next scalar is an accent.
        ///
        /// - Parameters:
        ///   - line: The text of the line.
        ///   - ignoringCase: Pass `true` to ignore the letter case of paths.
        init?(line: String, ignoringCase: Bool = false) {
            var scalars = Array(line.unicodeScalars)[...]

            // Remove white space at both ends, but keep a space at the end if a backslash escapes
            // it. `name\ ` matches a name that ends with a space, as in a .gitignore file.
            while let first = scalars.first, Self.isBlank(first) {
                scalars.removeFirst()
            }
            while let last = scalars.last, Self.isBlank(last), !Self.isEscaped(scalars.dropLast()) {
                scalars.removeLast()
            }

            // Ignore empty lines and comments
            guard let first = scalars.first, first != "#" else {
                return nil
            }

            // A rule that starts with `!` includes files again
            let isNegation = first == "!"
            if isNegation {
                scalars.removeFirst()
            }

            // A rule that ends with `/` applies only to directories
            let isDirectoryOnly = scalars.last == "/"
            if isDirectoryOnly {
                scalars.removeLast()
            }

            self.original = line
            self.isNegation = isNegation
            self.isDirectoryOnly = isDirectoryOnly
            self.ignoresCase = ignoringCase

            let (regexPattern, requiredText) = Self.translate(Array(scalars))
            // A file name can contain line breaks, so `.` must match them too
            var options: NSRegularExpression.Options = [.dotMatchesLineSeparators]
            if ignoringCase {
                options.insert(.caseInsensitive)
            }
            guard let regex = try? NSRegularExpression(pattern: regexPattern, options: options)
            else {
                return nil
            }

            self.regex = regex
            self.requiredText = Array(requiredText.utf8).map {
                ignoringCase ? Ignore.asciiLowercased($0) : $0
            }
        }

        private static func isBlank(_ scalar: Unicode.Scalar) -> Bool {
            CharacterSet.whitespaces.contains(scalar)
        }

        /// Returns `true` if a backslash escapes the scalar that follows these scalars.
        ///
        /// This is the case if the number of backslashes at the end is odd.
        private static func isEscaped(_ scalars: ArraySlice<Unicode.Scalar>) -> Bool {
            scalars.reversed().prefix { $0 == "\\" }.count % 2 == 1
        }

        /// Converts a rule to a regular expression.
        ///
        /// - Returns: The regular expression, and the longest text between two wildcards of the
        ///   rule. Each path that matches the rule contains this text.
        private static func translate(_ glob: [Unicode.Scalar]) -> (
            regex: String, requiredText: String
        ) {
            var pattern = ""
            var runs = [""]
            var i = 0

            // Adds a scalar that has no special meaning in the rule
            func appendLiteral(_ scalar: Unicode.Scalar) {
                if scalar.isASCII
                    && (scalar.properties.isAlphabetic || ("0"..."9").contains(scalar))
                    || scalar == "/" || scalar == "-" || scalar == "_"
                {
                    pattern.unicodeScalars.append(scalar)
                } else {
                    pattern += NSRegularExpression.escapedPattern(for: String(scalar))
                }
                runs[runs.count - 1].unicodeScalars.append(scalar)
            }

            // A rule with a `/` at its start or in the middle applies only at the top level. A `/`
            // at the end is not in `glob` any more.
            let isRooted = glob.contains("/")
            if isRooted {
                i = glob.first == "/" ? 1 : 0
                pattern = "^"
            }

            while i < glob.count {
                switch glob[i] {
                    case "*":
                        runs.append("")
                        if i + 1 < glob.count && glob[i + 1] == "*" {
                            if i + 2 < glob.count && glob[i + 2] == "/" {
                                // `**/` matches any number of directories, also none
                                pattern += "(.*/|)"
                                i += 2
                            } else if i + 2 >= glob.count {
                                // `**` at the end matches everything
                                pattern += ".*"
                                i += 1
                            } else {
                                // `**` before other text has the same meaning as `*`
                                pattern += "[^/]*"
                            }
                        } else {
                            // `*` matches any text without a slash
                            pattern += "[^/]*"
                        }

                    case "?":
                        pattern += "[^/]"
                        runs.append("")

                    case "\\":
                        // A backslash escapes the next scalar. At the end it has no effect.
                        guard i + 1 < glob.count else {
                            break
                        }
                        i += 1
                        appendLiteral(glob[i])

                    default:
                        appendLiteral(glob[i])
                }

                i += 1
            }

            // Any other rule can match at each level of the path
            if !isRooted {
                pattern = "(^|/)" + pattern
            }

            // A match must end at the end of the path. This uses `\z`, because `$` also matches
            // before a line break at the end.
            pattern += "\\z"

            return (pattern, runs.max { $0.utf8.count < $1.utf8.count } ?? "")
        }

        /// Returns `true` if the rule applies to the item at a path.
        ///
        /// A rule for a folder does not apply to the items in the folder.
        func matches(_ path: String, isDirectory: Bool) -> Bool {
            if isDirectoryOnly && !isDirectory {
                return false
            }

            // Most paths do not contain the required text. To search for it is much faster than to
            // run the regular expression. If the rule ignores the letter case, this search works
            // only for ASCII. For a path with other letters, the regular expression decides.
            if !requiredText.isEmpty,
                path.utf8.withContiguousStorageIfAvailable({ buffer in
                    ignoresCase
                        ? buffer.contains { $0 >= 0x80 }
                            || buffer.containsIgnoringASCIICase(bytes: requiredText)
                        : buffer.contains(bytes: requiredText)
                }) == false
            {
                return false
            }

            let range = NSRange(location: 0, length: path.utf16.count)
            return regex.firstMatch(in: path, options: [], range: range) != nil
        }
    }

    /// Creates rules that ignore nothing.
    public init() {
        self.patterns = []
        self.alwaysIgnored = []
    }

    /// Creates rules from the lines of a `.filesignore` file.
    ///
    /// If several rules apply to a path, the last one decides.
    ///
    /// These rules also ignore `.files`, `.filesignore` and the temporary files of an interrupted
    /// copy, in any letter case. A rule such as `!.files` does not change this. Without this
    /// protection, a source can change the settings of the next sync.
    ///
    /// - Parameter patterns: The rules. Empty lines and comments have no effect.
    public init(patterns: [String]) {
        self.patterns = patterns.compactMap { Pattern(line: $0) }
        self.alwaysIgnored = [
            ".filesignore", ".files", "*\(temporaryFileMarker)", "*\(temporaryFileMarker).*",
        ].compactMap { Pattern(line: $0, ignoringCase: true) }
    }

    /// Loads the rules from the `.filesignore` files of the user and of two directories.
    ///
    /// The rules of the home directory come first, then those of the left directory, and then those
    /// of the right directory. The last rule that applies to a path decides. A file that does not
    /// exist is not an error. A file that cannot be read is in ``errors``.
    ///
    /// - Parameters:
    ///   - leftPath: The path of the left directory.
    ///   - rightPath: The path of the right directory.
    ///   - home: The home directory of the user.
    /// - Returns: The rules of all files.
    public static func load(
        leftPath: String, rightPath: String, home: URL = .homeDirectory
    ) async -> Ignore {
        var filePaths: [String] = []

        filePaths.append(home.appending(path: ".filesignore").path(percentEncoded: false))

        filePaths.append(
            URL(fileURLWithPath: leftPath)
                .appendingPathComponent(".filesignore")
                .path(percentEncoded: false)
        )

        filePaths.append(
            URL(fileURLWithPath: rightPath)
                .appendingPathComponent(".filesignore")
                .path(percentEncoded: false)
        )

        // Read all files at the same time
        let texts = await withTaskGroup(of: (Int, Result<String?, SettingError>).self) { group in
            for (index, path) in filePaths.enumerated() {
                group.addTask { (index, await settingsText(at: path)) }
            }
            return await group.reduce(into: []) { $0.append($1) }
        }

        var patterns: [String] = []
        var loadedFiles: [String] = []
        var errors: [SettingError] = []
        for (index, text) in texts.sorted(by: { $0.0 < $1.0 }) {
            switch text {
                case .success(let text?):
                    patterns += text.components(separatedBy: .newlines)
                    loadedFiles.append(filePaths[index])
                case .success(nil): break
                case .failure(let error): errors.append(error)
            }
        }

        var ignore = Ignore(patterns: patterns)
        ignore.loadedFiles = loadedFiles
        ignore.errors = errors
        return ignore
    }

    /// Returns the lowercase form of an ASCII letter, or the same byte if it is not one.
    fileprivate static func asciiLowercased(_ byte: UInt8) -> UInt8 {
        (0x41...0x5A).contains(byte) ? byte | 0x20 : byte
    }

    /// Returns a Boolean value that indicates whether to ignore an item.
    ///
    /// Everything in an ignored folder is also ignored.
    ///
    /// - Parameters:
    ///   - relativePath: The path of the item, relative to the compared directory.
    ///   - isDirectory: Pass `true` if the item is a directory.
    public func shouldIgnore(_ relativePath: String, isDirectory: Bool = false) -> Bool {
        folders(of: relativePath).contains { ignoresItem(at: $0, isDirectory: true) }
            || ignoresItem(at: relativePath, isDirectory: isDirectory)
    }

    /// Returns `true` if the rules ignore the item itself. This does not look at its folders.
    ///
    /// A scan uses this, because it never looks into an ignored folder.
    func ignoresItem(at relativePath: String, isDirectory: Bool) -> Bool {
        if alwaysIgnored.contains(where: { $0.matches(relativePath, isDirectory: isDirectory) }) {
            return true
        }

        var ignored = false

        for pattern in patterns {
            if pattern.matches(relativePath, isDirectory: isDirectory) {
                ignored = !pattern.isNegation
            }
        }

        return ignored
    }
}

extension UnsafeBufferPointer<UInt8> {
    /// Returns `true` if the buffer contains these bytes one after another.
    fileprivate func contains(bytes: [UInt8]) -> Bool {
        guard let first = bytes.first, bytes.count <= count else {
            return false
        }
        return (0...(count - bytes.count)).contains { start in
            self[start] == first && self[start..<(start + bytes.count)].elementsEqual(bytes)
        }
    }

    /// Returns `true` if the buffer contains these bytes one after another, in any letter case.
    ///
    /// - Parameter bytes: The bytes to find. Their ASCII letters must be lowercase.
    fileprivate func containsIgnoringASCIICase(bytes: [UInt8]) -> Bool {
        guard bytes.count <= count else {
            return false
        }
        return (0...(count - bytes.count)).contains { start in
            self[start..<(start + bytes.count)].lazy.map(Ignore.asciiLowercased).elementsEqual(
                bytes)
        }
    }
}
